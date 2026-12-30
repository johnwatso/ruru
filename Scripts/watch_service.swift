#!/usr/bin/env swift
import Foundation

// Run once on a separate observer. No credentials, retries, state changes,
// redirects, or requests to ownership endpoints. A scheduler watches exit
// status AND missing observations, independently of the two applications.
final class StopRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct Authority: Decodable { let ready: Bool }
struct Workload: Decodable {
    let generatedAt: Date
    let status: String
    let discordConnected: Bool
    let ruruLeaseValid: Bool?
}

enum Route: String, Codable, Sendable {
    case authority, workload, console
    var path: String {
        switch self { case .authority: "/health"; case .workload: "/live"; case .console: "/" }
    }

    func endpoint(_ input: String) -> URL? {
        guard var c = URLComponents(string: input), let host = c.host, !host.isEmpty,
              c.scheme == "https" || (c.scheme == "http" && ["127.0.0.1", "[::1]"].contains(host)),
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              ["", "/", path].contains(c.percentEncodedPath) else { return nil }
        c.path = path
        return c.url
    }

    func inspect(_ status: Int, _ data: Data, at now: Date) -> String {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        switch self {
        case .authority:
            guard let body = try? decoder.decode(Authority.self, from: data) else { return "unverified" }
            if status == 503 && !body.ready { return "not_ready" }
            return status == 200 && body.ready ? "ready" : "unverified"
        case .workload:
            guard status == 200, let body = try? decoder.decode(Workload.self, from: data) else { return "unverified" }
            let age = now.timeIntervalSince(body.generatedAt)
            guard (-5...30).contains(age) else { return "stale_or_clock_skew" }
            if body.status == "online", body.discordConnected, body.ruruLeaseValid != false { return "online" }
            return ["offline", "passive"].contains(body.status) ? body.status : "unverified"
        case .console:
            return [200, 401, 403].contains(status) ? "responded" : "unverified"
        }
    }

    func observe(_ url: URL) async -> String {
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCache = nil
        settings.urlCredentialStorage = nil
        settings.httpCookieStorage = nil
        settings.waitsForConnectivity = false
        settings.timeoutIntervalForResource = 6
        let session = URLSession(configuration: settings, delegate: StopRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 4)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue(self == .console ? "text/html" : "application/json", forHTTPHeaderField: "Accept")
        do {
            let (bytes, result) = try await session.bytes(for: request)
            guard let response = result as? HTTPURLResponse else { return "unverified" }
            var body = Data()
            if self != .console {
                guard response.expectedContentLength <= 4096 else { return "oversize" }
                for try await byte in bytes {
                    guard body.count < 4096 else { return "oversize" }
                    body.append(byte)
                }
            }
            return inspect(response.statusCode, body, at: Date())
        } catch {
            return "unreachable"
        }
    }
}

let inputs = Array(CommandLine.arguments.dropFirst())
guard (2...3).contains(inputs.count), let authority = Route.authority.endpoint(inputs[0]),
      let workload = Route.workload.endpoint(inputs[1]),
      inputs.count == 2 || Route.console.endpoint(inputs[2]) != nil else {
    print("Usage: watch_service.swift AUTHORITY_ORIGIN SWIFTBOT_ORIGIN [CONSOLE_ORIGIN]")
    exit(2)
}
async let leaseRoute = Route.authority.observe(authority)
async let gateway = Route.workload.observe(workload)
var console = "omitted"
if inputs.count == 3, let url = Route.console.endpoint(inputs[2]) { console = await Route.console.observe(url) }
let observations = await (leaseRoute, gateway)
let row = ["at": Date().ISO8601Format(), "authority": observations.0, "workload": observations.1, "console": console]
print(String(decoding: try JSONEncoder().encode(row), as: UTF8.self))
exit(observations == ("ready", "online") && console != "unverified" && console != "unreachable" ? 0 : 1)
