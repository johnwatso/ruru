import CryptoKit
import Foundation

/// A bounded, application-neutral readiness state. It is diagnostic data only;
/// it never grants, renews, releases, or otherwise influences a lease.
public enum OperationalState: String, Codable, Sendable {
    case ready, synchronizing, outdated, degraded, unknown
}

/// One application-defined check, identified by a small stable namespace and ID.
/// `reasonCode` is deliberately a bounded machine code rather than free text.
public struct OperationalComponent: Codable, Sendable, Equatable {
    public let namespace: String
    public let id: String
    public let state: OperationalState
    public let reasonCode: String?

    public init(namespace: String, id: String, state: OperationalState, reasonCode: String? = nil) {
        self.namespace = namespace
        self.id = id
        self.state = state
        self.reasonCode = reasonCode
    }
}

/// A node's report of its non-authoritative operating condition.
public struct OperationalStatusReport: Codable, Sendable {
    public let version: Int
    public let clusterID: String
    public let nodeID: String
    public let nodeName: String?
    public let state: OperationalState
    public let components: [OperationalComponent]

    public init(clusterID: String, nodeID: String, nodeName: String? = nil,
                state: OperationalState, components: [OperationalComponent], version: Int = 1) {
        self.version = version
        self.clusterID = clusterID
        self.nodeID = nodeID
        self.nodeName = nodeName
        self.state = state
        self.components = components
    }
}

public struct OperationalStatusObservation: Sendable, Equatable {
    public let clusterID: String
    public let nodeID: String
    public let nodeName: String?
    public let state: OperationalState
    public let components: [OperationalComponent]
    public let ageSeconds: Double
    public let fresh: Bool
    /// Only validated metadata supplied with the current individual credential.
    public internal(set) var diagnostics: RuruApplicationDiagnostics?
    /// Receipt time comes from Ruru. Wall time is for display only.
    public internal(set) var receivedAt: Date?
    public internal(set) var receivedInstant: ContinuousClock.Instant?
}

/// Bounded, in-memory operational observations. They expire after restart or
/// credential replacement, just like presence reports, and deliberately have
/// no dependency on the durable lease store or its transaction path.
public actor OperationalStatusRegistry {
    public static let freshSeconds: Double = 45
    public static let retentionSeconds: Double = 600
    public static let maxNodesPerService = 32
    public static let maxComponents = 16
    private var authorization = WitnessAuthorization()
    private var tokens: [String: Data] = [:]
    private var nodeTokens: [String: [String: Data]] = [:]

    private struct Entry {
        let report: OperationalStatusReport
        let at: Double
        let receivedAt: Date
        let receivedInstant: ContinuousClock.Instant
        var diagnostics: RuruApplicationDiagnostics?

        func observation(at now: Double, includeDetails: Bool) -> OperationalStatusObservation {
            let age = max(0, now - at)
            return OperationalStatusObservation(clusterID: report.clusterID, nodeID: report.nodeID,
                nodeName: includeDetails ? WitnessNodeName.normalized(report.nodeName) : nil, state: report.state,
                components: includeDetails ? report.components : [], ageSeconds: age, fresh: age < OperationalStatusRegistry.freshSeconds,
                diagnostics: includeDetails ? diagnostics : nil, receivedAt: includeDetails ? receivedAt : nil,
                receivedInstant: includeDetails ? receivedInstant : nil)
        }
    }

    /// Preserve v1 semantics. Optional presentation metadata cannot turn a
    /// valid base readiness report into a refusal or supply a different state.
    private struct Envelope: Decodable {
        let report: OperationalStatusReport
        let diagnostics: RuruApplicationDiagnostics?
        private enum Key: CodingKey { case diagnostics }

        init(from decoder: Decoder) throws {
            report = try OperationalStatusReport(from: decoder)
            let values = try decoder.container(keyedBy: Key.self)
            diagnostics = try? values.decode(RuruApplicationDiagnostics.self, forKey: .diagnostics)
        }
    }
    private var entries: [String: [String: Entry]] = [:]
    private let clock: @Sendable () -> Double

    public init(clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.clock = clock
    }

    init(services: [WitnessServiceCredential]) throws {
        self.clock = { ProcessInfo.processInfo.systemUptime }
        authorization = try WitnessAuthorization(services: services)
        tokens = Self.tokenHashes(services)
        nodeTokens = Self.individualHashes(services)
    }

    public func configureServices(_ services: [WitnessServiceCredential]) throws {
        let updated = try WitnessAuthorization(services: services)
        let newTokens = Self.tokenHashes(services)
        entries = entries.filter { newTokens[$0.key] != nil && newTokens[$0.key] == tokens[$0.key] }
        let updatedNodes = Self.individualHashes(services)
        for (cluster, nodes) in entries {
            for (node, entry) in nodes where entry.diagnostics != nil && nodeTokens[cluster]?[node] != updatedNodes[cluster]?[node] {
                // A new installation can reuse an ID. Do not carry the prior
                // installation's optional claims across this boundary.
                entries[cluster]?[node]?.diagnostics = nil
            }
        }
        nodeTokens = updatedNodes
        tokens = newTokens
        authorization = updated
    }

    func route(_ request: HTTPRequest) -> LeaseReply {
        guard request.method == "POST", request.path == "/v1/operational-status/report" else {
            return .error("not_found", status: 404)
        }
        guard let identity = authorization.identity(for: request.headers["authorization"]) else {
            return .error("unauthorized", status: 401)
        }
        let cluster = identity.clusterID
        guard !request.body.isEmpty, request.body.count <= HTTPParser.maxBodyBytes,
              let envelope = try? JSONDecoder().decode(Envelope.self, from: request.body)
        else { return .error("invalid_request", status: 400) }
        let report = envelope.report
        guard report.version == 1, report.clusterID == cluster,
              WitnessPrimaryPreference.validNodeID(report.nodeID),
              report.nodeName == nil || WitnessNodeName.normalized(report.nodeName) != nil,
              report.components.count <= Self.maxComponents,
              isValid(report.components) else {
            return .error("invalid_request", status: 400)
        }
        // A node token, or the shared token for a paired node, may not report
        // for another node (SEC-N-10).
        guard identity.permits(nodeID: report.nodeID) else { return .error("forbidden_node", status: 403) }
        let now = clock()
        prune(at: now)
        guard entries[cluster]?[report.nodeID] != nil || (entries[cluster]?.count ?? 0) < Self.maxNodesPerService else {
            return .error("participant_limit", status: 429)
        }
        var entry = Entry(report: report, at: now, receivedAt: Date(), receivedInstant: .now)
        if identity.nodeID == report.nodeID, !identity.usedPrevious, let metadata = envelope.diagnostics,
           metadata.isValid(for: report.components.map { ($0.namespace, $0.id, $0.reasonCode) }) {
            entry.diagnostics = metadata
        }
        entries[cluster, default: [:]][report.nodeID] = entry
        return LeaseReply(status: 200, body: Data(#"{"version":1,"accepted":true,"freshSeconds":45,"reportAfterSeconds":15}"#.utf8))
    }

    public func snapshot() -> [OperationalStatusObservation] {
        let now = clock()
        prune(at: now)
        return entries.values.flatMap { $0.values }.map { $0.observation(at: now, includeDetails: true) }
            .sorted { ($0.clusterID, $0.nodeID) < ($1.clusterID, $1.nodeID) }
    }

    /// Service discovery only needs the base state and its age. Keep the
    /// presentation payload and other services out of the standby calculation.
    func readinessSnapshot(for cluster: String) -> [OperationalStatusObservation] {
        let now = clock()
        prune(at: now)
        return entries[cluster]?.values.map { $0.observation(at: now, includeDetails: false) } ?? []
    }

    private static func individualHashes(_ services: [WitnessServiceCredential]) -> [String: [String: Data]] {
        Dictionary(uniqueKeysWithValues: services.map { service in
            let nodes = service.nodeTokens.map { ($0.nodeID, Data(SHA256.hash(data: Data($0.token.utf8)))) }
            return (service.clusterID, Dictionary(uniqueKeysWithValues: nodes))
        })
    }

    private static func tokenHashes(_ services: [WitnessServiceCredential]) -> [String: Data] {
        Dictionary(uniqueKeysWithValues: services.map { ($0.clusterID, Data(SHA256.hash(data: Data($0.token.utf8)))) })
    }

    private func isValid(_ components: [OperationalComponent]) -> Bool {
        var seen = Set<String>()
        return components.allSatisfy { component in
            let key = component.namespace + "\u{0}" + component.id
            return seen.insert(key).inserted && Self.validCode(component.namespace, limit: 48) &&
                Self.validCode(component.id, limit: 64) &&
                (component.reasonCode == nil || Self.validCode(component.reasonCode!, limit: 64))
        }
    }

    private static func validCode(_ value: String, limit: Int) -> Bool {
        !value.isEmpty && value.utf8.count <= limit && value.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 || $0 == 95
        }
    }

    private func prune(at now: Double) {
        for cluster in Array(entries.keys) {
            entries[cluster] = entries[cluster]?.filter { max(0, now - $0.value.at) < Self.retentionSeconds }
            if entries[cluster]?.isEmpty == true { entries[cluster] = nil }
        }
    }
}
