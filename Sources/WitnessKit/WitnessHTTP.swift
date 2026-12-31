import CryptoKit
import Foundation

struct HTTPRequest: Sendable {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
}

enum HTTPParseResult {
    case incomplete
    case request(HTTPRequest)
    case reject(Int)
}

enum HTTPParser {
    static let maxHeaderBytes = 8_192
    static let maxBodyBytes = 4_096

    static let relayBodyBytes = 48 * 1024

    static func parse(_ data: Data, allowLargeRelay: (String?) -> Bool = { _ in false }) -> HTTPParseResult {
        guard let divider = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > maxHeaderBytes ? .reject(431) : .incomplete
        }
        guard divider.lowerBound <= maxHeaderBytes,
              let header = String(data: data[..<divider.lowerBound], encoding: .utf8),
              !header.contains("\0") else { return .reject(400) }
        let lines = header.components(separatedBy: "\r\n")
        guard let first = lines.first else { return .reject(400) }
        let pieces = first.split(separator: " ", omittingEmptySubsequences: false)
        guard pieces.count == 3, pieces[2] == "HTTP/1.1" || pieces[2] == "HTTP/1.0",
              pieces[1].hasPrefix("/"), lines.count <= 65 else { return .reject(400) }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex,
                  !line.hasPrefix(" "), !line.hasPrefix("\t") else { return .reject(400) }
            let name = line[..<colon].lowercased()
            guard name.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }),
                  headers[name] == nil else { return .reject(400) }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !value.unicodeScalars.contains(where: { $0.value < 32 && $0.value != 9 }) else { return .reject(400) }
            headers[name] = value
        }
        guard headers["transfer-encoding"] == nil else { return .reject(400) }
        let method = String(pieces[0])
        var length = 0
        if let supplied = headers["content-length"] {
            guard !supplied.isEmpty, supplied.utf8.allSatisfy({ (48...57).contains($0) }),
                  let parsed = Int(supplied) else { return .reject(400) }
            length = parsed
        } else if method == "POST" { return .reject(411) }
        if length > maxBodyBytes {
            guard length <= relayBodyBytes, method == "POST", pieces[1] == "/v1/service/relay",
                  allowLargeRelay(headers["authorization"]) else { return .reject(413) }
        }
        let bodyStart = divider.upperBound
        let available = data.count - bodyStart
        guard available >= length else { return .incomplete }
        guard available == length else { return .reject(400) }
        return .request(HTTPRequest(method: method, path: String(pieces[1]), headers: headers,
                                    body: Data(data[bodyStart...])))
    }
}

/// A bearer token issued to one paired server. It is accepted only for
/// requests that name this node, so a leaked token cannot impersonate a sibling
/// and can be revoked on its own.
public struct WitnessNodeToken: Codable, Sendable, Equatable {
    public let nodeID: String
    public let token: String
    public let name: String?
    /// The token this one replaced. Admitted only until `previousExpires`, so a client whose
    /// rotation response was lost can retry and collect the current token.
    public let previousToken: String?
    public let previousExpires: Date?
    public let transferKey: Data?
    public init(nodeID: String, token: String, name: String? = nil,
                previousToken: String? = nil, previousExpires: Date? = nil, transferKey: Data? = nil) {
        self.nodeID = nodeID; self.token = token; self.name = name
        self.transferKey = transferKey
        self.previousToken = previousToken; self.previousExpires = previousExpires
    }
}

public struct WitnessServiceCredential: Sendable {
    public static let maxNodeTokens = 32
    public let clusterID: String
    public let token: String
    /// The shared token this one replaced, while a rotation grace period lasts. It can still
    /// authenticate, and `/v1/credential/rotate` returns the current token to its holder.
    public let previousToken: String?
    /// When the previous shared token stops authenticating. Checked on every
    /// request, so a missed reconfiguration cannot extend the grace period.
    public let previousTokenExpires: Date?
    public let nodeTokens: [WitnessNodeToken]
    public let primaryPreference: WitnessPrimaryPreference
    public let coordinationPolicy: CoordinationPolicy
    public let leaseSeconds: Double
    public let maximumCheckpointAgeSeconds: Int
    /// When true, lease requests without the session protocol (0.2.0 clients)
    /// are refused before any lease state is read.
    public let requireLeaseSessions: Bool
    /// When false, the shared service token (current and previous) is refused
    /// on every route. Paired servers use their own node tokens.
    public let allowsSharedToken: Bool
    public init(clusterID: String, token: String, previousToken: String? = nil, previousTokenExpires: Date? = nil,
                nodeTokens: [WitnessNodeToken] = [],
                primaryPreference: WitnessPrimaryPreference = .init(),
                coordinationPolicy: CoordinationPolicy = .init(), leaseSeconds: Double = LeaseStore.leaseDuration,
                requireLeaseSessions: Bool = false, allowsSharedToken: Bool = true, maximumCheckpointAgeSeconds: Int = 0) {
        self.clusterID = clusterID
        self.token = token
        self.previousToken = previousToken
        self.previousTokenExpires = previousTokenExpires
        self.nodeTokens = nodeTokens
        self.primaryPreference = primaryPreference
        self.coordinationPolicy = coordinationPolicy
        self.maximumCheckpointAgeSeconds = maximumCheckpointAgeSeconds
        self.leaseSeconds = leaseSeconds
        self.requireLeaseSessions = requireLeaseSessions
        self.allowsSharedToken = allowsSharedToken
    }
}

/// Who a bearer token speaks for. `nodeID` is nil for the shared service token.
struct WitnessIdentity: Sendable, Equatable {
    let clusterID: String
    let nodeID: String?
    /// True when the caller presented a token that has since been replaced.
    var usedPrevious = false
    /// Node IDs in this service that have their own node token. The shared
    /// token can never speak for them.
    var pairedNodeIDs: Set<String> = []

    /// A node token may only act as its own node. The shared service token may
    /// act only for nodes that have not been paired with their own token.
    func permits(nodeID claimed: String?) -> Bool {
        guard let nodeID else {
            guard let claimed else { return true }
            return !pairedNodeIDs.contains(claimed)
        }
        return claimed == nil || claimed == nodeID
    }
}

struct WitnessAuthorization: Sendable {
    private struct NodeCode: Sendable { let identity: WitnessIdentity; let code: Data; let expires: Date? }
    private let codes: [String: Data]
    private let nodeCodes: [NodeCode]
    private let previousCodes: [String: (code: Data, expires: Date?)]
    private let previousNodeCodes: [NodeCode]
    private let pairedNodes: [String: Set<String>]
    private static let authContext = Data("Ruru-auth-v1".utf8)
    init() { codes = [:]; nodeCodes = []; previousCodes = [:]; previousNodeCodes = []; pairedNodes = [:] }

    init(services: [WitnessServiceCredential]) throws {
        let everyToken = services.flatMap {
            [$0.token] + [$0.previousToken].compactMap { $0 } +
                $0.nodeTokens.flatMap { [$0.token] + [$0.previousToken].compactMap { $0 } }
        }
        guard services.count <= 32,
              Set(services.map(\.clusterID)).count == services.count,
              Set(everyToken).count == everyToken.count else { throw WitnessError.invalidConfiguration }
        var codes: [String: Data] = [:]
        var nodeCodes: [NodeCode] = []
        var previousCodes: [String: (code: Data, expires: Date?)] = [:]
        var previousNodeCodes: [NodeCode] = []
        var paired: [String: Set<String>] = [:]
        func valid(_ token: String) -> Bool {
            token.utf8.count >= 32 && token.utf8.count <= 512 && !token.contains(where: \.isWhitespace)
        }
        func code(_ token: String) -> Data {
            Data(HMAC<SHA256>.authenticationCode(for: Self.authContext, using: SymmetricKey(data: Data(token.utf8))))
        }
        for service in services {
            guard !service.clusterID.isEmpty, service.clusterID.utf8.count <= 128,
                  !service.clusterID.contains(where: { $0.isNewline }),
                  service.token.utf8.count >= 32, service.token.utf8.count <= 512,
                  !service.token.contains(where: \.isWhitespace),
                  service.primaryPreference.isValid, service.coordinationPolicy.isValid,
                  LeaseStore.leaseDurationRange.contains(service.leaseSeconds) else { throw WitnessError.invalidConfiguration }
            if service.allowsSharedToken { codes[service.clusterID] = code(service.token) }
            if let previous = service.previousToken {
                guard valid(previous) else { throw WitnessError.invalidConfiguration }
                if service.allowsSharedToken { previousCodes[service.clusterID] = (code(previous), service.previousTokenExpires) }
            }
            paired[service.clusterID] = Set(service.nodeTokens.map(\.nodeID))
            let keys = service.nodeTokens.compactMap(\.transferKey)
            guard keys.allSatisfy({ $0.count == 32 }), Set(keys).count == keys.count,
                  service.nodeTokens.count <= WitnessServiceCredential.maxNodeTokens,
                  Set(service.nodeTokens.map(\.nodeID)).count == service.nodeTokens.count else { throw WitnessError.invalidConfiguration }
            for node in service.nodeTokens {
                guard WitnessPrimaryPreference.validNodeID(node.nodeID),
                      node.token.utf8.count >= 32, node.token.utf8.count <= 512,
                      !node.token.contains(where: \.isWhitespace) else { throw WitnessError.invalidConfiguration }
                nodeCodes.append(NodeCode(identity: WitnessIdentity(clusterID: service.clusterID, nodeID: node.nodeID),
                                          code: code(node.token), expires: nil))
                if let previous = node.previousToken {
                    guard valid(previous) else { throw WitnessError.invalidConfiguration }
                    previousNodeCodes.append(NodeCode(identity: WitnessIdentity(clusterID: service.clusterID, nodeID: node.nodeID, usedPrevious: true),
                                                      code: code(previous), expires: node.previousExpires))
                }
            }
        }
        self.codes = codes
        self.nodeCodes = nodeCodes
        self.previousCodes = previousCodes
        self.previousNodeCodes = previousNodeCodes
        pairedNodes = paired
    }
    func cluster(for header: String?) -> String? { identity(for: header)?.clusterID }

    /// Compares against every credential so timing does not reveal which one matched.
    func identity(for header: String?) -> WitnessIdentity? {
        guard let header, header.hasPrefix("Bearer "), header.utf8.count <= 519 else { return nil }
        let suppliedKey = SymmetricKey(data: Data(header.dropFirst(7).utf8))
        var matched: WitnessIdentity?
        for (cluster, code) in codes {
            if HMAC<SHA256>.isValidAuthenticationCode(code, authenticating: Self.authContext, using: suppliedKey) {
                matched = WitnessIdentity(clusterID: cluster, nodeID: nil, pairedNodeIDs: pairedNodes[cluster] ?? [])
            }
        }
        for node in nodeCodes {
            if HMAC<SHA256>.isValidAuthenticationCode(node.code, authenticating: Self.authContext, using: suppliedKey) {
                matched = node.identity
            }
        }
        let now = Date()
        for (cluster, previous) in previousCodes {
            if HMAC<SHA256>.isValidAuthenticationCode(previous.code, authenticating: Self.authContext, using: suppliedKey),
               previous.expires.map({ $0 > now }) ?? true {
                matched = WitnessIdentity(clusterID: cluster, nodeID: nil, usedPrevious: true,
                                          pairedNodeIDs: pairedNodes[cluster] ?? [])
            }
        }
        for node in previousNodeCodes {
            if HMAC<SHA256>.isValidAuthenticationCode(node.code, authenticating: Self.authContext, using: suppliedKey) {
                if node.expires.map({ $0 > now }) ?? true {
                    matched = node.identity
                }
            }
        }
        return matched
    }
}

/// What the app decided about a `POST /v1/credential/rotate` request.
public enum WitnessRotationOutcome: Sendable, Equatable {
    /// `token` is the caller's current credential; the one they presented stays valid for `previousValidSeconds`.
    case issued(token: String, previousValidSeconds: Double)
    /// A shared-token caller asked while no rotation was in progress.
    case notPending
    case throttled
    case failed
}

/// Supplied by the application, which owns persistence. Called only after the bearer token authenticated.
/// `usedPrevious` is true when the caller still holds a replaced token and just needs the current one.
public typealias WitnessCredentialRotator = @Sendable (_ clusterID: String, _ nodeID: String?, _ usedPrevious: Bool) async -> WitnessRotationOutcome

struct WitnessRouter: Sendable {
    let store: LeaseStore
    private let relay = ServiceRelay()
    private let authorization: WitnessAuthorization
    let services: [WitnessServiceCredential]
    let catalogue: CoordinationCatalogue
    let pairing: PairingDesk
    let participants: ParticipantPresence
    let operationalStatus: OperationalStatusRegistry
    private let authorityVersion: String?
    private let authorityBuild: String?
    private let policies: [String: WitnessServicePolicy]
    private let leaseSeconds: [String: Double]
    private let rotator: WitnessCredentialRotator?
    private let lookupClock: @Sendable () -> Double
    private let lookupObservationHook: @Sendable () async -> Void

    init(store: LeaseStore, clusterID: String, token: String, authorityVersion: String? = nil,
         authorityBuild: String? = nil) throws {
        try self.init(store: store, services: [WitnessServiceCredential(clusterID: clusterID, token: token)],
                      authorityVersion: authorityVersion, authorityBuild: authorityBuild)
    }

    init(store: LeaseStore, services: [WitnessServiceCredential], catalogue: CoordinationCatalogue? = nil,
         pairing: PairingDesk? = nil, participants: ParticipantPresence? = nil,
         operationalStatus: OperationalStatusRegistry? = nil, authorityVersion: String? = nil,
         authorityBuild: String? = nil, rotator: WitnessCredentialRotator? = nil,
         lookupClock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime },
         lookupObservationHook: @escaping @Sendable () async -> Void = {}) throws {
        self.rotator = rotator
        self.lookupClock = lookupClock
        self.lookupObservationHook = lookupObservationHook
        authorization = try WitnessAuthorization(services: services)
        self.services = services
        self.store = store
        self.catalogue = try catalogue ?? CoordinationCatalogue(services: services)
        self.pairing = pairing ?? PairingDesk()
        self.participants = try participants ?? ParticipantPresence(services: services)
        self.operationalStatus = try operationalStatus ?? OperationalStatusRegistry(services: services)
        self.authorityVersion = authorityVersion
        self.authorityBuild = authorityBuild
        policies = Dictionary(uniqueKeysWithValues: services.map {
            ($0.clusterID, WitnessServicePolicy(clusterID: $0.clusterID, preference: $0.primaryPreference))
        })
        leaseSeconds = Dictionary(uniqueKeysWithValues: services.map { ($0.clusterID, $0.leaseSeconds) })
    }

    func route(_ request: HTTPRequest) async -> LeaseReply {
        if request.method == "GET", request.path == "/v1/participants/owner-location" {
            return await ownerLocation(request)
        }
        if request.path.hasPrefix("/v1/participants/") { return await participants.route(request) }
        if request.method == "POST", request.path == "/v1/operational-status/application-ready" {
            guard let identity = authorization.identity(for: request.headers["authorization"]) else {
                return .error("unauthorized", status: 401)
            }
            guard let node = identity.nodeID, !identity.usedPrevious else {
                return .error("current_node_credential_required", status: 403)
            }
            guard let report = try? JSONDecoder().decode(LeaseRequest.self, from: request.body),
                  report.hasValidSession, report.term > 0 else { return .error("invalid_request", status: 400) }
            guard identity.clusterID == report.clusterID, node == report.nodeID else {
                return .error("forbidden_node", status: 403)
            }
            do {
                guard try await store.recordApplicationReady(report) else {
                    return .error("confirmation_unavailable", status: 409)
                }
                return LeaseReply(status: 200, body: Data(#"{"version":1,"accepted":true}"#.utf8))
            } catch { return .error("authority_unavailable", status: 503) }
        }
        if request.path.hasPrefix("/v1/operational-status/") { return await operationalStatus.route(request) }
        if request.path.hasPrefix("/v1/coordination/") { return await catalogue.route(request) }
        if request.method == "GET", request.path == "/health" || request.path.hasPrefix("/health?") {
            return health()
        }
        if request.method == "POST", request.path == "/v1/pair" || request.path == "/v1/pair/status" {
            return await routePairing(request)
        }
        if request.method == "POST", request.path == "/v1/credential/rotate" {
            return await routeRotation(request)
        }
        if request.method == "GET", request.path == "/v1/service" {
            guard let identity = authorization.identity(for: request.headers["authorization"]),
                  let service = services.first(where: { $0.clusterID == identity.clusterID }) else {
                return .error("unauthorized", status: 401)
            }
            let cluster = identity.clusterID
            do {
                let started = ContinuousClock.now
                async let roles = participants.snapshot()
                async let reports = operationalStatus.readinessSnapshot(for: cluster)
                let status = try await store.status(for: cluster)
                let samples = await (roles, reports)
                let duration = started.duration(to: .now).components
                let elapsed = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
                let evidence = await store.standbyEvidence(for: service, lease: status.lease, presence: samples.0,
                                                          reports: samples.1, elapsed: elapsed)
                let body = try JSONEncoder().encode(WitnessServiceDescription(service: service, lease: status.lease,
                                                                             recoverySeconds: status.recoverySeconds,
                                                                             authorityVersion: authorityVersion,
                                                                             authorityBuild: authorityBuild,
                                                                             rotationAvailable: rotator != nil,
                                                                             rotationPending: identity.usedPrevious,
                                                                             standbyEvidence: evidence,
                                                                             applicationDiagnostics: identity.nodeID != nil && !identity.usedPrevious))
                return LeaseReply(status: 200, body: body)
            } catch { return .error("authority_unavailable", status: 503) }
        }
        if request.method == "POST", request.path == "/v1/service/departure" {
            struct Departure: Decodable { let leaseID: String }
            guard let identity = authorization.identity(for: request.headers["authorization"]),
                  let node = identity.nodeID, !identity.usedPrevious,
                  let departure = try? JSONDecoder().decode(Departure.self, from: request.body),
                  let target = await store.planDeparture(cluster: identity.clusterID, owner: node, leaseID: departure.leaseID)
            else { return .error("no_successor", status: 409) }
            return LeaseReply(status: 200, body: (try? JSONEncoder().encode(target)) ?? Data())
        }
        if request.method == "POST", request.path == "/v1/service/relay" {
            guard let identity = authorization.identity(for: request.headers["authorization"]) else {
                return .error("unauthorized", status: 401)
            }
            guard let node = identity.nodeID, !identity.usedPrevious,
                  let service = services.first(where: { $0.clusterID == identity.clusterID }),
                  let command = try? JSONDecoder().decode(ServiceRelay.Command.self, from: request.body) else {
                return .error("relay_unavailable", status: 403)
            }
            let keys = Dictionary(uniqueKeysWithValues: service.nodeTokens.compactMap { entry in
                entry.transferKey.map { (entry.nodeID, $0) }
            })
            guard keys[node] != nil,
                  let owner = await store.relayOwner(cluster: identity.clusterID, node: node, leaseID: command.leaseID),
                  keys[owner.node] != nil else { return .error("relay_unavailable", status: 403) }
            let (reply, event) = await relay.handle(command, cluster: identity.clusterID, caller: node,
                                                    owner: owner.node, term: owner.term, keys: keys)
            if let event {
                await store.observeRelayRefresh(event, cluster: identity.clusterID, node: node,
                                                owner: owner.node, term: owner.term)
            }
            return reply
        }
        if request.method == "POST", request.path == "/v1/service/candidate" {
            struct Candidate: Decodable { let instanceID: String; let ready: Bool }
            guard let identity = authorization.identity(for: request.headers["authorization"]) else {
                return .error("unauthorized", status: 401)
            }
            guard let node = identity.nodeID else { return .error("pairing_required", status: 403) }
            guard let report = try? JSONDecoder().decode(Candidate.self, from: request.body),
                  LeaseRequest.validSessionField(report.instanceID, minimum: 16) else {
                return .error("invalid_request", status: 400)
            }
            let decision = await store.reportCandidate(cluster: identity.clusterID, node: node,
                                                       instance: report.instanceID, ready: report.ready)
            guard let data = try? JSONEncoder().encode(decision) else { return .error("authority_unavailable", status: 503) }
            return LeaseReply(status: 200, body: data)
        }
        if request.method == "POST", request.path == "/v1/service/policy" {
            guard let allowedCluster = authorization.cluster(for: request.headers["authorization"]) else {
                return .error("unauthorized", status: 401)
            }
            guard !request.body.isEmpty, request.body.count <= HTTPParser.maxBodyBytes,
                  let payload = try? JSONDecoder().decode(WitnessServicePolicyRequest.self, from: request.body) else {
                return .error("invalid_request", status: 400)
            }
            guard let policy = policies[payload.clusterID] else { return .error("unknown_cluster", status: 403) }
            guard payload.clusterID == allowedCluster else { return .error("forbidden_cluster", status: 403) }
            guard let body = try? JSONEncoder().encode(policy) else { return .error("authority_unavailable", status: 503) }
            return LeaseReply(status: 200, body: body)
        }
        guard request.method == "POST", request.path.hasPrefix("/v1/lease/"),
              let action = LeaseAction(rawValue: String(request.path.dropFirst("/v1/lease/".count))) else {
            return .error("not_found", status: 404)
        }
        guard let identity = authorization.identity(for: request.headers["authorization"]) else {
            return .error("unauthorized", status: 401)
        }
        let allowedCluster = identity.clusterID
        guard !request.body.isEmpty, request.body.count <= HTTPParser.maxBodyBytes,
              let payload = try? JSONDecoder().decode(LeaseRequest.self, from: request.body) else {
            return .error("invalid_request", status: 400)
        }
        guard policies[payload.clusterID] != nil else { return .error("unknown_cluster", status: 403) }
        guard payload.clusterID == allowedCluster else { return .error("forbidden_cluster", status: 403) }
        guard identity.permits(nodeID: payload.nodeID) else { return .error("forbidden_node", status: 403) }
        let service = services.first { $0.clusterID == payload.clusterID }
        return await store.apply(action, request: payload,
                                 leaseDuration: leaseSeconds[payload.clusterID] ?? LeaseStore.leaseDuration,
                                 requireSessions: service?.requireLeaseSessions ?? false, paired: identity.nodeID != nil)
    }

    /// Answered without the store actor or DuckDB: a flood of health checks
    /// costs a lock, a dictionary read and two `stat` calls each.
    func health() -> LeaseReply {
        let ready = store.health.isReady(clusterIDs: services.map(\.clusterID))
        return LeaseReply(status: ready ? 200 : 503, body: Data((ready ? #"{"ready":true}"# : #"{"ready":false}"#).utf8))
    }

    /// Identity for a request, or nil. Used by the server to admit
    /// authenticated traffic to reserved capacity before routing.
    func authenticates(_ header: String?) -> WitnessIdentity? { authorization.identity(for: header) }
}

private struct OwnerLocationResponse: Encodable {
    let version = 1
    let clusterID: String
    let state: String
    var ownerNodeID: String? = nil
    var term: Int64? = nil
    var origin: String? = nil
    var ageSeconds: Double? = nil
    var validForSeconds: Double? = nil
    var unavailableReason: String? = nil
    var nodeBoundReport: Bool? = nil
}

extension WitnessRouter {
    private func ownerLocation(_ request: HTTPRequest) async -> LeaseReply {
        guard let identity = authorization.identity(for: request.headers["authorization"]) else {
            return .error("unauthorized", status: 401)
        }
        let cluster = identity.clusterID
        do {
            for _ in 0..<2 {
                let started = lookupClock()
                let first = try await store.status(for: cluster)
                if first.recoverySeconds > 0 { return locationReply(.init(clusterID: cluster, state: "recovering")) }
                guard let lease = first.lease, !lease.ownerNodeID.isEmpty, lease.remainingSeconds > 0 else {
                    return locationReply(.init(clusterID: cluster, state: "noOwner"))
                }
                let observation = await participants.ownerObservation(clusterID: cluster, nodeID: lease.ownerNodeID)
                await lookupObservationHook()
                let second = try await store.status(for: cluster)
                guard second.recoverySeconds <= 0, let current = second.lease,
                      current.ownerNodeID == lease.ownerNodeID, current.term == lease.term,
                      current.remainingSeconds > 0 else { continue }
                var result = OwnerLocationResponse(clusterID: cluster, state: "ownerWithoutLocation",
                                                   ownerNodeID: current.ownerNodeID, term: current.term)
                guard let observation else {
                    result.unavailableReason = "noReport"
                    return locationReply(result)
                }
                let elapsed = max(0, lookupClock() - started)
                let age = observation.age + elapsed
                result.ageSeconds = age
                result.nodeBoundReport = observation.nodeBound
                guard age < ParticipantPresence.freshSeconds else {
                    result.unavailableReason = "stale"
                    return locationReply(result)
                }
                guard let origin = observation.origin else {
                    result.unavailableReason = "noOrigin"
                    return locationReply(result)
                }
                let validity = min(ParticipantPresence.freshSeconds - age, current.remainingSeconds - elapsed)
                guard validity > 0 else { continue }
                result = OwnerLocationResponse(clusterID: cluster, state: "located", ownerNodeID: current.ownerNodeID,
                                               term: current.term, origin: origin, ageSeconds: age,
                                               validForSeconds: validity, nodeBoundReport: observation.nodeBound)
                return locationReply(result)
            }
            return .error("owner_changed", status: 409)
        } catch { return .error("authority_unavailable", status: 503) }
    }

    private func locationReply(_ value: OwnerLocationResponse) -> LeaseReply {
        guard let body = try? JSONEncoder().encode(value) else { return .error("authority_unavailable", status: 503) }
        return LeaseReply(status: 200, body: body)
    }
}

// MARK: Pairing

struct PairClaim: Decodable {
    let code: String
    let proposedService: String?
    let transferKey: Data?
    let nodeID: String
    let nodeName: String?
}

struct PairStatusRequest: Decodable {
    let pairingID: String
}

extension WitnessRouter {
    /// Unauthenticated by design: the code (or pairing ID) is the credential,
    /// and nothing is released until the operator approves in Ruru.
    func routePairing(_ request: HTTPRequest) async -> LeaseReply {
        guard !request.body.isEmpty, request.body.count <= HTTPParser.maxBodyBytes else {
            return .error("invalid_request", status: 400)
        }
        func json(_ status: Int, _ object: [String: Any]) -> LeaseReply {
            LeaseReply(status: status, body: (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data())
        }
        if request.path == "/v1/pair" {
            guard let claim = try? JSONDecoder().decode(PairClaim.self, from: request.body),
                  WitnessPrimaryPreference.validNodeID(claim.nodeID) else {
                return .error("invalid_request", status: 400)
            }
            switch await pairing.claim(code: claim.code, nodeID: claim.nodeID, nodeName: WitnessNodeName.normalized(claim.nodeName), proposedService: claim.proposedService, transferKey: claim.transferKey) {
            case .accepted(let id): return json(202, ["pairingID": id, "status": "pending", "retryAfter": 2, "createsService": claim.proposedService != nil, "transferKeyAccepted": claim.transferKey != nil])
            case .invalid: return .error("invalid_code", status: 404)
            case .throttled: return .error("too_many_attempts", status: 429)
            case .full: return .error("pairing_busy", status: 503)
            }
        }
        guard let poll = try? JSONDecoder().decode(PairStatusRequest.self, from: request.body),
              !poll.pairingID.isEmpty, poll.pairingID.utf8.count <= 64 else {
            return .error("invalid_request", status: 400)
        }
        switch await pairing.status(of: poll.pairingID) {
        case .pending: return json(202, ["status": "pending", "retryAfter": 2])
        case .rejected: return .error("pairing_rejected", status: 403)
        case .expired: return .error("pairing_expired", status: 410)
        case .approved(let credential):
            return json(200, ["status": "approved", "clusterID": credential.clusterID,
                              "token": credential.token, "leaseSeconds": credential.leaseSeconds])
        }
    }
}

// MARK: Credential rotation

private struct RotationRequest: Decodable { let clusterID: String }

extension WitnessRouter {
    /// A paired server (own node token) rotates its own credential; a shared-token holder can only
    /// collect the token an operator already rotated. The caller never chooses the new value.
    func routeRotation(_ request: HTTPRequest) async -> LeaseReply {
        guard let rotator else { return .error("not_found", status: 404) }
        guard let identity = authorization.identity(for: request.headers["authorization"]) else {
            return .error("unauthorized", status: 401)
        }
        guard !request.body.isEmpty, request.body.count <= HTTPParser.maxBodyBytes,
              let payload = try? JSONDecoder().decode(RotationRequest.self, from: request.body) else {
            return .error("invalid_request", status: 400)
        }
        guard payload.clusterID == identity.clusterID else { return .error("forbidden_cluster", status: 403) }
        switch await rotator(identity.clusterID, identity.nodeID, identity.usedPrevious) {
        case .issued(let token, let seconds):
            let body = (try? JSONSerialization.data(withJSONObject: [
                "version": 1, "clusterID": identity.clusterID, "token": token, "previousValidSeconds": seconds
            ] as [String: Any], options: [.sortedKeys])) ?? Data()
            return LeaseReply(status: 200, body: body)
        case .notPending: return .error("no_rotation_pending", status: 409)
        case .throttled: return .error("rotation_throttled", status: 429)
        case .failed: return .error("authority_unavailable", status: 503)
        }
    }
}
