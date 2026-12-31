import Foundation
import RuruAlerting
import WitnessKit

extension ApplicationEvidence {
    var primaryComponent: Component? {
        let matching = components.filter { $0.state == state }
        return matching.count == 1 ? matching.first : nil
    }
    /// The application can report a phase while overall readiness is unknown.
    /// Keep the explicit uncertainty in the health indicator and inspector.
    var phase: String {
        if state == .unknown, let reason = primaryComponent?.reason { return reason }
        return summary
    }

    var receipt: String {
        UI.clockText(reportedAt, includeDay: true)
    }
}

extension ConsolePage {
    static func servicePicker(_ title: String, _ current: ConsoleService, _ services: [GuardedService]) -> String {
        guard services.count > 1 else { return "<h1>" + link("Choose", title) + "</h1>" }
        let buttons = services.map { service in
            let selected = service.id == current.id
            let name = "<span>" + service.name.escaped + "</span>" + (selected ? icon(14) + "<span class=sr>Current service</span>" : "")
            return link("Services", name, service.id, css: selected ? "chosen" : "")
        }.joined()
        return """
            <div class=picker><h1><button id=servicePicker aria-expanded=false aria-controls=serviceMenu>\(title)</button></h1>
            <nav id=serviceMenu aria-label="Switch services" hidden>\(buttons)
            \(link("Choose", "All services" + icon(21)))</nav></div>
            """
    }

    static func reports(_ evidence: ApplicationEvidence?) -> String {
        guard let report = evidence else {
            return "<p>No retained application report. Check that this server supports readiness reporting.</p>"
        }
        let when = report.reportedAt.formatted(date: .abbreviated, time: .standard)
        let source = report.name ?? "Application"
        let summary = report.fresh ? report.summary : "Stale · Last reported " + report.summary
        var html = "<p>\(source.escaped) · \(summary.escaped) · Received \(when.escaped)</p>"
        html += "<small>Reported by the application. Ruru verifies ownership separately.</small>"
        for item in report.components {
            let label = item.name + (item.dependency ? " · Dependency" : "")
            let state = item.state.rawValue.capitalized
            let tone: Tone = !report.fresh || item.state == .unknown ? .quiet : item.state == .ready ? .good : .warn
            html += row(label, badge(state, tone) + (item.reason.map { "<small>\($0.escaped)</small>" } ?? ""))
        }
        for value in report.metrics { html += row(value.name, value.display.escaped) }
        return html
    }

    static func serviceAdvisory(_ s: ConsoleService, incidents: [AlertIncident]) -> String {
        let item = incidents.first
        let report = s.granted ? s.owner?.diagnostics : nil
        var title: String
        var description: String
        var tone = Tone.warn
        var action = "<button data-reveal=application>Inspect report</button>"
        if !s.available {
            title = "Ownership unverified"
            description = "There is no current authority sample. Check the listener and restart recovery."
            action = link("Remote Access", "Check access", css: "")
            tone = .quiet
        } else if !s.running {
            title = s.operation
            description = s.explanation
            tone = .quiet
            action = link("Manage", "Review policy", s.id, css: "")
        } else if !s.granted {
            title = "Awaiting an owner"
            description = "Ruru has no current grant for this service. Review pairing and takeover eligibility."
            action = inspectLink(s, "Check recovery")
            tone = .quiet
        } else if let report, !report.fresh {
            let name = report.primaryComponent?.name ?? "Application"
            title = "Current application status unknown"
            description = "\(name) last reported \(report.phase.lowercased()) at \(report.receipt). The report is stale."
            tone = .quiet
        } else if let report, report.state != .ready {
            let subject = report.primaryComponent?.name ?? "Application"
            title = subject + " · " + report.phase
            let holder = s.owner?.name ?? "The owner"
            let ownership = "\(holder) still holds the lease."
            let protection = !s.managed ? "Failover is unverified." : !s.auto ? "Automatic failover is disabled."
                : s.protected ? "A standby is eligible." : "No standby is verified."
            description = "Reported at \(report.receipt). \(ownership) \(protection)"
            if report.state == .unknown {
                description = "Readiness unknown. " + description
                tone = .quiet
            }
            if report.primaryComponent?.dependency == true { action = "<button data-reveal=application>Inspect dependency</button>" }
        } else if let item {
            title = item.ruleName
            description = item.subject.name + " · Opened " + item.openedAt.formatted()
                + (item.verification == .verified ? ". Review the latest evidence." : ". Awaiting verification.")
            action = destination("Incidents", item.id, "Inspect incident", css: "")
            tone = item.verification == .unverified ? .quiet : item.severity == .critical ? .bad : .warn
        } else { return "" }
        if let item, item.verification == .verified, item.trigger == .nodeDegraded, let owner = s.owner,
           item.subject.id == "\(s.id)|\(owner.id)", report?.fresh == true, report?.state != .ready {
            description = "\(item.severity.title) incident since \(clockText(item.openedAt, seconds: false, includeDay: true)). "
                + description
        }
        return """
            <section class='serviceAlert \(tone.rawValue) observed'><div><h2>\(title.escaped)</h2>
            <p>\(description.escaped)</p></div>\(action)</section>
            """
    }

    static func serviceVitals(_ s: ConsoleService) -> String {
        func fact(_ name: String, _ value: String, _ detail: String, _ tone: Tone, _ attribute: String) -> String {
            """
            <button class='vital \(tone.rawValue)' \(attribute)><span>\(name)</span>
            <b class='dot observed'>\(value.escaped)</b><small class=observed>\(detail.escaped)</small>
            <small class=outdated>Last observation expired</small></button>
            """
        }
        let owner = s.granted ? s.owner : nil
        let report = owner?.diagnostics
        let app = s.appStatus
        let state = report?.fresh == true && app.tone == .warn ? report?.summary ?? app.text : app.text
        let age = report.map { "Last report at " + $0.receipt } ?? (s.granted ? "No recent report" : "No verified holder")
        let health = fact("Application health", state, age, app.tone, "data-reveal=application")
        let holder = owner.map { $0.name + ($0.active ? " · Active role" : " · Role unverified") } ?? "Check authority evidence"
        let ownership = fact("Ownership", s.granted ? "Lease held" : s.operation, holder, s.granted ? .good : .quiet, "data-reveal=leaseFacts")
        let protection = !s.managed || !s.granted ? s.protection : !s.auto && !s.eligible.isEmpty ? "Manual only"
            : !s.protected ? "No ready standby" : s.protection
        let hint = s.standbyShortfall && s.protected ? s.standbySummary : s.explanation
        let backup = fact("Failover protection", protection, hint, s.protectionTone,
                          "data-inspect='\(s.id.escaped)' data-ref='\(routeID("Services", s.id))'")
        return "<div class=vitals>\(health)\(ownership)\(backup)</div>"
    }

    static func relationships(_ s: ConsoleService) -> String {
        func point(_ name: String, _ label: String, _ tone: Tone, node: String? = nil) -> String {
            let body = "<span>\(name.escaped)</span><small>\(label.escaped)</small>"
            let css = "pathPoint " + tone.rawValue
            if let node {
                return "<button class='\(css)' data-node='\(node.escaped)'>\(body)\(icon(21))</button>"
            }
            return "<div class='\(css)'>\(body)</div>"
        }
        var path = point("Ruru authority", s.authority, s.available ? .good : .quiet)
        if let owner = s.owner {
            let label = s.granted ? "Lease holder" : s.available ? "Prior grant" : "Unverified"
            path += point(owner.name, label, s.granted ? .good : .quiet, node: owner.id)
            if s.granted {
                let report = owner.diagnostics
                let name = report?.primaryComponent?.name ?? "Application"
                let label = report?.fresh == true ? report?.phase ?? s.appStatus.text : s.appStatus.text
                path += point(name, label, s.appStatus.tone)
            }
        } else { path += point("Owner", s.available ? s.operation : "Unknown", .quiet) }
        let rows = s.otherNodes.map { node in
            let state = s.posture(node, holder: false)
            return point(node.name, state.label, state.tone, node: node.id)
        }
        if !rows.isEmpty {
            path += "<div class=alternate>" + rows.prefix(2).joined()
            if rows.count > 2 { path += details("\(rows.count - 2) more servers", rows.dropFirst(2).joined()) }
            path += "</div>"
        }
        return """
            <section class=path><div class=row><h2>Service path</h2>\(inspectLink(s, "Check recovery"))</div>
            <div class=observed>\(path)</div><span class=outdated>Refresh to verify server roles.</span>
            <small>Ownership and reports only. Ruru never proxies traffic.</small></section>
            """
    }
}
