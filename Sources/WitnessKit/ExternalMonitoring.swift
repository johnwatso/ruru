import CryptoKit
import Foundation

/// Completely separate credentials from the service and lease routes.
public actor HeartbeatInbox {
    private struct Entry {
        let digest: Data
        let started: ContinuousClock.Instant
        var received: ContinuousClock.Instant?
    }
    private var entries = [String: Entry]()
    private var listening = false
    public init() {}

    public func setListening(_ value: Bool) {
        listening = value
        if !value { entries.removeAll() }
    }

    public func configure(_ tokens: [String: String]) {
        var next = [String: Entry]()
        for (id, token) in tokens.prefix(MonitorTarget.maxTargets) where token.utf8.count >= 32 {
            let hash = Data(SHA256.hash(data: Data(token.utf8)))
            next[id] = entries[id]?.digest == hash ? entries[id] : Entry(digest: hash, started: .now)
        }
        entries = next
    }

    func accept(_ authorization: String?) -> Bool {
        guard listening, let authorization, authorization.hasPrefix("Bearer "), authorization.utf8.count <= 256 else { return false }
        let digest = Data(SHA256.hash(data: Data(authorization.dropFirst(7).utf8)))
        guard let id = entries.first(where: { $0.value.digest == digest })?.key else { return false }
        entries[id]?.received = .now
        return true
    }

    public func read(_ target: MonitorTarget, now: ContinuousClock.Instant = .now) -> MonitorResult {
        guard listening, let entry = entries[target.id] else {
            return .init(ok: false, detail: "Check-in receiver unavailable", inconclusive: true)
        }
        let age = (entry.received ?? entry.started).duration(to: now)
        if age >= .seconds(2 * target.intervalSeconds) { return .init(ok: false, detail: "Check-in overdue") }
        guard entry.received != nil else { return .init(ok: false, detail: "Waiting for first check-in", inconclusive: true) }
        return .init(ok: true, detail: "Checked in \(max(0, age.components.seconds))s ago")
    }
}

public struct UniFiPresence: Codable, Equatable, Sendable {
    public let console: String
    public let site: UUID
    public let client: UUID
    public init(console: String, site: UUID, client: UUID) {
        self.console = console
        self.site = site
        self.client = client
    }

    public static func validConsole(_ id: String) -> Bool {
        (1...128).contains(id.utf8.count) && id.allSatisfy {
            $0.isASCII && ($0.isLetter || $0.isNumber || "-_:".contains($0))
        }
    }
}

/// Read-only UniFi Connector. A partial listing cannot establish absence.
public actor UniFiReader {
    public struct Item: Identifiable, Decodable, Sendable {
        public let id: UUID
        public let name: String?
    }
    private struct Page: Decodable {
        let data: [Item]
        let offset: Int
        let totalCount: Int
    }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }
    private let session: URLSession
    private let rejectRedirects = NoRedirect()
    private struct Site: Hashable { let console: String; let id: UUID }
    private var reads = [Site: Task<Set<UUID>, Error>]()
    private var recent = [Site: (until: ContinuousClock.Instant, ids: Set<UUID>?)]()

    var siteCache = [Data: UniFiSiteCache]()
    var lastSiteSamples = [String: Date]()
    private let transport: (@Sendable (URLRequest) async throws -> Data)?

    public init() {
        self.init(transport: nil)
    }

    init(transport: (@Sendable (URLRequest) async throws -> Data)?) {
        self.transport = transport
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForResource = 10
        config.httpMaximumConnectionsPerHost = 2
        session = URLSession(configuration: config)
    }

    func fetch(_ url: URL, key: String) async throws -> Data {
        guard url.scheme == "https", url.host == "api.ui.com", !key.isEmpty, key.utf8.count <= 512,
              key.utf8.allSatisfy({ (33...126).contains($0) }) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue(key, forHTTPHeaderField: "X-API-Key")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let transport { return try await transport(request) }
        let (bytes, response) = try await session.bytes(for: request, delegate: rejectRedirects)
        defer { bytes.task.cancel() }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 512 * 1024 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }

    public func list(console: String, site: UUID? = nil, key: String) async throws -> [Item] {
        guard UniFiPresence.validConsole(console) else { throw URLError(.badURL) }
        let path = "https://api.ui.com/v1/connector/consoles/\(console)/proxy/network/integration/v1/sites"
            + (site.map { "/\($0.uuidString.lowercased())/clients" } ?? "")
        var items = [Item]()
        for _ in 0..<5 {
            try Task.checkCancellation()
            guard let url = URL(string: path + "?limit=100&offset=\(items.count)") else { throw URLError(.badURL) }
            let data = try await fetch(url, key: key)
            let page = try JSONDecoder().decode(Page.self, from: data)
            guard page.offset == items.count, page.data.count <= 100, page.totalCount <= 500 else { throw URLError(.badServerResponse) }
            items += page.data
            if items.count == page.totalCount, Set(items.map(\.id)).count == items.count { return items }
            guard !page.data.isEmpty else { break }
        }
        throw URLError(.cannotParseResponse)
    }

    public func check(_ selection: UniFiPresence, key: String) async -> MonitorResult {
        let site = Site(console: selection.console, id: selection.site)
        recent = recent.filter { $0.value.until > .now }
        if recent[site] == nil {
            if reads[site] == nil {
                reads[site] = Task {
                    let list = try await self.list(console: site.console, site: site.id, key: key)
                    return Set(list.map(\.id))
                }
            }
            let ids = try? await reads[site]?.value
            reads[site] = nil
            if recent.count >= MonitorTarget.maxTargets { recent.removeAll() }
            recent[site] = (.now + .seconds(25), ids)
        }
        guard let ids = recent[site]?.ids else {
            return .init(ok: false, detail: "UniFi data unavailable", inconclusive: true)
        }
        let present = ids.contains(selection.client)
        return .init(ok: present, detail: present ? "Connected according to UniFi" : "Absent from the connected client list")
    }
}
