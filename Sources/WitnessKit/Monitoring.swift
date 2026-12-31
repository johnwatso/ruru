import Darwin
import Foundation
import Network
import Security

/// A reachability target Ruru checks on a schedule. Monitoring is observation
/// only: results feed the UI and alerts and never touch leases or ownership.
public struct MonitorTarget: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case tcp = "TCP", http = "HTTP", dns = "DNS" }

    public static let maxTargets = 32
    public static let intervalRange = 30...3600
    public static let timeoutRange = 1...30
    public static let thresholdRange = 1...10
    public static let defaultInterval = 60
    public static let defaultTimeout = 10
    public static let defaultThreshold = 3

    public var id: String
    public var name: String
    public var kind: Kind
    /// TCP: host name or IP address. Unused for HTTP.
    public var host: String
    /// TCP: port. Unused for HTTP.
    public var port: Int
    /// HTTP: absolute http(s) URL. Unused for TCP.
    public var url: String
    /// DNS: the A-record name queried directly from the configured resolver.
    /// Unused for TCP and HTTP.
    public var dnsQueryName: String
    public var intervalSeconds: Int
    public var timeoutSeconds: Int
    /// Consecutive failures before the target is reported down.
    public var failureThreshold: Int
    public var enabled: Bool
    /// Whether this target being down counts as something needing attention on
    /// Overview. Off by default; the check and its alerts are unaffected.
    public var needsAttention: Bool
    /// Targets made through the remotely exposed web console must keep using a
    /// numeric, non-local address. This is persisted so a later DNS change
    /// cannot turn a safe browser-created target into a probe of this Mac.
    public var requiresNumericHost: Bool
    /// HTTP only: read the app's `/.well-known/ruru` status document on the
    /// same origin instead of `url`. Opt-in; see ENHANCED_MONITORING.md.
    public var enhancedStatus: Bool
    public var location: String
    public enum Purpose: String, Codable, CaseIterable, Sendable {
        case website = "Website", internet = "Internet", device = "Device", application = "Application", certificate = "Certificate", heartbeat = "Heartbeat", advanced = "Advanced"
    }
    public var purpose: Purpose
    public var presence: UniFiPresence?
    public var uniFiSite: UniFiSiteSelection?

    public init(id: String = UUID().uuidString.lowercased(), name: String, kind: Kind, host: String = "", port: Int = 0,
                url: String = "", dnsQueryName: String = "example.com", intervalSeconds: Int = MonitorTarget.defaultInterval,
                timeoutSeconds: Int = MonitorTarget.defaultTimeout,
                failureThreshold: Int = MonitorTarget.defaultThreshold, enabled: Bool = true,
                needsAttention: Bool = false, requiresNumericHost: Bool = false, enhancedStatus: Bool = false,
                location: String = "", purpose: Purpose = .advanced) {
        self.location = location
        self.purpose = purpose
        self.needsAttention = needsAttention
        self.enhancedStatus = enhancedStatus
        self.requiresNumericHost = requiresNumericHost
        self.id = id; self.name = name; self.kind = kind; self.host = host; self.port = port; self.url = url
        self.dnsQueryName = dnsQueryName
        self.intervalSeconds = intervalSeconds; self.timeoutSeconds = timeoutSeconds
        self.failureThreshold = failureThreshold; self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, host, port, url, dnsQueryName, intervalSeconds, timeoutSeconds, failureThreshold, enabled, needsAttention, requiresNumericHost, enhancedStatus, location, purpose, presence, uniFiSite
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        location = try values.decodeIfPresent(String.self, forKey: .location) ?? ""
        uniFiSite = try values.decodeIfPresent(UniFiSiteSelection.self, forKey: .uniFiSite)
        presence = try values.decodeIfPresent(UniFiPresence.self, forKey: .presence)
        purpose = try values.decodeIfPresent(Purpose.self, forKey: .purpose) ?? .advanced
        kind = try values.decode(Kind.self, forKey: .kind)
        host = try values.decode(String.self, forKey: .host)
        port = try values.decode(Int.self, forKey: .port)
        url = try values.decode(String.self, forKey: .url)
        dnsQueryName = try values.decodeIfPresent(String.self, forKey: .dnsQueryName) ?? "example.com"
        intervalSeconds = try values.decode(Int.self, forKey: .intervalSeconds)
        timeoutSeconds = try values.decode(Int.self, forKey: .timeoutSeconds)
        failureThreshold = try values.decode(Int.self, forKey: .failureThreshold)
        enabled = try values.decode(Bool.self, forKey: .enabled)
        needsAttention = try values.decodeIfPresent(Bool.self, forKey: .needsAttention) ?? false
        requiresNumericHost = try values.decodeIfPresent(Bool.self, forKey: .requiresNumericHost) ?? false
        enhancedStatus = try values.decodeIfPresent(Bool.self, forKey: .enhancedStatus) ?? false
    }

    /// What the target points at, for display.
    public var address: String {
        if purpose == .heartbeat { return "Inbound check-in" }
        if uniFiSite != nil { return "UniFi Site Manager" }
        if presence != nil { return "UniFi network presence" }
        return switch kind {
        case .tcp: host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
        case .http: enhancedStatus ? (Self.validURL(url).flatMap(MonitorStatusDocument.documentURL)?.absoluteString ?? url) : url
        case .dns: "\(host.contains(":") ? "[\(host)]" : host):\(port) · \(dnsQueryName)"
        }
    }

    /// Alert history and external destinations never need the HTTP request path,
    /// query, fragment or user information. Keep the actual probe URL local.
    public static func alertAddress(_ address: String, kind: Kind) -> String {
        guard kind == .http else { return address }
        let text = address.contains("://") ? address : "https://" + address
        guard let components = URLComponents(string: text), let host = components.host, !host.isEmpty else {
            return "HTTP monitor"
        }
        return host + (components.port.map { ":\($0)" } ?? "")
    }

    public var isValid: Bool {
        guard UUID(uuidString: id) != nil,
              location.isEmpty || (WitnessNodeName.normalized(location) == location && location.utf8.count <= 64),
              purpose != .certificate || (kind == .http && !enhancedStatus && URL(string: url)?.scheme?.lowercased() == "https"),
              WitnessNodeName.normalized(name) == name, name.utf8.count <= 128,
              Self.intervalRange.contains(intervalSeconds), Self.timeoutRange.contains(timeoutSeconds),
              timeoutSeconds < intervalSeconds, Self.thresholdRange.contains(failureThreshold),
              !enhancedStatus || kind == .http else { return false }
        if let uniFiSite {
            return purpose == .internet && kind == .tcp && host.isEmpty && port == 0 && url.isEmpty &&
                presence == nil && !requiresNumericHost && !enhancedStatus && uniFiSite.isValid
        }
        if purpose == .heartbeat { return presence == nil && !requiresNumericHost && !enhancedStatus }
        if let presence { return purpose == .device && !requiresNumericHost && !enhancedStatus && UniFiPresence.validConsole(presence.console) }
        switch kind {
        case .tcp: return Self.validHost(host) && (1...65535).contains(port)
        case .http: return Self.validURL(url) != nil
        case .dns: return Self.validHost(host) && (1...65535).contains(port) && Self.validDNSQueryName(dnsQueryName) != nil
        }
    }

    /// Targets the browser console may create. Browser-created targets use only
    /// numeric addresses: resolving a hostname at validation time would leave a
    /// DNS-rebinding gap before the later network connection. Native monitoring
    /// remains able to use a trusted operator's host names.
    public var isWebPermitted: Bool {
        guard isValid, uniFiSite == nil, presence == nil, purpose != .heartbeat else { return false }
        let hostText: String
        switch kind {
        case .http: hostText = Self.validURL(url)?.host ?? ""
        case .tcp, .dns: hostText = host
        }
        // IPv4-mapped and IPv4-compatible IPv6 forms (::ffff:7f00:1, 0:0:0:0:0:ffff:7f00:1)
        // reach the same machine as their IPv4 form, so judge them as that IPv4 address.
        let canonical = Self.canonicalHost(hostText)
        return Self.isNumericHost(canonical) && !Self.isRestrictedHost(canonical) && !Self.isAddressAssignedToThisMac(canonical)
    }

    static func canonicalHost(_ host: String) -> String {
        let name = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if let v6 = IPv6Address(name), let v4 = v6.asIPv4 { return "\(v4)" }
        return host
    }

    static func isNumericHost(_ host: String) -> Bool {
        let name = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return IPv4Address(name) != nil || IPv6Address(name) != nil
    }

    /// A remote operator must not be able to use an otherwise permitted LAN
    /// literal to reach Ruru itself. Re-evaluate this at each probe so DHCP and
    /// VPN address changes do not weaken the restriction.
    static func isAddressAssignedToThisMac(_ host: String) -> Bool {
        let name = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let expectedV4 = IPv4Address(name)?.rawValue
        let expectedV6 = IPv6Address(name)?.rawValue
        guard expectedV4 != nil || expectedV6 != nil else { return false }

        var interfaces: UnsafeMutablePointer<ifaddrs>?
        // The remote-origin policy fails closed if the local address set cannot
        // be inspected; otherwise a temporary system failure could expose a
        // service newly assigned to this Mac.
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return true }
        defer { freeifaddrs(first) }
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = current {
            defer { current = entry.pointee.ifa_next }
            guard let address = entry.pointee.ifa_addr,
                  address.pointee.sa_family == sa_family_t(AF_INET) || address.pointee.sa_family == sa_family_t(AF_INET6),
                  address.pointee.sa_len > 0 else { continue }
            var numericHost = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &numericHost, socklen_t(numericHost.count), nil, 0, NI_NUMERICHOST) == 0 else {
                continue
            }
            let bytes = numericHost.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
            let value = String(decoding: bytes, as: UTF8.self)
            if let expectedV4, IPv4Address(value)?.rawValue == expectedV4 { return true }
            if let expectedV6, IPv6Address(value)?.rawValue == expectedV6 { return true }
        }
        return false
    }

    static func isRestrictedHost(_ host: String) -> Bool {
        let name = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]."))
        if name.isEmpty || name == "localhost" || name.hasSuffix(".localhost") { return true }
        if name.contains(":") {
            guard let v6 = IPv6Address(name) else { return true }
            let bytes = Array(v6.rawValue)
            guard bytes.count == 16 else { return true }
            // Reserved 0000::/8 (includes ::, ::1, ::ffff:0:0/96, and 00ff::)
            if bytes[0] == 0x00 { return true }
            // Link-local (fe80::/10) and multicast (ff00::/8)
            if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 { return true }
            if bytes[0] == 0xFF { return true }
            return false
        }
        let octets = name.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        if octets.count == 4, octets.allSatisfy({ $0 != nil && (0...255).contains($0!) }) {
            let a = octets[0]!, b = octets[1]!
            return a == 0 || a == 127 || a >= 224 || (a == 169 && b == 254)
        }
        // Single-label decimal/hex forms such as 2130706433 or 0x7f000001.
        if Int(name) != nil || name.hasPrefix("0x") { return true }
        return false
    }

    /// Host names and IP literals only: no whitespace, paths, credentials or ports.
    public static func validHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.utf8.count <= 253 else { return false }
        return host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".-:_".contains($0)) }
    }

    public static func validURL(_ text: String) -> URL? {
        guard text.utf8.count <= 2048, let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    /// A conventional DNS name. Monitoring sends an A lookup only, so service
    /// labels and arbitrary record syntax are deliberately not accepted here.
    public static func validDNSQueryName(_ text: String) -> String? {
        let name = text.hasSuffix(".") ? String(text.dropLast()) : text
        guard !name.isEmpty, name.utf8.count <= 253, !name.contains("..") else { return nil }
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.allSatisfy({ label in
            guard (1...63).contains(label.utf8.count), label.first != "-", label.last != "-" else { return false }
            return label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }) else { return nil }
        return name
    }
}

public struct MonitorResult: Equatable, Sendable {
    public let time: Date
    public let ok: Bool
    public let latencyMilliseconds: Int?
    /// Short, secret-free explanation such as "HTTP 503" or "Connection refused".
    public let detail: String
    /// The check could not establish whether the target is up, for example because
    /// this Mac had no network or the check ran late after sleep. It is neither a
    /// success nor a confirmed failure and never counts toward a failure threshold.
    public let inconclusive: Bool
    /// Enhanced HTTP checks only: what the status document said, or why it
    /// could not be used. `MonitorState` keeps the latest one, not every copy.
    public private(set) var status: MonitorStatusOutcome?
    /// Preserves a small, typed historical state without retaining remote documents.
    public let reportedState: MonitorStatusDocument.State?
    public let uplink: UniFiUplink?
    public let siteReading: UniFiSiteReading?

    public init(time: Date = Date(), ok: Bool, latencyMilliseconds: Int? = nil, detail: String, inconclusive: Bool = false,
                status: MonitorStatusOutcome? = nil, uplink: UniFiUplink? = nil, siteReading: UniFiSiteReading? = nil) {
        self.siteReading = siteReading
        self.uplink = uplink
        self.time = time; self.ok = ok && !inconclusive; self.latencyMilliseconds = latencyMilliseconds
        self.detail = detail; self.inconclusive = inconclusive; self.status = status
        switch status {
        case .document(let document): reportedState = document.state
        case .issue: reportedState = .unknown
        case nil: reportedState = nil
        }
    }

    /// The same result without its status document, for retained history.
    var withoutStatus: MonitorResult {
        var copy = self
        copy.status = nil
        return copy
    }

    /// A confirmed failure: the check ran with working local conditions and failed.
    public var isFailure: Bool { !ok && !inconclusive }
}

public enum MonitorStatus: String, Sendable { case unknown, up, down }

public struct MonitorChange: Equatable, Sendable {
    public let time: Date
    public let status: MonitorStatus
    public let detail: String
}

/// Per-target state machine. A target goes down only after `failureThreshold`
/// consecutive failures and recovers on the first success, so one dropped packet
/// does not alert. The first result never produces a change on its own unless it
/// is already a confirmed failure.
public struct MonitorState: Equatable, Sendable {
    public static let historyLimit = 120
    public static let changeLimit = 20
    public static let statusEventLimit = 20

    public private(set) var status: MonitorStatus = .unknown
    public private(set) var consecutiveFailures = 0
    public private(set) var history: [MonitorResult] = []
    public private(set) var lastPollAt: Date?
    private var lastWANPeriod: Date?
    private var lastGatewaySnapshot: Date?
    public private(set) var changes: [MonitorChange] = []
    public var last: MonitorResult? { history.last }
    /// Enhanced monitors: the newest valid status document and when it was read.
    /// It is kept, and shown as stale, when later checks fail.
    public private(set) var statusDocument: MonitorStatusDocument?
    public private(set) var statusDocumentTime: Date?
    /// Why the most recent answered check had no usable document, if it had none.
    public private(set) var statusIssue: MonitorStatusDocument.Issue?
    /// Per-metric values for metrics in the newest document, oldest first.
    public private(set) var metricHistory: [String: [MonitorMetricSample]] = [:]
    public private(set) var statusEvents: [MonitorStatusEvent] = []

    /// The document came from the latest conclusive check.
    public var statusDocumentIsCurrent: Bool {
        guard let statusDocumentTime, let latest = history.last(where: { !$0.inconclusive }) else { return false }
        return latest.ok && latest.time == statusDocumentTime
    }

    public init() {}

    /// Records a result and returns a status change when one occurred.
    @discardableResult
    public mutating func record(_ result: MonitorResult, failureThreshold: Int) -> MonitorChange? {
        accept(result, failureThreshold: failureThreshold).change
    }

    /// Cached samples prove the poll completed. Only a new upstream reading
    /// advances failure counters, feeds alert rules or enters the rollup.
    fileprivate mutating func accept(_ result: MonitorResult, failureThreshold: Int) -> (accepted: Bool, change: MonitorChange?) {
        lastPollAt = result.time
        if let reading = result.siteReading {
            if let period = reading.period {
                if let lastWANPeriod, period <= lastWANPeriod { return (false, nil) }
                lastWANPeriod = period
            } else {
                if let lastGatewaySnapshot, reading.receivedAt <= lastGatewaySnapshot { return (false, nil) }
                lastGatewaySnapshot = reading.receivedAt
            }
        }
        if let status = result.status { recordStatus(status, at: result.time) }
        history.append(result.withoutStatus)
        if history.count > Self.historyLimit { history.removeFirst(history.count - Self.historyLimit) }
        // An inconclusive check is kept for display but neither confirms nor
        // clears a failure, so a local outage cannot look like a remote one.
        if result.inconclusive { return (true, nil) }
        consecutiveFailures = result.ok ? 0 : consecutiveFailures + 1

        let next: MonitorStatus
        if result.ok { next = .up }
        else if consecutiveFailures >= failureThreshold { next = .down }
        else { next = status }
        guard next != status else { return (true, nil) }
        let wasKnown = status != .unknown
        status = next
        let change = MonitorChange(time: result.time, status: next, detail: result.detail)
        changes.append(change)
        if changes.count > Self.changeLimit { changes.removeFirst(changes.count - Self.changeLimit) }
        // Unknown → up is the first observation, not news.
        return (true, wasKnown || next == .down ? change : nil)
    }

    private mutating func recordStatus(_ outcome: MonitorStatusOutcome, at time: Date) {
        switch outcome {
        case .issue(let issue):
            statusIssue = issue
        case .document(let document):
            statusIssue = nil
            if let previous = statusDocument {
                if previous.state != document.state {
                    appendEvent(MonitorStatusEvent(time: time, kind: .stateChanged(from: previous.state, to: document.state)))
                }
                if let old = previous.app.version, let new = document.app.version, old != new {
                    appendEvent(MonitorStatusEvent(time: time, kind: .versionChanged(from: old, to: new)))
                }
                if let old = previous.uptimeSeconds, let new = document.uptimeSeconds, new < old {
                    appendEvent(MonitorStatusEvent(time: time, kind: .restarted))
                }
            }
            statusDocument = document
            statusDocumentTime = time
            // Only metrics the app still reports are kept, so history stays bounded
            // by the document's own metric limit.
            var next: [String: [MonitorMetricSample]] = [:]
            for metric in document.metrics {
                var samples = metricHistory[metric.id] ?? []
                samples.append(MonitorMetricSample(time: time, value: metric.value))
                if samples.count > Self.historyLimit { samples.removeFirst(samples.count - Self.historyLimit) }
                next[metric.id] = samples
            }
            metricHistory = next
        }
    }

    private mutating func appendEvent(_ event: MonitorStatusEvent) {
        statusEvents.append(event)
        if statusEvents.count > Self.statusEventLimit { statusEvents.removeFirst(statusEvents.count - Self.statusEventLimit) }
    }

    /// Share of conclusive recorded checks that succeeded, 0...1, or nil with none.
    public var uptime: Double? {
        let conclusive = history.filter { !$0.inconclusive }
        guard !conclusive.isEmpty else { return nil }
        return Double(conclusive.filter(\.ok).count) / Double(conclusive.count)
    }
}

public enum MonitorProbe {
    public static func run(_ target: MonitorTarget) async -> MonitorResult {
        if target.uniFiSite != nil || target.presence != nil || target.purpose == .heartbeat {
            return MonitorResult(ok: false, detail: "Waiting for the reporting source", inconclusive: true)
        }
        // Enforce the browser-origin safety invariant at execution time too.
        // Configuration can outlive the request that created it, and checking
        // the literal immediately before any connection closes DNS rebinding.
        if target.requiresNumericHost && !target.isWebPermitted {
            return MonitorResult(ok: false, detail: "Web monitor requires a numeric non-local address")
        }
        return switch target.kind {
        case .tcp: await tcp(host: target.host, port: target.port, timeout: target.timeoutSeconds)
        case .http: await http(url: target.url, timeout: target.timeoutSeconds, statusDocument: target.enhancedStatus, certificate: target.purpose == .certificate)
        case .dns: await dns(host: target.host, port: target.port, queryName: target.dnsQueryName, timeout: target.timeoutSeconds)
        }
    }

    // MARK: TCP

    static func tcp(host: String, port: Int, timeout: Int) async -> MonitorResult {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            return MonitorResult(ok: false, detail: "Invalid port")
        }
        let started = ContinuousClock.now
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        let outcome: (ok: Bool, detail: String) = await withCheckedContinuation { continuation in
            let gate = OneShot(continuation)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: gate.finish((true, "Connected"))
                case .failed(let error): gate.finish((false, describe(error)))
                case .waiting(let error): gate.finish((false, describe(error)))
                case .cancelled: gate.finish((false, "Cancelled"))
                default: break
                }
            }
            connection.start(queue: .global(qos: .utility))
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .seconds(timeout)) {
                gate.finish((false, "Timed out after \(timeout) s"))
            }
        }
        connection.cancel()
        let elapsed = started.duration(to: .now)
        let milliseconds = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
        return MonitorResult(ok: outcome.ok, latencyMilliseconds: outcome.ok ? milliseconds : nil, detail: outcome.detail)
    }

    private static func describe(_ error: NWError) -> String {
        switch error {
        case .posix(let code):
            switch code {
            case .ECONNREFUSED: "Connection refused"
            case .ETIMEDOUT: "Timed out"
            case .EHOSTUNREACH, .ENETUNREACH: "Host unreachable"
            default: "Connection failed"
            }
        case .dns: "Name could not be resolved"
        default: "Connection failed"
        }
    }

    // MARK: DNS

    /// Sends one recursive UDP A lookup straight to the configured resolver.
    /// A TCP port check alone cannot tell whether a DNS service can answer.
    static func dns(host: String, port: Int, queryName: String, timeout: Int) async -> MonitorResult {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: port)),
              let normalizedName = MonitorTarget.validDNSQueryName(queryName) else {
            return MonitorResult(ok: false, detail: "Invalid DNS target")
        }
        let identifier = UInt16.random(in: .min ... .max)
        let query = dnsQuery(identifier: identifier, name: normalizedName)
        let started = ContinuousClock.now
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .udp)
        let outcome: (ok: Bool, detail: String) = await withCheckedContinuation { continuation in
            let gate = OneShot(continuation)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: query, completion: .contentProcessed { error in
                        guard error == nil else { gate.finish((false, "DNS request failed")); return }
                        connection.receiveMessage { data, _, _, error in
                            guard error == nil, let data else { gate.finish((false, "DNS request failed")); return }
                            gate.finish(dnsResponse(data, matching: identifier))
                        }
                    })
                case .failed, .waiting:
                    gate.finish((false, "DNS server could not be reached"))
                case .cancelled:
                    gate.finish((false, "DNS request cancelled"))
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .utility))
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .seconds(timeout)) {
                gate.finish((false, "DNS request timed out after \(timeout) s"))
            }
        }
        connection.cancel()
        let elapsed = started.duration(to: .now)
        let milliseconds = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
        return MonitorResult(ok: outcome.ok, latencyMilliseconds: outcome.ok ? milliseconds : nil, detail: outcome.detail)
    }

    private static func dnsQuery(identifier: UInt16, name: String) -> Data {
        var bytes: [UInt8] = [
            UInt8(identifier >> 8), UInt8(identifier & 0xFF),
            0x01, 0x00, // standard recursive query
            0x00, 0x01, // one question
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00
        ]
        for label in name.split(separator: ".") {
            bytes.append(UInt8(label.utf8.count))
            bytes.append(contentsOf: label.utf8)
        }
        bytes.append(0)
        bytes.append(contentsOf: [0x00, 0x01, 0x00, 0x01]) // A, IN
        return Data(bytes)
    }

    private static func dnsResponse(_ data: Data, matching identifier: UInt16) -> (ok: Bool, detail: String) {
        guard data.count >= 12,
              UInt16(data[0]) << 8 | UInt16(data[1]) == identifier,
              data[2] & 0x80 != 0 else {
            return (false, "Invalid DNS response")
        }
        switch data[3] & 0x0F {
        case 0: return (true, "DNS response")
        case 1: return (false, "DNS format error")
        case 2: return (false, "DNS server failure")
        case 3: return (false, "DNS name not found")
        case 5: return (false, "DNS query refused")
        default: return (false, "DNS response error")
        }
    }

    // MARK: HTTP

    /// With `statusDocument`, the single request goes to `/.well-known/ruru` on
    /// the same origin and a 200 body (at most 16 KiB) is parsed. A missing or
    /// invalid document never makes an answering server count as down.
    static func http(url text: String, timeout: Int, statusDocument: Bool = false, certificate: Bool = false) async -> MonitorResult {
        guard let configured = MonitorTarget.validURL(text) else { return MonitorResult(ok: false, detail: "Invalid URL") }
        guard let url = statusDocument ? MonitorStatusDocument.documentURL(for: configured) : configured else {
            return MonitorResult(ok: false, detail: "Invalid URL")
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = TimeInterval(timeout)
        configuration.timeoutIntervalForResource = TimeInterval(timeout)
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let delegate = NoRedirects()
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        if certificate { request.httpMethod = "HEAD" }
        request.setValue("Ruru-Monitor", forHTTPHeaderField: "User-Agent")
        if statusDocument { request.setValue("application/json", forHTTPHeaderField: "Accept") }
        let started = ContinuousClock.now
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { bytes.task.cancel(); return MonitorResult(ok: false, detail: "Not an HTTP response") }
            let elapsed = started.duration(to: .now)
            let milliseconds = Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
            if certificate {
                bytes.task.cancel()
                return certificateResult(expiry: delegate.expiration, now: Date())
            }
            // A redirect proves the server is answering; it is not followed.
            let ok = (200..<400).contains(http.statusCode)
            guard statusDocument, ok else {
                // Only headers matter: cancel as soon as the response arrives.
                bytes.task.cancel()
                return MonitorResult(ok: ok, latencyMilliseconds: ok ? milliseconds : nil, detail: "HTTP \(http.statusCode)")
            }
            let outcome: MonitorStatusOutcome
            if http.statusCode != 200 {
                bytes.task.cancel()
                outcome = .issue(.unavailable)
            } else if http.expectedContentLength > Int64(MonitorStatusDocument.maxBytes) {
                bytes.task.cancel()
                outcome = .issue(.tooLarge)
            } else {
                outcome = await readStatusDocument(bytes, origin: configured)
            }
            return MonitorResult(ok: true, latencyMilliseconds: milliseconds, detail: "HTTP \(http.statusCode)", status: outcome)
        } catch let error as URLError {
            // Missing local connectivity says nothing about the target itself.
            let local: Set<URLError.Code> = [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff]
            return MonitorResult(ok: false, detail: describe(error), inconclusive: local.contains(error.code))
        } catch {
            return MonitorResult(ok: false, detail: "Request failed")
        }
    }

    /// Reads at most `MonitorStatusDocument.maxBytes`; the session's resource
    /// timeout bounds a slow body.
    private static func readStatusDocument(_ bytes: URLSession.AsyncBytes, origin: URL) async -> MonitorStatusOutcome {
        var data = Data()
        data.reserveCapacity(4096)
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > MonitorStatusDocument.maxBytes { bytes.task.cancel(); return .issue(.tooLarge) }
            }
        } catch {
            return .issue(.incomplete)
        }
        switch MonitorStatusDocument.parse(data, origin: origin) {
        case .success(let document): return .document(document)
        case .failure(let issue): return .issue(issue)
        }
    }

    private static func describe(_ error: URLError) -> String {
        switch error.code {
        case .timedOut: "Timed out"
        case .cannotFindHost, .dnsLookupFailed: "Name could not be resolved"
        case .cannotConnectToHost: "Connection refused"
        case .networkConnectionLost, .notConnectedToInternet: "Network unavailable"
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid: "TLS certificate problem"
        default: "Request failed"
        }
    }

    static func certificateResult(expiry: Date?, now: Date) -> MonitorResult {
        guard let expiry else { return MonitorResult(ok: false, detail: "Certificate expiry unavailable", inconclusive: true) }
        let days = Int(floor(expiry.timeIntervalSince(now) / 86400))
        return MonitorResult(ok: days >= 14, detail: days < 0 ? "Certificate expired" : "Certificate expires in \(days) days")
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var observedExpiration: Date?
        var expiration: Date? { lock.withLock { observedExpiration } }

        func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            // Observe the leaf only. URLSession still performs normal system trust validation.
            defer { completionHandler(.performDefaultHandling, nil) }
            guard let trust = challenge.protectionSpace.serverTrust,
                  let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first,
                  let fields = SecCertificateCopyValues(leaf, [kSecOIDX509V1ValidityNotAfter] as CFArray, nil) as? [String: Any],
                  let field = fields[kSecOIDX509V1ValidityNotAfter as String] as? [String: Any],
                  let seconds = field[kSecPropertyKeyValue as String] as? Double else { return }
            lock.withLock { observedExpiration = Date(timeIntervalSinceReferenceDate: seconds) }
        }
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    /// Resumes a continuation exactly once from whichever callback fires first.
    private final class OneShot: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<(ok: Bool, detail: String), Never>?
        init(_ continuation: CheckedContinuation<(ok: Bool, detail: String), Never>) { self.continuation = continuation }
        func finish(_ value: (ok: Bool, detail: String)) {
            lock.lock(); let pending = continuation; continuation = nil; lock.unlock()
            pending?.resume(returning: value)
        }
    }
}

/// A change in a target's confirmed status, drained by the app for alerts.
public struct MonitorTransition: Equatable, Sendable {
    public let targetID: String
    public let name: String
    public let address: String
    public let change: MonitorChange
}

/// One finished check with the target's resulting confirmed status. Alerts and
/// history consume these; they never influence leases or ownership.
public struct MonitorObservation: Equatable, Sendable {
    public let targetID: String
    public let name: String
    public let address: String
    public let kind: MonitorTarget.Kind
    public let result: MonitorResult
    /// Confirmed status after this check; unchanged by inconclusive checks.
    public let status: MonitorStatus
    public let consecutiveFailures: Int
    public let failureThreshold: Int
    public let intervalSeconds: Int
    public let timeoutSeconds: Int
    public let change: MonitorChange?
    public internal(set) var isUniFiSite = false
}

/// Whether this Mac currently has a network path. Failures observed without one
/// are inconclusive. Only a coarse yes/no is kept; nothing is probed.
public final class NetworkPathGate: @unchecked Sendable {
    public static let shared = NetworkPathGate()
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var satisfied = true

    public init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock(); self.satisfied = path.status == .satisfied; self.lock.unlock()
        }
        monitor.start(queue: DispatchQueue(label: "dev.ruruapp.ruru.network-path", qos: .utility))
    }

    public var isAvailable: Bool { lock.lock(); defer { lock.unlock() }; return satisfied }
}

/// Runs one bounded task per enabled target. At most `MonitorTarget.maxTargets`
/// probes are ever in flight, each with its own timeout.
public actor MonitorEngine {
    public typealias Prober = @Sendable (MonitorTarget) async -> MonitorResult

    /// A check that starts this much later than scheduled suggests the Mac slept
    /// or stalled; its failure is not trusted.
    static let lateCheckSlack: Duration = .seconds(15)
    static let observationLimit = 256

    private let prober: Prober
    private let networkAvailable: @Sendable () -> Bool
    private var observations: [MonitorObservation] = []
    private var targets: [String: MonitorTarget] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]
    private var states: [String: MonitorState] = [:]
    private var pending: [MonitorTransition] = []

    public init(prober: @escaping Prober = { await MonitorProbe.run($0) },
                networkAvailable: @escaping @Sendable () -> Bool = { true }) {
        self.prober = prober
        self.networkAvailable = networkAvailable
    }

    /// Decides whether a failed check can be trusted. Pure, for testing.
    static func classify(_ result: MonitorResult, networkAvailable: Bool, late: Bool) -> MonitorResult {
        guard result.isFailure else { return result }
        if !networkAvailable {
            return MonitorResult(time: result.time, ok: false, detail: "This Mac has no network connection", inconclusive: true)
        }
        if late {
            return MonitorResult(time: result.time, ok: false, detail: "Check ran late (Mac was asleep or busy)", inconclusive: true)
        }
        return result
    }

    /// `lateness` is how long after its scheduled start a check actually began.
    static func isLate(lateness: Duration) -> Bool { lateness > lateCheckSlack }

    /// Applies the saved target list: new or changed targets restart, removed ones stop and lose history.
    public func configure(_ list: [MonitorTarget]) {
        let wanted = Dictionary(uniqueKeysWithValues: list.filter(\.isValid).prefix(MonitorTarget.maxTargets).map { ($0.id, $0) })
        for (id, task) in tasks where wanted[id] == nil || wanted[id] != targets[id] || wanted[id]?.enabled == false {
            task.cancel(); tasks[id] = nil
        }
        // A restore can keep an ID while replacing its endpoint. Never
        // attribute the old endpoint's evidence to the replacement.
        let replaced = Set(targets.keys.filter { wanted[$0] != targets[$0] })
        for id in replaced { states[id] = nil }
        observations.removeAll { replaced.contains($0.targetID) }
        pending.removeAll { replaced.contains($0.targetID) }
        targets = wanted
        for (id, target) in wanted where target.enabled && tasks[id] == nil {
            if states[id] == nil { states[id] = MonitorState() }
            tasks[id] = Task { [weak self] in await self?.loop(target) }
        }
    }

    public func stop() {
        for task in tasks.values { task.cancel() }
        tasks = [:]
    }

    public func snapshot() -> [String: MonitorState] { states }

    /// Every finished check since the last call, oldest first. Bounded: a stalled
    /// consumer loses the oldest observations rather than growing without limit.
    public func drainObservations() -> [MonitorObservation] {
        defer { observations = [] }
        return observations
    }

    /// Transitions since the last call, oldest first.
    public func drainTransitions() -> [MonitorTransition] {
        defer { pending = [] }
        return pending
    }

    /// Checks one target now, outside its schedule.
    public func checkNow(_ id: String) async {
        guard let target = targets[id] else { return }
        let result = Self.classify(await prober(target), networkAvailable: networkAvailable(), late: false)
        record(result, for: target)
    }

    private func loop(_ target: MonitorTarget) async {
        var scheduled = ContinuousClock.now
        while !Task.isCancelled {
            let late = Self.isLate(lateness: ContinuousClock.now - scheduled)
            let raw = await prober(target)
            if Task.isCancelled { return }
            let result = Self.classify(raw, networkAvailable: networkAvailable(), late: late)
            record(result, for: target)
            // Re-check soon after an inconclusive result instead of waiting a full
            // interval, so a brief local interruption resolves quickly.
            let wait = result.inconclusive && target.uniFiSite == nil ? min(target.intervalSeconds, 10) : target.intervalSeconds
            scheduled = ContinuousClock.now + .seconds(wait)
            do { try await Task.sleep(for: .seconds(wait)) } catch { return }
        }
    }

    private func record(_ result: MonitorResult, for target: MonitorTarget) {
        // The target may have been edited or removed while the probe ran.
        guard targets[target.id] == target else { return }
        var state = states[target.id] ?? MonitorState()
        let (accepted, change) = state.accept(result, failureThreshold: target.failureThreshold)
        states[target.id] = state
        guard accepted else { return }
        let address = MonitorTarget.alertAddress(target.address, kind: target.kind)
        if let change {
            pending.append(MonitorTransition(targetID: target.id, name: target.name, address: address, change: change))
            if pending.count > 64 { pending.removeFirst(pending.count - 64) }
        }
        observations.append(MonitorObservation(
            targetID: target.id, name: target.name, address: address, kind: target.kind, result: result,
            status: state.status, consecutiveFailures: state.consecutiveFailures,
            failureThreshold: target.failureThreshold, intervalSeconds: target.intervalSeconds,
            timeoutSeconds: target.timeoutSeconds, change: change, isUniFiSite: target.uniFiSite != nil))
        if observations.count > Self.observationLimit { observations.removeFirst(observations.count - Self.observationLimit) }
    }
}
