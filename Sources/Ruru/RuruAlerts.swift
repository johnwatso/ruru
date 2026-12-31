import Foundation
import RuruAlerting
import WitnessKit

/// Local operator guidance; it never clears an incident or changes authority state.
struct RuruIncidentGuidance {
    enum Destination: Equatable {
        case monitor(String), service(String), internet, overview
    }
    let detail: String
    let action: String
    let destination: Destination

    init(_ incident: AlertIncident) {
        let prefix = incident.verification == .unverified
            ? "Awaiting fresh evidence after restart. " : ""
        switch incident.subject.source {
        case .monitoring:
            if incident.trigger == .monitorCellular {
                detail = prefix + "Check the active WAN in UniFi. Ruru infers cellular use from the provider name. A fresh match for the primary ISP clears this warning."
            } else if incident.basis == .applicationReported {
                detail = prefix + "Check the gateway and recent WAN samples in UniFi Site Manager. Missing samples leave the incident open."
            } else {
                detail = prefix + (incident.trigger == .monitorSlow
                    ? "Check this target's response time from the Ruru Mac, then use Check Now. A successful check at or below the rule's limit confirms recovery; a failed or inconclusive check does not."
                    : "Check this target from the Ruru Mac, then use Check Now. A successful check confirms recovery; an inconclusive check leaves the incident open.")
            }
            action = "Review Target"
            destination = .monitor(incident.subject.id)
        case .guarding, .coordination, .operationalStatus:
            detail = prefix + "Check the service's servers and their application status. Restore connectivity or resolve the reported problem, then wait for fresh reports. Presence alone does not confirm readiness or grant ownership."
            action = "Review Service"
            destination = .service(incident.subject.groupID ?? incident.subject.id)
        case .authority:
            if incident.trigger == .internetAccessDown {
                detail = prefix + "Check this Mac's network and the connector in Remote Access. Restoring the route does not bypass lease recovery or change ownership."
                action = "Review Remote Access"
                destination = .internet
            } else {
                detail = prefix + (incident.trigger == .snapshotFailed
                    ? "Open Settings → Backup and check the snapshot error, free space and storage access. Keep the current database and its safety markers intact."
                    : "Review Ruru's authority status and error. If storage cannot open, preserve the database and safety markers; use the documented backup/restore process rather than deleting them.")
                action = "Review Ruru"
                destination = .overview
            }
        }
    }
}

/// Which problems Ruru reports, and where. The Discord webhook URL itself is a
/// secret and lives in Keychain; only whether to use it is stored here.
struct RuruAlertPreferences: Codable, Equatable {
    var notifications = true
    var discord = false
    var ntfy = false
    var serviceDown = true
    var failover = true
    var authorityProblems = true
    var participantStatus = false
    var operationalStatus = true
    var monitoring = true

    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self()
        notifications = try values.decodeIfPresent(Bool.self, forKey: .notifications) ?? defaults.notifications
        discord = try values.decodeIfPresent(Bool.self, forKey: .discord) ?? defaults.discord
        ntfy = try values.decodeIfPresent(Bool.self, forKey: .ntfy) ?? defaults.ntfy
        serviceDown = try values.decodeIfPresent(Bool.self, forKey: .serviceDown) ?? defaults.serviceDown
        failover = try values.decodeIfPresent(Bool.self, forKey: .failover) ?? defaults.failover
        authorityProblems = try values.decodeIfPresent(Bool.self, forKey: .authorityProblems) ?? defaults.authorityProblems
        participantStatus = try values.decodeIfPresent(Bool.self, forKey: .participantStatus) ?? defaults.participantStatus
        operationalStatus = try values.decodeIfPresent(Bool.self, forKey: .operationalStatus) ?? defaults.operationalStatus
        monitoring = try values.decodeIfPresent(Bool.self, forKey: .monitoring) ?? defaults.monitoring
    }
}

/// Both the topic (a capability on open servers) and the optional access token
/// live in a single Keychain record, never in preferences, backups or history.
struct RuruNtfy: Codable, Sendable, Equatable {
    static let keychainAccount = "ntfy-destination-v1"
    static let hosted = "https://ntfy.sh"
    let server: String
    let topic: String
    let token: String

    init?(server: String = hosted, topic: String, token: String = "") {
        let address = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let topic = topic.trimmingCharacters(in: .whitespaces)
        guard let url = URLComponents(string: address), url.scheme == "https",
              url.host?.isEmpty == false, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, url.path.isEmpty || url.path == "/",
              (1...65535).contains(url.port ?? 443), url.url != nil,
              (1...64).contains(topic.utf8.count),
              topic.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                  || (48...57).contains($0) || $0 == 45 || $0 == 95 }),
              token.utf8.count <= 512, token.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        self.server = address
        self.topic = topic
        self.token = token
    }

    func payload(for alert: RuruAlert, management: RuruAlertLink? = nil) throws -> Data {
        var message: [String: Any] = [
            "topic": topic, "title": String(alert.title.prefix(160)),
            "message": String(decoding: alert.detail.utf8.prefix(3996), as: UTF8.self),
            "priority": alert.severity == .critical ? 5 : (alert.severity == .warning ? 4 : 3)
        ]
        if let management { message["click"] = management.address }
        return try JSONSerialization.data(withJSONObject: message, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    func confirms(_ data: Data) -> Bool {
        struct Receipt: Decodable { let event: String; let topic: String }
        guard data.count <= 32_768, let receipt = try? JSONDecoder().decode(Receipt.self, from: data) else { return false }
        return receipt.event == "message" && receipt.topic == topic
    }

    func request(for alert: RuruAlert, management: RuruAlertLink? = nil) throws -> URLRequest {
        guard Self(server: server, topic: topic, token: token) == self, let url = URL(string: server) else {
            throw RuruBackup.Failure("Check your ntfy server, topic and access token.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        request.httpBody = try payload(for: alert, management: management)
        return request
    }
}

struct RuruAlert: Equatable {
    enum Kind: Equatable {
        case serviceDown, serviceRecovered, failover, authorityProblem, authorityRecovered
        case participantOnBattery, participantLowBattery, participantPowerRestored, participantSessionEnding
        case pairingRequest, test
        case monitorDown, monitorRecovered
        case operationalDegraded, operationalRecovered, failoverProtectionImpaired, failoverProtectionRestored
        /// Sent by an alert rule; its severity and footer come from the rule.
        case rule
    }
    enum Severity: Equatable { case critical, warning, resolved, info }

    /// Display names only; never include credentials or internal alert keys.
    struct Context: Equatable {
        let service: String
        var previousOwner: String? = nil
        var currentOwner: String? = nil
        var server: String? = nil
        var webUIURL: String? = nil
    }

    let kind: Kind
    let key: String
    let title: String
    let detail: String
    var context: Context? = nil
    /// Set for rule notifications, which carry their own severity and evidence label.
    var severityOverride: Severity? = nil
    var basisLabel: String? = nil

    var severity: Severity {
        if let severityOverride { return severityOverride }
        return switch kind {
        case .serviceDown, .authorityProblem, .participantLowBattery, .failoverProtectionImpaired, .monitorDown: .critical
        case .failover, .participantOnBattery, .participantSessionEnding, .operationalDegraded: .warning
        case .participantPowerRestored, .operationalRecovered, .failoverProtectionRestored: .resolved
        case .serviceRecovered, .authorityRecovered, .monitorRecovered: .resolved
        case .pairingRequest, .test, .rule: .info
        }
    }

    func isEnabled(in preferences: RuruAlertPreferences) -> Bool {
        switch kind {
        case .serviceDown, .serviceRecovered: preferences.serviceDown
        case .failover: preferences.failover
        case .authorityProblem, .authorityRecovered: preferences.authorityProblems
        case .participantOnBattery, .participantLowBattery, .participantPowerRestored, .participantSessionEnding:
            preferences.participantStatus
        case .operationalDegraded, .operationalRecovered, .failoverProtectionImpaired, .failoverProtectionRestored:
            preferences.operationalStatus
        case .monitorDown, .monitorRecovered: preferences.monitoring
        case .pairingRequest, .test, .rule: true
        }
    }
}

/// Display-only participant categories. Their history is durable but never
/// becomes ownership events or influences who may act for a service.
enum ParticipantActivityKind: String, Equatable {
    case onBattery, lowBattery, powerRestored, sessionEnding
    case operationalReady, operationalSynchronizing, operationalOutdated, operationalDegraded, operationalUnknown, operationalUnavailable
    case applicationReady
    case failoverProtectionImpaired, failoverProtectionRestored

    var title: String {
        switch self {
        case .onBattery: "UPS on battery"
        case .lowBattery: "Battery low"
        case .powerRestored: "Power restored"
        case .sessionEnding: "Session ending soon"
        case .applicationReady: "Application confirmed ready"
        case .operationalReady: "Operationally ready"
        case .operationalSynchronizing: "Synchronising"
        case .operationalOutdated: "Needs synchronisation"
        case .operationalDegraded: "Operationally degraded"
        case .operationalUnknown: "Application readiness unknown"
        case .operationalUnavailable: "Operational report unavailable"
        case .failoverProtectionImpaired: "Failover protection impaired"
        case .failoverProtectionRestored: "Failover protection restored"
        }
    }
    var symbol: String {
        switch self {
        case .onBattery: "bolt.trianglebadge.exclamationmark"
        case .lowBattery: "battery.0percent"
        case .powerRestored: "powerplug"
        case .sessionEnding: "bolt.shield"
        case .applicationReady: "checkmark.seal.fill"
        case .operationalReady: "checkmark.seal"
        case .operationalSynchronizing: "arrow.triangle.2.circlepath"
        case .operationalOutdated: "arrow.clockwise"
        case .operationalDegraded: "exclamationmark.triangle"
        case .operationalUnknown: "questionmark.circle"
        case .operationalUnavailable: "clock.badge.exclamationmark"
        case .failoverProtectionImpaired: "shield.slash"
        case .failoverProtectionRestored: "shield.checkered"
        }
    }

    var source: String {
        switch self {
        case .applicationReady, .operationalUnknown: "Application-reported"
        case .onBattery, .lowBattery, .powerRestored, .sessionEnding: "Application-reported"
        case .operationalReady, .operationalSynchronizing, .operationalOutdated, .operationalDegraded:
            "Application-reported"
        case .operationalUnavailable, .failoverProtectionImpaired, .failoverProtectionRestored:
            "Ruru-observed"
        }
    }
}

struct ParticipantActivityTransition {
    let clusterID: String
    let nodeID: String
    let nodeName: String
    let date: Date
    let kind: ParticipantActivityKind
    let detail: String
}

/// Edges from bounded operational reports. The monitor records what SwiftBot
/// reported separately from Ruru's own freshness/protection observations. It
/// does not read, write, or influence leases.
struct OperationalAlertMonitor {
    private enum Condition: Equatable {
        case ready, synchronizing, outdated, degraded, unknown, unavailable

        init(observation: OperationalStatusObservation) {
            guard observation.fresh else { self = .unavailable; return }
            switch observation.state {
            case .ready: self = .ready
            case .synchronizing: self = .synchronizing
            case .outdated: self = .outdated
            case .degraded: self = .degraded
            case .unknown: self = .unknown
            }
        }

        var activityKind: ParticipantActivityKind {
            switch self {
            case .ready: .operationalReady
            case .synchronizing: .operationalSynchronizing
            case .outdated: .operationalOutdated
            case .degraded: .operationalDegraded
            case .unknown: .operationalUnknown
            case .unavailable: .operationalUnavailable
            }
        }

        /// Application-neutral wording for rule notifications.
        var neutralDetail: String {
            switch self {
            case .ready: "The application reported that readiness checks are complete."
            case .synchronizing: "The application reported that synchronisation is in progress."
            case .outdated: "The application reported that required data is out of date."
            case .degraded: "The application reported a degraded operational condition."
            case .unknown: "The application reported that its readiness is unknown."
            case .unavailable: "Ruru observed that the operational report is stale or unavailable."
            }
        }

        var detail: String {
            switch self {
            case .ready: "SwiftBot reported that readiness checks are complete."
            case .synchronizing: "SwiftBot reported that synchronisation is in progress."
            case .outdated: "SwiftBot reported that required data is out of date."
            case .degraded: "SwiftBot reported a degraded operational condition."
            case .unknown: "The application reported that its readiness is unknown."
            case .unavailable: "Ruru observed that the operational report is stale or unavailable."
            }
        }
    }

    private struct NodeKey: Hashable, Comparable {
        let clusterID: String
        let nodeID: String

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.clusterID, lhs.nodeID) < (rhs.clusterID, rhs.nodeID)
        }
    }

    private enum ProtectionReading {
        case protected
        case impaired(since: Date)
    }

    private struct State {
        var condition: Condition
        var nodeName: String
        var wasReadyStandby = false
        var wasReady = false
        var changedAt = Date.distantPast
        var unavailableSince: TimeInterval?
        var awaitingStaleConfirmation = false
    }

    /// Notification debounce only; raw report freshness and node activity stay immediate.
    private static let staleAlertGrace: TimeInterval = 60
    private var alertConditions: [NodeKey: Condition] = [:]
    private var states: [NodeKey: State] = [:]
    // Missing evidence leaves an open incident intact across inconclusive polls.
    private var protectionReadings: [String: ProtectionReading] = [:]
    private var protectionImpaired: [String: Date] = [:]
    private var lastStandby: [String: String] = [:]
    private var lostContactAt: [String: TimeInterval] = [:]
    private var protectionDetail: [String: String] = [:]

    private struct StandbyDeficit {
        let minimum: Int
        let start: TimeInterval
        let since: Date
        var lastPoll: TimeInterval
        var confirmed = false
    }
    private var deficits: [String: StandbyDeficit] = [:]
    private var targetReadings: [String: (condition: ConditionState, detail: String)] = [:]
    private(set) var highWaterCount = 0
    var trackedNodeCount: Int { states.count }

    /// Evaluate the configured target independently of a previously protected
    /// baseline. A pause, stale grant or polling interruption cannot prove loss.
    private mutating func assessTargets(_ screens: [String: ConsoleService], owners: [String: String],
                                        services: [String: String], now: Date, uptime: TimeInterval) -> [RuruAlert] {
        var alerts: [RuruAlert] = []
        var pending: [String: StandbyDeficit] = [:]
        targetReadings.removeAll(keepingCapacity: true)
        for (cluster, screen) in screens where services[cluster] != nil && screen.minimumReadyStandbys > 0 {
            let minimum = screen.minimumReadyStandbys
            let detail = screen.standbySummary
            guard screen.granted, screen.managed, screen.owner?.id == owners[cluster] else {
                targetReadings[cluster] = (.inconclusive, "Waiting for a managed running grant.")
                continue
            }
            let previous = deficits[cluster]
            guard screen.standbyShortfall else {
                targetReadings[cluster] = (.clear, detail)
                if previous?.confirmed == true {
                    alerts.append(.init(kind: .failoverProtectionRestored, key: "target|\(cluster)",
                                        title: "\(screen.name) standby target met", detail: detail))
                }
                continue
            }
            var deficit = StandbyDeficit(minimum: minimum, start: uptime, since: now, lastPoll: uptime)
            if let previous, previous.minimum == minimum, (0...30).contains(uptime - previous.lastPoll) {
                deficit = previous
                deficit.lastPoll = uptime
            }
            if uptime - deficit.start >= 105 {
                targetReadings[cluster] = (.active(.init(since: deficit.since)), detail)
                if !deficit.confirmed {
                    deficit.confirmed = true
                    alerts.append(.init(kind: .failoverProtectionImpaired, key: "target|\(cluster)",
                                        title: "\(screen.name) standby target unmet", detail: detail,
                                        severityOverride: .warning))
                }
            } else {
                targetReadings[cluster] = (.inconclusive, detail)
            }
            pending[cluster] = deficit
        }
        deficits = pending
        return alerts
    }

    mutating func observe(_ observations: [OperationalStatusObservation], participants: [ParticipantObservation],
                          owners: [String: String], serviceNames: [String: String], at now: Date,
                          uptime: TimeInterval = ProcessInfo.processInfo.systemUptime,
                          eligibleStandbys: [String: Set<String>] = [:],
                          assessments: [String: ConsoleService] = [:])
        -> (alerts: [RuruAlert], events: [ParticipantActivityTransition]) {
        // Scope before generating any edges. Replaying retained rows for a
        // stopped or quarantined service would write a new baseline every poll.
        states = states.filter { serviceNames[$0.key.clusterID] != nil }
        let roles = Dictionary(uniqueKeysWithValues: participants.filter { $0.fresh && serviceNames[$0.clusterID] != nil }.map {
            (NodeKey(clusterID: $0.clusterID, nodeID: $0.nodeID), $0.role)
        })
        let latest = Dictionary(uniqueKeysWithValues: observations.filter { serviceNames[$0.clusterID] != nil }.map {
            (NodeKey(clusterID: $0.clusterID, nodeID: $0.nodeID), $0)
        })
        var protectedServices = Set<String>()
        var lostStandby = Set<String>()
        var alerts: [RuruAlert] = []
        var events: [ParticipantActivityTransition] = []

        for (key, observation) in latest.sorted(by: { $0.key < $1.key }) {
            let condition = Condition(observation: observation)
            let nodeName = observation.nodeName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? observation.nodeID
            let otherOwner = owners[key.clusterID].map { !$0.isEmpty && $0 != key.nodeID } ?? false
            let eligible = eligibleStandbys[key.clusterID]?.contains(key.nodeID) ?? true
            let readyStandby = otherOwner && eligible && condition == .ready && roles[key] == .standby
            if readyStandby { protectedServices.insert(key.clusterID) }
            let prior = states[key]
            let unavailableSince = condition == .unavailable ? (prior?.unavailableSince ?? uptime) : nil
            states[key] = State(condition: condition, nodeName: nodeName,
                                wasReadyStandby: readyStandby || prior?.wasReadyStandby == true,
                                wasReady: condition == .ready || prior?.wasReady == true,
                                changedAt: prior?.condition == condition ? prior!.changedAt : now,
                                unavailableSince: unavailableSince,
                                awaitingStaleConfirmation: unavailableSince.map { uptime - $0 < Self.staleAlertGrace } ?? false)
            guard prior?.condition != condition else { continue }
            events.append(.init(clusterID: observation.clusterID, nodeID: observation.nodeID, nodeName: nodeName,
                                date: now, kind: condition.activityKind, detail: condition.detail))
        }

        // A retained report that stops refreshing becomes a Ruru-observed
        // unavailable condition; it is deliberately distinct from a client
        // claiming that it is degraded.
        for (key, prior) in Array(states) where latest[key] == nil && serviceNames[key.clusterID] != nil {
            guard prior.condition != .unavailable else { continue }
            states[key] = State(condition: .unavailable, nodeName: prior.nodeName, wasReadyStandby: prior.wasReadyStandby,
                                wasReady: prior.wasReady, changedAt: now, unavailableSince: uptime,
                                awaitingStaleConfirmation: true)
            events.append(.init(clusterID: key.clusterID, nodeID: key.nodeID, nodeName: prior.nodeName, date: now,
                                kind: .operationalUnavailable, detail: Condition.unavailable.detail))
        }

        // Bound churn after registry eviction. Keep current reports plus at
        // most one registry's worth of recently absent nodes per service.
        // Forgetting a subject never produces a recovery signal.
        let missing = Dictionary(grouping: states.keys.filter { latest[$0] == nil }, by: \.clusterID)
        for keys in missing.values where keys.count > OperationalStatusRegistry.maxNodesPerService {
            let recent = keys.sorted {
                let left = states[$0]!.changedAt, right = states[$1]!.changedAt
                return left == right ? $0 < $1 : left > right
            }
            for key in recent.dropFirst(OperationalStatusRegistry.maxNodesPerService) { states[key] = nil }
        }
        highWaterCount = max(highWaterCount, states.count)
        for (key, var state) in states.sorted(by: { $0.key < $1.key }) {
            if let since = state.unavailableSince {
                state.awaitingStaleConfirmation = uptime - since < Self.staleAlertGrace
                states[key] = state
            }
            // History can establish loss, never current protection. A ready node
            // with a stale or unknown role gives no evidence either way.
            let changedRole = owners[key.clusterID] == key.nodeID || roles[key] == .active || roles[key] == .worker
                || eligibleStandbys[key.clusterID]?.contains(key.nodeID) == false
            if state.wasReadyStandby, state.condition != .ready || changedRole,
               !state.awaitingStaleConfirmation || protectionImpaired[key.clusterID] != nil {
                lostStandby.insert(key.clusterID)
            }
            guard !state.awaitingStaleConfirmation else { continue }
            let prior = alertConditions.updateValue(state.condition, forKey: key)
            guard let service = serviceNames[key.clusterID] else { continue }
            if prior == .ready, state.condition != .ready {
                alerts.append(.init(kind: .operationalDegraded, key: "operational|\(key.clusterID)|\(key.nodeID)",
                                    title: "\(state.nodeName) needs attention", detail: "\(service) · \(state.condition.detail)",
                                    context: .init(service: service, server: state.nodeName)))
            } else if let prior, prior != .ready, state.condition == .ready {
                alerts.append(.init(kind: .operationalRecovered, key: "operational|\(key.clusterID)|\(key.nodeID)",
                                    title: "\(state.nodeName) is operationally ready",
                                    detail: "\(service) · \(state.condition.detail)",
                                    context: .init(service: service, server: state.nodeName)))
            }
        }

        protectionReadings.removeAll(keepingCapacity: true)
        protectionDetail.removeAll(keepingCapacity: true)
        lastStandby = lastStandby.filter { serviceNames[$0.key] != nil }
        lostContactAt = lostContactAt.filter { serviceNames[$0.key] != nil }
        for (clusterID, service) in serviceNames.sorted(by: { $0.key < $1.key }) {
            guard let owner = owners[clusterID], !owner.isEmpty else { lostContactAt[clusterID] = nil; continue }
            let screen = assessments[clusterID]
            if let screen {
                guard screen.granted, screen.managed, screen.owner?.id == owner else {
                    lostContactAt[clusterID] = nil
                    continue
                }
                let holder = screen.owner?.name ?? "Unknown"
                if screen.protected, let next = screen.eligible.first {
                    lastStandby[clusterID] = next.id
                    lostContactAt[clusterID] = nil
                    protectionDetail[clusterID] = "Lease holder · \(holder). \(next.name) is eligible for automatic takeover."
                } else if let id = lastStandby[clusterID] {
                    let prior = screen.otherNodes.first { $0.id == id }
                    // Missing heartbeat/candidate data uses the same monotonic grace as stale app reports.
                    // Explicit policy changes and fresh negative reports are actionable immediately.
                    if screen.auto, let prior, prior.paired, prior.priority != nil, !prior.excluded,
                       !(prior.reportFresh == true && prior.reportIssue), prior.candidate != false,
                       (!prior.contactFresh || prior.reportFresh != true || prior.candidate == nil) {
                        let start = lostContactAt[clusterID] ?? uptime
                        lostContactAt[clusterID] = start
                        if protectionImpaired[clusterID] == nil && uptime - start < Self.staleAlertGrace { continue }
                    } else {
                        lostContactAt[clusterID] = nil
                    }
                    lostStandby.insert(clusterID)
                    let reason = screen.auto ? prior.map { "\($0.name) · \($0.reason)" } ?? screen.explanation : screen.explanation
                    protectionDetail[clusterID] = "Lease holder · \(holder). \(reason) Review recovery readiness in Services."
                } else {
                    // No observed protected baseline. Never invent a loss on first startup.
                    continue
                }
            }
            if !(screen?.protected ?? protectedServices.contains(clusterID)) {
                guard lostStandby.contains(clusterID) else { continue }
                protectionReadings[clusterID] = .impaired(since: protectionImpaired[clusterID] ?? now)
                guard protectionImpaired[clusterID] == nil else { continue }
                protectionImpaired[clusterID] = now
                events.append(.init(clusterID: clusterID, nodeID: "ruru", nodeName: "Ruru", date: now,
                                    kind: .failoverProtectionImpaired,
                                    detail: protectionDetail[clusterID] ?? "Ruru can no longer confirm a ready standby."))
                alerts.append(.init(kind: .failoverProtectionImpaired, key: "protection|\(clusterID)",
                                    title: "\(service) failover protection is impaired",
                                    detail: protectionDetail[clusterID] ?? "The service has an owner, but Ruru can no longer confirm a ready standby.",
                                    context: .init(service: service)))
            } else {
                protectionReadings[clusterID] = .protected
                guard protectionImpaired.removeValue(forKey: clusterID) != nil else { continue }
                events.append(.init(clusterID: clusterID, nodeID: "ruru", nodeName: "Ruru", date: now,
                                    kind: .failoverProtectionRestored,
                                    detail: protectionDetail[clusterID] ?? "Ruru observed an operationally ready standby."))
                alerts.append(.init(kind: .failoverProtectionRestored, key: "protection|\(clusterID)",
                                    title: "\(service) failover protection is restored",
                                    detail: protectionDetail[clusterID] ?? "Ruru observed an operationally ready standby again.",
                                    context: .init(service: service)))
            }
        }
        alerts += assessTargets(assessments, owners: owners, services: serviceNames, now: now, uptime: uptime)
        alertConditions = alertConditions.filter { states[$0.key] != nil }
        protectionImpaired = protectionImpaired.filter { serviceNames[$0.key] != nil }
        return (alerts, events)
    }

    /// Current readiness of every node that has been ready, and failover protection
    /// per service, as readings. A node that never became ready is not reported:
    /// "was ready and is not" is the condition worth a notification. What the
    /// application reported and what Ruru itself observed (a report gone stale)
    /// carry different evidence labels.
    func conditionSignals(subjects: RuruAlertSubjects, at now: Date) -> [AlertSignal] {
        var signals: [AlertSignal] = []
        for (key, state) in states.sorted(by: { $0.key < $1.key }) {
            guard let subject = subjects.node(clusterID: key.clusterID, nodeID: key.nodeID, name: state.nodeName) else { continue }
            let service = subject.groupName ?? key.clusterID
            if state.condition == .ready {
                signals.append(AlertSignal(
                    trigger: .nodeDegraded, subject: subject, shape: .condition(.clear),
                    title: "\(state.nodeName) is operationally ready",
                    detail: "\(service) · The application reported that readiness checks are complete.",
                    basis: .applicationReported, observedAt: now))
            } else if state.wasReady {
                let observed = state.condition == .unavailable
                signals.append(AlertSignal(
                    trigger: .nodeDegraded, subject: subject,
                    shape: state.awaitingStaleConfirmation ? .condition(.inconclusive)
                        : .condition(.active(.init(since: state.changedAt == .distantPast ? nil : state.changedAt,
                                                  confirmed: true, maxGap: 30))),
                    title: "\(state.nodeName) needs attention",
                    detail: "\(service) · " + (observed ? "Ruru observed that the operational report is stale or unavailable."
                                                       : state.condition.neutralDetail),
                    basis: observed ? .ruruObserved : .applicationReported, observedAt: now))
            }
        }
        for (clusterID, subject) in subjects.services.sorted(by: { $0.key < $1.key }) {
            if subjects.standbyTargets.contains(clusterID) {
                let reading = targetReadings[clusterID]
                    ?? (condition: .inconclusive, detail: "Waiting for evidence from a running managed service.")
                let target = SubjectRef(source: .guarding, kind: "standbyTarget", id: subject.id, name: subject.name,
                                        groupID: subject.id, groupName: subject.name)
                let title = reading.condition == .clear ? "standby target met"
                    : reading.condition == .inconclusive ? "standby target unverified" : "standby target unmet"
                signals.append(AlertSignal(
                    trigger: .protectionTargetMissed, subject: target, shape: .condition(reading.condition),
                    title: "\(subject.name) \(title)", detail: reading.detail,
                    basis: .ruruObserved, observedAt: now))
            }
            switch protectionReadings[clusterID] {
            case .impaired(let since):
                signals.append(AlertSignal(
                    trigger: .protectionImpaired, subject: subject,
                    shape: .condition(.active(.init(since: since, confirmed: true, maxGap: 30))),
                    title: "\(subject.name) failover protection is impaired",
                    detail: protectionDetail[clusterID] ?? "The service has an owner, but Ruru can no longer confirm a ready standby.",
                    basis: .ruruObserved, observedAt: now))
            case .protected:
                signals.append(AlertSignal(
                    trigger: .protectionImpaired, subject: subject, shape: .condition(.clear),
                    title: "\(subject.name) failover protection is restored",
                    detail: protectionDetail[clusterID] ?? "Ruru observed an operationally ready standby again.", basis: .ruruObserved, observedAt: now))
            case nil:
                signals.append(AlertSignal(
                    trigger: .protectionImpaired, subject: subject, shape: .condition(.inconclusive),
                    title: "\(subject.name) failover protection is unverified",
                    detail: "Ruru needs a current owner and fresh standby evidence.", basis: .ruruObserved, observedAt: now))
            }
        }
        return signals
    }
}

/// Detects edges in fresh, self-reported participant telemetry. The first
/// observation establishes a baseline so opening Ruru doesn't invent an alert.
struct ParticipantAlertMonitor {
    private struct State {
        var externalPower: Bool?
        var batteryPercent: Int?
        var sessionEnding: Bool?
        var onBattery = false
        var onBatterySince = Date.distantPast
        var nodeName = ""
        var clusterID = ""
        var nodeID = ""
    }
    private var states: [String: State] = [:]

    mutating func observe(_ observations: [ParticipantObservation], serviceNames: [String: String], at now: Date)
        -> (alerts: [RuruAlert], events: [ParticipantActivityTransition]) {
        var alerts: [RuruAlert] = []
        var events: [ParticipantActivityTransition] = []
        let fresh = observations.filter { $0.fresh && serviceNames[$0.clusterID] != nil }
        let seen = Set(fresh.map { "\($0.clusterID)|\($0.nodeID)" })
        for observation in fresh.sorted(by: {
            $0.clusterID == $1.clusterID ? $0.nodeID < $1.nodeID : $0.clusterID < $1.clusterID
        }) {
            let key = "\(observation.clusterID)|\(observation.nodeID)"
            let prior = states[key]
            let node = observation.nodeName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? observation.nodeID
            let service = serviceNames[observation.clusterID] ?? observation.clusterID
            func append(_ kind: ParticipantActivityKind, _ alertKind: RuruAlert.Kind, _ detail: String) {
                events.append(.init(clusterID: observation.clusterID, nodeID: observation.nodeID,
                                    nodeName: node, date: now, kind: kind, detail: detail))
                alerts.append(.init(kind: alertKind, key: "participant|\(alertKind)|\(key)",
                                    title: "\(node): \(kind.title)", detail: "\(service) · \(detail)"))
            }
            if let prior {
                if observation.powerSource == .ups, prior.externalPower == true, observation.externalPower == false {
                    append(.onBattery, .participantOnBattery, "The UPS is supplying power.")
                }
                if let percent = observation.batteryPercent, percent <= 20,
                   prior.batteryPercent.map({ $0 > 20 }) == true, observation.externalPower != true {
                    append(.lowBattery, .participantLowBattery, "Battery is at \(percent)%.")
                }
                if prior.externalPower == false, observation.externalPower == true {
                    append(.powerRestored, .participantPowerRestored, "External power is connected again.")
                }
                if prior.sessionEnding != true, observation.sessionEnding == true {
                    append(.sessionEnding, .participantSessionEnding, "The participant reports a planned session end.")
                }
            }
            let onBattery = observation.powerSource == .ups && observation.externalPower == false
            states[key] = State(externalPower: observation.externalPower,
                                batteryPercent: observation.batteryPercent,
                                sessionEnding: observation.sessionEnding,
                                onBattery: onBattery,
                                onBatterySince: onBattery ? (prior?.onBattery == true ? prior!.onBatterySince : now) : .distantPast,
                                nodeName: node, clusterID: observation.clusterID, nodeID: observation.nodeID)
        }
        // Participants are bounded per service by ParticipantPresence; prune
        // departed keys so this edge cache remains bounded as configurations change.
        states = states.filter { seen.contains($0.key) }
        return (alerts, events)
    }

    /// Whether each fresh participant is currently running on battery power. Only
    /// participants reporting now are read; an absent one produces no reading.
    func conditionSignals(subjects: RuruAlertSubjects, at now: Date) -> [AlertSignal] {
        states.sorted(by: { $0.key < $1.key }).compactMap { _, state in
            guard let subject = subjects.node(clusterID: state.clusterID, nodeID: state.nodeID, name: state.nodeName) else { return nil }
            let service = subject.groupName ?? state.clusterID
            if state.onBattery {
                return AlertSignal(
                    trigger: .participantOnBattery, subject: subject,
                    shape: .condition(.active(.init(since: state.onBatterySince, confirmed: true, maxGap: 90))),
                    title: "\(state.nodeName): UPS on battery", detail: "\(service) · The UPS is supplying power.",
                    basis: .applicationReported, observedAt: now)
            }
            guard state.externalPower != nil else { return nil }
            return AlertSignal(
                trigger: .participantOnBattery, subject: subject, shape: .condition(.clear),
                title: "\(state.nodeName): Power restored", detail: "\(service) · External power is connected again.",
                basis: .applicationReported, observedAt: now)
        }
    }
}

/// Spots every change of owner, planned or not, from the leases Ruru itself holds.
/// Failovers and outages are judged elsewhere; this only reports that ownership moved.
struct OwnershipTransferMonitor {
    struct Transfer: Equatable { let clusterID: String; let from: String; let to: String }
    private var previous: [String: RuruAlertMonitor.Owner] = [:]

    mutating func observe(owners: [String: RuruAlertMonitor.Owner], serving: Bool, services: Set<String>) -> [Transfer] {
        // While not serving, or in restart quarantine, leases say nothing about owners.
        guard serving else { return [] }
        var transfers: [Transfer] = []
        for (cluster, owner) in owners.sorted(by: { $0.key < $1.key }) where services.contains(cluster) {
            if let before = previous[cluster], before.nodeID != owner.nodeID {
                transfers.append(Transfer(clusterID: cluster, from: before.name, to: owner.name))
            }
            previous[cluster] = owner
        }
        previous = previous.filter { services.contains($0.key) }
        return transfers
    }
}

/// Stable identities for the things alerts are about. Ruru's guarded services are
/// referred to by their metadata ID, never their protocol cluster ID or name.
struct RuruAlertSubjects {
    static let authority = SubjectRef(source: .authority, kind: "ruru", id: "ruru", name: "Ruru")

    /// clusterID → the guarded service's subject.
    var services: [String: SubjectRef] = [:]
    var standbyTargets = Set<String>()

    init(services: [GuardedService] = []) {
        for service in services {
            if service.minimumReadyStandbys > 0 { standbyTargets.insert(service.clusterID) }
            self.services[service.clusterID] = SubjectRef(source: .guarding, kind: "service", id: service.id, name: service.name)
        }
    }

    func node(clusterID: String, nodeID: String, name: String) -> SubjectRef? {
        guard let service = services[clusterID] else { return nil }
        return SubjectRef(source: .operationalStatus, kind: "node", id: "\(service.id)|\(nodeID)", name: name,
                          groupID: service.id, groupName: service.name)
    }

    func monitor(_ target: MonitorTarget) -> SubjectRef {
        SubjectRef(source: .monitoring, kind: "monitor", id: target.id, name: target.name)
    }

    func monitor(id: String, name: String) -> SubjectRef {
        SubjectRef(source: .monitoring, kind: "monitor", id: id, name: name)
    }
}

/// Translates what Ruru's producers already detect into application-neutral signals.
enum RuruAlertSignals {
    /// A failover detected by the ownership monitor.
    static func failover(_ alert: RuruAlert, subjects: RuruAlertSubjects, at now: Date) -> AlertSignal? {
        guard alert.kind == .failover, alert.key.hasPrefix("failover|"),
              let subject = subjects.services[String(alert.key.dropFirst("failover|".count))] else { return nil }
        return AlertSignal(trigger: .failoverCompleted, subject: subject, shape: .event, title: alert.title,
                           detail: alert.detail, basis: .authoritativeLease, observedAt: now)
    }

    static func ownership(_ transfers: [OwnershipTransferMonitor.Transfer], subjects: RuruAlertSubjects, at now: Date) -> [AlertSignal] {
        transfers.compactMap { transfer in
            guard let subject = subjects.services[transfer.clusterID] else { return nil }
            return AlertSignal(trigger: .ownershipTransferred, subject: subject, shape: .event,
                               title: "\(subject.name) is now owned by \(transfer.to)", detail: "Previously \(transfer.from).",
                               basis: .authoritativeLease, observedAt: now)
        }
    }

    /// Low battery and planned session end are point-in-time reports.
    static func participantEvents(_ transitions: [ParticipantActivityTransition], subjects: RuruAlertSubjects,
                                  at now: Date) -> [AlertSignal] {
        transitions.compactMap { transition in
            let trigger: TriggerID
            switch transition.kind {
            case .lowBattery: trigger = .participantLowBattery
            case .sessionEnding: trigger = .participantSessionEnding
            default: return nil
            }
            guard let subject = subjects.node(clusterID: transition.clusterID, nodeID: transition.nodeID, name: transition.nodeName) else { return nil }
            return AlertSignal(trigger: trigger, subject: subject, shape: .event,
                               title: "\(transition.nodeName): \(transition.kind.title)",
                               detail: "\(subject.groupName ?? "") · \(transition.detail)", basis: .applicationReported, observedAt: now)
        }
    }

    private static func monitorGap(_ observation: MonitorObservation) -> TimeInterval {
        let cadence = observation.result.siteReading?.period == nil ? observation.intervalSeconds
            : max(300, observation.intervalSeconds)
        return max(120, Double(cadence * 3 + observation.timeoutSeconds))
    }

    private static func evidenceTime(_ observation: MonitorObservation, at now: Date) -> Date {
        let reading = observation.result.siteReading
        return min(now, reading?.period ?? reading?.receivedAt ?? observation.result.time)
    }

    /// A monitor's response time, for rules with a limit. A failed or inconclusive check has no
    /// response time, so it is inconclusive here; the unavailable rule covers outages.
    static func monitorLatency(_ observation: MonitorObservation, at now: Date) -> AlertSignal {
        let subject = RuruAlertSubjects().monitor(id: observation.targetID, name: observation.name)
        let result = observation.result
        let site = observation.isUniFiSite
        let basis: AlertBasis = site ? .applicationReported : .ruruObserved
        let maxGap = monitorGap(observation)
        guard result.ok, let latency = result.latencyMilliseconds else {
            return AlertSignal(trigger: .monitorSlow, subject: subject, shape: .condition(.inconclusive), title: "", detail: "",
                               basis: basis, observedAt: now)
        }
        let address = MonitorTarget.alertAddress(observation.address, kind: observation.kind)
        let detail = site ? "UniFi reports \(latency) ms average WAN latency" : "\(address) responded in \(latency) ms"
        return AlertSignal(trigger: .monitorSlow, subject: subject, shape: .condition(.measurement(Double(latency), maxGap: maxGap)),
                           title: site ? "High WAN latency at \(observation.name)" : "\(observation.name) is responding slowly",
                           detail: detail, basis: basis, observedAt: evidenceTime(observation, at: now),
                           recoveryTitle: site ? "WAN latency normal at \(observation.name)" : "\(observation.name) is responding normally",
                           recoveryDetail: detail)
    }

    static func cellular(_ observation: MonitorObservation, at now: Date) -> AlertSignal? {
        let result = observation.result
        guard observation.isUniFiSite else { return nil }
        // A removed provider mapping archives only this warning, even when the site stays monitored.
        let subject = SubjectRef(source: .monitoring, kind: "monitor", id: observation.targetID,
                                 name: observation.name, groupID: observation.targetID)
        guard result.ok, let uplink = result.uplink, uplink != .unidentified else {
            return AlertSignal(trigger: .monitorCellular, subject: subject, shape: .condition(.inconclusive),
                               title: "", detail: "", basis: .applicationReported, observedAt: now)
        }
        let gap = monitorGap(observation)
        let backup = uplink == .likelyCellular
        return AlertSignal(trigger: .monitorCellular, subject: subject,
                           shape: backup ? .condition(.active(.init(confirmed: true, maxGap: gap))) : .condition(.clear),
                           title: backup ? "\(observation.name) is likely on cellular" : "\(observation.name) reports its primary ISP again",
                           detail: result.detail, basis: .applicationReported, observedAt: evidenceTime(observation, at: now))
    }

    /// One check of a monitor. Failures and recoveries are readings of a condition:
    /// a failing check is evidence, a passing check clears it, and a check that
    /// could not tell (no network, ran late) neither confirms nor clears anything.
    static func monitor(_ observation: MonitorObservation, at now: Date) -> AlertSignal {
        let subject = RuruAlertSubjects().monitor(id: observation.targetID, name: observation.name)
        let result = observation.result
        let shape: AlertSignal.Shape
        let address = MonitorTarget.alertAddress(observation.address, kind: observation.kind)
        var title = "\(observation.name) is unreachable", detail = "\(address): \(result.detail)"
        if result.inconclusive {
            shape = .condition(.inconclusive)
        } else if result.ok {
            shape = .condition(.clear)
            title = "\(observation.name) is reachable again"; detail = address
        } else {
            // Three checks plus a timeout without a result means this monitor stopped reporting.
            let maxGap = monitorGap(observation)
            shape = .condition(.active(.init(failures: observation.consecutiveFailures,
                                             confirmed: observation.status == .down, maxGap: maxGap)))
        }
        if observation.isUniFiSite {
            title = result.ok ? "UniFi reports \(observation.name) online again" : "UniFi reports a connection problem at \(observation.name)"
            detail = result.detail
        }
        return AlertSignal(trigger: .monitorUnavailable, subject: subject, shape: shape, title: title, detail: detail,
                           basis: observation.isUniFiSite ? .applicationReported : .ruruObserved,
                           observedAt: evidenceTime(observation, at: now))
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Turns successive observations into alerts. Pure and deterministic: the
/// model feeds it once per poll, and tests feed it directly.
struct RuruAlertMonitor {
    struct Owner {
        let nodeID: String
        let name: String
        var webUIURL: String? = nil
    }
    struct Observation {
        var serviceRunning: Bool
        var recovering: Bool
        var serviceFailure: String?
        var tunnelError: String?
        var snapshotError: String?
        /// clusterID → current owner, identified by the durable lease's node ID.
        var owners: [String: Owner]
        /// clusterID → service name, for every configured service.
        var services: [String: String]
        /// IDs of release events, so planned hand-offs never alert.
        var releases: Set<String>
        var managed: Set<String> = []
    }

    /// An owner that disappears without releasing is "down" if nobody takes
    /// over within this time; a takeover inside it is reported as a failover.
    var takeoverGrace: TimeInterval = 15

    private var waitingSince = [String: Date]()
    private var owners: [String: Owner] = [:]
    private var lost: [String: (owner: Owner, since: Date)] = [:]
    private var down: [String: (owner: Owner, since: Date)] = [:]
    private var problems: [String: String] = [:]
    private var problemSince: [String: Date] = [:]
    private var seenReleases: Set<String>?
    /// Whether the last observation could judge ownership: serving, not in quarantine.
    private(set) var serving = false

    mutating func observe(_ observation: Observation, at now: Date) -> [RuruAlert] {
        var alerts = authorityAlerts(observation, at: now)
        serving = observation.serviceRunning && !observation.recovering
        // Ownership is only meaningful while serving and out of restart
        // quarantine; a stop or restart must not look like services failing.
        guard observation.serviceRunning, !observation.recovering else {
            owners = [:]; lost = [:]; down = [:]; waitingSince = [:]
            seenReleases = observation.releases
            return alerts
        }
        let newReleases = observation.releases.subtracting(seenReleases ?? observation.releases)
        seenReleases = observation.releases
        let released = Set(newReleases.compactMap { $0.split(separator: "|").first.map(String.init) })

        for (cluster, name) in observation.services.sorted(by: { $0.key < $1.key }) {
            let current = observation.owners[cluster]
            if let previous = owners[cluster], current == nil {
                if released.contains(cluster) { lost[cluster] = nil }
                else { lost[cluster] = (previous, now) }
            }
            if let current {
                if let loss = lost.removeValue(forKey: cluster) ?? down[cluster], loss.owner.nodeID != current.nodeID, observation.services[cluster] != nil {
                    alerts.append(RuruAlert(kind: .failover, key: "failover|" + cluster, title: "\(name) failed over",
                                            detail: "Ownership moved from \(loss.owner.name) to \(current.name).",
                                            context: .init(service: name, previousOwner: loss.owner.name, currentOwner: current.name,
                                                           webUIURL: ParticipantWebUI.normalizedURL(current.webUIURL))))
                } else if let previous = owners[cluster], previous.nodeID != current.nodeID, !released.contains(cluster) {
                    alerts.append(RuruAlert(kind: .failover, key: "failover|" + cluster, title: "\(name) failed over",
                                            detail: "Ownership moved from \(previous.name) to \(current.name).",
                                            context: .init(service: name, previousOwner: previous.name, currentOwner: current.name,
                                                           webUIURL: ParticipantWebUI.normalizedURL(current.webUIURL))))
                }
                if down.removeValue(forKey: cluster) != nil {
                    alerts.append(RuruAlert(kind: .serviceRecovered, key: "down|" + cluster, title: "\(name) is back",
                                            detail: "\(current.name) now owns \(name).",
                                            context: .init(service: name, currentOwner: current.name,
                                                           webUIURL: ParticipantWebUI.normalizedURL(current.webUIURL))))
                }
            } else if let loss = lost[cluster], now.timeIntervalSince(loss.since) >= takeoverGrace, down[cluster] == nil {
                lost[cluster] = nil
                down[cluster] = loss
                alerts.append(RuruAlert(kind: .serviceDown, key: "down|" + cluster, title: "\(name) is down",
                                        detail: "\(loss.owner.name) stopped renewing and no other server has taken over.",
                                        context: .init(service: name, previousOwner: loss.owner.name)))
            }
        }
        let waiting = observation.managed.filter { observation.services[$0] != nil && observation.owners[$0] == nil }
        waitingSince = Dictionary(uniqueKeysWithValues: waiting.map { ($0, waitingSince[$0] ?? now) })
        owners = observation.owners.filter { observation.services[$0.key] != nil }
        lost = lost.filter { observation.services[$0.key] != nil }
        down = down.filter { observation.services[$0.key] != nil }
        return alerts
    }

    /// The current state of Ruru's own conditions and of each service's ownership, as
    /// fresh readings for the alert engine. Authority problems are read every poll;
    /// ownership is only judged while serving, since a stop or restart quarantine
    /// says nothing about whether a service has lost its owner.
    func conditionSignals(subjects: RuruAlertSubjects, at now: Date) -> [AlertSignal] {
        var signals: [AlertSignal] = []
        let authority: [(key: String, trigger: TriggerID, problem: String, resolved: String)] = [
            ("listener", .serviceStopped, "Ruru's service stopped", "Ruru's service is running again"),
            ("snapshot", .snapshotFailed, "Ruru could not save a snapshot", "Ruru saved a snapshot"),
            ("tunnel", .internetAccessDown, "Ruru's Internet Access is down", "Ruru's Internet Access is back")
        ]
        for check in authority {
            if let detail = problems[check.key] {
                signals.append(AlertSignal(
                    trigger: check.trigger, subject: RuruAlertSubjects.authority,
                    shape: .condition(.active(.init(since: problemSince[check.key], confirmed: true, maxGap: 30))),
                    title: check.problem, detail: detail, basis: .ruruObserved, observedAt: now))
            } else {
                signals.append(AlertSignal(
                    trigger: check.trigger, subject: RuruAlertSubjects.authority, shape: .condition(.clear),
                    title: check.resolved, detail: "Resolved.", basis: .ruruObserved, observedAt: now))
            }
        }
        for (clusterID, subject) in subjects.services.sorted(by: { $0.key < $1.key }) {
            let shape: AlertSignal.Shape
            var title = "\(subject.name) is back", detail = "No server owns \(subject.name)."
            if !serving {
                shape = .condition(.inconclusive)
            } else if let loss = lost[clusterID] ?? down[clusterID] {
                signals.append(AlertSignal(
                    trigger: .primaryUnreachable, subject: subject,
                    shape: .condition(.active(.init(since: loss.since, confirmed: true, maxGap: 30))),
                    title: "\(subject.name) is down",
                    detail: "\(loss.owner.name) stopped renewing and no other server has taken over.",
                    basis: .authoritativeLease, observedAt: now))
                continue
            } else if let owner = owners[clusterID] {
                detail = "\(owner.name) now owns \(subject.name)."
                shape = .condition(.clear)
            } else {
                if let since = waitingSince[clusterID], now.timeIntervalSince(since) >= 45 {
                    signals.append(AlertSignal(trigger: .primaryUnreachable, subject: subject,
                        shape: .condition(.active(.init(since: since, confirmed: true, maxGap: 30))),
                        title: "\(subject.name) is waiting for an owner",
                        detail: "Check that a paired instance is running, synchronised and out of maintenance.",
                        basis: .authoritativeLease, observedAt: now))
                    continue
                }
                // No owner and no observed loss (for example right after a restart
                // quarantine) says nothing about recovery; only a live owner clears.
                shape = .condition(.inconclusive)
            }
            title = "\(subject.name) is back"
            signals.append(AlertSignal(trigger: .primaryUnreachable, subject: subject, shape: shape,
                                       title: title, detail: detail, basis: .authoritativeLease, observedAt: now))
        }
        return signals
    }

    private mutating func authorityAlerts(_ observation: Observation, at now: Date) -> [RuruAlert] {
        let checks: [(key: String, problem: String, resolved: String, detail: String?)] = [
            ("listener", "Ruru's service stopped", "Ruru's service is running again", observation.serviceFailure),
            ("snapshot", "Ruru could not save a snapshot", "Ruru saved a snapshot", observation.snapshotError),
            ("tunnel", "Ruru's Internet Access is down", "Ruru's Internet Access is back", observation.tunnelError)
        ]
        var alerts: [RuruAlert] = []
        for check in checks {
            if let detail = check.detail, problems[check.key] != detail {
                if problems[check.key] == nil { problemSince[check.key] = now }
                problems[check.key] = detail
                alerts.append(RuruAlert(kind: .authorityProblem, key: "authority|" + check.key, title: check.problem, detail: detail))
            } else if check.detail == nil, problems.removeValue(forKey: check.key) != nil {
                problemSince[check.key] = nil
                alerts.append(RuruAlert(kind: .authorityRecovered, key: "authority|" + check.key,
                                        title: check.resolved, detail: "Resolved."))
            }
        }
        return alerts
    }
}

/// Discord incoming webhooks. Only official Discord hosts are accepted, so a
/// pasted URL cannot send alerts to an arbitrary server.
enum RuruDiscordWebhook {
    static let keychainAccount = "discord-webhook"

    static func validated(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.utf8.count <= 512, let url = URL(string: trimmed), url.scheme == "https",
              let host = url.host?.lowercased(),
              ["discord.com", "discordapp.com", "ptb.discord.com", "canary.discord.com"].contains(host),
              url.user == nil, url.password == nil, url.port == nil, url.fragment == nil else { return nil }
        let parts = url.path.split(separator: "/")
        guard parts.count == 4, parts[0] == "api", parts[1] == "webhooks",
              Int64(parts[2]) != nil, parts[3].count >= 32,
              parts[3].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        return url
    }

    static func payload(for alert: RuruAlert, at date: Date, management: RuruAlertLink? = nil) throws -> Data {
        let color: Int = switch alert.severity {
        case .critical: 0xE5484D
        case .warning: 0xF5A524
        case .resolved: 0x30A46C
        case .info: 0x5865F2
        }
        let presentation: (icon: String, footer: String) = switch alert.kind {
        case .serviceDown: ("⛔", "Ruru • Guarding")
        case .serviceRecovered: ("✅", "Ruru • Guarding")
        case .failover: ("🔄", "Ruru • Guarding")
        case .authorityProblem: ("⚠️", "Ruru • System")
        case .authorityRecovered: ("✅", "Ruru • System")
        case .participantOnBattery: ("🔋", "Ruru • Participant status")
        case .participantLowBattery: ("🪫", "Ruru • Participant status")
        case .participantPowerRestored: ("🔌", "Ruru • Participant status")
        case .participantSessionEnding: ("⚡", "Ruru • Participant status")
        case .operationalDegraded: ("⚠️", "Ruru • Operational status")
        case .operationalRecovered: ("✅", "Ruru • Operational status")
        case .failoverProtectionImpaired: ("🛡️", "Ruru • Failover protection")
        case .failoverProtectionRestored: ("✅", "Ruru • Failover protection")
        case .monitorDown: ("📡", "Ruru • Monitoring")
        case .monitorRecovered: ("✅", "Ruru • Monitoring")
        case .pairingRequest: ("🔔", "Ruru • Pairing")
        case .test: ("✅", "Ruru • Test notification")
        case .rule:
            (Self.icon(for: alert.severity), "Ruru • Alerts" + (alert.basisLabel.map { " • \($0)" } ?? ""))
        }
        let description: String
        if alert.context != nil {
            description = switch alert.kind {
            case .serviceDown: "The owner stopped renewing and no other server has taken over."
            case .serviceRecovered: "Ownership has been restored."
            case .failover: ParticipantWebUI.normalizedURL(alert.context?.webUIURL) != nil
                ? "Another server has taken over ownership. Use the Web UI below to connect to the new owner."
                : "Another server has taken over ownership."
            case .pairingRequest: "Approve or reject this request in Ruru → Services."
            default: alert.detail
            }
        } else {
            description = alert.detail
        }
        var embed: [String: Any] = [
            "title": limitedText("\(presentation.icon) \(alert.title)", to: 256),
            "description": limitedText(plainText(description), to: 2_000),
            "color": color,
            "footer": ["text": presentation.footer],
            "timestamp": ISO8601DateFormatter().string(from: date)
        ]
        if let management { embed["url"] = management.address }
        if let context = alert.context {
            var fields: [[String: Any]] = []
            func addField(_ name: String, _ value: String?, inline: Bool) {
                guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                fields.append(["name": name, "value": limitedText(plainText(value), to: 512), "inline": inline])
            }
            addField("Service", context.service, inline: false)
            addField(alert.kind == .serviceDown ? "Last owner" : "Previous owner", context.previousOwner, inline: true)
            addField("Current owner", context.currentOwner, inline: true)
            addField("Server", context.server, inline: true)
            if [.failover, .serviceRecovered].contains(alert.kind),
               let url = ParticipantWebUI.normalizedURL(context.webUIURL) {
                let address = plainText(String(url.dropFirst("https://".count)))
                fields.append(["name": "Web UI", "value": "[\(address)](\(url))", "inline": false])
            }
            if !fields.isEmpty { embed["fields"] = fields }
        }
        let body: [String: Any] = [
            "username": "Ruru",
            "allowed_mentions": ["parse": [String]()],
            "embeds": [embed]
        ]
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    private static func icon(for severity: RuruAlert.Severity) -> String {
        switch severity { case .critical: "⛔"; case .warning: "⚠️"; case .resolved: "✅"; case .info: "ℹ️" }
    }

    /// Keep display names and error details from becoming Discord formatting.
    private static func plainText(_ text: String) -> String {
        text.reduce(into: "") { result, character in
            if "\\`*_~|>[]".contains(character) { result.append("\\") }
            result.append(character)
        }
    }

    /// A conservative UTF-16 budget also bounds emoji-heavy names. Preserve
    /// whole characters and leave room for an ellipsis when truncating.
    private static func limitedText(_ text: String, to limit: Int) -> String {
        guard text.utf16.count > limit else { return text }
        var result = ""
        var length = 0
        for character in text {
            let count = String(character).utf16.count
            guard length + count < limit else { break }
            result.append(character)
            length += count
        }
        return result + "…"
    }
}

/// Only the configured origin and a fixed local destination are shared.
struct RuruAlertLink: Sendable {
    let address: String
    init?(host: String) {
        guard host.utf8.count <= 253, host.contains("."),
              host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") }),
              CoordinationPolicy.normalizedOrigin("https://" + host) == "https://" + host else { return nil }
        address = "https://" + host + "/#Incidents"
    }
}
