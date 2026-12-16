import CryptoKit
import Foundation
import WitnessKit

extension WitnessAppModel {
    static func portable(_ target: MonitorTarget) -> Bool {
        guard !target.url.isEmpty else { return true }
        guard let u = URL(string: target.url) else { return false }
        return u.query == nil && u.fragment == nil && ["", "/"].contains(u.path)
    }

    static func safeMonitor(_ t: MonitorTarget) -> Bool {
        guard t.isValid, t.uniFiSite == nil else { return false }
        if t.purpose == .heartbeat { return t.presence == nil }
        return ConsoleMonitorPolicy.accepts(t)
    }

    private func discoveryID(_ item: NetService) -> String {
        Data(SHA256.hash(data: Data([item.name, item.type, item.domain].joined(separator: "\0").utf8))).web64
    }

    private func selectedDevice() -> MonitorTarget? {
        let browse = console.discovery
        guard let item = browse.selected, browse.suggestions.contains(item), item.port != console.port,
            item.port != console.trial?.port, item.port != configuration.port,
            let until = console.discoveryExpires, .now < until
        else { return nil }
        for address in item.addresses ?? [] {
            let text = address.withUnsafeBytes { raw -> String? in
                guard raw.count >= MemoryLayout<sockaddr_in>.size, let base = raw.baseAddress else { return nil }
                var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                guard
                    getnameinfo(
                        base.assumingMemoryBound(to: sockaddr.self), socklen_t(raw.count), &buffer,
                        socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0
                else { return nil }
                return String(decoding: buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
            }
            guard let text else { continue }
            let target = MonitorTarget(
                name: item.name, kind: .tcp, host: text, port: item.port,
                requiresNumericHost: true, location: "Local", purpose: .device)
            if ConsoleMonitorPolicy.accepts(target, discovery: true) { return target }
        }
        return nil
    }

    func monitorForm(_ target: MonitorTarget?) -> String {
        let rev = consoleRevision
        let t = target ?? MonitorTarget(name: "", kind: .http, port: 443, purpose: .website)
        let id = target?.id ?? ""
        var fields = UI.field("Name", "name", t.name) + UI.field("Location", "location", t.location)
        fields += UI.select(
            "Purpose", "purpose", MonitorTarget.Purpose.allCases.map { ($0.rawValue, $0.rawValue) }, t.purpose.rawValue)
        fields += UI.select(
            "Protocol", "kind", MonitorTarget.Kind.allCases.map { ($0.rawValue, $0.rawValue) }, t.kind.rawValue)
        fields +=
            "<p>Use public IPv4 addresses. For local devices, use Bonjour. HTTP checks use the site root. DNS uses port 53. Heartbeats need no address.</p>"
        fields += UI.field("HTTP or HTTPS URL", "url", t.url) + UI.field("TCP or DNS address", "host", t.host)
        fields +=
            UI.field("Port", "port", String(t.port), type: "number") + UI.field("DNS query", "dns", t.dnsQueryName)
        fields += UI.field("Interval · 30–3600 seconds", "interval", String(t.intervalSeconds), type: "number")
        fields += UI.field("Timeout · 1–30 seconds", "timeout", String(t.timeoutSeconds), type: "number")
        fields += UI.field("Failures before alert · 1–10", "threshold", String(t.failureThreshold), type: "number")
        fields += "<button type=submit data-override=testMonitor>Test without saving</button>"
        return UI.form("monitor", "Save check", id, rev, fields, css: "primary")
    }

    func monitorPage(_ page: String) -> String {
        let rev = consoleRevision
        var result = ""
        let list = configuration.monitorTargets.filter { page != "Internet" || $0.purpose == .internet }
        let groups = Dictionary(grouping: list) { $0.location.isEmpty ? "Unassigned" : $0.location }
        for group in groups.keys.sorted() {
            var html = ""
            for t in groups[group] ?? [] {
                let state = monitorStates[t.id]
                let source =
                    t.uniFiSite != nil ? "UniFi Site Manager" : t.presence != nil
                    ? "UniFi presence" : t.purpose == .heartbeat ? "Incoming heartbeat" : "From Ruru Mac"
                var status = t.enabled ? state?.status.rawValue.capitalized ?? "Unknown" : "Paused"
                if t.enabled, state?.last?.inconclusive == true { status = "Unknown" }
                if t.enabled, state?.last?.uplink == .likelyCellular { status = "Likely cellular" }
                html +=
                    UI.row(t.name, "<strong>\(status)</strong>")
                    + "<p>\(source) · \(t.purpose.rawValue) · every \(t.intervalSeconds)s</p>"
                if let last = state?.last {
                    if t.uniFiSite != nil { html += "<p>\(last.detail.escaped)</p>" }
                    html +=
                        "<small>\(last.time.formatted()) · \(last.latencyMilliseconds.map { "\($0) ms" } ?? "No latency")</small>"
                }
                var actions = UI.form("history", "Availability", t.id, rev)
                if t.enabled { actions += UI.form("check", "Check now", t.id, rev) }
                actions += UI.form("pauseCheck", t.enabled ? "Pause" : "Resume", t.id, rev)
                if t.purpose == .heartbeat {
                    actions += UI.form("heartbeat", "Issue heartbeat key", t.id, rev, "", "Replace the current key?")
                }
                actions += UI.form("removeCheck", "Remove", t.id, rev, "", "Delete this check?", css: "danger")
                html += "<div class=actions>\(actions)</div>"
                if let state {
                    let history = state.history.suffix(15).reversed().map { sample in
                        let label = sample.inconclusive ? "Unknown" : sample.ok ? "Up" : "Down"
                        let reading = t.uniFiSite != nil ? sample.detail.escaped : sample.latencyMilliseconds.map { "\($0) ms" } ?? "—"
                        return UI.row(sample.time.formatted(), "\(label) · \(reading)")
                    }.joined()
                    html += UI.details("Recent results", history)
                }
                if Self.safeMonitor(t) { html += UI.details("Edit check", monitorForm(t)) }
            }
            result += UI.panel(group, html)
        }
        if list.isEmpty { result += UI.panel("No checks yet", "<p>Add a check or choose a device to monitor.</p>") }
        result += UI.panel("Monitoring", UI.details("Add check", monitorForm(nil)))
        var suggestions = UI.form("discover", "Discover local services", "", rev)
        suggestions += "<p>Only selected local services are checked. Review the resolved address first.</p>"
        if let expires = console.discoveryExpires, .now < expires {
            for item in console.discovery.suggestions {
                suggestions += UI.row(
                    item.name + " · " + item.type, UI.form("resolve", "Review", discoveryID(item), rev))
                if item === console.discovery.selected {
                    if let device = selectedDevice() {
                        suggestions += UI.form(
                            "addLocal", "Monitor \(device.address.escaped)", discoveryID(item), rev,
                            UI.hidden("address", device.address), "Save this local TCP check?")
                    } else {
                        suggestions += "<small>Waiting for a permitted local IPv4 address and port.</small>"
                    }
                }
            }
            if console.discovery.issue != nil {
                suggestions += "<p>Local discovery failed. Check macOS Local Network permissions.</p>"
            }
        }
        var unifi = UI.form(
            "sites", "Find sites", "", rev,
            UI.field("Console ID", "console", console.unifiConsole)
                + UI.field("UniFi API key · replaces saved access after verification", "key", type: "password"))
        for site in console.sites.prefix(32) {
            unifi += UI.form("devices", "Browse " + (site.name ?? "Site").escaped, site.id.uuidString, rev)
        }
        for device in console.devices.prefix(100) {
            unifi += UI.row(
                device.name ?? "Client",
                UI.form(
                    "addDevice", "Monitor", device.id.uuidString, rev,
                    UI.hidden("site", console.siteID?.uuidString ?? "")))
        }
        return result + UI.panel("Bonjour", suggestions) + UI.panel("UniFi · network presence", unifi)
    }

    func executeMonitor(_ c: ConsoleCommand) async throws -> ConsoleResult {
        let current = configuration.monitorTargets.first { $0.id == c.target }
        switch c.action {
        case "monitor", "testMonitor":
            guard c.target.isEmpty || current.map(Self.safeMonitor) == true,
                let purpose = MonitorTarget.Purpose(rawValue: c["purpose"]),
                let kind = MonitorTarget.Kind(rawValue: c["kind"]),
                let interval = Int(c["interval"]), let timeout = Int(c["timeout"]), let threshold = Int(c["threshold"])
            else { throw ConsoleError() }
            let inbound = purpose == .heartbeat
            let t = MonitorTarget(
                id: current?.id ?? UUID().uuidString.lowercased(), name: c["name"], kind: kind,
                host: inbound || kind == .http ? "" : c["host"],
                port: inbound || kind == .http ? 0 : Int(c["port"]) ?? 0,
                url: inbound || kind != .http ? "" : c["url"], dnsQueryName: kind == .dns ? c["dns"] : "example.com",
                intervalSeconds: interval, timeoutSeconds: timeout, failureThreshold: threshold,
                enabled: current?.enabled ?? true,
                requiresNumericHost: !inbound, location: c["location"], purpose: purpose)
            let port = kind == .http ? (URL(string: t.url)?.port ?? (t.url.hasPrefix("https:") ? 443 : 80)) : t.port
            guard Self.safeMonitor(t),
                inbound || (port != console.port && port != console.trial?.port && port != configuration.port)
            else {
                throw ConsoleError(
                    "Check the name, timing, address and port. Remote checks require a permitted external numeric address."
                )
            }
            if c.action == "testMonitor" {
                guard !inbound else { throw ConsoleError("Save and issue a heartbeat key first.") }
                let result = await MonitorProbe.run(t)
                return .init(message: result.ok ? "Check passed." : "No successful response.")
            }
            try await saveMonitorTarget(t)
        case "resolve":
            guard let expires = console.discoveryExpires, .now < expires,
                let item = console.discovery.suggestions.first(where: { discoveryID($0) == c.target })
            else { throw ConsoleError.conflict }
            console.discovery.select(item)
            return .init(message: "Resolving the selected service.")
        case "addLocal":
            guard let item = console.discovery.selected, discoveryID(item) == c.target,
                let target = selectedDevice(), target.address == c["address"]
            else { throw ConsoleError.conflict }
            try await saveMonitorTarget(target)
        case "discover":
            console.discoveryExpires = .now.advanced(by: .seconds(120))
            console.discovery.browse()
            return .init(message: "Looking for services on the Ruru Mac’s network.")
        case "sites":
            let sites = try await uniFi.list(console: c["console"], key: c["key"])
            try WitnessKeychain.save(c["key"], account: "unifi-" + c["console"])
            console.unifiConsole = c["console"]
            console.sites = sites
            console.siteID = nil
            console.devices = []
        case "devices":
            guard let site = console.sites.first(where: { $0.id.uuidString == c.target }),
                let key = try WitnessKeychain.read("unifi-" + console.unifiConsole)
            else { throw ConsoleError.conflict }
            console.devices = try await uniFi.list(console: console.unifiConsole, site: site.id, key: key)
            console.siteID = site.id
        case "addDevice":
            guard let site = console.sites.first(where: { $0.id.uuidString == c["site"] && $0.id == console.siteID }),
                let device = console.devices.first(where: { $0.id.uuidString == c.target }),
                let key = try WitnessKeychain.read("unifi-" + console.unifiConsole)
            else { throw ConsoleError.conflict }
            try await addUniFiMonitor(console: console.unifiConsole, key: key, site: site, device: device)
        default:
            guard var target = current else { throw ConsoleError.conflict }
            switch c.action {
            case "check": await checkMonitorNow(target.id)
            case "removeCheck": try await removeMonitorTarget(id: target.id)
            case "pauseCheck":
                target.enabled.toggle()
                try await saveMonitorTarget(target)
            case "heartbeat":
                return .init(
                    message: "Copy the new heartbeat key now", secret: try await replaceHeartbeatToken(target.id))
            case "history":
                let summaries = await monitorUptime(target.id)
                let lines = summaries.map {
                    "\($0.label) · \($0.summary.ok)/\($0.summary.checks) successful · \($0.summary.inconclusive) unknown"
                }
                return .init(message: lines.isEmpty ? "No history yet." : lines.joined(separator: "\n"))
            default: throw ConsoleError()
            }
        }
        return .init()
    }
}
