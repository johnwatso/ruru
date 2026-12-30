import Darwin
import Foundation
import XCTest

/// Seeded random fault schedules over several minutes. The schedule (not the
/// OS thread interleaving) is reproducible from the seed; every action is
/// logged to orchestrator.jsonl.
final class ChaosRandomizedTests: ChaosBase {
    func runRandom(_ name: String, seed: UInt64, lease: Double, duration: Double, suspend: Bool, authorityFaults: Bool) async throws {
        let env = try env(name, seed: seed, lease: lease)
        let labels = ["A", "B", "C"]
        var live: [String: String] = [:]   // label -> instance
        for label in labels { live[label] = try env.startParticipant(label, effectMs: suspend ? 120 : 5, periodMs: 30) }
        var rng = SeededRNG(seed: seed)
        var pending: [(at: Int64, name: String, run: () throws -> Void)] = []
        var suspended: Set<String> = []
        let start = ChaosTime.nowNs()
        var next = start + Int64(2e9)
        var actions: [String: Int] = [:]
        func later(_ seconds: Double, _ name: String, _ run: @escaping () throws -> Void) {
            pending.append((ChaosTime.nowNs() + Int64(seconds * 1e9), name, run))
        }
        while s(start, ChaosTime.nowNs()) < duration {
            let now = ChaosTime.nowNs()
            for job in pending where job.at <= now { try job.run(); env.mark("scheduled", ["job": job.name]) }
            pending.removeAll { $0.at <= now }
            if now >= next {
                next = now + Int64(Double.random(in: 1.5...5, using: &rng) * 1e9)
                let label = labels.randomElement(using: &rng)!
                let roll = Double.random(in: 0..<1, using: &rng)
                let length = Double.random(in: 2...15, using: &rng)
                var action = ""
                switch roll {
                case ..<0.14:
                    let mode: FaultMode = Bool.random(using: &rng) ? .blackhole : .reset
                    action = "partition-\(mode.rawValue)"
                    env.proxy(label).configure { $0.requestMode = mode }
                    later(length, "heal-\(label)") { env.proxy(label).reset() }
                case ..<0.24:
                    let mode: FaultMode = Bool.random(using: &rng) ? .blackhole : .reset
                    action = "responses-lost-\(mode.rawValue)"
                    env.proxy(label).configure { $0.responseMode = mode }
                    later(length, "heal-\(label)") { env.proxy(label).reset() }
                case ..<0.36:
                    let p = Double.random(in: 0.1...0.5, using: &rng)
                    action = "loss-\(String(format: "%.2f", p))"
                    env.proxy(label).configure { $0.requestLoss = p; $0.responseLoss = p; $0.successResponseLoss = p / 2 }
                    later(length, "heal-\(label)") { env.proxy(label).reset() }
                case ..<0.48:
                    let d = Double.random(in: 0.2...(lease / 3), using: &rng)
                    action = "latency-\(String(format: "%.2f", d))"
                    env.proxy(label).configure { $0.requestDelay = 0...d; $0.responseDelay = 0...d }
                    later(length, "heal-\(label)") { env.proxy(label).reset() }
                case ..<0.58:
                    action = "duplicate-reorder"
                    env.proxy(label).configure { $0.duplicateProbability = 0.6; $0.duplicateDelay = 0...8; $0.requestDelay = 0...1 }
                    later(length, "heal-\(label)") { env.proxy(label).reset() }
                case ..<0.70:
                    action = "crash"
                    if let instance = live[label], !suspended.contains(instance) {
                        env.signal(instance, SIGKILL)
                        live[label] = nil
                        later(Double.random(in: 0.5...5, using: &rng), "restart-\(label)") { live[label] = try env.startParticipant(label, effectMs: suspend ? 120 : 5, periodMs: 30) }
                    }
                case ..<0.78:
                    action = "graceful-stop-owner"
                    if let owner = env.currentOwners().first, !suspended.contains(owner) {
                        let ownerLabel = self.label(owner)
                        env.stopGracefully(owner)
                        live[ownerLabel] = nil
                        later(1, "restart-\(ownerLabel)") { live[ownerLabel] = try env.startParticipant(ownerLabel, effectMs: suspend ? 120 : 5, periodMs: 30) }
                    }
                case ..<0.88:
                    if suspend, let instance = live[label], !suspended.contains(instance) {
                        action = "sigstop"
                        env.signal(instance, SIGSTOP)
                        suspended.insert(instance)
                        later(Double.random(in: 1...(lease * 1.5), using: &rng), "sigcont-\(instance)") {
                            env.signal(instance, SIGCONT); suspended.remove(instance)
                        }
                    } else { action = "noop" }
                case ..<0.94:
                    if authorityFaults {
                        action = "authority-sigkill"
                        env.signalAuthority(SIGKILL)
                        XCTAssertTrue(try env.startAuthority())
                    } else { action = "noop" }
                default:
                    if authorityFaults {
                        action = "authority-reopen"
                        env.command("reopen")
                    } else { action = "noop" }
                }
                actions[action, default: 0] += 1
                env.mark("action", ["action": action, "label": label])
            }
            await env.sleep(0.05)
        }
        for instance in suspended { env.signal(instance, SIGCONT) }
        for proxy in env.proxies.values { proxy.reset() }
        env.mark("heal_all")
        _ = await env.waitForOwner(timeout: lease * 3)
        await env.sleep(3)
        env.extra["actions"] = actions
        let a = env.finish()
        XCTAssertFalse(a.effects.isEmpty, "Local fencing must still allow valid work")
        assertSafe(a, fencedToo: !suspend, unfencedToo: !suspend)
        print("26 \(name) actions=\(actions) transitions=\(a.transitions) stale=\(a.fencedRejected) concurrent=\(a.unfencedConcurrentPairs) noOwner=\(a.summary()["noOwnerTimeS"]!)")
        let data = try JSONSerialization.data(withJSONObject: env.extra, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: env.logDir.appendingPathComponent("extra.json"))
    }

    /// Hold the only worker immediately before its second commit. No successor
    /// can rescue a term-only receiver by delivering a higher term first.
    func test26dLocalCommitRefusesExpiredWorkBeforeAnySuccessor() async throws {
        let env = try env("26d-local-commit-after-pause", seed: 304)
        let worker = try env.startParticipant("A", pauseBeforeCommit: true)
        let journal = env.logDir.appendingPathComponent("p-\(worker).jsonl")
        let limit = ContinuousClock.now + .seconds(12)
        while ContinuousClock.now < limit {
            if ChaosEnv.readJSONL(journal).contains(where: { $0["ev"] as? String == "pause_before_commit" }) { break }
            await env.sleep(0.05)
        }
        await env.sleep(11)
        env.signal(worker, SIGCONT)
        await env.sleep(2)
        let a = env.finish()
        assertSafe(a)
        XCTAssertGreaterThan(a.localCommitRefusals, 0)
        XCTAssertGreaterThan(a.effects.count, 0)
        XCTAssertEqual(a.effectsAfterDeadline, 0)
        let events = try XCTUnwrap(a.participantEvents[worker])
        let paused = try XCTUnwrap(events.first { $0["ev"] as? String == "pause_before_commit" })
        let begin = try XCTUnwrap(paused["begin"] as? NSNumber)
        let rejected = try XCTUnwrap(events.first { ($0["ev"] as? String) == "commit_refused" && ($0["begin"] as? NSNumber) == begin })
        let deadline = try XCTUnwrap(rejected["deadline"] as? NSNumber)
        let time = try XCTUnwrap(rejected["t"] as? NSNumber)
        XCTAssertLessThan(begin.int64Value, deadline.int64Value)
        XCTAssertGreaterThanOrEqual(time.int64Value, deadline.int64Value)
        XCTAssertFalse(a.effects.contains { $0.begin == begin.int64Value })
    }

    func test26aRandomized10sWithSuspendAndAuthorityFaults() async throws {
        try await runRandom("26a-random-seed101-lease10", seed: 101, lease: 10, duration: 300, suspend: true, authorityFaults: true)
    }

    func test26bRandomized10sNetworkAndCrashOnly() async throws {
        try await runRandom("26b-random-seed202-lease10-nosuspend", seed: 202, lease: 10, duration: 180, suspend: false, authorityFaults: true)
    }

    func test26cRandomized30s() async throws {
        try await runRandom("26c-random-seed303-lease30", seed: 303, lease: 30, duration: 240, suspend: true, authorityFaults: true)
    }
}
