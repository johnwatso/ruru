import Darwin
import Foundation
import XCTest

/// Floods, concurrency, failover cycling.
final class ChaosLoadTests: ChaosBase {
    private func window(_ a: ChaosAnalysis, proxy: String, from: Int64, to: Int64) -> [String: Any] {
        var server: [Double] = [], client: [Double] = []
        var failures = 0, total = 0
        var failureKinds: [String: Int] = [:]
        for r in a.proxyRecords where r["proxy"] as? String == proxy && r["dup"] == nil {
            guard let path = r["path"] as? String, path == "/v1/lease/renew" || path == "/v1/lease/acquire",
                  let accept = (r["tAccept"] as? NSNumber)?.int64Value, accept >= from, accept <= to else { continue }
            if path == "/v1/lease/renew" { total += 1 }
            let status = (r["status"] as? NSNumber)?.intValue ?? -9
            if path == "/v1/lease/renew" {
                if status == 200, let f = (r["tForward"] as? NSNumber)?.int64Value, let d = (r["tUpstreamDone"] as? NSNumber)?.int64Value {
                    server.append(Double(d - f) / 1e6)
                    if let delivered = (r["tDelivered"] as? NSNumber)?.int64Value { client.append(Double(delivered - accept) / 1e6) }
                } else {
                    failures += 1
                    failureKinds["\(status)/\(r["fault"] as? String ?? "")", default: 0] += 1
                }
            }
        }
        return ["renewServer": latencySummary(server), "renewClient": latencySummary(client),
                "renewFailures": failures, "renewTotal": total, "failureKinds": failureKinds]
    }

    func runFlood(_ name: String, lease: Double = 10, duration: Double = 30, make: (ChaosEnv) -> [Flood]) async throws {
        let env = try env(name, seed: 24, lease: lease)
        let owner = try env.startParticipant("A")
        _ = await env.waitForOwner(timeout: 10)
        try env.startParticipant("B")
        await env.sleep(10)
        let baselineFrom = env.startedNs, floodStart = ChaosTime.nowNs()
        let authoritySampler = ResourceSampler(pid: env.authority!.processIdentifier)
        let selfSampler = ResourceSampler(pid: getpid())
        env.mark("flood_start")
        let floods = make(env)
        await env.sleep(duration)
        let floodStats = floods.map { $0.stop() }
        let floodEnd = ChaosTime.nowNs()
        env.mark("flood_end")
        let authorityResources = authoritySampler.stop(), selfResources = selfSampler.stop()
        let recovered = await env.waitForOwner(timeout: lease * 3)
        env.extra["recoveryAfterFloodS"] = recovered.map { _ in s(floodEnd, ChaosTime.nowNs()) } ?? -1
        await env.sleep(5)
        let a = env.finish()
        assertSafe(a)
        let during = a.validTime(of: owner, from: floodStart, to: floodEnd) / s(floodStart, floodEnd)
        let anyone = a.validTime(from: floodStart, to: floodEnd) / s(floodStart, floodEnd)
        var extra: [String: Any] = [
            "flood": floodStats, "authorityResources": authorityResources, "testProcessResources": selfResources,
            "baseline": window(a, proxy: "A", from: baselineFrom, to: floodStart),
            "duringFlood": window(a, proxy: "A", from: floodStart, to: floodEnd),
            "originalOwnerValidPctDuringFlood": 100 * during, "anyOwnerValidPctDuringFlood": 100 * anyone,
            "transitions": a.transitions, "ownershipLosses": a.ownershipLosses, "maxNoOwnerGapS": a.maxGapSeconds,
            "floodSeconds": duration, "leaseSeconds": lease,
        ]
        for (k, v) in env.extra { extra[k] = v }
        let data = try JSONSerialization.data(withJSONObject: extra, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: env.logDir.appendingPathComponent("flood.json"))
        print("24 \(name) ownerValid=\(100 * during)% anyValid=\(100 * anyone)% during=\(extra["duringFlood"]!) auth=\(authorityResources) floods=\(floodStats)")
        // SEC-N-03/04 (0.2.1): unauthenticated or idle traffic never costs the
        // owner its lease. 0.2.0 lost ownership under 24a, 24e-32 and 24e-64.
        XCTAssertEqual(a.transitions, 0, "\(name): ownership changed during the flood")
        XCTAssertEqual(a.ownershipLosses, 0, "\(name): the owner lost its lease during the flood")
        XCTAssertGreaterThan(during, 0.95, "\(name): owner valid only \(100 * during)% of the flood")
    }

    func test24aHealthFlood() async throws {
        try await runFlood("24a-flood-health") { [Flood(label: "health", port: $0.authorityPort, concurrency: 64, request: Flood.get("/health"))] }
    }

    func test24bUnauthenticatedLeaseFlood() async throws {
        try await runFlood("24b-flood-unauth-renew") {
            [Flood(label: "unauth", port: $0.authorityPort, concurrency: 64,
                   request: leaseRequest("renew", node: "A", term: 1, token: "attacker-token-attacker-token-attacker-00"))]
        }
    }

    func test24cWebPathFlood() async throws {
        try await runFlood("24c-flood-web") { [Flood(label: "web", port: $0.authorityPort, concurrency: 64, request: Flood.get("/web/index.html"))] }
    }

    func test24dCoordinationFlood() async throws {
        try await runFlood("24d-flood-coordination") {
            [Flood(label: "coordination", port: $0.authorityPort, concurrency: 64, request: Flood.get("/v1/coordination/capabilities"))]
        }
    }

    func test24eSlowloris() async throws {
        try await runFlood("24e-slowloris-64") { [Flood(slowlorisPort: $0.authorityPort, connections: 64)] }
        try await runFlood("24e-slowloris-24") { [Flood(slowlorisPort: $0.authorityPort, connections: 24)] }
        try await runFlood("24e-slowloris-32") { [Flood(slowlorisPort: $0.authorityPort, connections: 32)] }
    }

    func test24fSlowloris30sLease() async throws {
        try await runFlood("24f-slowloris-64-lease30", lease: 30, duration: 60) { [Flood(slowlorisPort: $0.authorityPort, connections: 64)] }
    }

    func test24gMixedFlood() async throws {
        try await runFlood("24g-flood-mixed") {
            [Flood(label: "health", port: $0.authorityPort, concurrency: 24, request: Flood.get("/health")),
             Flood(label: "unauth", port: $0.authorityPort, concurrency: 24, request: leaseRequest("acquire", node: "X", token: "attacker-token-attacker-token-attacker-00")),
             Flood(label: "web", port: $0.authorityPort, concurrency: 8, request: Flood.get("/")),
             Flood(label: "coordination", port: $0.authorityPort, concurrency: 8, request: Flood.get("/v1/coordination/capabilities"))]
        }
    }

    /// Hundreds of simultaneous acquires from distinct nodes over real HTTP.
    func test23ConcurrentAcquires() async throws {
        let env = try env("23-concurrent-acquires", seed: 23)
        let sampler = ResourceSampler(pid: env.authority!.processIdentifier, interval: 0.2)
        var rounds: [[String: Any]] = []
        var previousTerm: Int64 = 0
        for round in 0..<6 {
            let count = 400
            let gate = NSCondition()
            final class Box: @unchecked Sendable { var open = false; var results: [(Int, String?, Int64?, Double)] = [] }
            let box = Box()
            let lock = NSLock()
            let done = DispatchGroup()
            for i in 0..<count {
                done.enter()
                let request = leaseRequest("acquire", node: "n\(round)-\(i)")
                let port = env.authorityPort
                let thread = Thread {
                    gate.lock(); while !box.open { gate.wait() }; gate.unlock()
                    let start = ChaosTime.nowNs()
                    let reply = directHTTP(port, request, timeout: 10)
                    let json = (try? JSONSerialization.jsonObject(with: reply.body)) as? [String: Any]
                    lock.lock()
                    box.results.append((reply.status, json?["ownerNodeID"] as? String, (json?["term"] as? NSNumber)?.int64Value,
                                    Double(ChaosTime.nowNs() - start) / 1e6))
                    lock.unlock()
                    done.leave()
                }
                thread.stackSize = 256 * 1024
                thread.start()
            }
            usleep(200_000)
            gate.lock(); box.open = true; gate.broadcast(); gate.unlock()
            done.wait()
            let results = box.results
            let grants = results.filter { $0.0 == 200 }
            let owners = Set(grants.compactMap { $0.1 })
            var statuses: [String: Int] = [:]
            for r in results { statuses["\(r.0)", default: 0] += 1 }
            let term = grants.compactMap { $0.2 }.max() ?? 0
            XCTAssertEqual(owners.count, 1, "round \(round): \(owners.count) owners")
            XCTAssertGreaterThan(term, previousTerm)
            previousTerm = term
            rounds.append(["round": round, "requests": count, "statuses": statuses, "owners": owners.count, "term": term,
                           "latency": latencySummary(results.filter { $0.0 > 0 }.map { $0.3 })])
            if let owner = owners.first { _ = directHTTP(env.authorityPort, leaseRequest("release", node: owner, term: term)) }
        }
        env.extra["rounds"] = rounds
        env.extra["authorityResources"] = sampler.stop()
        let a = env.finish()
        assertSafe(a)
        let data = try JSONSerialization.data(withJSONObject: env.extra, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: env.logDir.appendingPathComponent("extra.json"))
        print("23 \(rounds)")
    }

    /// 120 graceful failover/failback cycles (release-based handover).
    func test25GracefulFailoverCycles() async throws {
        let env = try env("25-failover-cycles-graceful", seed: 25)
        try env.startParticipant("A", retryMs: 100)
        _ = await env.waitForOwner(timeout: 10)
        try env.startParticipant("B", retryMs: 100)
        var handovers: [Double] = []
        for _ in 0..<120 {
            guard let (owner, _) = await env.waitForOwner(timeout: 20) else { XCTFail("no owner"); break }
            await env.sleep(0.3)
            let t = ChaosTime.nowNs()
            env.stopGracefully(owner)
            guard await env.waitForOwner(excluding: [owner], timeout: 20) != nil else { XCTFail("no handover"); break }
            handovers.append(s(t, ChaosTime.nowNs()))
            try env.startParticipant(label(owner), retryMs: 100)
        }
        env.extra["cycles"] = handovers.count
        env.extra["handoverS"] = ["p50": percentile(handovers, 50) ?? -1, "p95": percentile(handovers, 95) ?? -1,
                                  "max": handovers.max() ?? -1, "min": handovers.min() ?? -1]
        let a = env.finish()
        assertSafe(a)
        XCTAssertGreaterThanOrEqual(a.transitions, 100)
        print("25 handovers \(env.extra["handoverS"]!) transitions=\(a.transitions) oscillations=\(a.oscillations)")
    }

    /// Crash-based failover/failback cycles (SIGKILL, no release).
    func test25bCrashFailoverCycles() async throws {
        let env = try env("25b-failover-cycles-crash", seed: 251)
        try env.startParticipant("A")
        _ = await env.waitForOwner(timeout: 10)
        try env.startParticipant("B")
        var failovers: [Double] = []
        var rng = SeededRNG(seed: 251)
        for _ in 0..<15 {
            guard let (owner, _) = await env.waitForOwner(timeout: 30) else { XCTFail("no owner"); break }
            await env.sleep(Double.random(in: 0.2...3.2, using: &rng))
            let t = ChaosTime.nowNs()
            env.signal(owner, SIGKILL)
            guard await env.waitForOwner(excluding: [owner], timeout: 30) != nil else { XCTFail("no failover"); break }
            failovers.append(s(t, ChaosTime.nowNs()))
            try env.startParticipant(label(owner))
        }
        env.extra["failovers"] = failovers
        env.extra["failoverS"] = ["p50": percentile(failovers, 50) ?? -1, "p95": percentile(failovers, 95) ?? -1,
                                  "max": failovers.max() ?? -1, "min": failovers.min() ?? -1]
        let a = env.finish()
        assertSafe(a)
        print("25b failover \(env.extra["failoverS"]!) transitions=\(a.transitions)")
    }
}
