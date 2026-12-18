import Darwin
import Foundation

/// Minimal blocking BSD-socket helpers, loopback only.
enum Sock {
    static func noSigPipe(_ fd: Int32) {
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    }

    static func listenLoopback() -> (Int32, UInt16) {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        precondition(fd >= 0)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        precondition(bound == 0, "bind failed \(errno)")
        precondition(listen(fd, 256) == 0)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        return (fd, UInt16(bigEndian: address.sin_port))
    }

    /// Connects to 127.0.0.1:port. Returns -1 on refusal.
    static func connectLoopback(_ port: UInt16) -> Int32 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return -1 }
        noSigPipe(fd)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if result != 0 { Darwin.close(fd); return -1 }
        return fd
    }

    static func waitReadable(_ fd: Int32, timeout: Double) -> Bool {
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        return poll(&descriptor, 1, Int32(max(0, timeout * 1000))) > 0
    }

    /// Reads one HTTP request: headers plus Content-Length body.
    static func readRequest(_ fd: Int32, timeout: Double) -> Data? {
        var data = Data()
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while Date() < deadline {
            if let divider = data.range(of: Data("\r\n\r\n".utf8)) {
                let header = String(decoding: data[..<divider.lowerBound], as: UTF8.self).lowercased()
                var length = 0
                for line in header.components(separatedBy: "\r\n") where line.hasPrefix("content-length:") {
                    length = Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) ?? 0
                }
                if data.count - divider.upperBound >= length { return data }
            }
            guard waitReadable(fd, timeout: deadline.timeIntervalSinceNow) else { break }
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { return data.isEmpty ? nil : data }
            data.append(contentsOf: buffer[0..<n])
            if data.count > 64_000 { return data }
        }
        return data.isEmpty ? nil : data
    }

    /// Reads until EOF or timeout.
    static func readAll(_ fd: Int32, timeout: Double) -> Data {
        var data = Data()
        let deadline = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while Date() < deadline {
            guard waitReadable(fd, timeout: deadline.timeIntervalSinceNow) else { break }
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { break }
            data.append(contentsOf: buffer[0..<n])
        }
        return data
    }

    @discardableResult
    static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { raw -> Bool in
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(fd, raw.baseAddress! + offset, raw.count - offset)
                if n <= 0 { return false }
                offset += n
            }
            return true
        }
    }

    /// Abortive close: the peer sees ECONNRESET, like a dropped path.
    static func reset(_ fd: Int32) {
        var linger = Darwin.linger(l_onoff: 1, l_linger: 0)
        setsockopt(fd, SOL_SOCKET, SO_LINGER, &linger, socklen_t(MemoryLayout<Darwin.linger>.size))
        Darwin.close(fd)
    }

    static func status(of response: Data) -> Int {
        guard let line = String(data: response.prefix(64), encoding: .utf8)?.components(separatedBy: "\r\n").first else { return -1 }
        let parts = line.split(separator: " ")
        return parts.count >= 2 ? Int(parts[1]) ?? -1 : -1
    }

    static func body(of response: Data) -> Data {
        guard let divider = response.range(of: Data("\r\n\r\n".utf8)) else { return Data() }
        return Data(response[divider.upperBound...])
    }
}

/// How a proxy treats a request or response.
enum FaultMode: String { case forward, reset, blackhole }

struct FaultConfig {
    /// Applied to every request (partition) or every response (asymmetric).
    var requestMode: FaultMode = .forward
    var responseMode: FaultMode = .forward
    var requestLoss = 0.0
    var responseLoss = 0.0
    /// Drops only 200 responses: lost successful acquire/renew replies.
    var successResponseLoss = 0.0
    var lossMode: FaultMode = .reset
    var requestDelay: ClosedRange<Double> = 0...0
    var responseDelay: ClosedRange<Double> = 0...0
    var duplicateProbability = 0.0
    var duplicateDelay: ClosedRange<Double> = 0...0
    /// How long a blackholed connection is held before being closed.
    var blackholeHold = 12.0
}

/// A loopback TCP proxy in front of the real WitnessHTTPServer, one per
/// participant, so faults can be applied to one participant at a time. Every
/// request/response is logged with timestamps on the shared timeline.
final class FaultProxy: @unchecked Sendable {
    let name: String
    let port: UInt16
    private let listenFD: Int32
    private let lock = NSLock()
    private var upstreamPort: UInt16
    private var config = FaultConfig()
    private var rng: SeededRNG
    private var nextID = 0
    private var stopped = false
    private let log: JSONLWriter

    init(name: String, upstream: UInt16, seed: UInt64, logPath: String) {
        self.name = name
        upstreamPort = upstream
        rng = SeededRNG(seed: seed)
        log = JSONLWriter(path: logPath)
        (listenFD, port) = Sock.listenLoopback()
        let thread = Thread { [self] in acceptLoop() }
        thread.stackSize = 1 << 20
        thread.start()
    }

    func setUpstream(_ port: UInt16) { lock.lock(); upstreamPort = port; lock.unlock() }

    func configure(_ change: (inout FaultConfig) -> Void) {
        lock.lock(); change(&config); let snapshot = config; lock.unlock()
        log.write(["ev": "config", "proxy": name, "requestMode": snapshot.requestMode.rawValue,
                   "responseMode": snapshot.responseMode.rawValue, "requestLoss": snapshot.requestLoss,
                   "responseLoss": snapshot.responseLoss, "successResponseLoss": snapshot.successResponseLoss,
                   "requestDelay": [snapshot.requestDelay.lowerBound, snapshot.requestDelay.upperBound],
                   "responseDelay": [snapshot.responseDelay.lowerBound, snapshot.responseDelay.upperBound],
                   "duplicate": snapshot.duplicateProbability])
    }

    func reset() { configure { $0 = FaultConfig() } }

    func stop() {
        lock.lock(); stopped = true; lock.unlock()
        shutdown(listenFD, SHUT_RDWR)
        Darwin.close(listenFD)
    }

    private func acceptLoop() {
        while true {
            let fd = accept(listenFD, nil, nil)
            if fd < 0 {
                lock.lock(); let done = stopped; lock.unlock()
                if done { return }
                continue
            }
            Sock.noSigPipe(fd)
            lock.lock(); nextID += 1; let id = nextID; lock.unlock()
            let thread = Thread { [self] in handle(fd, id: id) }
            thread.stackSize = 1 << 20
            thread.start()
        }
    }

    private func draw(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound == range.upperBound ? range.lowerBound : Double.random(in: range, using: &rng)
    }

    private func chance(_ p: Double) -> Bool { p > 0 && Double.random(in: 0..<1, using: &rng) < p }

    private func blackhole(_ fd: Int32, hold: Double) {
        let deadline = Date().addingTimeInterval(hold)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while Date() < deadline {
            if Sock.waitReadable(fd, timeout: min(0.5, deadline.timeIntervalSinceNow)) {
                if read(fd, &buffer, buffer.count) <= 0 { break }
            }
        }
        Darwin.close(fd)
    }

    private func handle(_ fd: Int32, id: Int) {
        var record: [String: Any] = ["ev": "req", "proxy": name, "id": id, "tAccept": ChaosTime.nowNs()]
        defer { log.write(record) }
        guard let incoming = Sock.readRequest(fd, timeout: 10) else {
            record["fault"] = "client_no_request"; Darwin.close(fd); return
        }
        // This proxy uses a fresh upstream socket per request and reads until
        // EOF. Connection is hop-by-hop. Do not forward URLSession's keep-alive
        // negotiation to the authority or wait out a valid grant before delivery.
        var request = incoming
        if let end = incoming.range(of: Data("\r\n\r\n".utf8)),
           let head = String(data: incoming[..<end.lowerBound], encoding: .utf8) {
            let lines = head.components(separatedBy: "\r\n").map { line in
                line.lowercased().hasPrefix("connection:") ? "Connection: close" : line
            }
            request = Data(lines.joined(separator: "\r\n").utf8)
            request.append(incoming[end.lowerBound...])
        }
        let line = String(decoding: request.prefix(200), as: UTF8.self).components(separatedBy: "\r\n").first ?? ""
        record["line"] = line
        let path = line.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        // Keep only the join keys used by ChaosAnalysis. Session secrets stay off disk.
        let fields = (try? JSONSerialization.jsonObject(with: Sock.body(of: request))) as? [String: Any]
        let keys = fields?.filter { ["clusterID", "nodeID", "term"].contains($0.key) } ?? [:]
        let body = String(decoding: (try? JSONSerialization.data(withJSONObject: keys)) ?? Data(), as: UTF8.self)
        record["path"] = path
        record["reqBody"] = body
        record["tRead"] = ChaosTime.nowNs()

        lock.lock()
        let c = config
        let upstream = upstreamPort
        var requestFault = c.requestMode
        if requestFault == .forward, chance(c.requestLoss) { requestFault = c.lossMode }
        let requestDelay = draw(c.requestDelay)
        let duplicate = chance(c.duplicateProbability)
        let duplicateDelay = draw(c.duplicateDelay)
        let responseDelay = draw(c.responseDelay)
        let responseRoll = Double.random(in: 0..<1, using: &rng)
        let successRoll = Double.random(in: 0..<1, using: &rng)
        lock.unlock()

        switch requestFault {
        case .reset:
            record["fault"] = "request_reset"; Sock.reset(fd); return
        case .blackhole:
            record["fault"] = "request_blackhole"; blackhole(fd, hold: c.blackholeHold)
            record["tClosed"] = ChaosTime.nowNs(); return
        case .forward: break
        }
        if requestDelay > 0 { record["requestDelay"] = requestDelay; usleep(useconds_t(requestDelay * 1e6)) }
        if duplicate {
            record["duplicated"] = duplicateDelay
            let copy = request
            let thread = Thread { [self] in
                if duplicateDelay > 0 { usleep(useconds_t(duplicateDelay * 1e6)) }
                var dup: [String: Any] = ["ev": "req", "proxy": name, "id": id, "dup": true, "path": path,
                                          "reqBody": body, "tAccept": ChaosTime.nowNs()]
                dup["tForward"] = ChaosTime.nowNs()
                let upstreamFD = Sock.connectLoopback(upstream)
                if upstreamFD >= 0 {
                    Sock.writeAll(upstreamFD, copy)
                    let response = Sock.readAll(upstreamFD, timeout: 15)
                    Darwin.close(upstreamFD)
                    dup["tUpstreamDone"] = ChaosTime.nowNs()
                    dup["status"] = Sock.status(of: response)
                    dup["respBody"] = String(decoding: Sock.body(of: response), as: UTF8.self)
                } else { dup["status"] = -1; dup["fault"] = "upstream_refused" }
                log.write(dup)
            }
            thread.start()
        }
        record["tForward"] = ChaosTime.nowNs()
        let upstreamFD = Sock.connectLoopback(upstream)
        guard upstreamFD >= 0 else {
            record["status"] = -1; record["fault"] = "upstream_refused"; Sock.reset(fd); return
        }
        Sock.writeAll(upstreamFD, request)
        let response = Sock.readAll(upstreamFD, timeout: 15)
        Darwin.close(upstreamFD)
        record["tUpstreamDone"] = ChaosTime.nowNs()
        let status = Sock.status(of: response)
        record["status"] = status
        record["respBody"] = String(decoding: Sock.body(of: response), as: UTF8.self)
        if response.isEmpty { record["fault"] = "upstream_closed"; Sock.reset(fd); return }

        var responseFault = c.responseMode
        if responseFault == .forward, c.responseLoss > 0, responseRoll < c.responseLoss { responseFault = c.lossMode }
        if responseFault == .forward, status == 200, c.successResponseLoss > 0, successRoll < c.successResponseLoss {
            responseFault = c.lossMode
        }
        switch responseFault {
        case .reset:
            record["fault"] = "response_reset"; Sock.reset(fd); return
        case .blackhole:
            record["fault"] = "response_blackhole"; blackhole(fd, hold: c.blackholeHold); return
        case .forward: break
        }
        if responseDelay > 0 { record["responseDelay"] = responseDelay; usleep(useconds_t(responseDelay * 1e6)) }
        Sock.writeAll(fd, response)
        record["tDelivered"] = ChaosTime.nowNs()
        Darwin.close(fd)
    }
}
