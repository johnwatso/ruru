import CryptoKit
import Foundation

/// Site Manager IDs are opaque strings, distinct from Network Connector site UUIDs.
public struct UniFiSiteSelection: Codable, Equatable, Sendable {
    public let hostID: String
    public let siteID: String
    public let primaryISP: String
    public let cellularISP: String

    public init(hostID: String, siteID: String, primaryISP: String = "", cellularISP: String = "") {
        self.hostID = hostID
        self.siteID = siteID
        self.primaryISP = primaryISP.trimmingCharacters(in: .whitespacesAndNewlines)
        self.cellularISP = cellularISP.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isValid: Bool {
        guard UniFiPresence.validConsole(hostID), UniFiPresence.validConsole(siteID) else { return false }
        if primaryISP.isEmpty && cellularISP.isEmpty { return true }
        return WitnessNodeName.normalized(primaryISP) == primaryISP &&
            WitnessNodeName.normalized(cellularISP) == cellularISP &&
            primaryISP.caseInsensitiveCompare(cellularISP) != .orderedSame
    }
}

public enum UniFiUplink: Sendable, Equatable {
    case primary, likelyCellular, unidentified
}

public struct UniFiSite: Identifiable, Sendable {
    public let hostID: String
    public let siteID: String
    public let name: String
    public let provider: String?
    public var id: String { hostID + "/" + siteID }
    fileprivate let gatewayOffline: Bool?
    fileprivate let configuredWANs: Int?
    fileprivate let uptime: Double?
    fileprivate let sample: Sample?

    fileprivate struct Sample: Sendable {
        let date: Date
        let links: [WAN]
    }

    fileprivate struct WAN: Decodable, Sendable {
        let ispName: String?
        let avgLatency: Int?
        let packetLoss: Double?
        let uptime: Double?
        let downtime: Double?
    }

    /// Gateway state comes from the site. ISP metrics are five-minute observations,
    /// never proof of which physical port is carrying all traffic right now.
    func result(for selection: UniFiSiteSelection, now: Date) -> MonitorResult {
        guard let gatewayOffline else {
            return .init(time: now, ok: false, detail: "UniFi gateway status unavailable", inconclusive: true)
        }
        if gatewayOffline { return .init(time: now, ok: false, detail: "UniFi reports the gateway offline") }
        guard let sample, (0...900).contains(now.timeIntervalSince(sample.date)) else {
            return .init(time: now, ok: false, detail: "Gateway reported online · No recent WAN sample", inconclusive: true)
        }
        let time = sample.date.formatted(date: .omitted, time: .shortened)
        let live = sample.links.filter { ($0.uptime ?? 0) > 0 }
        guard let wan = live.first else {
            // A failed primary alone says nothing about the remaining uplinks.
            if sample.links.count >= (configuredWANs ?? 1),
               sample.links.allSatisfy({ $0.uptime == 0 && ($0.downtime ?? 0) > 0 }) {
                return .init(time: now, ok: false, detail: "UniFi reports no WAN uptime · 5 min at \(time)")
            }
            return .init(time: now, ok: false, detail: "WAN state uncertain · 5 min at \(time)", inconclusive: true)
        }
        if live.count > 1 {
            return .init(time: now, ok: true, detail: "Multiple WANs reported uptime · 5 min at \(time)", uplink: .unidentified)
        }
        let isp = WitnessNodeName.normalized(wan.ispName)
        var parts = [String]()
        var uplink = UniFiUplink.unidentified
        if let isp, let provider, isp.caseInsensitiveCompare(provider) != .orderedSame {
            parts.append("Site ISP \(provider) · WAN sample \(isp) · Route uncertain")
        } else if let isp {
            if !selection.cellularISP.isEmpty && isp.caseInsensitiveCompare(selection.cellularISP) == .orderedSame {
                uplink = .likelyCellular
                parts.append("Likely cellular")
            } else if isp.caseInsensitiveCompare(selection.primaryISP) == .orderedSame {
                uplink = .primary
                parts.append("Primary")
            } else if !selection.primaryISP.isEmpty {
                parts.append("Unmapped ISP")
            }
            parts.append(isp)
        } else {
            parts.append("ISP unknown")
        }
        parts.append("5 min at \(time)")
        if let loss = wan.packetLoss, (0...100).contains(loss) { parts.append("\(loss.formatted())% loss") }
        if let uptime, (0...100).contains(uptime) { parts.append("\(uptime.formatted())% WAN uptime") }
        let latency = wan.avgLatency.flatMap { (0...60_000).contains($0) ? $0 : nil }
        return .init(time: now, ok: true, latencyMilliseconds: latency, detail: parts.joined(separator: " · "), uplink: uplink)
    }
}

private struct SitePage: Decodable {
    struct Row: Decodable {
        struct Meta: Decodable { let desc, name: String? }
        struct Statistics: Decodable {
            struct Counts: Decodable { let gatewayDevice, offlineGatewayDevice, wanConfiguration: Int? }
            struct ISP: Decodable { let name: String? }
            struct Percentages: Decodable { let wanUptime: Double? }
            let counts: Counts?
            let ispInfo: ISP?
            let percentages: Percentages?
        }
        let hostId, siteId: String
        let meta: Meta?
        let statistics: Statistics?

        func site(sample: UniFiSite.Sample?) -> UniFiSite {
            let counts = statistics?.counts
            var offline: Bool?
            if let total = counts?.gatewayDevice, total > 0, let down = counts?.offlineGatewayDevice,
               (0...total).contains(down) { offline = total == down }
            return UniFiSite(hostID: hostId, siteID: siteId,
                             name: WitnessNodeName.normalized(meta?.desc) ?? WitnessNodeName.normalized(meta?.name) ?? "UniFi site",
                             provider: WitnessNodeName.normalized(statistics?.ispInfo?.name),
                             gatewayOffline: offline, configuredWANs: counts?.wanConfiguration,
                             uptime: statistics?.percentages?.wanUptime, sample: sample)
        }
    }
    let data: [Row]
    let nextToken: String?
}

private struct Metrics: Decodable {
    struct Row: Decodable {
        struct Period: Decodable {
            let data: [String: UniFiSite.WAN]?
            let metricTime: String
        }
        let hostId, siteId: String
        let metricType: String
        let periods: [Period]
    }
    let data: [Row]

    func latest() throws -> [String: UniFiSite.Sample] {
        var samples = [String: UniFiSite.Sample]()
        let parser = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions.insert(.withFractionalSeconds)
        for row in data where row.metricType == "5m" {
            let id = row.hostId + "/" + row.siteId
            let periods = row.periods.compactMap { period -> (Date, Row.Period)? in
                guard let date = parser.date(from: period.metricTime) ?? fractional.date(from: period.metricTime) else { return nil }
                return (date, period)
            }
            guard let newest = periods.max(by: { $0.0 < $1.0 }), let data = newest.1.data else { continue }
            // Site Manager documents "wan". Extra numbered WANs, when present,
            // must not be mistaken for proof that a particular route is active.
            let links = data.filter { $0.key.hasPrefix("wan") && $0.key.dropFirst(3).allSatisfy(\.isNumber) }
            guard !links.isEmpty else { continue }
            guard samples[id] == nil, periods.filter({ $0.0 == newest.0 }).count == 1 else { throw URLError(.cannotParseResponse) }
            samples[id] = .init(date: newest.0, links: Array(links.values))
        }
        return samples
    }
}

struct UniFiSiteCache {
    let until: ContinuousClock.Instant
    let task: Task<[UniFiSite], Error>
}

extension UniFiReader {
    /// Share the account-wide snapshot between sites without sharing data across keys.
    public func sites(key: String) async throws -> [UniFiSite] {
        guard !key.isEmpty, key.utf8.count <= 512 else { throw URLError(.badURL) }
        let digest = Data(SHA256.hash(data: Data(key.utf8)))
        siteCache = siteCache.filter { $0.value.until > .now }
        if let pending = siteCache[digest] { return try await pending.task.value }
        guard siteCache.count < MonitorTarget.maxTargets else { throw URLError(.resourceUnavailable) }
        let task = Task { try await self.readSites(key: key) }
        siteCache[digest] = .init(until: .now + .seconds(45), task: task)
        return try await task.value
    }

    private func readSites(key: String) async throws -> [UniFiSite] {
        var rows = [SitePage.Row]()
        var tokens = Set<String>()
        var token: String?
        for _ in 0..<5 {
            var query = [URLQueryItem(name: "pageSize", value: "100")]
            if let token { query.append(.init(name: "nextToken", value: token)) }
            let url = URL(string: "https://api.ui.com/v1/sites")!.appending(queryItems: query)
            let page = try JSONDecoder().decode(SitePage.self, from: await fetch(url, key: key))
            guard page.data.count <= 100 else { throw URLError(.cannotParseResponse) }
            rows += page.data
            token = page.nextToken
            guard let token, !token.isEmpty else { break }
            guard token.utf8.count <= 1024, tokens.insert(token).inserted else { throw URLError(.cannotParseResponse) }
        }
        guard token?.isEmpty != false, Set(rows.map { $0.hostId + "/" + $0.siteId }).count == rows.count,
              rows.allSatisfy({ UniFiSiteSelection(hostID: $0.hostId, siteID: $0.siteId).isValid }) else {
            throw URLError(.cannotParseResponse)
        }
        guard !rows.isEmpty else { return [] }
        let now = Date()
        let metricsURL = URL(string: "https://api.ui.com/v1/isp-metrics/5m")!.appending(queryItems: [
            .init(name: "beginTimestamp", value: now.addingTimeInterval(-1200).ISO8601Format()),
            .init(name: "endTimestamp", value: now.ISO8601Format())
        ])
        // Retain explicit gateway failures even if metrics are unavailable.
        let samples = try? JSONDecoder().decode(Metrics.self, from: await fetch(metricsURL, key: key)).latest()
        return rows.map { $0.site(sample: samples?[$0.hostId + "/" + $0.siteId]) }
    }

    public func check(_ selection: UniFiSiteSelection, key: String) async -> MonitorResult {
        guard selection.isValid, let sites = try? await sites(key: key),
              let site = sites.first(where: { $0.hostID == selection.hostID && $0.siteID == selection.siteID }) else {
            return .init(ok: false, detail: "Site unavailable · Check UniFi access", inconclusive: true)
        }
        let now = Date()
        // A lagging cloud response must not undo a newer provider observation.
        if site.gatewayOffline == false, let date = site.sample?.date, date <= now {
            lastSiteSamples = lastSiteSamples.filter { (0...900).contains(now.timeIntervalSince($0.value)) }
            if let latest = lastSiteSamples[site.id], latest > date {
                return .init(ok: false, detail: "UniFi returned an older WAN sample", inconclusive: true)
            }
            if lastSiteSamples.count >= MonitorTarget.maxTargets, lastSiteSamples[site.id] == nil,
               let oldest = lastSiteSamples.min(by: { $0.value < $1.value }) {
                lastSiteSamples[oldest.key] = nil
            }
            lastSiteSamples[site.id] = date
        }
        return site.result(for: selection, now: now)
    }
}
