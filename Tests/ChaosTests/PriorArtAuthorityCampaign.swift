import Foundation
import XCTest
@testable import WitnessKit

// Standalone audit fixture. Append to an existing WitnessKitTests source in
// a disposable checkout. No app model, Keychain, host network or real database.
final class AuthorityCampaign: XCTestCase {
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var time = 0.0
        func read() -> Double { lock.withLock { time } }
        func tick() { lock.withLock { time += 1 } }
    }

    private struct Participant {
        var term: Int64 = 0
        var until = 0.0
    }

    private struct Delayed {
        let participant: Int
        let sent: Double
        let arrival: Double
        let grant: LeaseGrant
        let generation: Int
    }

    func testSeededPartitionsAndRecovery() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("leases.duckdb")
        let clock = Clock()
        var store: LeaseStore? = try LeaseStore(databaseURL: url, clock: clock.read)
        let names = ["north", "south", "west"]
        var participants = names.map { _ in Participant() }
        var generations = [0, 0, 0]
        var pending = [Delayed]()
        var seed: UInt64 = 20261213
        func draw(_ limit: UInt64) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 32) % limit)
        }
        var ownerByTerm = [Int64: String]()
        var lastTerm: Int64 = 0
        var latencies = [Double]()
        var observations = 0
        var workingTicks = 0
        var drops = 0
        func verify(_ now: Double) {
            let active = participants.indices.filter { participants[$0].until > now }
            XCTAssertLessThanOrEqual(active.count, 1, "overlap at simulated second \(now)")
            observations += 1
        }

        for tick in 0..<1200 {
            clock.tick()
            let now = clock.read()
            if [190, 194, 720].contains(tick) {
                store = nil
                store = try LeaseStore(databaseURL: url, clock: clock.read)
            }
            if [100, 490, 800].contains(tick) {
                let affected = tick == 490 ? Array(names.indices) : [draw(3)]
                for i in affected {
                    generations[i] += 1
                    participants[i] = Participant()
                }
            }
            for reply in pending.filter({ $0.arrival == now }) {
                let i = reply.participant
                guard reply.generation == generations[i], reply.grant.term >= participants[i].term else { continue }
                participants[i].term = reply.grant.term
                // Model a conservative client which times from request start.
                participants[i].until = reply.sent + reply.grant.expiresInSeconds - 1
                verify(now)
            }
            pending.removeAll { $0.arrival <= now }
            let shift = draw(3)
            for offset in names.indices {
                let i = (offset + shift) % names.count
                if (260..<300).contains(tick) || (i == 0 && (400..<470).contains(tick)) || draw(5) == 0 { continue }
                guard !pending.contains(where: { $0.participant == i }) else { continue }
                let p = participants[i]
                let action: LeaseAction = p.until > now ? .renew : .acquire
                if action == .renew && p.until - now > 5 { continue }
                let began = DispatchTime.now().uptimeNanoseconds
                let reply = await store!.apply(action, request: .init(clusterID: "audit", nodeID: names[i], term: p.term), leaseDuration: 10)
                let elapsed = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6
                guard reply.status == 200 else {
                    XCTAssertTrue([409, 503].contains(reply.status))
                    continue
                }
                if action == .renew { latencies.append(elapsed) }
                let grant = try JSONDecoder().decode(LeaseGrant.self, from: reply.body)
                XCTAssertEqual(grant.ownerNodeID, names[i])
                XCTAssertGreaterThanOrEqual(grant.term, lastTerm)
                lastTerm = grant.term
                if let known = ownerByTerm[grant.term] { XCTAssertEqual(known, names[i]) }
                ownerByTerm[grant.term] = names[i]
                if draw(6) == 0 { drops += 1; continue }
                pending.append(Delayed(participant: i, sent: now, arrival: now + Double(1 + draw(12)),
                                       grant: grant, generation: generations[i]))
            }
            verify(now)
            if participants.contains(where: { $0.until > now }) { workingTicks += 1 }
        }
        latencies.sort()
        XCTAssertGreaterThan(latencies.count, 5)
        XCTAssertGreaterThan(ownerByTerm.count, 5)
        print("campaign ticks=1200 checks=\(observations) usableTicks=\(workingTicks) terms=\(ownerByTerm.count) droppedSuccesses=\(drops) renewals=\(latencies.count) p50ms=\(latencies[latencies.count/2]) p95ms=\(latencies[latencies.count*95/100]) maxms=\(latencies.last!)")
    }

    func testRealClockTakeover() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try LeaseStore(databaseURL: directory.appendingPathComponent("leases.duckdb"))
        let start = ContinuousClock.now
        let first = await store.apply(.acquire, request: .init(clusterID: "audit", nodeID: "a", term: 0), leaseDuration: 10)
        XCTAssertEqual(first.status, 200)
        var conflicts = 0
        repeat {
            let reply = await store.apply(.acquire, request: .init(clusterID: "audit", nodeID: "b", term: 0), leaseDuration: 10)
            if reply.status == 200 {
                let duration = start.duration(to: .now)
                XCTAssertGreaterThanOrEqual(duration, .seconds(10))
                print("real-clock takeover \(duration) deniedPolls=\(conflicts)")
                return
            }
            XCTAssertEqual(reply.status, 409)
            conflicts += 1
            try await Task.sleep(for: .milliseconds(150))
        } while start.duration(to: .now) < .seconds(20)
        XCTFail("standby did not acquire")
    }
}
