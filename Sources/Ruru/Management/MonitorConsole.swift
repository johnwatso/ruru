import CryptoKit
import Foundation
import RuruAlerting
import WitnessKit

/// A strip partitions actual observations, with no synthesized samples for gaps.
enum MonitorMark: String {
    case passed = "Passed", failed = "Failed", unknown = "Unknown", cellular = "Cellular"
    case degraded = "Degraded", maintenance = "Maintenance"

    init(_ sample: MonitorResult, maintenance: Bool) {
        if maintenance { self = .maintenance }
        else if sample.inconclusive { self = .unknown }
        else if sample.isFailure { self = .failed }
        else if sample.uplink == .likelyCellular { self = .cellular }
        else if sample.reportedState == .unknown { self = .unknown }
        else if let state = sample.reportedState, state != .ready { self = .degraded }
        else { self = .passed }
    }
}

/// Presentation only. Never feed inferred freshness back to monitoring or alerts.
enum CheckDisplay: String, CaseIterable {
    case down = "Down", degraded = "Degraded", stale = "Stale", unknown = "Unknown"
    case pending = "Pending", healthy = "Healthy", paused = "Paused"

    init(_ target: MonitorTarget, _ state: MonitorState?, slow: Bool = false, now: Date = Date()) {
        guard target.enabled else { self = .paused; return }
        guard let state, let last = state.last else { self = .pending; return }
        let age = now.timeIntervalSince(state.lastPollAt ?? last.time)
        if age < -5 || age > Double(2 * target.intervalSeconds + target.timeoutSeconds) { self = .stale }
        else if last.inconclusive { self = .unknown }
        else if state.status == .down { self = .down }
        else if !last.ok || last.uplink == .likelyCellular || slow { self = .degraded }
        else if target.enhancedStatus {
            if !state.statusDocumentIsCurrent || state.statusDocument?.state == .unknown { self = .unknown }
            else { self = state.statusDocument?.state == .ready ? .healthy : .degraded }
        } else { self = state.status == .up ? .healthy : .unknown }
    }

    var tone: UI.Tone {
        switch self {
        case .down: .bad
        case .healthy: .good
        case .degraded: .warn
        default: .quiet
        }
    }
}

extension WitnessAppModel {
    func checkDisplay(_ t: MonitorTarget) -> CheckDisplay {
        CheckDisplay(t, monitorStates[t.id], slow: latencyIncident(t))
    }

    private func latencyIncident(_ t: MonitorTarget) -> Bool {
        alertSnapshot.openIncidents.contains {
            $0.trigger == .monitorSlow && $0.subject.id == t.id && $0.verification == .verified
        }
    }

    func checkReason(_ t: MonitorTarget) -> String {
        let state = monitorStates[t.id]
        switch checkDisplay(t) {
        case .paused: return "Paused. Past results only."
        case .pending: return "Waiting for the first observation."
        case .stale: return "No current result within the expected check window."
        case .unknown:
            if state?.last?.inconclusive == true { return "Inconclusive check. No change confirmed." }
            return "Current application status unavailable."
        case .down: return "Failure threshold reached · \(state?.consecutiveFailures ?? 0) consecutive failures."
        case .degraded:
            if state?.last?.ok == false {
                return "Failed check · \(state?.consecutiveFailures ?? 0) of \(t.failureThreshold) before Down."
            }
            var reasons = [String]()
            if state?.last?.uplink == .likelyCellular { reasons.append("Likely cellular uplink") }
            if latencyIncident(t) { reasons.append("Open latency warning") }
            if t.enhancedStatus, state?.statusDocumentIsCurrent == true,
                let report = state?.statusDocument, report.state != .ready {
                reasons.append("Application reported " + report.state.rawValue)
            }
            return reasons.joined(separator: " · ")
        case .healthy: return ""
        }
    }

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

    /// Preserve gaps. Never interpolate missing readings or use a synthetic zero.
    private func latencyTrend(_ samples: [MonitorResult]) -> String {
        let readings = samples.map { $0.inconclusive ? nil : $0.latencyMilliseconds }
        let measured = readings.compactMap { $0 }
        guard measured.count >= 3, let high = measured.max(), let low = measured.min() else { return "" }
        var path = ""
        var contiguous = false
        for (index, reading) in readings.enumerated() {
            guard let reading else { contiguous = false; continue }
            let x = index * 96 / (samples.count - 1) + 2
            let y = 22 - Int(20 * Double(reading) / Double(max(high, 1)))
            path += "\(contiguous ? "L" : "M")\(x) \(y)"
            contiguous = true
        }
        guard path.contains("L") else { return "" }
        return """
            <div class=spark><svg aria-hidden=true viewBox="0 0 100 24"><path d="\(path)"/></svg>
            <small>Latency · \(low)–\(high) ms</small></div>
            """
    }

    func observation(_ sample: MonitorResult, target: MonitorTarget) -> String {
        let result = sample.inconclusive ? "Unknown" : !sample.ok ? "Failed" : "Passed"
        let kind = target.uniFiSite != nil ? "UniFi" : target.purpose == .heartbeat ? "Heartbeat" : target.kind.rawValue.uppercased()
        var parts = [sample.time.formatted(date: .abbreviated, time: .standard), kind, result]
        if inMaintenance(target.id, at: sample.time) { parts.append("Maintenance") }
        if let state = sample.reportedState { parts.append("Application " + state.rawValue) }
        if sample.ok {
            switch sample.uplink {
            case .primary: parts.append("Primary ISP reported")
            case .likelyCellular: parts.append("Likely cellular")
            case .unidentified: parts.append("Route uncertain")
            case nil: break
            }
        }
        if let reading = sample.siteReading {
            parts.append(reading.summary)
        }
        if let latency = sample.latencyMilliseconds { parts.append("\(latency) ms") }
        // Only expose fixed probe diagnostics, never remote payloads, URLs or credentials.
        let safe = ["Connection refused", "Timed out", "Host unreachable", "Connection failed",
                    "Name could not be resolved", "Network unavailable", "TLS certificate problem",
                    "Request failed", "This Mac has no network connection", "Check ran late (Mac was asleep or busy)",
                    "Certificate expired", "Certificate expiry unavailable", "Waiting for the reporting source"]
        if safe.contains(sample.detail) || sample.detail.wholeMatch(of: /HTTP [0-9]{3}/) != nil {
            parts.append(sample.detail)
        }
        return parts.joined(separator: " · ")
    }

    func historyStrip(_ samples: [MonitorResult], target: MonitorTarget) -> String {
        guard !samples.isEmpty else { return "<small>Waiting for observations</small>" }
        var counts: [MonitorMark: Int] = [:]
        var previous: Date?
        var gap = false
        var newest = ""
        let expected = target.uniFiSite == nil ? target.intervalSeconds : max(300, target.intervalSeconds)
        let bars = samples.map { sample in
            let mark = MonitorMark(sample, maintenance: inMaintenance(target.id, at: sample.time))
            counts[mark, default: 0] += 1
            newest = observation(sample, target: target)
            if let previous, sample.time.timeIntervalSince(previous) > Double(2 * expected + target.timeoutSeconds) {
                gap = true
                newest += " · Gap since " + previous.formatted(date: .abbreviated, time: .standard)
            }
            previous = sample.time
            return "<span class='\(mark.rawValue)' data-reading='\(newest.escaped)'></span>"
        }.joined()
        var caption = "\(counts[.passed, default: 0]) passed · \(counts[.failed, default: 0]) failed · \(counts[.unknown, default: 0]) unknown"
        if let count = counts[.degraded] { caption += " · \(count) degraded" }
        if let count = counts[.cellular] { caption += " · \(count) likely cellular" }
        if let count = counts[.maintenance] { caption += " · \(count) maintenance" }
        if gap { caption += " · Gaps in observations" }
        return """
            <span class=history role=slider tabindex=0 data-strip='\(target.id.escaped)'
            aria-label='\(target.name.escaped) observations, oldest first' aria-valuemin=1
            aria-valuemax=\(samples.count) aria-valuenow=\(samples.count) aria-valuetext='\(newest.escaped)'>\(bars)</span>
            <small>\(caption)</small><small class=reading hidden></small>
            """
    }

    func windowRevision(_ id: String, base: String) -> String {
        let schedule = alertSnapshot.maintenance[id].map { "\($0.start.timeIntervalSince1970)-\($0.end.timeIntervalSince1970)-\($0.reason)" } ?? "none"
        return base + "." + schedule
    }

    func windowNotice(_ id: String) -> String {
        guard let window = alertSnapshot.maintenance[id] else { return "" }
        return "<small class='warningText observed'>\(window.summary(at: Date()).escaped)</small>"
    }

    /// WANs report activity over a period. Neither a port number nor a single
    /// ISP sighting establishes how traffic was routed or which link failed.
    func wanEvidence(_ target: MonitorTarget) -> String {
        guard target.uniFiSite != nil else { return "" }
        let state = monitorStates[target.id]
        var notes = [String]()
        switch checkDisplay(target) {
        case .pending, .unknown, .paused, .stale:
            notes.append("Current WAN status unavailable")
        case .healthy, .degraded, .down:
            if let sample = state?.last {
                switch sample.isFailure ? nil : sample.uplink {
                case .primary:
                    let prior = state?.history.dropLast().last { $0.uplink == .likelyCellular || $0.uplink == .primary }
                    notes.append(prior?.uplink == .likelyCellular ? "Primary ISP reported again" : "Primary ISP reported")
                case .likelyCellular: notes.append("Likely cellular backup · primary route unconfirmed")
                case .unidentified: notes.append("WAN activity reported · route uncertain")
                case nil:
                    if sample.isFailure, let reading = sample.siteReading {
                        notes.append(reading.period == nil ? "Gateway reported offline" : "No WAN uptime reported")
                    } else { notes.append("Current route unknown") }
                }
                if let reading = sample.siteReading { notes.append(reading.summary) }
            }
        }
        let incidents = alertSnapshot.openIncidents.filter { $0.subject.source == .monitoring && $0.subject.id == target.id }
        var html = notes.isEmpty ? "" : "<small class=observed>\(notes.joined(separator: " · ").escaped)</small>"
        for incident in incidents.prefix(3) {
            let label = incident.trigger == .monitorCellular ? "Cellular warning" :
                incident.trigger == .monitorSlow ? "Latency warning" : "Site incident"
            let suffix = incident.verification == .verified ? "" : " · unverified"
            html += UI.destination("Incidents", incident.id, label + suffix)
        }
        return html
    }

    private func maintenanceForm(_ target: MonitorTarget, _ rev: String) -> String {
        guard alertRulesActive else { return "<small>Maintenance requires the alert rules engine.</small>" }
        let id = target.id
        let revision = windowRevision(id, base: rev)
        if alertSnapshot.maintenance[id] != nil {
            return UI.form("cancelWindow", "Cancel maintenance", id, revision, "",
                           "Resume normal notification policy for \(target.name)? Open incidents remain visible.")
        }
        let fields = "<p>Mute new notifications for this monitor only. Checks, incidents and failover continue.</p>"
            + UI.field("Start in UTC · leave blank for now", "start", type: "datetime-local")
            + UI.select("Duration", "minutes", [("15","15 minutes"), ("30","30 minutes"), ("60","1 hour"), ("240","4 hours"), ("1440","1 day"), ("10080","7 days")], "60")
            + UI.select("Reason", "reason", MonitorWindow.reasons.map { ($0,$0) })
        return UI.details("Plan maintenance", UI.form("planWindow", "Schedule maintenance", id, revision, fields,
            "Mute notifications for \(target.name) during this window? Already queued messages may still arrive."))
    }

    private func checkCard(_ t: MonitorTarget, _ status: CheckDisplay, _ rev: String) -> String {
        let state = monitorStates[t.id]
        let last = state?.last
        let source: String
        let address: String
        if t.uniFiSite != nil || t.presence != nil || t.purpose == .heartbeat {
            source = t.address
            address = t.purpose.rawValue
        } else {
            source = "Ruru Mac · \(t.kind.rawValue.uppercased())"
            // Suppress credentials, queries and private URL paths, including host-created checks.
            address = t.kind == .http ? (URLComponents(string: t.url)?.host ?? "Website") : t.address
        }
        let samples = Array((state?.history ?? []).suffix(30))
        let history = samples.reversed().map { sample in
            "<p class=line>" + observation(sample, target: t).escaped + "</p>"
        }.joined()
        let success = state?.history.last(where: { $0.ok && !$0.inconclusive })?.time.formatted() ?? "None recorded"
        let location = t.location.isEmpty ? "Unassigned" : t.location
        let latency = last?.latencyMilliseconds.map { "\($0) ms" } ?? "No latency"
        var actions = UI.form("history", "Availability", t.id, rev)
        if t.enabled { actions += UI.form("check", "Check now", t.id, rev) }
        actions += UI.form("pauseCheck", t.enabled ? "Pause" : "Resume", t.id, rev, "",
                           t.enabled ? "Pause \(t.name)? Checks and related alerts will stop." : "")
        var settings = Self.safeMonitor(t) ? UI.details("Edit check", monitorForm(t)) : ""
        if t.purpose == .heartbeat {
            settings += UI.form("heartbeat", "Issue heartbeat key", t.id, rev, "", "Replace the current key?")
        }
        settings += UI.form("removeCheck", "Remove check", t.id, rev, "", "Delete \(t.name)?", css: "danger")
        let note = checkReason(t)
        let services = configuration.guardedServices.filter { configuration.serviceMonitorLinks[$0.id]?[t.id] != nil }
        let linked = services.isEmpty ? "" : UI.details("Linked services · \(services.count)",
            services.map { UI.link("Services", $0.name.escaped, $0.id) }.joined(separator: " · "))
        var chart = historyStrip(samples, target: t)
        if let start = samples.first, let end = samples.last {
            chart += "<small>\(start.time.formatted()) – \(end.time.formatted()) · Sample order</small>"
        }
        let rank = CheckDisplay.allCases.firstIndex(of: status) ?? 0
        return """
            <article data-id='\(t.id.escaped)' data-anchor='\(UI.routeID("Monitors", t.id))' data-category='\(status.rawValue)' data-name='\(t.name.escaped)' data-status='\(rank)'
            data-recent='\(last?.time.timeIntervalSince1970 ?? 0)' data-latency='\(last?.latencyMilliseconds ?? -1)'>
            <div class=row><h3>\(monitorLabel(t).escaped)</h3>\(UI.badge(status.rawValue,status.tone))</div>
            <p>\(address.escaped) · \(location.escaped)</p><small>\(source.escaped) · every \(t.intervalSeconds)s</small>
            \(windowNotice(t.id))\(wanEvidence(t))\(chart)\(latencyTrend(samples))<p>\(note.escaped)</p>
            <small>Last check · \(state?.lastPollAt?.formatted() ?? "Pending") · \(latency)</small>
            <small>Last success · \(success)</small>
            \(history.isEmpty ? "" : "<details data-results><summary>Recent results</summary>\(history)</details>")
            <div class=actions>\(actions)</div>\(linked)\(maintenanceForm(t, rev))\(UI.details("Manage check",settings))</article>
            """
    }

    func monitorPage(_ page: String) -> String {
        let rev = consoleRevision
        let list = configuration.monitorTargets.filter { page != "Internet" || $0.purpose == .internet || $0.uniFiSite != nil }
        let groups = Dictionary(grouping: list) { $0.location.isEmpty ? "Unassigned" : $0.location }
        let tabs = [("Monitors", "All checks"), ("Locations", "Locations"), ("Internet", "Internet")].map { route, label in
            let selected = page == route ? " class=selected aria-current=page" : ""
            return "<button data-page='\(route)'\(selected)>\(label)</button>"
        }.joined()
        var result = "<nav class=actions aria-label='Monitor views'>\(tabs)</nav>"
        if list.isEmpty {
            let title = page == "Internet" ? "No internet checks configured" : "No checks configured"
            result += UI.panel(title, "<p>Choose Add check, select a purpose and assign a location. You can also discover devices on the Ruru Mac’s network.</p>")
        } else {
            if page == "Internet" { result += "<p>Internet checks and UniFi site observations. The management connection is independent.</p>" }
            if page == "Locations" { result += "<p>Locations group checks by their configured label. Expand a location to inspect individual results.</p>" }
            result += UI.filters("Search checks or locations", CheckDisplay.allCases.map(\.rawValue), sort: true)
            func cards(_ targets: [MonitorTarget]) -> String {
                "<div class=checks>" + targets.map { checkCard($0, checkDisplay($0), rev) }.joined() + "</div>"
            }
            if page == "Locations" {
                for name in groups.keys.sorted() {
                    let targets = groups[name] ?? []
                    let states = targets.map { checkDisplay($0) }
                    let worst = CheckDisplay.allCases.first { states.contains($0) } ?? .unknown
                    let internet = targets.filter { $0.purpose == .internet || $0.uniFiSite != nil }
                    let wan = internet.map { checkDisplay($0).rawValue }.joined(separator: ", ")
                    let time = targets.compactMap { monitorStates[$0.id]?.last?.time }.max()?.formatted() ?? "Pending"
                    let info = "\(states.filter { $0 == .healthy }.count)/\(states.count) healthy · Internet \(wan.isEmpty ? "not configured" : wan)"
                    result += "<section class=location><div class=row><h2>\(name.escaped)</h2>\(UI.badge(worst.rawValue,worst.tone))</div>"
                        + "<p>\(info)</p><small>Last check · \(time)</small>" + UI.details("View checks", cards(targets)) + "</section>"
                }
            } else { result += cards(list) }
        }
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
        return result + UI.panel("Device discovery", UI.details("Bonjour", suggestions) + UI.details("UniFi · network presence", unifi))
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
                enabled: current?.enabled ?? true, needsAttention: current?.needsAttention ?? false,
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
                let periods = summaries.map {
                    ConsolePeriod(label: $0.label, checks: $0.summary.checks, ok: $0.summary.ok,
                                  unknown: $0.summary.inconclusive, latency: $0.summary.averageLatencyMilliseconds)
                }
                return .init(periods: periods, message: lines.isEmpty ? "No history yet." : lines.joined(separator: "\n"))
            default: throw ConsoleError()
            }
        }
        return .init()
    }
}
