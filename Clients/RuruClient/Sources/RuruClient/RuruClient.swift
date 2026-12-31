import Foundation

/// Connection details for one Ruru service, as shown in Ruru's Connection Details.
public struct RuruConfiguration: Sendable {
    public var endpoint: URL
    public var clusterID: String
    /// Stable identity of this server. Never derive it from order or a display name.
    public var nodeID: String
    /// Optional readable name shown in Ruru's console.
    public var nodeName: String?
    /// The service's bearer token. Keep it in Keychain or another secret store.
    public var token: String
    /// Identifies this running process to Ruru's session protocol. Leave nil to
    /// use `RuruInstance.current`, which differs for every process, so two
    /// processes (or a cloned Mac) sharing a node ID can never share ownership.
    public var instanceID: String?

    public init(endpoint: URL, clusterID: String, nodeID: String, nodeName: String? = nil, token: String,
                instanceID: String? = nil) {
        self.endpoint = endpoint
        self.clusterID = clusterID
        self.nodeID = nodeID
        self.nodeName = nodeName
        self.token = token
        self.instanceID = instanceID
    }
}

extension RuruConfiguration: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "RuruConfiguration(endpoint: \(endpoint.absoluteString), clusterID: \(clusterID), nodeID: \(nodeID), token: <redacted>)"
    }
    public var debugDescription: String { description }
    public var customMirror: Mirror {
        Mirror(self, children: ["endpoint": endpoint, "clusterID": clusterID, "nodeID": nodeID,
                                "nodeName": nodeName as Any, "token": "<redacted>"], displayStyle: .struct)
    }

    /// True when requests may be sent: HTTPS, or HTTP only to this Mac.
    public var hasSecureTransport: Bool {
        guard let scheme = endpoint.scheme?.lowercased(), let host = endpoint.host?.lowercased(), !host.isEmpty else {
            return false
        }
        if scheme == "https" { return true }
        return scheme == "http" && ["127.0.0.1", "::1", "[::1]", "localhost"].contains(host)
    }
}

/// The identity of this process for Ruru's session protocol.
public enum RuruInstance {
    /// Random for every process launch; never persisted or derived from hardware.
    public static let current: String = RuruLeaseClient.randomIdentifier()
}

/// A granted lease. `term` is a fencing token: send it with every side effect
/// and have downstream systems reject anything older than the newest term seen.
public struct RuruLease: Sendable, Equatable {
    public let term: Int64
    public let ownerNodeID: String
    /// Measured from request send time, with a safety margin for clock-rate
    /// differences and stopping work. Every side effect must check this deadline.
    public let deadline: ContinuousClock.Instant
    public let duration: Duration
    /// The session secret this lease is bound to. Renew and release present it,
    /// so only this session's holder can extend or end it. Never log it.
    public let leaseID: String?
    /// True when Ruru bound this grant to the session (Ruru 0.2.1 and later).
    /// False against older Ruru, where node ID and term alone identify the lease.
    public let isSessionBound: Bool

    public var isValid: Bool { ContinuousClock.now < deadline }

    /// Admit a short, synchronous local commit after queued work. Call under
    /// the same isolation as the current lease and supply its latest value.
    /// Neither a renewal nor a different session may revive an old operation.
    /// This is a final local check, not a guarantee about a remote delivery.
    @discardableResult
    public func commitIfCurrent(_ current: RuruLease?, _ commit: () throws -> Void) rethrows -> Bool {
        guard !Task.isCancelled, let current, isSessionBound, current.isSessionBound,
              let leaseID, !leaseID.isEmpty, current.leaseID == leaseID,
              current.ownerNodeID == ownerNodeID, current.term == term,
              ContinuousClock.now < min(deadline, current.deadline) else { return false }
        try commit()
        return true
    }
}

extension RuruLease: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "RuruLease(term: \(term), ownerNodeID: \(ownerNodeID), sessionBound: \(isSessionBound))"
    }
    public var debugDescription: String { description }
}

public enum RuruError: Error, Equatable, Sendable {
    /// Another server owns the lease.
    case ownershipHeld
    /// This server's lease expired or was replaced. Stop work immediately.
    case ownershipLost
    /// Ruru restarted and is waiting out earlier leases. Retry later.
    case recovering
    case unauthorized
    case forbidden(String)
    case invalidRequest
    case server(status: Int, code: String)
    case transport(String)
}

/// A participant's self-reported power source for display in Ruru.
public enum RuruPowerSource: String, Encodable, Sendable {
    case ac, ups, battery, unknown
}

/// A non-authoritative node readiness state reported to Ruru.
public enum RuruOperationalState: String, Encodable, Sendable {
    case ready, synchronizing, outdated, degraded, unknown
}

/// One bounded application check in an operational-status report.
public struct RuruOperationalComponent: Encodable, Sendable {
    public let namespace: String
    public let id: String
    public let state: RuruOperationalState
    public let reasonCode: String?

    public init(namespace: String, id: String, state: RuruOperationalState, reasonCode: String? = nil) {
        self.namespace = namespace; self.id = id; self.state = state; self.reasonCode = reasonCode
    }
}

/// The service description returned by `GET /v1/service`.
public struct RuruServiceDecision: Decodable, Equatable, Sendable {
    public let running: Bool
    public let revision: Int64
    public let selectedNodeID: String?
    public let transferTo: String?
    public let automaticFailback: Bool
}

public struct RuruServiceDescription: Decodable, Sendable, Equatable {
    public struct Capability: Decodable, Sendable, Equatable {
        public let version: Int
        public let enabled: Bool
    }
    public struct Lease: Decodable, Sendable, Equatable {
        public let ownerNodeID: String?
        public let term: Int64
        public let remainingSeconds: Double
    }
    /// Expire from the start of the describe request. Display only, never a grant.
    public struct StandbyEvidence: Decodable, Equatable, Sendable {
        public let automaticFailover: Bool
        public let readyCount: Int
        public let validForSeconds: Double
    }
    public let standbyEvidence: StandbyEvidence?
    public let version: Int
    public let authority: String
    /// Ruru's marketing version, for diagnostic display only.
    public let authorityVersion: String?
    /// Ruru's build number, for diagnostic display only.
    public let authorityBuild: String?
    public let clusterID: String
    public let leaseSeconds: Double
    public let recoverySeconds: Double
    public let capabilities: [String: Capability]
    public let lease: Lease?
    /// True when this Ruru supports `rotateCredential()`. Absent on older releases.
    public let credentialRotation: Bool?
    /// True when the token this client used has been replaced: call `rotateCredential()` to collect the current one.
    public let credentialRotationPending: Bool?

    public var isCredentialRotationPending: Bool { credentialRotationPending == true }

    public func supports(_ capability: String, version: Int = 1) -> Bool {
        capabilities[capability].map { $0.enabled && $0.version >= version } ?? false
    }
}

/// A lookup-specific failure, separate from the existing lease error API.
public enum RuruOwnerLocationError: Error, Equatable, Sendable {
    case ownerChanged
}

/// A short-lived discovery hint, never a lease or proof of peer identity.
public struct RuruOwnerLocation: Sendable, Equatable {
    public enum State: String, Decodable, Sendable { case located, ownerWithoutLocation, noOwner, recovering, unknown }
    public enum UnavailableReason: String, Decodable, Sendable { case noReport, stale, noOrigin, unknown }
    public let version: Int
    public let clusterID: String
    public let state: State
    public let ownerNodeID: String?
    public let term: Int64?
    public let origin: URL?
    public let ageSeconds: Double?
    public let validForSeconds: Double?
    /// Conservative local expiry, measured from request start, not response receipt.
    public let deadline: ContinuousClock.Instant?
    public let unavailableReason: UnavailableReason?
    public let nodeBoundReport: Bool?
    public var isUsable: Bool { deadline.map { ContinuousClock.now < $0 } ?? false }
}

private struct OwnerLocationWire: Decodable {
    let version: Int
    let clusterID: String
    let state: String
    let ownerNodeID: String?
    let term: Int64?
    let origin: String?
    let ageSeconds: Double?
    let validForSeconds: Double?
    let unavailableReason: String?
    let nodeBoundReport: Bool?
}

/// A credential issued by `RuruLeaseClient.rotateCredential()`.
public struct RuruRotatedCredential: Sendable, Equatable {
    /// The new bearer token. Save it to Keychain before using it, then make a client with it.
    public let token: String
    /// How long the token that made the request keeps working, so a lost response can be retried.
    public let previousValidSeconds: Double
}

/// What `maintain` reports as ownership changes.
public enum RuruLeaseState: Sendable, Equatable {
    /// This server owns the service. Do work, fenced with `lease.term`.
    case owner(RuruLease)
    /// Another server owns it, or nobody does yet. Do not do exclusive work.
    case standby
    /// Ruru can't be reached or is recovering. Do not do exclusive work.
    case unavailable(RuruError)
}

/// A client for Ruru's lease protocol (`/v1/lease/acquire|renew|release`).
public actor RuruLeaseClient {
    public enum ParticipantRole: String, Encodable, Sendable { case active, standby, worker, unknown }
    public let configuration: RuruConfiguration
    private let session: URLSession
    private var highestTerm: Int64 = 0
    // Release retires an ownership epoch even when its HTTP response is lost.
    // This floor also protects pre-session authorities and replacement clients
    // renewing a previously granted lease without a local activeLeaseID.
    private var retiredThroughTerm: Int64 = 0
    private var retirementGeneration: UInt64 = 0
    /// The session secret for the acquire in progress. Kept across retries of an
    /// acquire that has not returned a grant (so a lost response recovers the
    /// same session), and replaced as soon as a grant arrives: a secret that has
    /// been granted, renewed or released is never offered to a new acquire.
    private var pendingLeaseID: String?
    /// The session this client last received a grant for and has not released.
    /// `acquire()` by the current owner returns that same session.
    private var activeLeaseID: String?
    private var activeDeadline: ContinuousClock.Instant?
    private let instanceID: String

    /// A private, ephemeral session: no cache, cookies or credential storage.
    public static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    public init(configuration: RuruConfiguration, session: URLSession = RuruLeaseClient.defaultSession) {
        self.configuration = configuration
        self.session = session
        instanceID = configuration.instanceID ?? RuruInstance.current
    }

    static func randomIdentifier() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<4).map { _ in String(format: "%08x", UInt32.random(in: .min ... .max, using: &generator)) }.joined()
    }

    /// Requests ownership. Succeeds for the current owner too (same term).
    public func acquire() async throws -> RuruLease {
        // Reuse the held session while it is valid (a re-acquire confirms it),
        // or an acquire whose answer never arrived. Otherwise start a new one:
        // Ruru never grants an ended session again.
        if let deadline = activeDeadline, ContinuousClock.now >= deadline { activeLeaseID = nil; activeDeadline = nil }
        let leaseID = pendingLeaseID ?? activeLeaseID ?? Self.randomIdentifier()
        pendingLeaseID = leaseID
        let generation = retirementGeneration
        let lease: RuruLease
        do { lease = try await self.lease(.acquire, term: highestTerm, leaseID: leaseID) }
        catch let error as RuruError {
            // Only an answer that may not have been delivered keeps the secret
            // for a retry; any definite refusal retires it.
            switch error {
            case .transport, .recovering: break
            case .server(let status, _) where status >= 500: break
            default: if pendingLeaseID == leaseID { pendingLeaseID = nil }
                if activeLeaseID == leaseID { activeLeaseID = nil; activeDeadline = nil }
            }
            throw error
        }
        guard generation == retirementGeneration, lease.term > retiredThroughTerm,
              lease.term >= highestTerm, lease.isValid, !Task.isCancelled else { throw RuruError.ownershipLost }
        if pendingLeaseID == leaseID { pendingLeaseID = nil }
        activeLeaseID = lease.leaseID
        activeDeadline = lease.leaseID == nil ? nil : lease.deadline
        return lease
    }

    /// Requests ownership only when Ruru's fencing term is at least
    /// `minimumTerm`.
    ///
    /// This is useful after recovering an application's own durable fencing
    /// state. If Ruru grants an older term, the client releases that temporary
    /// ownership before reporting `ownershipLost`; it must never silently
    /// discard a valid lease and make other participants wait for it to expire.
    /// A release transport error is propagated because the client cannot know
    /// whether Ruru received the release request.
    public func acquire(minimumTerm: Int64) async throws -> RuruLease {
        let lease = try await acquire()
        guard lease.term > retiredThroughTerm, lease.term >= highestTerm,
              lease.isValid, !Task.isCancelled else { throw RuruError.ownershipLost }
        guard lease.term >= minimumTerm else {
            try await release(lease)
            throw RuruError.ownershipLost
        }
        return lease
    }

    /// Extends `lease`. Throws `ownershipLost` if it expired or changed hands.
    public func renew(_ lease: RuruLease) async throws -> RuruLease {
        guard lease.isValid, lease.term > retiredThroughTerm,
              lease.term >= highestTerm else { throw RuruError.ownershipLost }
        // A transport timeout is not an ownership deadline. Interrupt a stalled
        // request at the earlier local deadline instead of waiting ten seconds.
        let renewed = try await withThrowingTaskGroup(of: RuruLease.self) { group in
            group.addTask { try await self.lease(.renew, term: lease.term, leaseID: lease.leaseID) }
            group.addTask {
                try await Task.sleep(until: lease.deadline, clock: .continuous)
                throw RuruError.ownershipLost
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
        // The actor may also have yielded while draining the losing task.
        guard lease.isValid, renewed.isValid, renewed.term > retiredThroughTerm,
              renewed.term >= highestTerm, !Task.isCancelled else { throw RuruError.ownershipLost }
        if let id = renewed.leaseID {
            // A replacement client may receive the live session via renew
            // after credential rotation. Adopt it only after every check.
            activeLeaseID = id
            activeDeadline = renewed.deadline
        }
        return renewed
    }

    /// Gives up ownership so another server can take over without waiting.
    public func release(_ lease: RuruLease) async throws {
        // Retire the secret before sending: even if this release is delayed and
        // arrives late, no later acquire from this client can carry it.
        if lease.term > retiredThroughTerm, lease.term >= highestTerm {
            retirementGeneration &+= 1
            pendingLeaseID = nil
            activeLeaseID = nil
            activeDeadline = nil
        }
        retiredThroughTerm = max(retiredThroughTerm, lease.term)
        _ = try await send("/v1/lease/release", body: request(term: lease.term, leaseID: lease.leaseID))
    }

    /// Looks up the current owner's reported origin. Discover `ownerLocation` first.
    /// The caller must authenticate the peer and bound caching by the returned lifetime.
    public func ownerLocation() async throws -> RuruOwnerLocation {
        let sent = ContinuousClock.now
        let data: Data
        do { data = try await send("/v1/participants/owner-location", body: nil) }
        catch RuruError.server(status: 409, code: "owner_changed") { throw RuruOwnerLocationError.ownerChanged }
        let wire: OwnerLocationWire
        do { wire = try JSONDecoder().decode(OwnerLocationWire.self, from: data) }
        catch { throw RuruError.server(status: 200, code: "invalid_response") }
        let invalid = RuruError.server(status: 200, code: "invalid_response")
        guard wire.version == 1, wire.clusterID == configuration.clusterID else { throw invalid }
        let state = RuruOwnerLocation.State(rawValue: wire.state) ?? .unknown
        let reason = wire.unavailableReason.map { RuruOwnerLocation.UnavailableReason(rawValue: $0) ?? .unknown }
        var origin: URL?
        var deadline: ContinuousClock.Instant?
        if state == .located {
            guard let id = wire.ownerNodeID, !id.isEmpty, let term = wire.term, term > 0,
                  let raw = wire.origin, let parts = URLComponents(string: raw),
                  parts.scheme?.lowercased() == "https", parts.host?.isEmpty == false,
                  parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
                  parts.path.isEmpty || parts.path == "/", let parsed = parts.url,
                  let age = wire.ageSeconds, age.isFinite, age >= 0,
                  let validity = wire.validForSeconds, validity.isFinite, validity > 0,
                  wire.nodeBoundReport != nil, reason == nil else { throw invalid }
            origin = parsed
            deadline = sent + .seconds(min(validity, 45))
        } else if state == .ownerWithoutLocation {
            guard let id = wire.ownerNodeID, !id.isEmpty, let term = wire.term, term > 0,
                  reason != nil, wire.origin == nil, wire.validForSeconds == nil else { throw invalid }
        } else if state == .noOwner || state == .recovering {
            guard wire.ownerNodeID == nil, wire.term == nil, wire.origin == nil,
                  wire.validForSeconds == nil, reason == nil else { throw invalid }
        }
        return RuruOwnerLocation(version: wire.version, clusterID: wire.clusterID, state: state,
                                 ownerNodeID: wire.ownerNodeID, term: wire.term, origin: origin,
                                 ageSeconds: wire.ageSeconds, validForSeconds: wire.validForSeconds,
                                 deadline: deadline, unavailableReason: reason, nodeBoundReport: wire.nodeBoundReport)
    }

    /// Report readiness for selection. Nil means legacy policy. Selection alone
    /// never authorizes work. Only a current grant from this client can do that.
    public func reportCandidate(ready: Bool) async throws -> RuruServiceDecision? {
        struct Candidate: Encodable { let instanceID: String; let ready: Bool }
        let body = try JSONEncoder().encode(Candidate(instanceID: instanceID, ready: ready))
        let data = try await send("/v1/service/candidate", body: body)
        do { return try JSONDecoder().decode(RuruServiceDecision?.self, from: data) }
        catch { throw RuruError.server(status: 200, code: "invalid_response") }
    }

    /// The service's capabilities, lease length and current state.
    public func describe() async throws -> RuruServiceDescription {
        let data = try await send("/v1/service", body: nil)
        do { return try JSONDecoder().decode(RuruServiceDescription.self, from: data) }
        catch { throw RuruError.server(status: 200, code: "invalid_response") }
    }

    /// Asks Ruru for a fresh credential, or the current one after an operator rotated the service key.
    ///
    /// A paired server (its own node token) always receives a newly issued token and may rotate at most once a
    /// minute. A holder of the shared service token can only collect a token an operator already rotated; it
    /// otherwise throws `.server(status: 409, code: "no_rotation_pending")`. The caller must persist the returned
    /// token **before** using it. The token used for this request stays valid for `previousValidSeconds`, so
    /// retrying after a lost response is safe. This client keeps using its own token; create a new one.
    /// Discover `credentialRotation` through `describe()` first.
    public func rotateCredential() async throws -> RuruRotatedCredential {
        struct Request: Encodable { let clusterID: String }
        struct Reply: Decodable { let version: Int; let clusterID: String; let token: String; let previousValidSeconds: Double }
        let data = try await send("/v1/credential/rotate", body: try JSONEncoder().encode(Request(clusterID: configuration.clusterID)))
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.version == 1,
              reply.clusterID == configuration.clusterID, reply.token.utf8.count >= 32, reply.token.utf8.count <= 512,
              !reply.token.contains(where: \.isWhitespace), reply.token != configuration.token,
              reply.previousValidSeconds.isFinite, reply.previousValidSeconds >= 0 else {
            throw RuruError.server(status: 200, code: "invalid_response")
        }
        return RuruRotatedCredential(token: reply.token, previousValidSeconds: reply.previousValidSeconds)
    }

    /// Collects a pending rotation, if any: `nil` when nothing was rotated. Safe to call on every start-up.
    public func collectPendingCredential() async throws -> RuruRotatedCredential? {
        let description = try await describe()
        guard description.isCredentialRotationPending else { return nil }
        return try await rotateCredential()
    }

    /// Call every 15 seconds, independently of lease acquisition/renewal.
    /// Discover `participantPresence` first; a report never grants ownership.
    public func reportPresence(role: ParticipantRole = .unknown, webUIURL: URL? = nil,
                               powerSource: RuruPowerSource? = nil, externalPower: Bool? = nil,
                               batteryPercent: Int? = nil, batteryTimeRemaining: Int? = nil,
                               sessionEnding: Bool? = nil) async throws {
        struct Report: Encodable {
            let version = 1
            let clusterID: String
            let nodeID: String
            let nodeName: String?
            let role: ParticipantRole
            let webUIURL: String?
            let powerSource: RuruPowerSource?
            let externalPower: Bool?
            let batteryPercent: Int?
            let batteryTimeRemaining: Int?
            let sessionEnding: Bool?
        }
        let body = try JSONEncoder().encode(Report(clusterID: configuration.clusterID,
            nodeID: configuration.nodeID, nodeName: configuration.nodeName, role: role,
            webUIURL: webUIURL?.absoluteString, powerSource: powerSource, externalPower: externalPower,
            batteryPercent: batteryPercent, batteryTimeRemaining: batteryTimeRemaining,
            sessionEnding: sessionEnding))
        let data = try await send("/v1/participants/report", body: body)
        struct Reply: Decodable { let version: Int; let accepted: Bool }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.version == 1, reply.accepted else {
            throw RuruError.server(status: 200, code: "invalid_response")
        }
    }

    /// Reports application readiness separately from presence and lease ownership.
    /// Discover `operationalStatus` first. Reporting has no authority effect.
    public func reportOperationalStatus(state: RuruOperationalState,
                                        components: [RuruOperationalComponent]) async throws {
        try await sendOperationalStatus(state: state, components: components, diagnostics: nil)
    }

    /// Discover applicationDiagnostics v1 and use the current paired credential.
    /// Sends one bounded projection. Links, version, build and uptime stay local.
    /// Dependency IDs identify checks in this report, never other Ruru services.
    public func reportOperationalStatus(document: RuruStatusDocument, dependencies: Set<String> = []) async throws {
        guard document.components.count <= RuruStatusDocument.maxComponents,
              document.metrics.count <= RuruApplicationDiagnostics.maxMetrics,
              dependencies.count <= document.components.count else { throw RuruError.invalidRequest }
        let components = document.components.map {
            RuruOperationalComponent(namespace: document.app.id, id: $0.id, state: $0.state, reasonCode: $0.reasonCode)
        }
        let diagnostics = RuruApplicationDiagnostics(
            app: .init(id: document.app.id, name: document.app.name), reasonCode: document.reasonCode,
            labels: document.components.map { .init(id: $0.id, name: $0.name, dependency: dependencies.contains($0.id)) },
            metrics: document.metrics.map { .init(id: $0.id, name: $0.name, value: $0.value, unit: $0.unit) })
        guard dependencies.isSubset(of: Set(document.components.map(\.id))),
              diagnostics.isValid(for: components.map { ($0.namespace, $0.id, $0.reasonCode) })
        else { throw RuruError.invalidRequest }
        try await sendOperationalStatus(state: document.state, components: components, diagnostics: diagnostics)
    }

    private func sendOperationalStatus(state: RuruOperationalState, components: [RuruOperationalComponent],
                                       diagnostics: RuruApplicationDiagnostics?) async throws {
        struct Report: Encodable {
            let version = 1
            let clusterID: String
            let nodeID: String
            let nodeName: String?
            let state: RuruOperationalState
            let components: [RuruOperationalComponent]
            let diagnostics: RuruApplicationDiagnostics?
        }
        let body = try JSONEncoder().encode(Report(clusterID: configuration.clusterID, nodeID: configuration.nodeID,
            nodeName: configuration.nodeName, state: state, components: components, diagnostics: diagnostics))
        if diagnostics != nil, body.count > RuruApplicationDiagnostics.maxReportBytes { throw RuruError.invalidRequest }
        let data = try await send("/v1/operational-status/report", body: body)
        struct Reply: Decodable { let version: Int; let accepted: Bool }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.version == 1, reply.accepted else {
            throw RuruError.server(status: 200, code: "invalid_response")
        }
    }

    /// After discovering applicationConfirmation v1, call from the active worker
    /// once it verifies its own workload for this grant. Never await this in the
    /// maintain callback. An acknowledgement neither extends nor proves ownership.
    public func confirmApplicationReady(for lease: RuruLease) async throws {
        guard lease.isSessionBound, lease.isValid, lease.ownerNodeID == configuration.nodeID,
              let id = lease.leaseID, id == activeLeaseID, lease.term == highestTerm else {
            throw RuruError.invalidRequest
        }
        let data = try await send("/v1/operational-status/application-ready",
                                  body: request(term: lease.term, leaseID: id))
        struct Reply: Decodable { let version: Int; let accepted: Bool }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.version == 1, reply.accepted else {
            throw RuruError.server(status: 200, code: "invalid_response")
        }
    }

    /// Keeps ownership for as long as the calling task runs, reporting each
    /// change to `onChange`. Renews at a third of the lease and bounds renewal
    /// waits by the local deadline, reporting loss when permission expires. Cancelling the
    /// task reports standby, awaits the callback to stop/drain work, then
    /// releases the lease (best effort). Callbacks must return promptly; workers
    /// must independently enforce `lease.deadline` on every side effect.
    public func maintain(retryInterval: Duration = .seconds(5),
                         onChange: @escaping @Sendable (RuruLeaseState) async -> Void) async {
        var state: RuruLeaseState?
        var current: RuruLease?
        func report(_ next: RuruLeaseState) async {
            guard next != state else { return }
            state = next
            await onChange(next)
        }
        while !Task.isCancelled {
            if let lease = current {
                let renewAt = lease.deadline - lease.duration * 2 / 3
                try? await Task.sleep(until: renewAt, clock: .continuous)
                if Task.isCancelled { break }
                do {
                    current = try await renew(lease)
                    await report(.owner(current!))
                } catch RuruError.ownershipLost {
                    if Task.isCancelled { break }
                    current = nil
                    await report(.standby)
                } catch {
                    if Task.isCancelled { break }
                    // Keep trying until the local deadline, then stop being owner.
                    var outcome = RuruLeaseState.unavailable(error as? RuruError ?? .transport("\(error)"))
                    retrying: while !Task.isCancelled, lease.isValid {
                        let retryAt = min(lease.deadline, ContinuousClock.now + min(.seconds(1), lease.duration / 10))
                        try? await Task.sleep(until: retryAt, clock: .continuous)
                        guard !Task.isCancelled, lease.isValid else { break retrying }
                        do {
                            let renewed = try await renew(lease)
                            current = renewed
                            outcome = .owner(renewed)
                            break retrying
                        } catch RuruError.ownershipLost {
                            outcome = .standby
                            break retrying
                        } catch { continue }
                    }
                    if Task.isCancelled { break }
                    if case .owner = outcome {} else { current = nil }
                    await report(outcome)
                }
            } else {
                do {
                    current = try await acquire()
                    await report(.owner(current!))
                    continue
                } catch RuruError.ownershipHeld {
                    await report(.standby)
                } catch {
                    await report(.unavailable(error as? RuruError ?? .transport("\(error)")))
                }
                try? await Task.sleep(for: Self.jittered(retryInterval))
            }
        }
        // Stop and drain output before making ownership available to a successor.
        // Use a fresh task so the callback can complete despite cancellation.
        if state != .standby {
            state = .standby
            await Task { await onChange(.standby) }.value
        }
        // URLSession aborts requests from a cancelled task, so release from a
        // fresh task; otherwise the next owner waits for the lease to expire.
        if let current, current.isValid {
            await Task { try? await self.release(current) }.value
        }
    }

    // MARK: Protocol

    private enum Action: String { case acquire, renew }

    private struct LeaseRequest: Encodable {
        let clusterID: String
        let nodeID: String
        let term: Int64
        let nodeName: String?
        let instanceID: String?
        let leaseID: String?
    }

    private struct LeaseGrant: Decodable {
        let ownerNodeID: String
        let term: Int64
        let expiresInSeconds: Double
        let leaseSessions: Bool?
    }

    /// A lease obtained from a pre-session Ruru renews and releases without a
    /// secret, so the requests match what that authority understands.
    private func request(term: Int64, leaseID: String?) throws -> Data {
        try JSONEncoder().encode(LeaseRequest(clusterID: configuration.clusterID, nodeID: configuration.nodeID,
                                              term: term, nodeName: configuration.nodeName,
                                              instanceID: leaseID == nil ? nil : instanceID, leaseID: leaseID))
    }

    private func lease(_ action: Action, term: Int64, leaseID: String?) async throws -> RuruLease {
        let sent = ContinuousClock.now
        let data = try await send("/v1/lease/" + action.rawValue, body: request(term: term, leaseID: leaseID))
        guard let grant = try? JSONDecoder().decode(LeaseGrant.self, from: data),
              grant.expiresInSeconds.isFinite, grant.expiresInSeconds > 0, grant.expiresInSeconds <= 300,
              grant.term > 0, grant.term < (1 << 62) else {
            throw RuruError.server(status: 200, code: "invalid_response")
        }
        guard grant.term > retiredThroughTerm else { throw RuruError.ownershipLost }
        // A grant naming another owner is never ownership.
        guard grant.ownerNodeID == configuration.nodeID, grant.term >= highestTerm else { throw RuruError.ownershipHeld }
        guard action != .renew || grant.term == term else { throw RuruError.ownershipLost }
        let duration = Duration.milliseconds(Int64(grant.expiresInSeconds * 1000))
        let margin = Duration.seconds(min(2, grant.expiresInSeconds / 10))
        let deadline = sent + duration - margin
        guard ContinuousClock.now < deadline, !Task.isCancelled else { throw RuruError.ownershipLost }
        highestTerm = grant.term
        let bound = leaseID != nil && grant.leaseSessions == true
        return RuruLease(term: grant.term, ownerNodeID: grant.ownerNodeID, deadline: deadline, duration: duration,
                         leaseID: bound ? leaseID : nil, isSessionBound: bound)
    }

    func send(_ path: String, body: Data?) async throws -> Data {
        // Never send the bearer token in cleartext off this Mac.
        guard configuration.hasSecureTransport else { throw RuruError.transport("insecure_endpoint") }
        var request = URLRequest(url: configuration.endpoint.appendingPathComponent(String(path.dropFirst())))
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        request.timeoutInterval = 10
        request.setValue("Bearer " + configuration.token, forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request, delegate: RefuseRedirects.shared) }
        catch { throw RuruError.transport(error.localizedDescription) }
        // A refused redirect surfaces as the 30x response itself.
        if let status = (response as? HTTPURLResponse)?.statusCode, (300..<400).contains(status) {
            throw RuruError.transport("redirect_refused")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) { return data }
        let code = (try? JSONDecoder().decode([String: String].self, from: data))?["error"] ?? ""
        switch (status, code) {
        case (409, "ownership_held") where path.hasPrefix("/v1/lease/"): throw RuruError.ownershipHeld
        case (409, _) where path.hasPrefix("/v1/lease/"): throw RuruError.ownershipLost
        case (503, "authority_recovering"): throw RuruError.recovering
        case (401, _): throw RuruError.unauthorized
        case (403, _): throw RuruError.forbidden(code)
        case (400, _): throw RuruError.invalidRequest
        default: throw RuruError.server(status: status, code: code)
        }
    }

    private static func jittered(_ interval: Duration) -> Duration {
        interval * Double.random(in: 0.8...1.2)
    }
}

/// Refuses every HTTP redirect, so a 30x can never re-send the bearer token or
/// return a grant from another host. Applies to any session, including the caller's.
final class RefuseRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = RefuseRedirects()
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
