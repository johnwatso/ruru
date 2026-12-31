import Foundation
import RuruAlerting
import WitnessKit

extension WitnessAppModel {
    /// A dashboard headline only. Show verified faults before gaps in coverage.
    private func headline(_ summary: OverviewSummary) -> (String, UI.Tone) {
        let auth = authorityIndicator.tone
        if auth == .bad || summary.incidents.contains(where: { $0.attentionOrder == 0 }) {
            return ("Critical", .bad)
        }
        let services = summary.services, checks = summary.checks
        if auth == .warn || summary.incidents.contains(where: { $0.verification == .verified })
            || checks.contains(.down) || checks.contains(.degraded)
            || services.contains(where: { $0.appStatus.tone == .warn || ($0.running && $0.available && !$0.granted) })
            || internetStatus.state == .error || (configuration.tunnel.enabled && internetStatus.state != .enabled)
            || snapshotError != nil || alertDeliveryError != nil || !alertSnapshot.deliveryProblems.isEmpty {
            return ("Degraded", .warn)
        }
        if services.isEmpty && checks.isEmpty { return ("Not configured", .quiet) }
        if !alertSnapshot.started || !alertSnapshot.storage.isUsable { return ("Limited coverage", .warn) }
        if summary.shortfalls > 0 { return ("Limited redundancy", .warn) }
        if auth == .quiet || !summary.incidents.isEmpty || checks.contains(where: { [.stale, .unknown, .pending].contains($0) })
            || services.contains(where: { !$0.available || $0.granted && $0.appStatus.tone == .quiet }) {
            return ("Unknown", .quiet)
        }
        if services.contains(where: { $0.granted && !$0.protected }) { return ("Limited redundancy", .warn) }
        if services.contains(where: { !$0.running }) || checks.contains(.paused) { return ("Limited coverage", .quiet) }
        return ("Operational", .good)
    }

    func overviewPage() -> String {
        let rev = consoleRevision
        let services = configuration.guardedServices.map { serviceScreen($0, summaryRevision: rev) }
        let targets = configuration.monitorTargets
        let summary = OverviewSummary(services: services, checks: targets.map(checkDisplay), incidents: alertSnapshot.openIncidents)
        let (title, tone) = headline(summary)
        let authority = authorityIndicator
        let records = RecordedReliability(events: snapshot?.events ?? [], history: alertSnapshot.history)
        let issues = overviewIssues(summary, records: records)
        let fresh = services.isEmpty && targets.isEmpty
        let observed = summary.checks.filter { $0 == .down }.count
        let count = summary.incidents.count
        let unverified = summary.incidents.filter { $0.verification != .verified }.count
        func indicator(_ page: String, _ text: String, _ hint: String, _ tone: UI.Tone) -> String {
            UI.link(page, "<span class='dot \(tone.rawValue)'>\(text.escaped)</span><small>\(hint.escaped)</small>", css: "link indicator")
        }
        var facts = indicator("Remote Access", authority.text, "Local authority", authority.tone)
        if !services.isEmpty {
            let n = services.count
            facts += indicator("Choose", "\(summary.healthy) of \(n) healthy", n == 1 ? "Guarded service" : "Guarded services",
                               summary.healthy == n ? .good : services.contains { $0.appStatus.tone == .warn } ? .warn : .quiet)
            let detail = summary.shortfalls > 0 ? "\(summary.shortfalls) below target" : "Automatic failover"
            facts += indicator("Choose", "\(summary.covered) of \(n) protected", detail,
                               summary.covered == n && summary.shortfalls == 0 ? .good : services.contains { $0.protectionTone == .warn } ? .warn : .quiet)
        }
        if !targets.isEmpty {
            let detail = observed == 0 ? "Monitors" : "Monitors · \(observed) down"
            facts += indicator("Monitors", "\(summary.passing) of \(targets.count) healthy", detail,
                               observed > 0 ? .bad : summary.passing == targets.count ? .good : summary.checks.contains(.degraded) ? .warn : .quiet)
        }
        if !fresh || count > 0 {
            let active = count == 1 ? "1 open incident" : "\(count) open incidents"
            facts += indicator("Incidents", active, unverified == 0 ? "Incident review" : "\(unverified) unverified",
                               count == 0 || unverified == count ? .quiet : summary.incidents.contains { $0.attentionOrder == 0 } ? .bad : .warn)
        }
        let window = services.map(\.displayWindow).min() ?? .infinity
        let limit = window.isFinite ? " data-lease='\(window)'" : ""
        var html = """
            <div class="title overviewTitle"\(limit)><h1>Overview</h1><div class="summaryTone \(tone.rawValue) observed"><h2>\(title)</h2></div>
            <span class=outdated>Stale data</span></div><div class="facts observed">\(facts)</div>
            """
        if !issues.isEmpty {
            let first = issues.prefix(3).map(\.html).joined()
            let rest = issues.count > 3 ? UI.details("\(issues.count - 3) more to review", issues.dropFirst(3).map(\.html).joined()) : ""
            let emphasis = issues.first?.priority == 0 ? " urgent" : ""
            html += "<section class='attention\(emphasis) observed'><h2>Needs attention</h2>\(first)\(rest)</section>"
        }
        html += possibleSharedIssues()
        if fresh { return html + UI.setupGuide() }
        html += UI.comparison(summary.serviceRows)
        let changes = operationalEvents(nil, includeAlerts: true)
        let recent = UI.eventFeed(changes, service: nil, reliability: records.disclosure)
        let monitors = monitorOverview(targets)
        if monitors.isEmpty {
            html += "<div class=panorama>\(recent)\(authorityDetail())</div>"
        } else {
            html += "<div class=panorama><div class=stack>\(monitors)</div><div class=stack>\(recent)\(authorityDetail())</div></div>"
        }
        return html
    }

    private func authorityDetail() -> String {
        var publicTest = "Not checked"
        if let hop = transportDiagnostics?.publicHealth, let time = hop.checkedAt {
            publicTest = "\(hop.health.rawValue.capitalized) · \(UI.age(-time.timeIntervalSinceNow)) ago"
        }
        var status = UI.row("Local listener", UI.badge(statusText, authorityIndicator.tone))
        status += UI.row("Client tunnel setting", internetStatus.state.rawValue.capitalized)
        status += UI.row("Last route check", publicTest.escaped)
        if !configuration.guardedServices.isEmpty {
            status += UI.row("Fresh server reports", "\(participantObservations.filter(\.fresh).count)")
        }
        status += "<small>The management connection is separate from client reachability.</small>"
        return UI.section("Ruru authority", UI.link("Remote Access", "Connections"), "<div class=observed>" + status + "</div>")
    }

    func operationalEvents(_ service: GuardedService?, includeAlerts: Bool) -> [ConsoleEvent] {
        var entries = [ConsoleEvent]()
        let grants = service.map { events(for: $0.clusterID) } ?? snapshot?.events ?? []
        let ordered = grants.prefix(80).sorted { $0.time > $1.time }
        for (index, event) in ordered.enumerated() {
            if ["Renewed", "Renew", "Heartbeat"].contains(event.action) { continue }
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
                    symbol: description.1, tone: description.2, kind: event.action, subject: event.clusterID))
        }
        for event in participantActivity.lazy.filter({ service == nil || $0.clusterID == service?.clusterID }).prefix(60) {
            let kind = ParticipantActivityKind(rawValue: event.kind)
            let tone: UI.Tone
            switch kind {
            case .powerRestored, .operationalReady, .applicationReady, .failoverProtectionRestored: tone = .good
            case .operationalSynchronizing, nil: tone = .quiet
            default: tone = .warn
            }
            let info: String
            switch kind {
            case .operationalUnavailable: info = "No fresh application report"
            case .operationalReady: info = "The application reported readiness"
            case .failoverProtectionRestored: info = "Standby checks passed"
            case .failoverProtectionImpaired: info = "Automatic recovery prerequisites were missing"
            case .operationalDegraded: info = "The application reported reduced service"
            case .applicationReady: info = "Workload readiness confirmed"
            default: info = kind?.source ?? "Participant observation"
            }
            let context = service == nil ? serviceName(for: event.clusterID) : info
            entries.append(
                ConsoleEvent(
                    time: event.time, category: "Nodes", id: event.id, node: event.nodeID,
                    title: event.nodeName + " · " + (kind?.title ?? event.kind),
                    detail: context + (event.confirmedTerm.map { " · Term \($0)" } ?? ""),
                    symbol: 11, tone: tone, kind: event.kind, subject: event.clusterID))
        }
        if includeAlerts {
            for event in alertSnapshot.history.prefix(60) {
                // Only associate scoped alerts when we have a stable subject ID.
                if let service {
                    let subject = alertSnapshot.openIncidents.first(where: { $0.id == event.incidentID })?.subject
                    guard event.guardedServiceID == service.id || (event.guardedServiceID == nil &&
                        subject?.source != .monitoring && (subject?.id == service.id || subject?.groupID == service.id)) else { continue }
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
                        kind: event.kind.rawValue, routine: ![.opened, .recovered, .event].contains(event.kind),
                        subject: event.incidentID ?? String(event.id)))
            }
        }
        let targets = service.map(associatedMonitors) ?? configuration.monitorTargets
        for target in targets {
            guard let state = monitorStates[target.id] else { continue }
            let since = service.flatMap { configuration.serviceMonitorLinks[$0.id]?[target.id] } ?? .distantPast
            func record(_ date: Date, _ title: String, _ description: String, _ tone: UI.Tone) {
                guard date >= since else { return }
                let maintenance = inMaintenance(target.id, at: date) ? " · During maintenance" : ""
                entries.append(.init(time: date, category: "Monitors", id: Int64(date.timeIntervalSince1970 * 1000), node: nil,
                    title: target.name + " · " + title, detail: description + maintenance, symbol: 2, tone: tone, kind: title, subject: target.id))
            }
            for (index, change) in state.changes.enumerated() where change.status != .unknown {
                let up = change.status == .up
                // The first success is a baseline. When retention has dropped the
                // preceding failure, there is also no evidence to call it recovery.
                if up && (index == 0 || state.changes[index - 1].status != .down || state.changes[index - 1].time < since) { continue }
                record(change.time, up ? "Check recovered" : "Check down",
                       up ? "A successful check was recorded." : "The failure threshold was reached.", up ? .good : .bad)
            }
            if target.uniFiSite != nil {
                for (old, sample) in zip(state.history, state.history.dropFirst()) where old.ok && sample.ok && old.time >= since {
                    if old.uplink == .primary && sample.uplink == .likelyCellular {
                        record(sample.time, "Likely cellular backup", "UniFi reported the mapped backup provider.", .warn)
                    } else if old.uplink == .likelyCellular && sample.uplink == .primary {
                        record(sample.time, "Primary ISP reported again", "UniFi reported the mapped primary provider.", .good)
                    }
                }
            }
        }
        for move in console.attempts where service == nil || service?.id == move.serviceID && service?.clusterID == move.cluster {
            entries.append(.init(time: move.requested, category: "Ownership", id: Int64(move.requested.timeIntervalSince1970 * 1000),
                node: move.destination, title: serviceName(for: move.cluster) + " · Handover requested",
                detail: move.name + " · " + (move.outcome ?? "Outcome unconfirmed"), symbol: 16, tone: .accent,
                kind: "Requested", subject: move.cluster))
        }
        return entries.sorted { $0.time > $1.time }
    }

    private func timeline(_ id: String) -> String {
        let service = configuration.guardedServices.first { $0.id == id }
        let entries = operationalEvents(service, includeAlerts: true)
        if entries.isEmpty { return UI.empty("No recent activity", "Ownership, monitor and alert events appear here.", 6) }
        let hint = entries.count > 240 ? "<small>Showing the latest 240 retained events.</small>" : ""
        return hint + entries.prefix(240).map {
            "<div data-category='\($0.category)'>" + $0.html(compact: false) + "</div>"
        }.joined()
    }

    func activityPage(_ id: String) -> String {
        var result = UI.row(
            "Sign-ins, administration and access changes", UI.link("Audit Log", "Audit Log" + UI.icon(21)))
        if let service = configuration.guardedServices.first(where: { $0.id == id }) {
            result += UI.row(service.name + " ownership, nodes and linked alerts", UI.link("Activity", "Clear service"))
        }
        return result + UI.filters("Search recent activity", ["Ownership", "Nodes", "Monitors", "Alerts"])
            + UI.panel("Recent events", timeline(id))
    }

    func incidentsPage() -> String {
        let open = alertSnapshot.openIncidents
        let history = alertSnapshot.history
        var result = possibleSharedIssues() + UI.filters("Search incidents", ["Open", "Recovered", "Archived"])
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
        for item in open.sorted(by: { $0.attentionOrder < $1.attentionOrder }) {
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
            if let id = item.relatedService, let s = configuration.guardedServices.first(where: { $0.id == id }) {
                body += UI.link("Services", "Inspect " + s.name.escaped, id)
            }
            result += "<div data-category=Open data-anchor='\(UI.routeID("Incidents", item.id))'>" + UI.section(item.subject.name, badge, body) + "</div>"
        }
        let closed = history.filter { $0.kind == .recovered || $0.kind == .archived }.prefix(60)
        var rows = "<p>Recent recovery and archive events. An archive does not confirm recovery.</p>"
        for event in closed {
            var detail = event.ruleName
            if let id = event.incidentID,
                let start = history.filter({ $0.incidentID == id && $0.kind == .opened && $0.time <= event.time }).min(by: { $0.time < $1.time })
            {
                detail += " · First retained notice \(start.time.formatted()) · \(UI.age(event.time.timeIntervalSince(start.time))) to this record"
            }
            let anchor = event.incidentID.map { UI.routeID("Incidents", $0) } ?? ""
            rows +=
                "<div data-anchor='\(anchor)' data-category='\(event.kind.title)'>"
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
    var subject = ""
    var recordKey: String { UI.routeID(category, "\(subject)/\(id)/\(kind)") }

    func html(compact: Bool) -> String {
        let when =
            compact ? UI.age(-time.timeIntervalSinceNow) + " ago" : time.formatted(date: .abbreviated, time: .standard)
        let row = UI.event(title, detail, when, symbol, tone)
        if compact { return row }
        let key = recordKey
        let stamp = time.ISO8601Format(.iso8601.time(includingFractionalSeconds: true))
        let source = kind == "Requested" ? "Local command request" : category == "Ownership" ? "Authority decision. Workload impact unknown." :
            category == "Nodes" ? "Participant observation" : category == "Monitors" ? "Monitor observation" : "Alert evaluation"
        let metadata = "\(category) #\(id) · \(kind) · \(stamp) · \(source) · \(UI.age(max(0, -time.timeIntervalSinceNow))) ago"
        return """
            <details class=record data-record='\(key)'><summary>\(row)</summary>
            <small>\(metadata.escaped)</small></details>
            """
    }
}
