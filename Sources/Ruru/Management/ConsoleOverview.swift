import Foundation
import RuruAlerting
import WitnessKit

extension WitnessAppModel {
    /// Read-only presentation. Never used for control, alerting or candidate selection.
    private func health(_ services: [ConsoleService], _ checks: [CheckDisplay]) -> (String, UI.Tone, String, String) {
        if state == .failed || error != nil || legacyStorageNeedsReplacement {
            return (
                "Critical", .bad, "The authority needs attention. Check client access and storage.", "Remote Access"
            )
        }
        if let incident = alertSnapshot.openIncidents.first(where: {
            $0.severity == .critical && $0.verification == .verified
        }) {
            return ("Critical", .bad, "\(incident.subject.name) · \(incident.ruleName)", "Incidents")
        }
        if isRecovering || state != .running {
            return ("Degraded", .warn, "Client listener · \(statusText). Check renewal access.", "Remote Access")
        }
        if let s = services.first(where: { $0.granted && $0.owner?.reportIssue == true }),
           let warning = s.readinessWarning {
            return ("Degraded", .warn, "\(s.name) · \(warning)\(s.owner?.reportAge ?? "")", "Choose")
        }
        if let s = services.first(where: { $0.available && $0.running && !$0.granted }) {
            return ("Degraded", .warn, "\(s.name) is waiting for a lease holder.", "Choose")
        }
        if let s = services.first(where: \.standbyShortfall) {
            return ("Limited redundancy", .warn, "\(s.name) · \(s.standbySummary)", "Choose")
        }
        if services.contains(where: { !$0.available }) || checks.contains(.stale) {
            return (
                "Unknown", .warn, "Some observations are stale or unavailable. Review the last results.",
                checks.contains(.stale) ? "Monitors" : "Services"
            )
        }
        if internetStatus.state == .error || (configuration.tunnel.enabled && internetStatus.state != .enabled) {
            return (
                "Degraded", .warn, "The client route needs attention. Check connectivity separately.", "Remote Access"
            )
        }
        if snapshotError != nil { return ("Degraded", .warn, "Review the last storage snapshot.", "Storage") }
        if !alertSnapshot.openIncidents.isEmpty {
            return ("Degraded", .warn, "Open incidents need review, including any awaiting verification.", "Incidents")
        }
        if checks.contains(.down) || checks.contains(.degraded) {
            return ("Degraded", .warn, "One or more checks are failing or reporting reduced service.", "Monitors")
        }
        if services.isEmpty && checks.isEmpty {
            return ("Not configured", .quiet, "Add a service or a check to begin.", "Choose")
        }
        if !alertSnapshot.started || !alertSnapshot.storage.isUsable || alertDeliveryError != nil
            || !alertSnapshot.deliveryProblems.isEmpty
        {
            return ("Degraded", .warn, "Check alerting, history storage and delivery on the Ruru Mac.", "Notifications")
        }
        if let s = services.first(where: { $0.granted && !$0.observedRunning }) {
            return ("Unknown", .quiet, "\(s.name) has a lease but no fresh active-role report.", "Choose")
        }
        if let s = services.first(where: { $0.granted && $0.owner?.report == nil }) {
            return ("Unknown", .quiet, "\(s.name) has no application readiness report.", "Choose")
        }
        if let s = services.first(where: { $0.granted && !$0.protected }) {
            return ("Limited redundancy", .warn, "\(s.name) is running. \(s.explanation)", "Choose")
        }
        if checks.contains(.unknown) || checks.contains(.pending) {
            return ("Unknown", .quiet, "Waiting for conclusive monitor results.", "Monitors")
        }
        if services.contains(where: { !$0.running }) {
            return ("Limited coverage", .quiet, "At least one service is stopped or stopping by policy.", "Choose")
        }
        if services.isEmpty && !checks.contains(.healthy) {
            return ("Not configured", .quiet, "There are no active checks or services.", "Monitors")
        }
        return ("Operational", .good, "No issues in current observations.", "Activity")
    }

    func overviewPage() -> String {
        let rev = consoleRevision
        let services = configuration.guardedServices.map { serviceScreen($0, summaryRevision: rev) }
        let checks = configuration.monitorTargets.map { checkDisplay($0) }
        let incidents = alertSnapshot.openIncidents
        let down = checks.filter { $0 == .down }.count
        let uncertain = checks.filter { [.unknown, .stale, .pending].contains($0) }.count
        let impaired = checks.filter { $0 == .degraded }.count
        let paused = checks.filter { $0 == .paused }.count
        let counts = [(down, "down"), (impaired, "degraded"), (uncertain, "unverified"), (paused, "paused")]
        let checkHint = counts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
        let unverified = incidents.filter { $0.verification == .unverified }.count
        let (title, tone, reason, page) = health(services, checks)
        let running = services.filter(\.observedRunning).count
        let protected = services.filter(\.protected).count
        func metric(
            _ label: String, _ value: String, _ hint: String, _ icon: Int, _ page: String, _ tone: UI.Tone = .accent
        ) -> String {
            let text = "<span>\(label)\(UI.icon(icon))</span><strong>\(value)</strong><small>\(hint)</small>"
            return UI.link(page, text, css: "metric \(tone.rawValue)")
        }
        let count = services.count
        let metrics =
            metric("Active owners", "\(running) / \(count)", count == 0 ? "No services" : "Lease and active role", 1, "Choose")
            + metric(
                "Protected", "\(protected) / \(count)", count == 0 ? "No services" : "Automatic failover ready",
                18, "Choose", protected < running ? .warn : .accent)
            + metric(
                "Open incidents", "\(incidents.count)",
                unverified > 0 ? "\(unverified) unverified" : incidents.isEmpty ? "None recorded" : "Review incidents",
                5, "Incidents", incidents.isEmpty ? .accent : .bad)
            + metric(
                "Monitors", "\(checks.count)",
                checks.isEmpty ? "Not configured" : checkHint.isEmpty ? "All checks healthy" : checkHint, 2,
                "Monitors", down > 0 ? .bad : (impaired + uncertain > 0 ? .warn : .accent))
        let serviceIssues = services.filter { !$0.protected || $0.standbyShortfall || $0.readinessWarning != nil }.count
        let checkIssues = down + impaired + uncertain
        let attentionCounts = [
            (incidents.count, incidents.count == 1 ? "open incident" : "open incidents"),
            (serviceIssues, serviceIssues == 1 ? "service to review" : "services to review"),
            (checkIssues, checkIssues == 1 ? "check to review" : "checks to review"),
        ].filter { $0.0 > 0 }
        let summary = attentionCounts.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
        let issues = attentionCounts.count > 1 ? "<small>\(summary)</small>" : ""
        var html = """
            <section class='health \(tone.rawValue)'><i>\(UI.icon(tone == .good ? 14 : tone == .quiet ? 2 : 23))</i>
            <div><h2>\(title)</h2><span class=outdated>Stale data</span><p class=observed>\(reason.escaped)</p>\(issues)</div>\(UI.link(page, "Review" + UI.icon(21)))</section>
            <div class=metrics>\(metrics)</div>
            """
        var attention = ""
        if !pairingRequests.isEmpty { attention += UI.row("Pairing requests", UI.link("Choose", "Review")) }
        if snapshotError != nil || legacyStorageNeedsReplacement {
            attention += UI.row("Storage needs attention", UI.link("Storage", "Review"))
        }
        if alertDeliveryError != nil || !alertSnapshot.deliveryProblems.isEmpty {
            attention += UI.row("Alert delivery failed", UI.link("Notifications", "Review"))
        }
        let windows = configuration.monitorTargets.filter { alertSnapshot.maintenance[$0.id]?.active(at: Date()) == true }
        if !windows.isEmpty {
            attention += UI.row("Maintenance · \(windows.count) monitors muted", UI.link("Monitors", "Review"))
        }
        if !attention.isEmpty { html += UI.panel("Needs attention", attention) }
        // Stable within each group, preserving the operator's configured order.
        let ordered = services.sorted { lhs, rhs in
            func rank(_ s: ConsoleService) -> Int {
                if !s.available || s.standbyShortfall || (s.running && (!s.granted || s.readinessWarning != nil)) { return 0 }
                return s.protected ? 2 : 1
            }
            return rank(lhs) < rank(rhs)
        }
        let cards =
            services.isEmpty
            ? UI.empty("No services", "Pair a server to begin guarding an application.", 1)
            : ordered.prefix(5).map(UI.serviceCard).joined()
        let fresh = participantObservations.filter(\.fresh)
        let contact = fresh.map(\.ageSeconds).min().map { UI.age($0) + " ago" } ?? "Unknown"
        var publicTest = "Not checked"
        if let hop = transportDiagnostics?.publicHealth, let time = hop.checkedAt {
            publicTest = "\(hop.health.rawValue.capitalized) · \(UI.age(-time.timeIntervalSinceNow)) ago"
        }
        let status =
            UI.row("Local lease listener", UI.badge(statusText, state == .running && !isRecovering ? .good : .warn))
            + UI.row("Client tunnel setting", internetStatus.state.rawValue.capitalized)
            + UI.row("Client route from this Mac", publicTest)
            + UI.row("Fresh node reports", "\(fresh.count)") + UI.row("Last node contact", contact)
            + "<small>Management is separate. A tunnel setting alone cannot confirm client reachability.</small>"
        let events = timeline("", compact: true)
        html += UI.section("Services", UI.link("Choose", "All services (\(services.count))" + UI.icon(21)), cards)
        html += recentChecks()
        html +=
            "<div class=grid>" + UI.section("Infrastructure", UI.link("Remote Access", "Connections"), status)
            + UI.section("Recent activity", UI.link("Activity", "See all"), events) + "</div>"
        return html
    }

    func operationalEvents(_ service: GuardedService?, includeAlerts: Bool) -> [ConsoleEvent] {
        var entries = [ConsoleEvent]()
        let grants = service.map { events(for: $0.clusterID) } ?? snapshot?.events ?? []
        let ordered = grants.prefix(80).sorted { $0.time > $1.time }
        for (index, event) in ordered.enumerated() {
            let name = nodeDisplayName(for: event.nodeID, reportedName: event.nodeName, clusterID: event.clusterID)
            let description: (String, Int, UI.Tone)
            switch event.action {
            case "Acquired":
                let preceding = ordered.dropFirst(index + 1).first {
                    $0.clusterID == event.clusterID && ["Acquired", "Released", "Resumed"].contains($0.action)
                }
                if let preceding, preceding.nodeID == event.nodeID, preceding.term < event.term {
                    description = ("reacquired lease on the same node", 18, .good)
                } else {
                    description = ("acquired lease", 18, .good)
                }
            case "Released": description = ("released lease", 25, .quiet)
            case "Resumed": description = ("resumed lease", 13, .good)
            case "DuplicateInstance": description = ("had a second instance refused", 23, .warn)
            default: description = ("· " + event.action, 6, .quiet)
            }
            entries.append(
                ConsoleEvent(
                    time: event.time, category: "Ownership", id: event.id, node: event.nodeID,
                    title: name + " " + description.0,
                    detail: serviceName(for: event.clusterID) + " · Term \(event.term)",
                    symbol: description.1, tone: description.2, kind: event.action))
        }
        for event in participantActivity.prefix(60) where service == nil || event.clusterID == service?.clusterID {
            let kind = ParticipantActivityKind(rawValue: event.kind)
            let tone: UI.Tone
            switch kind {
            case .powerRestored, .operationalReady, .applicationReady, .failoverProtectionRestored: tone = .good
            case .operationalSynchronizing, nil: tone = .quiet
            default: tone = .warn
            }
            entries.append(
                ConsoleEvent(
                    time: event.time, category: "Nodes", id: event.id, node: event.nodeID,
                    title: event.nodeName + " · " + (kind?.title ?? event.kind),
                    detail: serviceName(for: event.clusterID) + (event.confirmedTerm.map { " · Term \($0)" } ?? ""),
                    symbol: 11, tone: tone, kind: event.kind))
        }
        if includeAlerts {
            for event in alertSnapshot.history.prefix(60) {
                // Only associate scoped alerts when we have a stable subject ID.
                if let service {
                    let subject = alertSnapshot.openIncidents.first(where: { $0.id == event.incidentID })?.subject
                    guard event.guardedServiceID == service.id || (event.guardedServiceID == nil &&
                        (subject?.id == service.id || subject?.groupID == service.id)) else { continue }
                }
                let delivery = event.deliveries.map {
                    let stamp = $0.time.ISO8601Format(.iso8601.time(includingFractionalSeconds: true))
                    return " · \($0.destination.rawValue) \($0.status.rawValue) \(stamp)"
                }.joined()
                let restored = event.kind == .recovered || event.kind == .stable
                let label =
                    event.kind == .opened
                    ? "Incident opened" : event.kind == .recovered ? "Incident recovered" : event.kind.title
                entries.append(
                    ConsoleEvent(
                        time: event.time, category: "Alerts", id: event.id, node: nil,
                        title: label + " · " + event.subjectName, detail: event.ruleName + " · " + event.severity.title + delivery,
                        symbol: restored ? 14 : 5, tone: restored ? .good : event.severity == .critical ? .bad : .quiet,
                        kind: event.kind.rawValue, routine: ![.opened, .recovered, .event].contains(event.kind)))
            }
        }
        return entries.sorted { $0.time > $1.time }
    }

    private func timeline(_ id: String, compact: Bool) -> String {
        let service = configuration.guardedServices.first { $0.id == id }
        let entries = operationalEvents(service, includeAlerts: true).filter { !compact || !$0.routine }
        if entries.isEmpty { return UI.empty("No recent activity", "Ownership and alert events appear here.", 6) }
        return entries.prefix(compact ? 4 : entries.count).map {
            "<div data-category='\($0.category)'>" + $0.html(compact: compact) + "</div>"
        }.joined()
    }

    func activityPage(_ id: String) -> String {
        var result = UI.row(
            "Sign-ins, administration and access changes", UI.link("Audit Log", "Audit Log" + UI.icon(21)))
        if let service = configuration.guardedServices.first(where: { $0.id == id }) {
            result += UI.row(service.name + " ownership, nodes and linked alerts", UI.link("Activity", "Clear service"))
        }
        return result + UI.filters("Search recent activity", ["Ownership", "Nodes", "Alerts"])
            + UI.panel("Recent events", timeline(id, compact: false))
    }

    func incidentsPage() -> String {
        let open = alertSnapshot.openIncidents
        let history = alertSnapshot.history
        var result = UI.filters("Search incidents", ["Open", "Recovered", "Archived"])
        if !alertSnapshot.started || !alertSnapshot.storage.isUsable {
            result += UI.empty("Incident coverage limited", "Review alerting and history storage on the Ruru Mac.", 23)
        }
        if open.isEmpty && alertSnapshot.started && alertSnapshot.storage.isUsable {
            result +=
                "<div data-category=Open>"
                + UI.empty("No active incidents.", "Recoveries appear below when recorded.", 14) + "</div>"
        }
        let locations = Dictionary(grouping: configuration.monitorTargets.filter { !$0.location.isEmpty }) { $0.location }
        let affected = Set(open.filter { $0.subject.source == .monitoring }.map(\.subject.id))
        for item in open {
            let label = item.verification == .verified ? "Open" : "Open · Unverified"
            let badge = UI.badge(item.severity.title, item.severity == .critical ? .bad : .warn)
            var body = "<p>\(item.ruleName.escaped) · \(label)</p>"
            body +=
                "<small>Opened \(item.openedAt.formatted()) · \(UI.age(-item.openedAt.timeIntervalSinceNow)) ago</small>"
            body +=
                "<p>Check the latest observation and network access. Acknowledging stops reminders until recovery.</p>"
            if item.subject.source == .monitoring, let target = configuration.monitorTargets.first(where: { $0.id == item.subject.id }) {
                let neighbors = (locations[target.location] ?? []).filter { $0.id != target.id && affected.contains($0.id) }
                if !neighbors.isEmpty {
                    let names = neighbors.prefix(4).map(\.name).joined(separator: ", ")
                    body += "<p>Also affected at \(target.location.escaped) · \(names.escaped)\(neighbors.count > 4 ? " and more" : ""). Shared cause unconfirmed.</p>"
                    body += UI.link("Locations", "Compare location checks")
                }
                body += windowNotice(target.id)
                body += "<small>Current check · \(checkDisplay(target).rawValue) \(checkReason(target).escaped)</small>"
            }
            if let time = item.acknowledgedAt {
                body += UI.badge("Acknowledged " + time.formatted())
            } else {
                body += UI.form(
                    "ack", "Acknowledge", item.id, "", "", "Stop reminders? The incident stays open until recovery.")
            }
            let events = history.filter { $0.incidentID == item.id }.prefix(12)
            if !events.isEmpty {
                body += UI.details(
                    "Incident timeline",
                    events.map { UI.event($0.kind.title, $0.severity.title, $0.time.formatted(), 5) }.joined())
            }
            result += "<div data-category=Open>" + UI.section(item.subject.name, badge, body) + "</div>"
        }
        let closed = history.filter { $0.kind == .recovered || $0.kind == .archived }.prefix(60)
        var rows = "<p>Recent recovery and archive events. An archive does not confirm recovery.</p>"
        for event in closed {
            var detail = event.ruleName
            if let id = event.incidentID,
                let start = history.first(where: { $0.incidentID == id && $0.kind == .opened })
            {
                detail += " · Opened \(start.time.formatted()) · \(UI.age(event.time.timeIntervalSince(start.time)))"
            }
            rows +=
                "<div data-category='\(event.kind.title)'>"
                + UI.event(
                    event.subjectName + " · " + event.kind.title, detail, event.time.formatted(),
                    event.kind == .recovered ? 14 : 6) + "</div>"
        }
        if closed.isEmpty {
            rows += "<small>No closing events in recent history. Review Activity for earlier observations.</small>"
        }
        return result + "<div id=closed>" + UI.section("Incident history", UI.link("Activity", "Activity"), rows)
            + "</div>"
    }
}

/// The public event summary and bounded identifiers are safe for an authenticated view.
/// Free-form diagnostics, token-bearing requests and destinations are deliberately excluded.
struct ConsoleEvent {
    let time: Date
    let category: String
    let id: Int64
    let node: String?
    let title: String
    let detail: String
    let symbol: Int
    let tone: UI.Tone
    let kind: String
    var routine = false

    func html(compact: Bool) -> String {
        let when =
            compact ? UI.age(-time.timeIntervalSinceNow) + " ago" : time.formatted(date: .abbreviated, time: .standard)
        let row = UI.event(title, detail, when, symbol, tone)
        if compact { return row }
        let key = "\(category)-\(id)"
        let stamp = time.ISO8601Format(.iso8601.time(includingFractionalSeconds: true))
        let source = category == "Ownership" ? "Authority decision. Workload impact unknown." :
            category == "Nodes" ? "Participant observation" : "Alert evaluation"
        let metadata = "\(category) #\(id) · \(kind) · \(stamp) · \(source) · \(UI.age(max(0, -time.timeIntervalSinceNow))) ago"
        return """
            <details class=record data-record='\(key)'><summary>\(row)</summary>
            <small>\(metadata.escaped)</small></details>
            """
    }
}
