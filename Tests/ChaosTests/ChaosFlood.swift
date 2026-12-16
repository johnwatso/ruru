import Darwin
import Foundation

/// Unauthenticated load generators aimed directly at the authority port.
final class Flood: @unchecked Sendable {
    private let lock = NSLock()
    private var running = true
    private var statuses: [Int: Int] = [:]
    private var connectFailures = 0
    private var resets = 0
    private var completed = 0
    private var threads = 0
    private var portValue: UInt16
    let label: String

    var port: UInt16 {
        get { lock.lock(); defer { lock.unlock() }; return portValue }
        set { lock.lock(); portValue = newValue; lock.unlock() }
    }

    private var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return running }

    /// `concurrency` threads each send complete requests back to back.
    init(label: String, port: UInt16, concurrency: Int, request: Data) {
        self.label = label
        portValue = port
        threads = concurrency
        for _ in 0..<concurrency {
            let thread = Thread { [self] in
                while isRunning {
                    let fd = Sock.connectLoopback(self.port)
                    if fd < 0 { lock.lock(); connectFailures += 1; lock.unlock(); usleep(2_000); continue }
                    Sock.writeAll(fd, request)
                    let response = Sock.readAll(fd, timeout: 6)
                    Darwin.close(fd)
                    lock.lock()
                    if response.isEmpty { resets += 1 } else { statuses[Sock.status(of: response), default: 0] += 1; completed += 1 }
                    lock.unlock()
                }
            }
            thread.start()
        }
    }

    /// Slowloris: `connections` sockets that send a partial request line and
    /// then hold the connection open until the server closes it, reconnecting
    /// immediately. Never completes a request.
    init(slowlorisPort port: UInt16, connections: Int, partial: String = "POST /v1/lease/renew HTTP/1.1\r\nHost: x\r\n") {
        label = "slowloris"
        portValue = port
        threads = connections
        for _ in 0..<connections {
            let thread = Thread { [self] in
                var buffer = [UInt8](repeating: 0, count: 1024)
                while isRunning {
                    let fd = Sock.connectLoopback(self.port)
                    if fd < 0 { lock.lock(); connectFailures += 1; lock.unlock(); usleep(2_000); continue }
                    Sock.writeAll(fd, Data(partial.utf8))
                    lock.lock(); completed += 1; lock.unlock()
                    while isRunning {
                        if Sock.waitReadable(fd, timeout: 0.25) {
                            if read(fd, &buffer, buffer.count) <= 0 { break }
                        }
                    }
                    Darwin.close(fd)
                }
            }
            thread.start()
        }
    }

    func stop() -> [String: Any] {
        lock.lock(); running = false
        let result: [String: Any] = ["label": label, "threads": threads, "completedOrOpened": completed,
                                     "connectFailures": connectFailures, "emptyOrReset": resets,
                                     "statuses": Dictionary(uniqueKeysWithValues: statuses.map { ("\($0.key)", $0.value) })]
        lock.unlock()
        usleep(300_000)
        return result
    }

    static func get(_ path: String, auth: String? = nil) -> Data {
        var text = "GET \(path) HTTP/1.1\r\nHost: 127.0.0.1\r\n"
        if let auth { text += "Authorization: Bearer \(auth)\r\n" }
        return Data((text + "\r\n").utf8)
    }

    static func post(_ path: String, body: String, auth: String? = nil) -> Data {
        var text = "POST \(path) HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\n"
        if let auth { text += "Authorization: Bearer \(auth)\r\n" }
        return Data((text + "\r\n" + body).utf8)
    }
}
