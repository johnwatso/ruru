import Foundation
import RuruAlerting
import WitnessKit

extension WitnessAppModel {
    var guardingSummary: String {
        let count = configuration.guardedServices.count
        return "\(count) \(count == 1 ? "service" : "services") · \(activeServiceCount) with an owner"
    }
    var activeServiceCount: Int {
        configuration.guardedServices.filter { (lease(for: $0.clusterID)?.remainingSeconds ?? 0) > 0 }.count
    }
    enum MenuBarIcon: String {
        case normal = "RuruMenuBar"
        case attention = "RuruMenuBarAttention"
        case error = "RuruMenuBarError"

        init(health: [WitnessHealth]) {
            if health.contains(.error) { self = .error }
            else { self = health.isEmpty ? .normal : .attention }
        }

        var description: String {
            switch self {
            case .normal: "No issues"
            case .attention: "Needs attention"
            case .error: "Error"
            }
        }
    }

    var menuBarIcon: MenuBarIcon { MenuBarIcon(health: attentionItems.map(\.health)) }
    var menuServiceSummary: String {
        let services = configuration.guardedServices
        if services.count == 1, let service = services.first {
            return service.name + " · " + serviceScreen(service, summaryRevision: "").status
        }
        return "Services · " + guardingSummary
    }

    var isRecovering: Bool { (snapshot?.recoverySeconds ?? 0) > 0 }
    var statusText: String { state == .running && isRecovering ? "Recovering" : state.rawValue }
    var localURL: String {
        let host = configuration.bindAddress == "::1" ? "[::1]" : "127.0.0.1"
        return "http://\(host):\(listenerPort.map(Int.init) ?? configuration.port)"
    }

    struct Attention: Identifiable {
        enum Tier: String { case authority = "Authority", guarding = "Guarding", transport = "Transport", monitoring = "Monitoring", alerts = "Alerts" }
        enum Action { case continueSetup, start, setupStorage, page(WitnessPage) }
        let id: String
        let tier: Tier
        let title: String
        let detail: String
        let health: WitnessHealth
        let actionTitle: String
        let action: Action
    }

    /// What stops Ruru being useful right now, most important first. Shown on
    /// Overview, each with the one action that fixes it.
    var attentionItems: [Attention] {
        var items: [Attention] = []

        // Authority tier — highest priority
        if let error {
            items.append(.init(id: "authority-error", tier: .authority, title: "Authority unavailable",
                               detail: error, health: .error,
                               actionTitle: legacyStorageNeedsReplacement ? "Set Up DuckDB…" : "Review",
                               action: legacyStorageNeedsReplacement ? .setupStorage : .page(.internet)))
        }
        if isRecovering {
            items.append(.init(id: "recovery", tier: .authority, title: "Restart quarantine",
                               detail: "Affected services may need to wait up to \(Int(ceil(snapshot?.recoverySeconds ?? 0))) seconds while earlier leases expire.",
                               health: .warning, actionTitle: "Services", action: .page(.guarding)))
        }

        // Guarding tier — pairing requests
        let waiting = pairingRequests.count
        if waiting > 0 {
            items.append(.init(id: "pairing", tier: .guarding,
                               title: waiting == 1 ? "A server wants to pair" : "\(waiting) servers want to pair",
                               detail: "Approve or reject in the service’s page.", health: .warning,
                               actionTitle: "Review", action: .page(.guarding)))
        }
        guard configuration.setup.completed else {
            items.insert(.init(id: "setup", tier: .authority, title: "Finish setting up Ruru",
                               detail: "A few steps remain before your servers can use Ruru.", health: .warning,
                               actionTitle: "Resume Setup", action: .continueSetup), at: 0)
            return items
        }
        if state == .stopped, !legacyStorageNeedsReplacement {
            items.append(.init(id: "stopped", tier: .authority, title: "Ruru is stopped",
                               detail: "Servers can’t take or keep ownership until it runs.",
                               health: .warning, actionTitle: "Start", action: .start))
        }

        // Transport tier
        if !configuration.tunnel.isConfigured, !configuration.setup.localOnly {
            items.append(.init(id: "address", tier: .transport, title: "No public address",
                               detail: "Servers on other Macs can’t reach Ruru until Remote Access is set up.",
                               health: .warning, actionTitle: "Set Up", action: .page(.internet)))
        }
        if internetStatus.state == .error {
            items.append(.init(id: "transport-error", tier: .transport, title: "Tunnel unavailable",
                               detail: internetStatus.detail, health: .error,
                               actionTitle: "Remote Access", action: .page(.internet)))
        }

        // Guarding tier — services
        if configuration.services.isEmpty {
            items.append(.init(id: "services", tier: .guarding, title: "No services yet",
                               detail: "Add an app such as SwiftBot, then pair its servers.",
                               health: .inactive, actionTitle: "Add Service", action: .page(.guarding)))
        }
        var seenClusters = Set<String>()
        for service in configuration.services where seenClusters.insert(service.clusterID).inserted
            && knownNodes(for: service.clusterID).isEmpty
            && (pairedServers[service.clusterID] ?? []).isEmpty {
            items.append(.init(id: "unpaired-" + service.id, tier: .guarding,
                               title: "\(service.name) has no servers yet",
                               detail: "Pair its servers with a code from Connection Details.", health: .inactive,
                               actionTitle: "Pair", action: .page(.guarding)))
        }

        // Alerts tier — incidents Ruru can't currently show as healthy
        let open = alertSnapshot.openIncidents
        if !open.isEmpty {
            let unverified = open.filter { $0.verification == .unverified }.count
            let verified = open.count - unverified
            items.append(.init(id: "alerts", tier: .alerts,
                               title: open.count == 1 ? "1 open alert" : "\(open.count) open alerts",
                               detail: unverified == 0 ? open.prefix(3).map(\.title).joined(separator: " · ")
                                   : (verified == 0 ? "Ruru restarted and hasn't observed \(unverified == 1 ? "this" : "these") since. Not shown as healthy."
                                      : "\(verified) active, \(unverified) unverified since Ruru restarted."),
                               health: verified > 0 ? .error : .warning, actionTitle: "Alerts", action: .page(.alerts)))
        }

        // Monitoring tier — confirmed-down targets only
        let down = configuration.monitorTargets.filter { monitorStates[$0.id]?.status == .down }
        if !down.isEmpty {
            items.append(.init(id: "monitoring", tier: .monitoring,
                               title: down.count == 1 ? "\(down[0].name) is unreachable" : "\(down.count) monitored targets are unreachable",
                               detail: down.count == 1 ? (monitorStates[down[0].id]?.last?.detail ?? "Checks are failing.") : down.map(\.name).joined(separator: ", "),
                               health: .error, actionTitle: "Monitoring", action: .page(.monitoring)))
        }
        return items
    }

    /// What the Overview's single attention row summarises: distinct, actionable
    /// problems outside the authority itself. Authority problems stay in the top
    /// card, and setup states (no services, no servers yet, no public address)
    /// are not problems. Keys are stable identifiers of the underlying issue, so
    /// an alert opened by a monitor outage is the same issue as the outage.
    struct OverviewAttention: Equatable {
        struct Item: Identifiable, Equatable {
            let id: String
            let title: String
            let detail: String
            let page: WitnessPage
        }
        var items: [Item] = []
        var count: Int { items.count }
    }

    var overviewAttention: OverviewAttention {
        var result = OverviewAttention()
        func add(_ id: String, _ title: String, _ detail: String, _ page: WitnessPage) {
            guard !result.items.contains(where: { $0.id == id }) else { return }
            result.items.append(.init(id: id, title: title, detail: detail, page: page))
        }
        // Only targets the user opted in count; the rest are quiet on Overview.
        let counted = Dictionary(uniqueKeysWithValues: configuration.monitorTargets.map { ($0.id, $0.needsAttention) })
        let down = configuration.monitorTargets.filter { $0.needsAttention && monitorStates[$0.id]?.status == .down }
        let downIDs = Set(down.map(\.id))
        for target in down {
            add("monitor:" + target.id, "\(target.name) is unreachable",
                monitorStates[target.id]?.last?.detail ?? "Checks are failing.", .monitoring)
        }
        for incident in alertSnapshot.openIncidents {
            let subject = incident.subject
            if subject.source == .authority { continue }
            // An outage and the alert it raised are one issue, and it is that
            // target's: it counts only for targets that opted in.
            if subject.source == .monitoring, subject.kind == "monitor",
               downIDs.contains(subject.id) || counted[subject.id] != true { continue }
            add("alert:\(subject.source.rawValue):\(subject.kind):\(subject.id):\(incident.trigger.rawValue)",
                incident.title, incident.detail, .alerts)
        }
        for request in pairingRequests {
            add("pairing:" + request.id, "\(request.nodeName ?? request.nodeID) wants to pair",
                "Approve or reject it in Services.", .guarding)
        }
        for enrollment in coordinationEnrollments {
            add("sharing:" + enrollment.id.uuidString, serviceName(for: enrollment.clusterID) + " · Review website", enrollment.origin, .coordination)
        }
        if internetStatus.state == .error { add("transport", "Tunnel unavailable", internetStatus.detail, .internet) }
        return result
    }
}
