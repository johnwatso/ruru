import Foundation
import Network
import WitnessKit

struct ConsoleService: Sendable {
    struct Node: Sendable {
        let id: String
        let name: String
        let ready: Bool
        let reason: String
        var contact: String = "Presence unknown"
        var active = false
        var report: String?
        var reportIssue = false
        var reportUnknown = false
        var freshFor: Double = .infinity
        var priority: Int?
        var paired = false
        var role = "Unknown"
        var contactFresh = false
        var standbyRole = false
        var reportAge = ""
        var reportFresh: Bool?
        var heartbeatSeen = false
        var excluded = false
        var candidate: Bool?
        var candidateContact = ""
        var power: String?
        var activity = ""

        var rank: String {
            priority.map { $0 == 1 ? "Preferred · #1" : "Priority #\($0)" } ?? (paired ? "Unranked" : "Unpaired")
        }
    }
    let id: String
    let name: String
    let rev: String
    let icon: String
    let running: Bool
    let managed: Bool
    let available: Bool
    var owner: Node?
    let standby: Node?
    let preferred: String
    let remaining: Int
    let auto: Bool
    let failback: Bool
    var activity: String
    var recoveryRows = ""
    var nodes: [Node] = []
    var term: String = ""
    var duration: Int = 0
    var evidenceSeconds: Double = .infinity
    var authority = "Awaiting evidence"
    var minimumReadyStandbys = 0
    var applicationConfirmation: Date?
    var standbyShortfall: Bool {
        minimumReadyStandbys > 0 && granted && managed && (!auto || eligible.count < minimumReadyStandbys)
    }
    var standbySummary: String {
        guard minimumReadyStandbys > 0 else { return "No standby target set." }
        guard managed, granted else { return "Waiting for a managed running grant to assess the standby target." }
        let count = auto ? eligible.count : 0
        let detail = "\(count) of \(minimumReadyStandbys) required standbys ready."
        guard standbyShortfall else { return detail }
        guard auto else { return detail + " Automatic failover disabled." }
        if let node = otherNodes.first(where: { !$0.ready }) { return detail + " \(node.name) · \(node.reason)" }
        return detail + " Pair another installation."
    }
    var otherNodes: [Node] { nodes.isEmpty ? [standby].compactMap { $0 } : nodes }
    var eligible: [Node] { otherNodes.filter { $0.ready && $0.id != owner?.id } }

    // Presentation only. The authority validates the selected node again when a command arrives.
    func posture(_ node: Node, holder: Bool) -> (label: String, reason: String, tone: ConsolePage.Tone) {
        if !available { return ("Unverified", "Waiting for current authority evidence.", .quiet) }
        if holder {
            guard running else { return ("Prior grant", "Stopping. The prior grant may still be valid.", .warn) }
            let reason = !node.active ? "Active role unconfirmed" : node.reportIssue ? "Check application readiness" : node.report == nil ? "Readiness unknown" : "Owns lease term \(term)"
            return ("Lease holder", reason, node.active && !node.reportIssue && node.report != nil ? .good : .warn)
        }
        if !node.paired { return ("Unpaired", "Pair this installation to enable takeover.", .quiet) }
        if !running { return ("Ineligible", "Service stopped by policy.", .quiet) }
        if !managed { return ("Unverified", "Legacy clients manage selection.", .quiet) }
        if !node.ready { return ("Ineligible", node.reason, .warn) }
        return ("Ready standby", auto ? "Eligible for takeover" : "Manual switch only", .good)
    }

    var healthy: Bool { protected && readinessWarning == nil && !standbyShortfall }
    var readinessWarning: String? {
        guard granted, let owner else { return nil }
        if owner.reportIssue { return "\(owner.name) · Application \(owner.report ?? "unverified")" }
        if !owner.active { return "Lease held. Active role unconfirmed." }
        if owner.report == nil { return "No application readiness report." }
        return nil
    }
    var displayWindow: Double {
        guard available else { return .infinity }
        return min(evidenceSeconds, owner?.freshFor ?? .infinity, eligible.map(\.freshFor).min() ?? .infinity)
    }
    var granted: Bool { available && running && owner != nil && remaining > 0 }
    var observedRunning: Bool { granted && owner?.active == true }
    var operation: String {
        if !available { return "Unknown" }
        if !running { return remaining > 0 ? "Stopping" : "Stopped" }
        if !granted { return "Awaiting owner" }
        return observedRunning ? "Running" : "Lease held"
    }
    var protection: String {
        if standbyShortfall && protected { return "Below target" }
        if protected { return "Protected" }
        if !available || !managed { return "Unverified" }
        return "Unprotected"
    }
    var explanation: String {
        if !available { return "Waiting for current authority evidence." }
        if !running { return remaining > 0 ? "Prior permission can continue until expiry." : "Start to allow new grants." }
        if !managed { return "Legacy guarding · automatic recovery cannot be verified." }
        if !granted { return "Waiting for an eligible node to acquire the lease." }
        if !auto { return eligible.isEmpty ? "Automatic failover disabled. No ready standby." : "Automatic failover disabled. Manual switch available." }
        if protected {
            let count = eligible.count
            return count > 1 ? "Automatic recovery ready · \(count) eligible standbys" : "Automatic recovery ready · \(standby?.name ?? "")"
        }
        guard let alternate = standby ?? otherNodes.first else { return "No standby configured." }
        return "\(alternate.name) · \(alternate.reason)"
    }
    var protected: Bool {
        granted && managed && auto && !eligible.isEmpty
    }
    var status: String {
        if !available { return running ? "Evidence unavailable" : "Stop saved · grant unconfirmed" }
        if !running { return remaining > 0 ? "Stopping" : "Stopped" }
        if owner == nil || remaining <= 0 { return "Waiting for an owner" }
        if !managed { return "Legacy guarding" }
        if !auto { return "Manual failover" }
        if standbyShortfall { return "Standby target unmet" }
        return protected ? "Protected" : "No ready standby"
    }
}

extension ConsolePage {
    @TaskLocal static var permission: ConsolePermission?

    static func field(_ label: String, _ name: String, _ value: String = "", type: String = "text") -> String {
        let bounds = ["standbys": (0, WitnessServiceCredential.maxNodeTokens - 1), "seconds": (10, 300), "interval": (30, 3600), "timeout": (1, 30), "threshold": (1, 10)]
        let validation = bounds[name].map { " required min=\($0.0) max=\($0.1)" } ?? ""
        return "<label>\(label.escaped)<input\(validation) type='\(type)' name='\(name)' value='\(value.escaped)' autocomplete=off></label>"
    }
    static func check(_ label: String, _ name: String, _ value: Bool) -> String {
        "<label class=check><input type=checkbox name='\(name)' \(value ? "checked" : "")>\(label.escaped)</label>"
    }
    static func select(_ title: String, _ key: String, _ values: [(String, String)], _ value: String = "") -> String {
        "<label>\(title.escaped)<select name='\(key)'>"
            + values.map { k, v in
                "<option value='\(k.escaped)' \(k == value ? "selected":"")>\(v.escaped)</option>"
            }.joined() + "</select></label>"
    }
    static func form(
        _ action: String, _ label: String, _ target: String = "", _ rev: String = "",
        _ fields: String = "", _ confirm: String = "", css: String = "", extra: String = ""
    ) -> String {
        let allowed = permission?.permits(action, target: target) ?? true
        let open = allowed ? "" : "<fieldset disabled><legend class=sr>Restricted by the Ruru Mac</legend>"
        let close = allowed ? "" : "</fieldset><small class=restriction>Restricted by Mac</small>"
        return """
            <form data-action='\(action)' data-target='\(target.escaped)' data-rev='\(rev.escaped)' data-confirm='\(confirm.escaped)'>
            \(open)\(fields)<button type=submit class='\(css)' \(extra)>\(label)</button>\(close)</form>
            """
    }
    static func hidden(_ name: String, _ value: String) -> String {
        "<input type=hidden name='\(name)' value='\(value.escaped)'>"
    }
    static func panel(_ title: String, _ content: String) -> String {
        "<section><h2>\(title.escaped)</h2>\(content)</section>"
    }
    static func details(_ title: String, _ content: String) -> String {
        "<details><summary>\(title.escaped)</summary>\(content)</details>"
    }
    static func row(_ label: String, _ right: String) -> String {
        "<div class='row line'><b>\(label.escaped)</b>\(right)</div>"
    }
    static func age(_ seconds: Double) -> String {
        let n = Int(max(0, min(seconds, 315_360_000)))
        return n < 60 ? "\(n)s" : n < 3600 ? "\(n/60)m" : n < 86400 ? "\(n/3600)h" : "\(n/86400)d"
    }
    static func event(_ title: String, _ subtitle: String, _ ago: String, _ n: Int = 13, _ tone: Tone = .quiet) -> String {
        "<div class=event><i class='\(tone.rawValue)'>\(icon(n))</i><span><b>\(title.escaped)</b><small>\(subtitle.escaped)</small></span><time>\(ago.escaped)</time></div>"
    }

    static func serviceBadges(_ s: ConsoleService) -> String {
        let life = s.displayWindow.isFinite ? " data-lease='\(s.displayWindow)'" : ""
        let tone: Tone = s.observedRunning && s.readinessWarning == nil ? .good : s.granted || s.available && s.running ? .warn : .quiet
        return "<span class='states observed'\(life)>"
            + badge(s.operation, tone)
            + readinessLink(s)
            + "</span><span class=outdated>Last observation</span>"
    }

    private static func serviceIcon(_ s: ConsoleService) -> String {
        if s.icon.isEmpty { return "<span class='serviceIcon generic'>\(icon(12))</span>" }
        return "<span class=serviceIcon><img src='\(s.icon)' alt=''></span>"
    }

    static func serviceCard(_ s: ConsoleService) -> String {
        let host = s.owner.map { (s.granted ? "Lease holder · " : "Last grant · ") + $0.name } ?? (s.available ? "No current lease holder" : "Lease holder unknown")
        let info = "<span><b>\(s.name.escaped)</b><small>\(host.escaped)</small></span>"
        let issue = s.readinessWarning.map { "<small class=warningText>\($0.escaped)</small>" } ?? ""
        let summary = s.standbyShortfall ? s.standbySummary : s.explanation
        let state = "<span>\(serviceBadges(s))<span class=observed><small>\(summary.escaped)</small>\(issue)</span></span>"
        return "<div class=serviceCard>" + serviceIcon(s) + link("Services", info, s.id, css: "link resource")
            + state + icon(21) + "</div>"
    }

    static func switchForm(_ s: ConsoleService, _ node: ConsoleService.Node) -> String {
        guard let owner = s.owner, s.granted, node.ready, node.id != owner.id else { return "" }
        let label = node.priority == 1 ? "Return to \(node.name)" : "Switch to \(node.name)"
        let current = owner.active ? "Active role reported" : "Active role unconfirmed"
        let review = """
            Service · \(s.name)
            Lease holder · \(owner.name)
            \(current) · Application \(owner.report ?? "unknown")
            Target · \(node.name)
            Ready standby · Eligible at last update

            Ask the current holder to drain and release its lease? Service may be interrupted. Verify the new grant and application readiness after the request.
            """
        return form("switch", icon(16) + label.escaped, s.id, s.rev, hidden("node", node.id), review, css: "operational")
    }

    static func service(_ s: ConsoleService, transfer: String = "", switching: Bool = false) -> String {
        var panels = ""
        func device(_ node: ConsoleService.Node, holder: Bool) -> String {
            let state = s.posture(node, holder: holder)
            let wire = holder && s.granted ? "holder" : node.ready && !holder && s.available && s.running ? "ready" : ""
            let name = node.name.escaped
            let app = node.report ?? "Unknown"
            let contact = node.contact.escaped
            let marker = badge(state.label, state.tone)
            let id = node.id.escaped
            let role = node.role.escaped
            let grant = !s.available ? "Unknown" : holder ? "Term \(s.term) · \(s.remaining)s at update" : "No grant"
            let details = row("Node ID", "<code>\(id)</code>") + row("Selection", node.rank)
                + row("Connection", node.contactFresh ? "Fresh report" : "Unverified")
                + row("Last contact", contact) + row("Reported role", role)
                + row("Application", (app + node.reportAge).escaped)
                + row("Lease", grant.escaped) + (node.power.map { row("Power", $0.escaped) } ?? "")
            let activity = node.activity.isEmpty ? "<p>No recent events for this node.</p>" : node.activity
            panels += """
                <div class=nodePanel data-panel='\(id)' hidden>
                <button class=link data-return>\(icon(22))\(s.name.escaped) topology</button>
                <div class=title><h1>\(name)</h1><span class=outdated>Last observation</span></div>
                <div class=grid>\(section("Node status", "<span class=observed>\(marker)</span>", details))
                <div class=stack>\(section("Recovery",link("Manage","Manage",s.id),
                    "<p class=observed>\(state.reason.escaped)</p><p class=observed>\(s.explanation.escaped)</p><span class=observed>\(readinessLink(s))</span>"))
                \(panel("Recent node activity",activity))</div></div></div>
                """
            return """
                <button class='device \(wire)' data-node='\(id)' aria-label='Inspect \(name)'>
                <span class=row><i>\(icon(holder ? 11 : 12))</i><b>\(name)</b>\(icon(21))</span>
                <span class=observed>\(marker)</span><span class=outdated>Last observation</span>
                <span class=attributes><span>\(node.rank)</span><span>\(contact)</span></span>
                <span class=attributes><span>Role · \(role)</span><span class='\(node.reportIssue ? "warningText" : "")'>App · \(app.escaped)</span></span>
                <small class=observed>\(state.reason.escaped)</small></button>
                """
        }
        var devices = s.owner.map { device($0, holder: true) }
            ?? "<div class=device>\(empty(s.available ? "No lease holder" : "Owner unknown", s.explanation, 11))</div>"
        devices += s.otherNodes.map { device($0, holder: false) }.joined()
        if s.otherNodes.isEmpty {
            devices += "<div class=device>\(empty("No standby", "Pair another installation to prepare for failover.", 12))</div>"
        }
        func fact(_ label: String, _ value: String) -> String {
            "<span><small>\(label)</small><b>\(value.escaped)</b></span>"
        }
        let remaining = !s.available ? "Unknown" : s.owner == nil ? "No grant" : "\(s.remaining)s"
        let lease = fact("Lease term", !s.available || s.term.isEmpty ? "—" : s.term)
            + fact("Remaining at update", remaining) + fact("Configured duration", "\(s.duration)s")
        var actions = ""
        if s.managed {
            if s.running {
                actions += form(
                    "stop", icon(15) + "Stop Service", s.id, s.rev, "",
                    "Stop \(s.name) across all instances until you start it again? Existing permission may last up to five minutes.",
                    css: "danger")
                if !switching, let next = s.standby { actions += switchForm(s, next) }
            } else if s.available && s.remaining == 0 {
                actions += form(
                    "start", "Start Service", s.id, s.rev, "", "Allow eligible instances to run again?", css: "primary")
            }
        }
        func toggle(_ label: String, _ action: String, _ on: Bool) -> String {
            row(
                label,
                form(
                    action, "", s.id, s.rev, hidden("value", on ? "off" : "on"),
                    "\(on ? "Disable":"Enable") \(label.lowercased()) for \(s.name)?", css: "toggle",
                    extra: "role=switch aria-label='\(label)' aria-checked='\(on)'"))
        }
        var policy = ""
        if s.managed {
            policy = row("Preferred node", s.preferred.escaped)
            if s.available {
                policy += toggle("Automatic failover", "failover", s.auto) + toggle("Automatic return", "failback", s.failback)
            } else {
                policy += "<p>Policy changes require fresh authority data.</p>"
            }
            policy += "<small>\(s.failback ? "Return depends on sustained readiness and the hold period." : "Keep the current owner when the preferred node returns.")</small>"
        } else {
            policy = "<p>Pair installations and require lease sessions to enable managed selection.</p>"
        }
        if s.minimumReadyStandbys > 0 {
            policy += row("Standby target", "<span class=observed>" + s.standbySummary.escaped + "</span>")
        }
        let posture = switching ? "Handover requested. Verify the target grant and application reports." : s.explanation
        let title = serviceIcon(s) + "<span>\(s.name.escaped)</span>" + icon(17)
        let controls = form("pair", icon(9) + "Pair a Mac", s.id, s.rev)
            + link("Manage", icon(8) + "Manage", s.id, css: "")
        return """
            <div id=topology class=stack><div class=title><h1>\(link("Choose",title))</h1><div class=actions>\(controls)</div></div>
            \(transfer)
            <section><div class=row><h2>Failover topology</h2>\(serviceBadges(s))</div>
            <div class=authority><i>\(icon(18))</i><div><b>Ruru authority</b>
            <small>\(s.authority.escaped) · Lease coordination</small></div><small class=outdated>Lease evidence stale</small><div class="lease observed">\(lease)</div></div>
            <div class=devices>\(devices)</div>
            <div class='row foot'><div><b class=observed>\(posture.escaped)</b>
            \(s.readinessWarning.map { "<small class='observed warningText'>\($0.escaped)</small>" } ?? "")
            <small class=outdated>Refresh to verify recovery readiness.</small></div>
            <div class=actions>\(actions)</div></div></section>
            <div class=grid>\(section("Failover", link("Manage","Edit priority",s.id),policy))
            \(section("Recent activity",link("Activity","See all",s.id),s.activity.isEmpty ? "<p>No service events yet.</p>" : s.activity))</div>
            <section class=recovery>\(details("Recovery history", "<p>\(RecoveryRecord.note)</p>" + s.recoveryRows))</section>
            </div>\(panels)\(readinessPanel(s))
            """
    }
}

/// Browser-created probes are pinned to a canonical IPv4 literal. Local addresses
/// can only enter through a selected Bonjour record, never a submitted URL.
enum ConsoleMonitorPolicy {
    static func local(_ address: String) -> Bool? {
        guard let v4 = IPv4Address(address), v4.rawValue.map({ String($0) }).joined(separator: ".") == address else {
            return nil
        }
        let a = v4.rawValue[0]
        let b = v4.rawValue[1]
        guard a != 0, a != 127, a < 224, !(a == 169 && b == 254),
            !(a == 100 && (64...127).contains(b)), !(a == 198 && (18...19).contains(b)),
            !(a == 192 && b == 0 && v4.rawValue[2] == 0), address != "168.63.129.16"
        else { return nil }
        return a == 10 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168)
    }

    static func accepts(_ t: MonitorTarget, discovery: Bool = false) -> Bool {
        guard t.isValid, t.requiresNumericHost, t.isWebPermitted else { return false }
        if discovery {
            return t.kind == .tcp && t.purpose == .device && local(t.host) == true
                && [22, 80, 443, 445, 8080, 8443].contains(t.port)
        }
        switch t.kind {
        case .dns: return local(t.host) == false && t.port == 53
        case .http:
            guard let u = URL(string: t.url), let host = u.host, local(host) == false,
                u.query == nil, u.fragment == nil, ["", "/"].contains(u.path)
            else { return false }
            return [80, 443, 8080, 8443].contains(u.port ?? 443)
        case .tcp: return local(t.host) == false && [22, 53, 80, 443, 8080, 8443].contains(t.port)
        }
    }
}
