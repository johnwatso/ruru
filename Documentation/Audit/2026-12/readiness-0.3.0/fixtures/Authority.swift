import Foundation
import WitnessKit
import RuruClient

// Disposable fixture for the two-coordinator XCTest. Only the port and test actions cross files.
@main struct Authority {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let store = try LeaseStore(databaseURL: root.appendingPathComponent("test.duckdb"))
        let nodes = try ["akl", "ivc"].enumerated().map { i, id in
            let key = try RuruTransferIdentity(seed: Data(repeating: UInt8(11+i), count: 32))
            return WitnessNodeToken(nodeID: id, token: String(repeating: id, count: 20), transferKey: key.publicKey)
        }
        let server = try WitnessHTTPServer(store: store, services: [
            .init(clusterID: "bot", token: String(repeating: "s", count: 40), nodeTokens: nodes,
                  leaseSeconds: 60, requireLeaseSessions: true, allowsSharedToken: false)
        ])
        var control = try await store.setControl(.init(priority: ["akl", "ivc"]), for: "bot", operationID: UUID())
        let port = try await server.start(bindAddress: "127.0.0.1", port: 0)
        func signal(_ name: String, _ text: String = "OK") throws {
            try Data(text.utf8).write(to: root.appendingPathComponent(name), options: .atomic)
        }
        try signal("port", String(port))
        for action in ["transfer", "stop", "done"] {
            let end = ContinuousClock.now + .seconds(120)
            while !FileManager.default.fileExists(atPath: root.appendingPathComponent(action).path) {
                if ContinuousClock.now > end { throw CocoaError(.fileReadUnknown) }
                try await Task.sleep(for: .milliseconds(50))
            }
            if action == "transfer" {
                try await store.requestTransfer(cluster: "bot", to: "ivc", revision: control.revision)
            } else if action == "stop" {
                guard let current = await store.serviceControls()["bot"] else { throw CocoaError(.fileReadUnknown) }
                control = current
                control.running = false
                control = try await store.setControl(control, for: "bot", operationID: UUID())
            }
            try signal(action + ".ok")
        }
        await server.stop()
    }
}
