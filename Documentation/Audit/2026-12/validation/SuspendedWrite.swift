import Darwin
import Foundation
import RuruClient
import WitnessKit

/// Compile with SwiftBot's actual transport sources, never the app entry point.
/// The only suspended process is this fixture's own child.
@main
struct SuspendedWrite {
    enum Failure: Error { case badInput, noRequest, suspension, expiredSuccess, takeover, replay }
    static let cluster = "isolated-suspension"

    static func main() async {
        do {
            if CommandLine.arguments.count == 1 { try await exercise() }
            else { try await send() }
        } catch {
            print("FAIL \(error)")
            exit(1)
        }
    }

    static func send() async throws {
        guard CommandLine.arguments.count == 3, let authority = UInt16(CommandLine.arguments[1]),
              let receiver = UInt16(CommandLine.arguments[2]), let token = readLine() else { throw Failure.badInput }
        let endpoint = URL(string: "http://127.0.0.1:\(authority)")!
        let client = RuruLeaseClient(configuration: .init(endpoint: endpoint, clusterID: cluster, nodeID: "a", token: token))
        let lease = try await client.acquire(minimumTerm: 0)
        let gate = DiscordWritePermit()
        gate.update(enabled: true, deadline: lease.deadline)
        let transport = DiscordRESTTransport(session: URLSession(configuration: .ephemeral),
                                             limiter: DiscordRateLimiter(), writePermit: gate)
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(receiver)/messages")!)
        request.httpMethod = "POST"
        request.httpBody = Data("term=\(lease.term)".utf8)
        do {
            _ = try await transport.perform(request)
            throw Failure.expiredSuccess
        } catch is CancellationError {
        } catch let error as URLError where [.cancelled, .timedOut].contains(error.code) {}
        await gate.drain()
        guard ContinuousClock.now >= lease.deadline, (try? gate.capture()) == nil else { throw Failure.expiredSuccess }
        print("Old sender rejected completion and drained pending writes")
    }

    static func exercise() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LeaseStore(databaseURL: folder.appendingPathComponent("leases.duckdb"))
        let token = UUID().uuidString + UUID().uuidString
        let service = WitnessServiceCredential(clusterID: cluster, token: token, leaseSeconds: 10)
        let server = try WitnessHTTPServer(store: store, services: [service])
        let authority = try await server.start(bindAddress: "127.0.0.1", port: 0)
        let (listener, port) = Sock.listenLoopback()
        defer { close(listener) }
        let child = Process(), input = Pipe()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = [String(authority), String(port)]
        child.standardInput = input
        try child.run()
        defer {
            if child.isRunning {
                kill(child.processIdentifier, SIGCONT)
                child.terminate()
            }
        }
        try input.fileHandleForWriting.write(contentsOf: Data((token + "\n").utf8))
        try input.fileHandleForWriting.close()
        guard Sock.waitReadable(listener, timeout: 8) else { throw Failure.noRequest }
        let socket = accept(listener, nil, nil)
        guard socket >= 0 else { throw Failure.noRequest }
        defer { close(socket) }
        Sock.noSigPipe(socket)
        guard let request = Sock.readRequest(socket, timeout: 2), Sock.body(of: request) == Data("term=1".utf8)
        else { throw Failure.noRequest }
        guard child.isRunning, kill(child.processIdentifier, SIGSTOP) == 0 else { throw Failure.suspension }
        let standby = LeaseRequest(clusterID: cluster, nodeID: "b", term: 1,
                                   instanceID: UUID().uuidString, leaseID: UUID().uuidString)
        guard await store.apply(.acquire, request: standby, leaseDuration: 10).status == 409 else { throw Failure.takeover }
        try await Task.sleep(for: .milliseconds(10_200))
        let result = await store.apply(.acquire, request: standby, leaseDuration: 10)
        let grant = try JSONDecoder().decode(LeaseGrant.self, from: result.body)
        guard grant.term == 2, grant.ownerNodeID == "b" else { throw Failure.takeover }
        // Negative control. The receiver already has the bytes and can still
        // act on term 1 even though B owns term 2. It replies with success.
        let response = "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: 2\r\n\r\nOK"
        guard Sock.writeAll(socket, Data(response.utf8)) else { throw Failure.noRequest }
        print("Unfenced receiver could accept term 1 after takeover by term 2")
        guard kill(child.processIdentifier, SIGCONT) == 0 else { throw Failure.suspension }
        let limit = ContinuousClock.now + .seconds(5)
        while child.isRunning, ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(50)) }
        guard !child.isRunning, child.terminationStatus == 0 else { throw Failure.expiredSuccess }
        guard !Sock.waitReadable(listener, timeout: 0.2) else { throw Failure.replay }
        await server.stop()
        print("PASS one POST, no stale success or replay")
    }
}
