import Darwin
import Foundation
import WitnessKit

/// One configured service. Every service is equal; `kind` is only a template
/// that chooses an icon and pairing instructions.
struct GuardedService: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable { case swiftBot = "SwiftBot", custom = "Other app" }
    static let leaseSecondsRange = 10...300
    /// The conservative default for a general-purpose service.
    static let defaultLeaseSeconds = 30

    /// Template defaults are applied only when creating a service. Existing
    /// saved services retain their chosen duration.
    static func defaultLeaseSeconds(for kind: Kind) -> Int {
        kind == .swiftBot ? 300 : defaultLeaseSeconds
    }

    var id = UUID().uuidString.lowercased()
    var name: String
    var clusterID: String
    var kind: Kind = .custom
    var nodeDisplayNames: [String: String] = [:]
    /// Node IDs the operator hid from Known Servers. Display only: history and terms are untouched,
    /// and an ID that reports again reappears.
    var dismissedNodeIDs: [String] = []
    /// How long a grant lasts. Clients renew at about a third of this.
    var leaseSeconds = GuardedService.defaultLeaseSeconds
    /// Refuse lease requests from clients without the session protocol (0.2.0
    /// clients). Off for existing services until every server is upgraded.
    var requireLeaseSessions = false
    /// Accept the service's shared bearer token. Paired servers use their own
    /// node tokens and do not need it.
    var allowsSharedToken = true
    /// Monitoring intent only. An unset target preserves standalone deployments.
    static let standbyRange = 0...(WitnessServiceCredential.maxNodeTokens - 1)
    var minimumReadyStandbys = 0
    static let checkpointAgeRange = 0...86_400
    var maximumCheckpointAgeSeconds = 0

    init(id: String = UUID().uuidString.lowercased(), name: String, clusterID: String, kind: Kind = .custom,
         nodeDisplayNames: [String: String] = [:], leaseSeconds: Int = GuardedService.defaultLeaseSeconds) {
        self.id = id; self.name = name; self.clusterID = clusterID; self.kind = kind
        self.nodeDisplayNames = nodeDisplayNames; self.leaseSeconds = leaseSeconds
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        clusterID = try values.decode(String.self, forKey: .clusterID)
        kind = try values.decodeIfPresent(Kind.self, forKey: .kind) ?? .custom
        nodeDisplayNames = try values.decodeIfPresent([String: String].self, forKey: .nodeDisplayNames) ?? [:]
        dismissedNodeIDs = try values.decodeIfPresent([String].self, forKey: .dismissedNodeIDs) ?? []
        leaseSeconds = try values.decodeIfPresent(Int.self, forKey: .leaseSeconds) ?? Self.defaultLeaseSeconds
        requireLeaseSessions = try values.decodeIfPresent(Bool.self, forKey: .requireLeaseSessions) ?? false
        maximumCheckpointAgeSeconds = try values.decodeIfPresent(Int.self, forKey: .maximumCheckpointAgeSeconds) ?? 0
        minimumReadyStandbys = try values.decodeIfPresent(Int.self, forKey: .minimumReadyStandbys) ?? 0
        allowsSharedToken = try values.decodeIfPresent(Bool.self, forKey: .allowsSharedToken) ?? true
    }

    var symbol: String { kind == .swiftBot ? "bubble.left.and.bubble.right" : "server.rack" }
    /// The SwiftBot template keeps SwiftBot's own app icon.
    var brandAsset: String? { kind == .swiftBot ? "SwiftBotLogo" : nil }
    var keychainAccount: String { "service-" + id }
    var isValid: Bool {
        WitnessNodeName.normalized(name) == name && name.utf8.count <= 128 &&
        !clusterID.isEmpty && clusterID == clusterID.trimmingCharacters(in: .whitespacesAndNewlines) &&
        clusterID.utf8.count <= 128 && clusterID.rangeOfCharacter(from: .controlCharacters) == nil &&
        UUID(uuidString: id) != nil && Self.leaseSecondsRange.contains(leaseSeconds) &&
        Self.checkpointAgeRange.contains(maximumCheckpointAgeSeconds) &&
        Self.standbyRange.contains(minimumReadyStandbys) && WitnessConfiguration.validNames(nodeDisplayNames) &&
        dismissedNodeIDs.count <= 256 && dismissedNodeIDs.allSatisfy { !$0.isEmpty && $0.utf8.count <= 128 }
    }
}

/// First-run setup progress. Steps that can be read from state (tunnel,
/// services) are not stored; only the choices that can't be are.
struct RuruSetupState: Codable, Equatable {
    /// The operator finished (or deliberately closed out) the setup assistant.
    var completed = false
    /// The operator chose to test without a public address.
    var localOnly = false

    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        completed = try values.decodeIfPresent(Bool.self, forKey: .completed) ?? false
        localOnly = try values.decodeIfPresent(Bool.self, forKey: .localOnly) ?? false
    }
}

struct WitnessConfiguration: Codable, Equatable {
    var setup = RuruSetupState()
    var bindAddress = "127.0.0.1"
    var port = 38990
    var publicEndpoint = ""
    var startAutomatically = true
    var tunnel = WitnessTunnelSettings()
    var alerts = RuruAlertPreferences()
    /// Every configured service, in display order. A fresh install has none.
    var services: [GuardedService] = []
    // Keyed by stable service metadata ID, so a removed/re-added service cannot
    // inherit another service's preference, even when its cluster ID is reused.
    var servicePrimaryPreferences: [String: WitnessPrimaryPreference] = [:]

    var serviceCoordinationPolicies: [String: CoordinationPolicy] = [:]
    /// Reachability targets. Observation only; independent of guarded services.
    var monitorTargets: [MonitorTarget] = []
    /// Service metadata ID → monitor ID → first eligible observation time.
    /// Changing a link never changes policy, alert scope or an active probe.
    var serviceMonitorLinks: [String: [String: Date]] = [:]

    mutating func removeMonitor(id: String) {
        monitorTargets.removeAll { $0.id == id }
        for service in serviceMonitorLinks.keys {
            serviceMonitorLinks[service]?[id] = nil
            if serviceMonitorLinks[service]?.isEmpty == true { serviceMonitorLinks[service] = nil }
        }
    }

    func coordinationPolicy(for serviceID: String) -> CoordinationPolicy {
        serviceCoordinationPolicies[serviceID] ?? .init()
    }

    mutating func approveCoordinationOrigin(_ origin: String, for serviceID: String) throws {
        var policy = coordinationPolicy(for: serviceID)
        policy.enabled = true
        if !policy.allowedOrigins.contains(origin) { policy.allowedOrigins.append(origin) }
        try setCoordinationPolicy(policy, for: serviceID)
    }

    mutating func setCoordinationPolicy(_ policy: CoordinationPolicy, for serviceID: String) throws {
        guard guardedServices.contains(where: { $0.id == serviceID }), policy.isValid else {
            throw WitnessStorage.ConfigurationError.invalidCoordinationPolicy
        }
        serviceCoordinationPolicies[serviceID] = policy
    }

    func primaryPreference(for serviceID: String) -> WitnessPrimaryPreference {
        servicePrimaryPreferences[serviceID] ?? .init()
    }

    @discardableResult
    mutating func setPreferredPrimary(_ nodeID: String?, for serviceID: String) throws -> Bool {
        guard guardedServices.contains(where: { $0.id == serviceID }),
              nodeID.map(WitnessPrimaryPreference.validNodeID) != false else {
            throw WitnessStorage.ConfigurationError.invalidPrimaryPreference
        }
        let previous = primaryPreference(for: serviceID)
        guard previous.isValid else { throw WitnessStorage.ConfigurationError.invalidPrimaryPreference }
        guard previous.preferredPrimaryNodeID != nodeID else { return false }
        guard previous.revision < Int64.max else { throw WitnessStorage.ConfigurationError.invalidPrimaryPreference }
        servicePrimaryPreferences[serviceID] = .init(preferredPrimaryNodeID: nodeID, revision: previous.revision + 1)
        return true
    }

    var guardedServices: [GuardedService] { services }

    mutating func removeGuardedService(id: String) throws {
        guard services.contains(where: { $0.id == id }) else { throw WitnessStorage.ConfigurationError.invalid }
        services.removeAll { $0.id == id }
        servicePrimaryPreferences.removeValue(forKey: id)
        serviceCoordinationPolicies.removeValue(forKey: id)
        serviceMonitorLinks.removeValue(forKey: id)
    }

    static func validNames(_ names: [String: String]) -> Bool {
        names.count <= 256 && names.allSatisfy {
            !$0.key.isEmpty && $0.key.utf8.count <= 128 && WitnessNodeName.normalized($0.value) == $0.value
        }
    }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case setup, bindAddress, port, publicEndpoint, startAutomatically, tunnel, alerts, services, servicePrimaryPreferences, serviceCoordinationPolicies, monitorTargets, serviceMonitorLinks
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        bindAddress = try values.decode(String.self, forKey: .bindAddress)
        port = try values.decode(Int.self, forKey: .port)
        publicEndpoint = try values.decode(String.self, forKey: .publicEndpoint)
        startAutomatically = try values.decode(Bool.self, forKey: .startAutomatically)
        tunnel = try values.decodeIfPresent(WitnessTunnelSettings.self, forKey: .tunnel) ?? WitnessTunnelSettings()
        alerts = try values.decodeIfPresent(RuruAlertPreferences.self, forKey: .alerts) ?? RuruAlertPreferences()
        setup = try values.decodeIfPresent(RuruSetupState.self, forKey: .setup) ?? RuruSetupState()
        services = try values.decode([GuardedService].self, forKey: .services)
        serviceCoordinationPolicies = try values.decodeIfPresent([String: CoordinationPolicy].self, forKey: .serviceCoordinationPolicies) ?? [:]
        servicePrimaryPreferences = try values.decodeIfPresent([String: WitnessPrimaryPreference].self, forKey: .servicePrimaryPreferences) ?? [:]
        monitorTargets = try values.decodeIfPresent([MonitorTarget].self, forKey: .monitorTargets) ?? []
        serviceMonitorLinks = try values.decodeIfPresent([String: [String: Date]].self, forKey: .serviceMonitorLinks) ?? [:]
    }

    var isValid: Bool {
        let services = guardedServices
        guard Set(serviceCoordinationPolicies.keys).isSubset(of: Set(services.map(\.id))),
              serviceCoordinationPolicies.values.allSatisfy(\.isValid) else { return false }
        guard Set(servicePrimaryPreferences.keys).isSubset(of: Set(services.map(\.id))),
              servicePrimaryPreferences.values.allSatisfy(\.isValid) else { return false }
        guard services.count <= 32, services.allSatisfy(\.isValid),
              Set(services.map(\.clusterID)).count == services.count,
              Set(services.map(\.id)).count == services.count else { return false }
        guard monitorTargets.count <= MonitorTarget.maxTargets, monitorTargets.allSatisfy(\.isValid),
              Set(monitorTargets.map(\.id)).count == monitorTargets.count else { return false }
        let monitorIDs = Set(monitorTargets.map(\.id))
        guard serviceMonitorLinks.count <= services.count,
              Set(serviceMonitorLinks.keys).isSubset(of: Set(services.map(\.id))),
              serviceMonitorLinks.values.allSatisfy({ links in
                  !links.isEmpty && links.count <= monitorIDs.count && links.allSatisfy {
                      monitorIDs.contains($0.key) && $0.value.timeIntervalSinceReferenceDate.isFinite
                  }
              }) else { return false }
        guard ["127.0.0.1", "0.0.0.0", "::1"].contains(bindAddress), (1...65535).contains(port) else { return false }
        guard UUID(uuidString: tunnel.instanceID) != nil else { return false }
        if !tunnel.hostname.isEmpty || !tunnel.tunnelID.isEmpty || !tunnel.accountID.isEmpty {
            guard tunnel.isConfigured else { return false }
            guard WitnessInternetSetup.normalizedHostname(tunnel.hostname) == tunnel.hostname,
                  UUID(uuidString: tunnel.tunnelID) != nil, !tunnel.accountID.isEmpty,
                  bindAddress == "127.0.0.1", publicEndpoint == tunnel.publicURL else { return false }
        } else if tunnel.enabled { return false }
        if publicEndpoint.isEmpty { return true }
        guard let url = URL(string: publicEndpoint), url.scheme == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return false }
        return true
    }
}

enum WitnessStorage {
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ruru", isDirectory: true)
    }
    /// The running Cloudflare connector's PID, start time and path (SEC-A-03).
    static var connectorRecordURL: URL { directory.appendingPathComponent("cloudflared.record") }

    static func load(from directory: URL = Self.directory) throws -> WitnessConfiguration {
        let url = directory.appendingPathComponent("configuration.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return WitnessConfiguration() }
        let settings = try JSONDecoder().decode(WitnessConfiguration.self, from: Data(contentsOf: url))
        guard settings.isValid else { throw ConfigurationError.invalid }
        return settings
    }

    static func save(_ settings: WitnessConfiguration, in directory: URL = Self.directory) throws {
        guard settings.isValid else { throw ConfigurationError.invalid }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let url = directory.appendingPathComponent("configuration.json")
        try encoder.encode(settings).write(to: url, options: .atomic)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.synchronize()
        let descriptor = Darwin.open(directory.path, O_RDONLY)
        guard descriptor >= 0 else { throw ConfigurationError.persistence }
        defer { Darwin.close(descriptor) }
        guard fsync(descriptor) == 0 else { throw ConfigurationError.persistence }
    }

    enum ConfigurationError: LocalizedError {
        case invalid, invalidNodeName, persistence, invalidPrimaryPreference, invalidCoordinationPolicy
        var errorDescription: String? {
            switch self {
            case .invalid: "Check the cluster ID, listener port, and HTTPS endpoint."
            case .invalidNodeName: "Choose a short name on one line for this server."
            case .persistence: "Ruru could not durably save its settings. Check storage access and free space."
            case .invalidCoordinationPolicy: "Choose a configured service and up to eight HTTPS origins without paths or credentials."
            case .invalidPrimaryPreference: "Choose a guarded service and a valid server node ID of up to 128 bytes."
            }
        }
    }
}

/// A cluster name can be reused. Credentials belong to one particular service
/// installation even when a restore or an interrupted removal reuses that name.
struct ServiceTokenIndex<Value: Codable>: Codable {
    let byService: [String: Entry]
    struct Entry: Codable {
        let clusterID: String
        let value: Value
    }

    init(_ values: [String: Value], services: [GuardedService]) {
        byService = Dictionary(uniqueKeysWithValues: services.compactMap { service in
            values[service.clusterID].map { (service.id, Entry(clusterID: service.clusterID, value: $0)) }
        })
    }

    func values(for services: [GuardedService]) -> [String: Value] {
        Dictionary(uniqueKeysWithValues: services.compactMap { service in
            guard let entry = byService[service.id], entry.clusterID == service.clusterID else { return nil }
            return (service.clusterID, entry.value)
        })
    }

    static func load(_ text: String?, services: [GuardedService], migrate: (String) throws -> Void) throws -> [String: Value] {
        guard let text else { return [:] }
        let data = Data(text.utf8)
        if let index = try? JSONDecoder().decode(Self.self, from: data) { return index.values(for: services) }
        let legacy = try JSONDecoder().decode([String: Value].self, from: data)
        let index = Self(legacy, services: services)
        try migrate(try index.encoded())
        return index.values(for: services)
    }

    func encoded() throws -> String {
        try String(decoding: JSONEncoder().encode(self), as: UTF8.self)
    }
}
