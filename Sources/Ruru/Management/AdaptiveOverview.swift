import Foundation
import RuruAlerting
import WitnessKit

/// Presentation of an existing sampled service. No candidate or alert evaluation runs here.
extension ConsoleService {
    var appStatus: (text: String, tone: UI.Tone) {
        guard available else { return ("Unknown", .quiet) }
        guard running else { return (operation, .quiet) }
        guard granted, let owner else { return ("Unverified", .quiet) }
        guard let report = owner.report else { return ("Awaiting report", .quiet) }
        if owner.reportFresh == false { return ("Stale", .quiet) }
        if owner.reportUnknown { return ("Unknown", .quiet) }
        if owner.reportIssue { return (report, .warn) }
        guard observedRunning, owner.reportFresh == true else { return ("Unverified", .quiet) }
        return ("Healthy", .good)
    }

    var protectionTone: UI.Tone {
        if protected && !standbyShortfall { return .good }
        return running && available && managed && granted ? .warn : .quiet
    }

    var reviewOrder: Int {
        if !running { return 3 }
        if !granted || readinessWarning != nil { return 0 }
        if !protected || standbyShortfall { return 1 }
        return 2
    }
}

extension AlertIncident {
    var relatedService: String? {
        switch subject.source {
        case .guarding: subject.kind == "service" ? subject.id : subject.groupID
        case .coordination, .operationalStatus: subject.groupID
        default: nil
        }
    }

    var attentionOrder: Int {
        verification != .verified ? 2 : severity == .critical ? 0 : 1
    }
}

struct OverviewSummary {
    let services: [ConsoleService]
    let checks: [CheckDisplay]
    let incidents: [AlertIncident]

    var healthy: Int { services.filter { $0.appStatus.tone == .good }.count }
    var covered: Int { services.filter(\.protected).count }
    var shortfalls: Int { services.filter(\.standbyShortfall).count }
    var passing: Int { checks.filter { $0 == .healthy }.count }
    var serviceRows: [ConsoleService] {
        let urgent = Set(incidents.compactMap(\.relatedService))
        func rank(_ s: ConsoleService) -> Int { urgent.contains(s.id) ? -1 : s.reviewOrder }
        return services.sorted { rank($0) < rank($1) }
    }
}

/// Counts only changes supported by the bounded journals already in this snapshot.
/// Even adjacent terms do not establish why ownership moved or whether an app recovered.
struct RecordedReliability {
    private(set) var hourlyChanges = [String: Int]()
    private(set) var changes = 0
    private(set) var opened = 0
    private(set) var recovered = 0

    init(events: [WitnessEvent] = [], history: [AlertHistoryEntry] = [], now: Date = Date()) {
        let start = now.addingTimeInterval(-86400)
        var next = [String: WitnessEvent]()
        for previous in events.prefix(80).filter({ $0.action == "Acquired" }).sorted(by: { $0.id > $1.id }) {
            let cluster = previous.clusterID
            defer { next[cluster] = previous }
            guard let grant = next[cluster], previous.id < grant.id,
                  previous.term > 0, grant.term > 1, previous.term == grant.term - 1,
                  previous.time <= grant.time, start <= grant.time, grant.time <= now,
                  !previous.nodeID.isEmpty, !grant.nodeID.isEmpty, previous.nodeID != grant.nodeID else { continue }
            changes += 1
            if now.timeIntervalSince(grant.time) <= 3600 { hourlyChanges[cluster, default: 0] += 1 }
        }
        var openings = Set<String>(), recoveries = Set<String>()
        for entry in history.prefix(60) where start <= entry.time && entry.time <= now {
            guard let id = entry.incidentID, !id.isEmpty else { continue }
            if entry.kind == .opened { openings.insert(id) }
            if entry.kind == .recovered { recoveries.insert(id) }
        }
        opened = openings.count
        recovered = recoveries.count
    }

    var disclosure: String {
        var counts = ""
        if changes > 0 { counts += UI.row("Owner changes", "\(changes)") }
        if opened > 0 { counts += UI.row("Incidents opened", "\(opened)") }
        if recovered > 0 { counts += UI.row("Incidents recovered", "\(recovered)") }
        guard !counts.isEmpty else { return "" }
        let note = "<small>Counts may be incomplete. Based on up to 80 authority events and 60 alert entries. Only consecutive grants with different owners count as changes.</small>"
        return UI.details("Recorded in the last 24 hours", counts + note)
    }
}

struct OverviewIssue {
    let key: String
    let priority: Int
    let title: String
    let detail: String
    let action: String
    var since: Date?

    var html: String {
        let tone: UI.Tone = priority == 0 ? .bad : priority == 1 ? .warn : .quiet
        let label = priority == 0 ? "Critical" : priority == 1 ? "Warning" : "Review"
        let duration = since.flatMap { $0 <= Date() ? " · Open for " + UI.age(-$0.timeIntervalSinceNow) : nil } ?? ""
        return """
            <div class='issue \(tone.rawValue)' data-stable='\(key.escaped)'>
            <i>\(UI.icon(priority == 2 ? 6 : 23))</i><div><b><span class=sr>\(label) · </span>\(title.escaped)</b>
            <small>\(detail.escaped)\(duration)</small></div>\(action)</div>
            """
    }
}

extension WitnessAppModel {
    var authorityIndicator: (text: String, tone: UI.Tone) {
        if state == .failed || error != nil || legacyStorageNeedsReplacement { return ("Authority unavailable", .bad) }
        guard state == .running, !isRecovering else { return ("Authority · " + statusText, .warn) }
        guard let consoleSample, consoleSample.duration(to: .now) < .seconds(8), snapshot != nil else {
            return ("Authority unverified", .quiet)
        }
        return ("Ruru operational", .good)
    }

    func overviewIssues(_ summary: OverviewSummary, records: RecordedReliability = .init()) -> [OverviewIssue] {
        var rows = [OverviewIssue]()
        var seen = Set<String>()
        func add(_ key: String, _ priority: Int, _ title: String, _ detail: String, _ action: String, _ since: Date? = nil) {
            if seen.insert(key).inserted {
                rows.append(.init(key: key, priority: priority, title: title, detail: detail, action: action, since: since))
            }
        }
        let auth = authorityIndicator
        if auth.tone != .good {
            add("authority", auth.tone == .bad ? 0 : 1, auth.text,
                "New grants or renewals may be blocked. Check the listener on the Ruru Mac.", UI.link("Remote Access", "Check access"))
        }
        let monitors = configuration.monitorTargets
        let ordered = summary.incidents.sorted { $0.attentionOrder < $1.attentionOrder }
        for item in ordered {
            let ref = item.subject
            if ref.source == .monitoring, let target = monitors.first(where: { $0.id == ref.id }), !target.needsAttention { continue }
            if ref.source == .authority, item.trigger == .serviceStopped, seen.contains("authority") { continue }
            let serviceName = item.relatedService.flatMap { id in summary.services.first { $0.id == id }?.name }
            let subjectName = serviceName ?? ref.name
            let label: String
            if item.verification == .unverified {
                label = item.ruleName + " · Awaiting verification"
            } else {
                switch item.trigger {
                case .nodeDegraded: label = "Application readiness affected"
                case .monitorUnavailable: label = "Monitor unavailable"
                case .monitorSlow: label = "Slow responses"
                case .monitorCellular: label = "Likely cellular backup"
                default: label = item.ruleName
                }
            }
            let action = UI.destination("Incidents", item.id, "Inspect incident")
            let subject = item.relatedService ?? ref.id
            let key = "\(ref.source.rawValue)/\(ref.kind)/\(subject)/\(ref.id)/\(item.trigger.rawValue)"
            let hint: String
            switch item.trigger {
            case .monitorUnavailable, .monitorSlow, .monitorCellular:
                hint = "Check the latest observations and route."
                if item.verification == .verified {
                    let state: CheckDisplay = item.trigger == .monitorUnavailable ? .down : .degraded
                    seen.insert("monitor/" + ref.id + "/" + state.rawValue)
                }
            case .protectionImpaired, .protectionTargetMissed:
                hint = "Review standby reports and priority."
                seen.insert("coverage/" + subject)
            case .nodeDegraded: hint = "Check the application report from " + ref.name + "."
            case .snapshotFailed: hint = "Check storage on the Mac."; seen.insert("storage")
            case .internetAccessDown: hint = "Check client access."; seen.insert("route")
            case .primaryUnreachable: hint = "Verify the current owner and standby reports."
            default: hint = "Check the latest evidence before taking action."
            }
            add(key, item.attentionOrder, subjectName + " · " + label, hint, action, item.openedAt)
        }
        if auth.tone == .good {
            for s in summary.services where s.running && s.available {
                let inspect = UI.link("Services", "Review service", s.id)
                if !s.granted {
                    if !ordered.contains(where: { $0.relatedService == s.id && $0.trigger == .primaryUnreachable }) {
                        add("owner/" + s.id, 2, s.name + " is awaiting an owner", "Check the participating servers and their priority.", inspect)
                    }
                    continue
                }
                // A single current reconnect belongs in the service row. Existing alert
                // criteria promote sustained application loss, never a UI timer.
                if s.owner?.reportFresh == false || s.owner?.contactFresh == false {
                    if !ordered.contains(where: { $0.relatedService == s.id && $0.trigger == .nodeDegraded }) {
                        add("reports/" + s.id, 2, s.name + " · Current activity unverified",
                            "Check the holder’s heartbeat and application report.", inspect)
                    }
                }
                if s.standbyShortfall || (s.managed && s.auto && !s.protected) {
                    let title = s.standbyShortfall ? "Standby target unmet" : "No verified standby"
                    add("coverage/" + s.id, 1, s.name + " · " + title,
                        s.standbyShortfall ? s.standbySummary : s.explanation, UI.inspectLink(s, "Check recovery"))
                }
            }
        }
        for service in configuration.guardedServices {
            guard let count = records.hourlyChanges[service.clusterID], count >= 3 else { continue }
            add("changes/" + service.id, 2, service.name + " · Repeated changes of owner",
                "\(count) recorded in the last hour. Check for planned handovers and interruptions.",
                UI.link("Activity", "Review changes", service.id))
        }
        for (target, status) in zip(monitors, summary.checks) where target.needsAttention {
            guard alertSnapshot.maintenance[target.id]?.active(at: Date()) != true else { continue }
            guard [.down, .stale, .degraded].contains(status) else { continue }
            let detail = checkReason(target)
            add("monitor/" + target.id + "/" + status.rawValue, status == .down ? 0 : status == .stale ? 2 : 1,
                target.name + " · " + status.rawValue, detail, UI.destination("Monitors", target.id, "Check history"))
        }
        if internetStatus.state == .error || (configuration.tunnel.enabled && internetStatus.state != .enabled) {
            add("route", 1, "Client route needs review", "Check reachability from a client.", UI.link("Remote Access", "Connections"))
        }
        if snapshotError != nil || legacyStorageNeedsReplacement {
            add("storage", 1, "Storage needs attention", "Review the last backup on the Ruru Mac.", UI.link("Storage", "Review storage"))
        }
        if !alertSnapshot.started || !alertSnapshot.storage.isUsable {
            add("alerting", 1, "Incident coverage limited", "Review alert history storage on the Ruru Mac.", UI.link("Incidents", "Incidents"))
        }
        if alertDeliveryError != nil || !alertSnapshot.deliveryProblems.isEmpty {
            add("delivery", 1, "Alert delivery failed", "Verify notification destinations.", UI.link("Notifications", "Notifications"))
        }
        if !pairingRequests.isEmpty {
            add("pairing", 2, "Pairing requests", "Compare verification digits before approval.", UI.link("Choose", "Review"))
        }
        for item in coordinationEnrollments {
            if let s = configuration.guardedServices.first(where: { $0.clusterID == item.clusterID }) {
                add("sharing/" + s.id, 2, s.name + " · Website request", "Check the requested origin.", UI.link("Manage", "Review", s.id))
            }
        }
        return rows.sorted { $0.priority < $1.priority }
    }

    func monitorOverview(_ targets: [MonitorTarget], linked: Bool = false) -> String {
        guard !targets.isEmpty else { return "" }
        let groups = Dictionary(grouping: targets) { checkDisplay($0) }
        let ordered = CheckDisplay.allCases.flatMap { groups[$0] ?? [] }
        let limit = linked ? 3 : 6
        let rows = ordered.prefix(limit).map { target in
            let state = monitorStates[target.id]
            let status = checkDisplay(target)
            let history = Array((state?.history ?? []).suffix(30))
            let chart = historyStrip(history, target: target)
            let kind = target.uniFiSite != nil ? "UniFi" : target.purpose == .heartbeat ? "Heartbeat" : target.kind.rawValue.uppercased()
            let condition = checkReason(target)
            let ago = state?.last.flatMap { $0.time <= Date() ? UI.age(-$0.time.timeIntervalSinceNow) + " ago" : nil }
            let info = [kind, ago, condition.isEmpty ? nil : condition].compactMap { $0 }.joined(separator: " · ")
            let body = "<span><b>\(monitorLabel(target).escaped)</b><small>\(info.escaped)</small>\(windowNotice(target.id))</span>"
            return """
                <div class=signal data-stable='monitor-\(target.id.escaped)'>
                \(UI.destination("Monitors", target.id, body, css: "link resource"))
                <span class=observed>\(UI.badge(status.rawValue, status.tone))</span><span class=outdated>Last observation</span>
                <div class=strip>\(chart)\(wanEvidence(target))</div></div>
                """
        }.joined()
        let title = linked ? (targets.allSatisfy { $0.purpose == .internet || $0.uniFiSite != nil } ? "Internet evidence" : "Linked monitors") : "Infrastructure"
        let more = targets.count > limit ? "Showing \(limit) of \(targets.count). " : ""
        let rest = linked && targets.count > limit ? UI.details("Other linked monitors", ordered.dropFirst(limit).map {
            UI.row($0.name, UI.destination("Monitors", $0.id, checkDisplay($0).rawValue))
        }.joined()) : ""
        let hint = linked && more.isEmpty ? "" : "<small>\(more)Up to 30 observations · Select a bar for details</small>"
        return UI.section(title, UI.link("Monitors", linked ? "Monitors" : "View all monitors", css: "link forward"), hint + rows + rest)
    }
}

extension ConsolePage {
    static func inspectLink(_ s: ConsoleService, _ label: String) -> String {
        "<button class=link data-ref='\(routeID("Services", s.id))' data-inspect='\(s.id.escaped)'>\(label)</button>"
    }

    static func comparison(_ services: [ConsoleService]) -> String {
        guard !services.isEmpty else { return "" }
        let columns = "<div class=columns aria-hidden=true><span>Service</span><span>App health</span><span>Current owner</span><span>Failover</span></div>"
        let rows = services.prefix(5).map { s in
            let life = s.displayWindow.isFinite ? " data-lease='\(s.displayWindow)'" : ""
            let name = serviceIcon(s) + "<b>\(s.name.escaped)</b>"
            let owner = s.granted ? s.owner?.name ?? "Unknown" : s.operation
            let role = s.granted ? (s.observedRunning ? "Active role" : "Role unverified") : ""
            let status = s.appStatus
            let age = s.owner.flatMap { s.granted && !$0.reportAge.isEmpty ? $0.reportAge.components(separatedBy: " · ").dropFirst().first : nil }
            let detail = age.map { "<small>\($0.escaped)</small>" } ?? ""
            let serverCount = s.otherNodes.count + (s.owner == nil ? 0 : 1)
            let extra = services.count == 1 ? """
                <div class='solo observed'><span>\(serverCount) known \(serverCount == 1 ? "server" : "servers")</span>
                <span>\((s.standbyShortfall ? s.standbySummary : s.explanation).escaped)</span></div>
                """ : ""
            return """
                <div class=serviceCard data-stable='service-\(s.id.escaped)'\(life)>
                \(link("Services", name, s.id, css: "link resource"))
                <span class='observed \(status.tone.rawValue)'><span class=sr>App health · </span><b class=dot>\(status.text.escaped)</b>\(detail)</span>
                <span class=observed><span class=sr>Current owner · </span>\(owner.escaped)<small>\(role)</small></span>
                <span class=observed>\(readinessLink(s))</span><span class=outdated>Last observation</span>
                \(extra)</div>
                """
        }.joined()
        return "<section class=comparison><div class=row><h2>Guarded services</h2>" + link("Choose", "View all services" + icon(21))
            + "</div>" + columns + rows + "</section>"
    }

    static func setupGuide() -> String {
        func step(_ title: String, _ detail: String, _ page: String, _ iconIndex: Int) -> String {
            let text = "<i>\(icon(iconIndex))</i><span><b>\(title)</b><small>\(detail)</small></span>" + icon(21)
            return link(page, text, css: "link setupStep")
        }
        let write = permission?.permits("create", target: "") == true
        let hint = write ? "Choose what Ruru should watch. You can start with either a service or a monitor."
            : "Ask an administrator with service and monitoring access to configure these on the Ruru Mac."
        return """
            <section class=setupGuide><h2>Welcome to Ruru</h2><p>\(hint)</p>
            \(step("Add a guarded service", "Coordinate ownership and recovery for an application.", "Choose", 1))
            \(step("Pair a server", "Open a service and choose Pair a Mac. Compare the verification digits.", "Choose", 12))
            \(step("Add a monitor", "Check an endpoint or heartbeat independently. Configure UniFi sites on the Mac.", "Monitors", 2))
            \(step("Set up notifications", "Choose when to send alerts and test delivery.", "Notifications", 5))
            \(step("Review remote access", "Review client connectivity and the permissions set on the Mac.", "Remote Access", 7))
            </section>
            """
    }
}
