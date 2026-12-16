import Foundation
import Network

struct ConsoleError: Error, Sendable {
    let status: Int
    let message: String
    init(_ message: String = "Request rejected.", _ status: Int = 400) {
        self.message = message
        self.status = status
    }
    static let denied = ConsoleError("Passkey verification required.", 401)
    static let conflict = ConsoleError("State changed. Refresh and review the new details.", 409)
}

struct ConsoleRequest: Sendable {
    var method: String
    var path: String
    var headers: [String: String]
    var body = Data()

    func cookie(_ name: String) -> String? {
        let values = (headers["cookie"] ?? "").split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix(name + "=") }
        guard values.count == 1 else { return nil }
        return String(values[0].dropFirst(name.count + 1))
    }

    static func parse(_ data: Data) throws -> Self? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            guard data.count <= 8192 else { throw ConsoleError() }
            return nil
        }
        guard end.lowerBound <= 8192, let head = String(data: data[..<end.lowerBound], encoding: .ascii)
        else { throw ConsoleError() }
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines[0].components(separatedBy: " ")
        guard parts.count == 3, parts[2] == "HTTP/1.1", ["GET", "POST"].contains(parts[0]),
            parts[1].first == "/", !parts[1].contains("?")
        else { throw ConsoleError() }
        var headers = [String: String]()
        for line in lines.dropFirst() {
            let pair = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            let name = String(pair.first ?? "").lowercased()
            guard pair.count == 2, !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }),
                headers[name] == nil, !["transfer-encoding", "content-encoding", "expect", "upgrade"].contains(name)
            else { throw ConsoleError() }
            headers[name] = pair[1].trimmingCharacters(in: .whitespaces)
        }
        let size = headers["content-length"] ?? "0"
        guard let count = Int(size), String(count) == size, (0...65536).contains(count),
            (parts[0] == "GET") == (count == 0), data.count <= end.upperBound + count
        else { throw ConsoleError() }
        guard data.count == end.upperBound + count else { return nil }
        return Self(method: parts[0], path: parts[1], headers: headers, body: Data(data.suffix(count)))
    }
}

struct ConsoleReply: Sendable {
    var status = 200
    var type = "application/json; charset=utf-8"
    var body = Data("{}".utf8)
    var cookies: [String] = []

    static func json(_ value: [String: Any], _ status: Int = 200) -> Self {
        guard JSONSerialization.isValidJSONObject(value), let data = try? JSONSerialization.data(withJSONObject: value)
        else { return Self(status: 500) }
        return Self(status: status, body: data)
    }

    mutating func set(_ name: String, _ value: String) {
        cookies.append(
            "__Host-" + name + "=" + value + "; Secure; Path=/; HttpOnly; SameSite=Strict"
                + (value.isEmpty ? "; Max-Age=0" : ""))
    }

    var wire: Data {
        var lines = [
            "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")",
            "Content-Type: \(type)", "Content-Length: \(body.count)", "Connection: close",
            "Cache-Control: private, no-store", "X-Content-Type-Options: nosniff", "X-Frame-Options: DENY",
            "Referrer-Policy: no-referrer", "Cross-Origin-Resource-Policy: same-origin",
            "Cross-Origin-Opener-Policy: same-origin", "Strict-Transport-Security: max-age=31536000",
            "Permissions-Policy: publickey-credentials-get=(self), publickey-credentials-create=(self), camera=(), microphone=(), geolocation=()",
            "Content-Security-Policy: default-src 'none'; img-src 'self' data:; script-src 'self'; style-src 'self'; connect-src 'self'; frame-ancestors 'none'; form-action 'none'; base-uri 'none'",
        ]
        lines += cookies.map { "Set-Cookie: " + $0 }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + body
    }
}

/// A separate serial queue owns all connection state. One request per connection.
final class ManagementHTTP: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.ruru.management", qos: .utility)
    private let listener: NWListener
    private var clients = [UUID: NWConnection]()
    private var processing = Set<UUID>()
    private var stopped = false
    private let handle: @Sendable (ConsoleRequest) async -> ConsoleReply
    init(port: UInt16, handle: @escaping @Sendable (ConsoleRequest) async -> ConsoleReply) throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .init(rawValue: port)!)
        listener = try NWListener(using: params)
        self.handle = handle
    }

    func start(_ report: @escaping @Sendable (UInt16?) -> Void) {
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: report(self?.listener.port?.rawValue)
            case .failed: report(nil)
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] client in
            guard let self, !self.stopped, self.clients.count < 12 else { return client.cancel() }
            let id = UUID()
            self.clients[id] = client
            client.start(queue: self.queue)
            self.queue.asyncAfter(deadline: .now() + 8) { [weak self] in
                if self?.processing.contains(id) != true { self?.close(id) }
            }
            self.read(id, Data())
        }
        listener.start(queue: queue)
    }

    func stop() {
        queue.async { [self] in
            stopped = true
            listener.cancel()
            for client in clients.values { client.cancel() }
            clients.removeAll()
        }
    }

    private func close(_ id: UUID) {
        processing.remove(id)
        clients.removeValue(forKey: id)?.cancel()
    }

    private func read(_ id: UUID, _ data: Data) {
        clients[id]?.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] chunk, _, eof, error in
            guard let self, error == nil, let chunk else {
                self?.close(id)
                return
            }
            let combined = data + chunk
            do {
                guard let request = try ConsoleRequest.parse(combined) else {
                    if eof { self.close(id) } else { self.read(id, combined) }
                    return
                }
                guard self.clients[id] != nil else { return }
                self.processing.insert(id)
                self.queue.asyncAfter(deadline: .now() + 120) { [weak self] in self?.close(id) }
                Task {
                    let response = await self.handle(request)
                    self.queue.async { self.send(id, response) }
                }
            } catch { self.send(id, ConsoleReply(status: 400)) }
        }
    }

    private func send(_ id: UUID, _ response: ConsoleReply) {
        clients[id]?.send(content: response.wire, completion: .contentProcessed { [weak self] _ in self?.close(id) })
    }
}
