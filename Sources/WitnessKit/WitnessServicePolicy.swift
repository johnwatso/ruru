import Foundation

/// Operator intent only. A preference is never permission to perform work.
public struct WitnessPrimaryPreference: Codable, Equatable, Sendable {
    public var preferredPrimaryNodeID: String?
    public var revision: Int64

    public init(preferredPrimaryNodeID: String? = nil, revision: Int64 = 0) {
        self.preferredPrimaryNodeID = preferredPrimaryNodeID
        self.revision = revision
    }

    public var isValid: Bool {
        revision >= 0 && preferredPrimaryNodeID.map(Self.validNodeID) != false
    }

    public static func validNodeID(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 128 &&
        value == value.trimmingCharacters(in: .whitespacesAndNewlines) &&
        value.rangeOfCharacter(from: .controlCharacters) == nil
    }
}

public struct WitnessServicePolicy: Codable, Equatable, Sendable {
    public let version: Int
    public let clusterID: String
    public let preferredPrimaryNodeID: String?
    public let preferenceRevision: Int64

    public init(clusterID: String, preference: WitnessPrimaryPreference) {
        version = 1
        self.clusterID = clusterID
        preferredPrimaryNodeID = preference.preferredPrimaryNodeID
        preferenceRevision = preference.revision
    }

    private enum CodingKeys: String, CodingKey {
        case version, clusterID, preferredPrimaryNodeID, preferenceRevision
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(version, forKey: .version)
        try values.encode(clusterID, forKey: .clusterID)
        // Clearing is explicit on the wire; do not leave a stale client value.
        try values.encode(preferredPrimaryNodeID, forKey: .preferredPrimaryNodeID)
        try values.encode(preferenceRevision, forKey: .preferenceRevision)
    }
}

struct WitnessServicePolicyRequest: Decodable {
    let clusterID: String
}

/// `GET /v1/service`: what the calling token's service supports, and its state.
/// Clients feature-detect from `capabilities` instead of assuming a version.
public struct WitnessServiceDescription: Codable, Equatable, Sendable {
    public struct Capability: Codable, Equatable, Sendable {
        public let version: Int
        public let enabled: Bool
    }
    public struct Lease: Codable, Equatable, Sendable {
        public let ownerNodeID: String?
        public let term: Int64
        public let remainingSeconds: Double
    }

    /// Bounded evidence for this service only. Never consulted by election.
    public struct StandbyEvidence: Codable, Equatable, Sendable {
        public let automaticFailover: Bool
        public let readyCount: Int
        public let validForSeconds: Double
    }
    public let standbyEvidence: StandbyEvidence?
    public let version: Int
    public let authority: String
    /// The Ruru application release that is serving this response. This is
    /// diagnostic metadata, not a compatibility gate; use capabilities for
    /// feature negotiation.
    public let authorityVersion: String?
    /// The build number for `authorityVersion`, when the hosting app provides it.
    public let authorityBuild: String?
    public let clusterID: String
    public let leaseSeconds: Double
    public let recoverySeconds: Double
    public let capabilities: [String: Capability]
    public let lease: Lease?
    /// True when this Ruru supports `POST /v1/credential/rotate`.
    public let credentialRotation: Bool?
    /// True when the presented token has been replaced: call rotate to collect the current one.
    public let credentialRotationPending: Bool?

    init(service: WitnessServiceCredential, lease: LeaseStatus?, recoverySeconds: Double,
         authorityVersion: String?, authorityBuild: String?,
         rotationAvailable: Bool = false, rotationPending: Bool = false, standbyEvidence: StandbyEvidence? = nil,
         applicationDiagnostics: Bool = false) {
        self.standbyEvidence = standbyEvidence
        credentialRotation = rotationAvailable
        credentialRotationPending = rotationAvailable && rotationPending
        version = 1
        authority = "Ruru"
        self.authorityVersion = authorityVersion
        self.authorityBuild = authorityBuild
        clusterID = service.clusterID
        leaseSeconds = service.leaseSeconds
        self.recoverySeconds = recoverySeconds
        capabilities = [
            "encryptedRelay": .init(version: 1, enabled: true),
            "serviceControl": .init(version: 1, enabled: true),
            "standbyEvidence": .init(version: 1, enabled: true),
            "lease": .init(version: 1, enabled: true),
            "primaryPreference": .init(version: 1, enabled: true),
            "participantPresence": .init(version: 1, enabled: true),
            "ownerLocation": .init(version: 1, enabled: true),
            "applicationConfirmation": .init(version: 1, enabled: true),
            "operationalStatus": .init(version: 1, enabled: true),
            "applicationDiagnostics": .init(version: 1, enabled: applicationDiagnostics),
            "coordination": .init(version: 1, enabled: service.coordinationPolicy.enabled),
            "leaseSessions": .init(version: 1, enabled: true),
            "leaseSessionsRequired": .init(version: 1, enabled: service.requireLeaseSessions)
        ]
        self.lease = lease.map {
            Lease(ownerNodeID: $0.ownerNodeID.isEmpty ? nil : $0.ownerNodeID, term: $0.term, remainingSeconds: $0.remainingSeconds)
        }
    }
}

/// Native operator intent for one cluster. Absence preserves v1 election behaviour.
/// Revision and operation identity prevent an old Start from undoing a later Stop.
public struct ServiceControl: Codable, Equatable, Sendable {
    public var running: Bool
    public var priority: [String]
    public var maintenance: Set<String>
    public var automaticFailover: Bool
    public var automaticFailback: Bool
    public internal(set) var revision: Int64 = 0
    public internal(set) var operationID: UUID?
    public internal(set) var stoppedThroughTerm: Int64 = 0

    public init(running: Bool = true, priority: [String] = [], maintenance: Set<String> = [],
                automaticFailover: Bool = true, automaticFailback: Bool = false) {
        self.running = running
        self.priority = priority
        self.maintenance = maintenance
        self.automaticFailover = automaticFailover
        self.automaticFailback = automaticFailback
    }

    var valid: Bool {
        revision >= 0 && revision < Int64.max && stoppedThroughTerm >= 0 &&
        priority.count <= WitnessServiceCredential.maxNodeTokens &&
        Set(priority).count == priority.count && priority.allSatisfy(WitnessPrimaryPreference.validNodeID) &&
        maintenance.isSubset(of: Set(priority))
    }
}

public enum ServiceControlError: LocalizedError {
    case stale, invalid
    public var errorDescription: String? {
        switch self {
        case .stale: "Service settings changed. Reload before trying again."
        case .invalid: "Choose valid paired instances for this service."
        }
    }
}

public struct ServiceDecision: Codable, Equatable, Sendable {
    public let running: Bool
    public let revision: Int64
    public let selectedNodeID: String?
    public let transferTo: String?
    public let automaticFailback: Bool
}

/// All readiness evidence is local to this process and uses monotonic time.
struct CandidateReports {
    struct Report {
        var instance: String
        var received: Double
        var readySince: Double
    }
    // Only one completed download per known candidate can bridge a short
    // installation. This evidence never makes an unready node selectable.
    struct Refresh {
        let transfer: UUID
        let term: Int64
        let prior: Report
        let downloaded: Double
        var withdrew = false
    }
    var refreshes = [String: Refresh]()
    var lastContact = [String: Double]()
    var reports = [String: Report]()
    // At most one confirmed checkpoint per enrolled node. Monitoring only.
    var checkpoints = [String: (id: UUID, term: Int64, began: Double)]()
    var offer: (node: String, since: Double, rotated: Bool)?
    var requested: (node: String, until: Double)?
    var failedTarget: String?
    var retryAfter: Double = 0

    mutating func expireRequest(now: Double) {
        if let request = requested, request.until <= now {
            failedTarget = request.node
            retryAfter = now + 600
            requested = nil
        }
    }
    var lastGrant: Double?
    static let freshness: Double = 45

    mutating func downloaded(node: String, transfer: UUID, term: Int64, now: Double) {
        refreshes[node] = nil
        guard let prior = reports[node], now - prior.received < Self.freshness else { return }
        refreshes[node] = Refresh(transfer: transfer, term: term, prior: prior, downloaded: now)
    }

    mutating func acknowledged(node: String, transfer: UUID, term: Int64, now: Double) {
        guard let refresh = refreshes.removeValue(forKey: node), refresh.withdrew,
              refresh.transfer == transfer, refresh.term == term,
              now - refresh.downloaded <= 10, now - refresh.prior.received < Self.freshness,
              let current = reports[node], current.instance == refresh.prior.instance else { return }
        // Transfer receipt plus fresh positive readiness restores only the
        // automatic return timer. Never manufacture a report or extend its TTL.
        reports[node]?.readySince = refresh.prior.readySince
    }

    mutating func update(node: String, instance: String, ready: Bool, now: Double) {
        lastContact[node] = now
        if let refresh = refreshes[node] {
            if refresh.prior.instance != instance || now - refresh.downloaded > 10 || (!ready && refresh.withdrew) {
                refreshes[node] = nil
            } else if !ready {
                refreshes[node]?.withdrew = true
            }
        }
        guard ready else { reports[node] = nil; return }
        let prior = reports[node]
        let continued = prior.map { $0.instance == instance && now - $0.received < Self.freshness } ?? false
        reports[node] = Report(instance: instance, received: now, readySince: continued ? prior!.readySince : now)
    }

    mutating func select(_ policy: ServiceControl, owner: String?, now: Double) -> ServiceDecision {
        let eligible = policy.priority.filter { node in
            guard !policy.maintenance.contains(node), let report = reports[node] else { return false }
            return now - report.received < Self.freshness
        }
        var selected: String?
        var transfer: String?
        expireRequest(now: now)
        // The recipient may withdraw readiness while installing the final
        // checkpoint. Keep a live owner's reservation until the target confirms
        // again, disconnects, is excluded or the original window expires.
        if let request = requested, !eligible.contains(request.node),
           owner == nil || policy.maintenance.contains(request.node) || !policy.priority.contains(request.node)
            || lastContact[request.node].map({ now - $0 >= Self.freshness }) != false {
            failedTarget = request.node
            retryAfter = now + 600
            requested = nil
        }
        if policy.running {
            if let owner {
                offer = nil
                selected = owner
                if let target = requested?.node, target != owner {
                    transfer = eligible.contains(target) ? target : nil
                } else if policy.maintenance.contains(owner) {
                    transfer = eligible.first
                } else if policy.automaticFailback, now >= retryAfter, let first = policy.priority.first, first != owner,
                          eligible.contains(first), let ready = reports[first]?.readySince,
                          now - ready >= 60, now - (lastGrant ?? ready) >= 600 {
                    transfer = first
                }
                if let transfer, requested == nil { requested = (transfer, now + 60) }
            } else if let requested {
                selected = requested.node
            } else if policy.automaticFailover, !eligible.isEmpty {
                // Avoid waiting indefinitely on a ready client that never acquires.
                if let current = offer, let index = eligible.firstIndex(of: current.node),
                   now - current.since >= 20, eligible.count > 1 {
                    let next = eligible[(index + 1) % eligible.count]
                    offer = (next, now, next != eligible.first)
                } else if let current = offer, current.rotated, eligible.contains(current.node) {
                    // Give the fallback its full turn even if the preferred Mac keeps reporting.
                } else if offer?.node != eligible.first {
                    offer = (eligible[0], now, false)
                }
                selected = offer?.node
            } else if let first = policy.priority.first, eligible.contains(first) {
                selected = first
            }
        }
        return ServiceDecision(running: policy.running, revision: policy.revision, selectedNodeID: selected,
                               transferTo: transfer, automaticFailback: policy.automaticFailback)
    }
}
