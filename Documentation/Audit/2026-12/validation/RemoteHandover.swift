import Foundation
import WitnessKit

/// Two-machine lease rehearsal. Exchange only synthetic lease requests over
/// SSH stdin/stdout. No port forwarding, service credentials or live app.
/// A runs on the initiating Mac. The authority and B run on the SSH host.
@main
struct RemoteHandover {
    enum Failure: Error { case usage, protocolError, conflict }
    static let cluster = "isolated-handover"

    struct Message: Codable {
        let action: LeaseAction
        let request: LeaseRequest
    }

    static func main() async {
        do {
            let args = CommandLine.arguments
            if args.count == 2, args[1] == "serve" { try await serve() }
            else if args.count == 3 { try await exercise(host: args[1], directory: args[2]) }
            else { throw Failure.usage }
        } catch {
            FileHandle.standardError.write(Data("Handover failed: \(error)\n".utf8))
            exit(1)
        }
    }

    static func serve() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try LeaseStore(databaseURL: root.appendingPathComponent("leases.duckdb"))
        let standby = LeaseRequest(clusterID: cluster, nodeID: "b", term: 1,
                                   instanceID: UUID().uuidString, leaseID: UUID().uuidString)
        func reply(_ value: String) {
            print(value)
            fflush(stdout)
        }
        reply("ready")
        while let line = readLine() {
            if line == "takeover" {
                guard await store.apply(.acquire, request: standby, leaseDuration: 10).status == 409 else {
                    throw Failure.conflict
                }
                let begin = ContinuousClock.now
                while begin.duration(to: .now) < .seconds(13) {
                    try await Task.sleep(for: .milliseconds(200))
                    let result = await store.apply(.acquire, request: standby, leaseDuration: 10)
                    if result.status == 409 { continue }
                    let grant = try JSONDecoder().decode(LeaseGrant.self, from: result.body)
                    guard grant.term == 2, grant.ownerNodeID == "b" else { throw Failure.conflict }
                    reply("b 2")
                    break
                }
                guard try await store.status(for: cluster).lease?.ownerNodeID == "b" else { throw Failure.conflict }
            } else {
                let message = try JSONDecoder().decode(Message.self, from: Data(line.utf8))
                guard message.request.nodeID == "a", message.request.clusterID == cluster else { throw Failure.protocolError }
                let result = await store.apply(message.action, request: message.request, leaseDuration: 10)
                if result.status == 409 { reply("denied"); continue }
                let grant = try JSONDecoder().decode(LeaseGrant.self, from: result.body)
                guard grant.term == 1, grant.ownerNodeID == "a", grant.leaseSessions == true else { throw Failure.conflict }
                reply("a 1")
            }
        }
    }

    static func exercise(host: String, directory: String) async throws {
        guard host.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9.-]*$"#, options: .regularExpression) != nil,
              directory.range(of: #"^/private/tmp/RuruValidation\.[a-zA-Z0-9]+$"#, options: .regularExpression) != nil else {
            throw Failure.usage
        }
        let child = Process(), input = Pipe(), output = Pipe()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        child.arguments = ["-T", "-oBatchMode=yes", "-oStrictHostKeyChecking=yes", "-oConnectTimeout=12",
                           "-oServerAliveInterval=5", "-oServerAliveCountMax=2", host, directory + "/handover-x86_64 serve"]
        child.standardInput = input
        child.standardOutput = output
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        func exchange(_ request: String?, _ expected: String) throws {
            if let request { try input.fileHandleForWriting.write(contentsOf: Data((request + "\n").utf8)) }
            for byte in (expected + "\n").utf8 {
                guard try output.fileHandleForReading.read(upToCount: 1)?.first == byte else { throw Failure.protocolError }
            }
        }
        try exchange(nil, "ready")
        let instance = UUID().uuidString, secret = UUID().uuidString
        func send(_ action: LeaseAction, _ expected: String) throws {
            let message = Message(action: action, request: LeaseRequest(clusterID: cluster, nodeID: "a",
                term: action == .acquire ? 0 : 1, instanceID: instance, leaseID: secret))
            try exchange(String(decoding: JSONEncoder().encode(message), as: UTF8.self), expected)
        }
        try send(.acquire, "a 1")
        let start = ContinuousClock.now
        try send(.renew, "a 1")
        let latency = start.duration(to: .now)
        guard latency < .seconds(9) else { throw Failure.conflict }
        try exchange("takeover", "b 2")
        let elapsed = start.duration(to: .now)
        guard elapsed >= .seconds(10) else { throw Failure.conflict }
        try send(.renew, "denied")
        try input.fileHandleForWriting.close()
        child.waitUntilExit()
        guard child.terminationStatus == 0 else { throw Failure.protocolError }
        print("PASS A=1 B=2 renewal=\(latency) takeover=\(elapsed) stale-renewal=denied")
    }
}
