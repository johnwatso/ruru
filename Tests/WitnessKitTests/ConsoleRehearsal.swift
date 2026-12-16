import Foundation
import RuruClient
import XCTest

@testable import WitnessKit

// The optional browser rehearsal shares its disposable database with two real
// loopback clients in a separate cluster. No DNS, live settings or Keychain.
enum ConsoleRehearsal {
    static func start(store: LeaseStore) async throws -> Task<Void, Error> {
        let nodes = ["akl", "ivc"]
        let keys = try nodes.map { _ in try RuruTransferIdentity(seed: Data.entropy()) }
        let tokens = zip(nodes, keys).map { id, key in
            WitnessNodeToken(nodeID: id, token: Data.entropy().web64, transferKey: key.publicKey)
        }
        let server = try WitnessHTTPServer(
            store: store,
            services: [
                .init(
                    clusterID: "sync", token: Data.entropy().web64, nodeTokens: tokens,
                    requireLeaseSessions: true, allowsSharedToken: false)
            ])
        let port = try await server.start(port: 0)
        let clients = tokens.map { token in
            RuruLeaseClient(
                configuration: .init(
                    endpoint: URL(string: "http://127.0.0.1:\(port)")!,
                    clusterID: "sync", nodeID: token.nodeID, token: token.token))
        }
        do {
            var lease = try await clients[0].acquire()
            let initial = lease.term
            let directory = try await clients[0].relayDirectory(lease: lease)
            var samples = [Double]()
            for _ in 0..<30 {
                let begin = ContinuousClock.now
                lease = try await clients[0].renew(lease)
                samples.append(elapsed(begin))
                XCTAssertEqual(lease.term, initial)
                try await Task.sleep(for: .milliseconds(40))
            }
            report("before browser", samples)
            let first = lease
            return Task {
                defer { Task { await server.stop() } }
                var grant = first
                var loaded = [Double]()
                var transfers = 0
                while !Task.isCancelled {
                    // Never interrupt an in-flight request when the browser ends.
                    let send = loaded.count.isMultiple(of: 5)
                    let task = Task { [grant, transfers] in
                        let begin = ContinuousClock.now
                        let next = try await clients[0].renew(grant)
                        let latency = elapsed(begin)
                        if send {
                            let payload = Data(repeating: UInt8(truncatingIfNeeded: transfers), count: 8192)
                            let id = try await clients[0].publish(
                                payload, to: "ivc", using: keys[0], directory: directory, lease: next)
                            let result = try await clients[1].receive(using: keys[1], directory: directory)
                            let item = try XCTUnwrap(result)
                            XCTAssertTrue(item.payload == payload)
                            XCTAssertEqual(item.id, id)
                            try await clients[1].acknowledge(item)
                            let refreshed = try await clients[0].relayDirectory(lease: next)
                            XCTAssertEqual(refreshed.receipts["ivc"], id)
                        }
                        return (next, latency)
                    }
                    let (renewal, latency) = try await task.value
                    if send { transfers += 1 }
                    grant = renewal
                    XCTAssertTrue(grant.isValid)
                    XCTAssertEqual(grant.term, initial)
                    loaded.append(latency)
                    try? await Task.sleep(for: .milliseconds(100))
                }
                report("with browser", loaded)
                print("Ruru rehearsal verified transfers \(transfers)")
                XCTAssertGreaterThan(transfers, 0)
            }
        } catch {
            await server.stop()
            throw error
        }
    }

    private static func elapsed(_ start: ContinuousClock.Instant) -> Double {
        let value = start.duration(to: .now).components
        return Double(value.seconds) * 1000 + Double(value.attoseconds) / 1e15
    }

    private static func report(_ phase: String, _ samples: [Double]) {
        let sorted = samples.sorted()
        guard let max = sorted.last else { return }
        let p95 = sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
        print("Ruru rehearsal \(phase) renewals \(samples.count) p95 \(p95) ms max \(max) ms")
    }
}
