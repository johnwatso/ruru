import Foundation
import Network
import WitnessKit

struct ConsoleService: Sendable {
    struct Node: Sendable {
        let id: String
        let name: String
        let ready: Bool
        let reason: String
    }
    let id: String
    let name: String
    let rev: String
    let icon: String
    let running: Bool
    let managed: Bool
    let available: Bool
    let owner: Node?
    let standby: Node?
    let preferred: String
    let remaining: Int
    let auto: Bool
    let failback: Bool
    let activity: String
    var protected: Bool {
        running && managed && available && auto && owner != nil && remaining > 0 && standby?.ready == true
            && owner?.id != standby?.id
    }
    var status: String {
        if !available { return running ? "Evidence unavailable" : "Stop saved · grant unconfirmed" }
        if !running { return remaining > 0 ? "Stopping" : "Stopped" }
        if owner == nil || remaining <= 0 { return "Waiting for an owner" }
        if !managed { return "Legacy guarding" }
        if !auto { return "Manual failover" }
        return protected ? "Protected" : "No ready standby"
    }
}

extension ConsolePage {
    @TaskLocal static var permission: ConsolePermission?

    static func field(_ label: String, _ name: String, _ value: String = "", type: String = "text") -> String {
        "<label>\(label.escaped)<input type='\(type)' name='\(name)' value='\(value.escaped)' autocomplete=off></label>"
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
        let open = allowed ? "" : "<fieldset disabled title='Restricted by Remote Access settings'>"
        let close = allowed ? "" : "</fieldset>"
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
    static func event(_ title: String, _ subtitle: String, _ ago: String, _ n: Int = 13) -> String {
        "<div class=event><i>\(icon(n))</i><span><b>\(title.escaped)</b><small>\(subtitle.escaped)</small></span><time>\(ago.escaped)</time></div>"
    }

    static func observation(_ label: String) -> String {
        "<span class=observed>\(label.escaped)</span><span class=outdated>Last observation</span>"
    }

    static func service(_ s: ConsoleService) -> String {
        func device(_ node: ConsoleService.Node?, owner: Bool) -> String {
            let ready = !owner && node?.ready == true && s.available
            let role =
                owner
                ? (!s.available ? "Last owner" : s.running ? "Active" : "Prior grant")
                : (ready ? "Ready standby" : "Standby")
            let info =
                owner && s.remaining > 0
                ? "Lease remaining　\(s.remaining / 60)m \(s.remaining % 60)s"
                : node?.reason ?? (owner ? "No current grant" : "Pair another Mac to enable failover")
            return """
                <div class='device \(ready ? "ready":"")'><i>\(icon(owner ? 11 : 12))</i>
                <div><strong>\(observation(role))</strong><b>\(node?.name.escaped ?? (owner ? "No owner":"Not paired"))</b>
                <small>\(info.escaped)</small></div></div>
                """
        }
        let badge = s.protected ? "<span class=badge>\(icon(18))Protected</span>" : "<b>\(observation(s.status))</b>"
        var actions = ""
        if s.managed {
            if s.running {
                actions += form(
                    "stop", icon(15) + "Stop Service", s.id, s.rev, "",
                    "Stop \(s.name) across all instances until you start it again? Existing permission may last up to five minutes.",
                    css: "danger")
                if s.available, let next = s.standby, next.ready, let owner = s.owner {
                    let short = next.name.components(separatedBy: " · ").first ?? next.name
                    let label = !short.isEmpty && !owner.name.hasPrefix(short) ? short : next.name
                    actions += form(
                        "switch", icon(16) + "Switch to " + label.escaped, s.id, s.rev, hidden("node", next.id),
                        "Ask \(owner.name) to drain and hand over to \(next.name)? Check the observed owner afterwards.",
                        css: "primary")
                }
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
        let policy =
            s.managed
            ? row("Preferred Mac", "<small>\(s.preferred.escaped)</small>")
                + toggle("Automatic failover", "failover", s.auto) + toggle("Automatic return", "failback", s.failback)
                + "<small>\(s.failback ? "Return when the preferred Mac is eligible." : "Keep the current Mac when the preferred Mac returns.")</small>"
            : "<p>Pair all installations and enable lease sessions to use managed failover.</p>"
        return """
            <div class=title>\(link("Choose","<img alt='' src='\(s.icon)'><h1>\(s.name.escaped)</h1>"+icon(17)))
            <div class=actions>\(form("pair",icon(9)+"<span>Pair a Mac</span>",s.id,s.rev,extra:"aria-label='Pair a Mac'"))
            \(link("Manage",icon(10)+"<span class=sr>Manage service</span>",s.id,css:""))</div></div>
            <section><div class=row><h2>Service status</h2>\(badge)</div>
            <div class=devices>\(device(s.owner,owner:true))\(icon(13))\(device(s.standby,owner:false))</div>
            <div class='row foot'><small>\(observation(s.protected ? "Standby readiness verified" : s.status))</small>
            <div class=actions>\(actions)</div></div></section>
            <div class=grid><section><div class=row><h2>Failover</h2>\(link("Manage","Edit priority",s.id))</div>
            \(policy)</section><section><div class=row><h2>Recent activity</h2>\(link("Activity","See all",s.id))</div>
            \(s.activity.isEmpty ? "<p>No service events yet.</p>" : s.activity)</section></div>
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
