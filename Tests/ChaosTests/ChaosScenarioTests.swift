import Darwin
import Foundation
import XCTest

/// Real-time chaos scenarios: real authority subprocess (LeaseStore +
/// WitnessHTTPServer over loopback HTTP, real DuckDB in a temp dir), fault
/// proxies, and RuruClient-based participant subprocesses.
class ChaosBase: XCTestCase {
    func env(_ name: String, seed: UInt64 = 1, lease: Double = 10, services: [ServiceSpec]? = nil) throws -> ChaosEnv {
        let env = try ChaosEnv(name, seed: seed)
        env.services = services ?? [ServiceSpec(leaseSeconds: lease)]
        XCTAssertTrue(try env.startAuthority(), "authority failed to start")
        return env
    }

    func assertSafe(_ a: ChaosAnalysis, fencedToo: Bool = true, unfencedToo: Bool = true,
                    file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.overlaps.count, 0, "validity overlap: \(a.overlaps.prefix(3))", file: file, line: line)
        XCTAssertEqual(a.termViolations.count, 0, "term violation: \(a.termViolations.prefix(3))", file: file, line: line)
        XCTAssertEqual(a.authorityOverlaps.count, 0, "authority granted while live: \(a.authorityOverlaps.prefix(3))", file: file, line: line)
        XCTAssertEqual(a.authorityTermReuse.count, 0, "term reuse", file: file, line: line)
        XCTAssertEqual(a.fencedAcceptedAfterDeadline, 0, "term-only receiver accepted expired work", file: file, line: line)
        if fencedToo { XCTAssertEqual(a.fencedRejected, 0, "stale fenced writes", file: file, line: line) }
        if unfencedToo { XCTAssertEqual(a.unfencedConcurrentPairs, 0, "concurrent unfenced effects", file: file, line: line) }
    }

    func s(_ from: Int64, _ to: Int64) -> Double { Double(to - from) / 1e9 }

    /// Owner instance's label ("A#2" -> "A").
    func label(_ instance: String) -> String { String(instance.split(separator: "#").first!) }
}

/// Direct loopback HTTP to the authority, bypassing proxies.
func directHTTP(_ port: UInt16, _ request: Data, timeout: Double = 6) -> (status: Int, body: Data) {
    let fd = Sock.connectLoopback(port)
    guard fd >= 0 else { return (-1, Data()) }
    Sock.writeAll(fd, request)
    let response = Sock.readAll(fd, timeout: timeout)
    Darwin.close(fd)
    return (response.isEmpty ? -2 : Sock.status(of: response), Sock.body(of: response))
}

func leaseRequest(_ action: String, node: String, term: Int64 = 0, token: String = chaosToken, cluster: String = "bot") -> Data {
    Flood.post("/v1/lease/\(action)", body: #"{"clusterID":"\#(cluster)","nodeID":"\#(node)","term":\#(term)}"#, auth: token)
}

func grantTerm(_ body: Data) -> Int64? {
    ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any]).flatMap { ($0["term"] as? NSNumber)?.int64Value }
}

final class ChaosScenarioTests: ChaosBase {
    func testDecisionTimesResolveOnlyUniqueGrantPairs() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func line(_ fields: [String: Any]) throws -> Data {
            try JSONSerialization.data(withJSONObject: fields) + Data([10])
        }
        func proxy(_ node: String, _ term: Int, _ start: Int) throws -> Data {
            let reply = try line(["ownerNodeID": node, "term": term, "expiresInSeconds": 10])
            return try line(["ev": "req", "status": 200, "path": "/v1/lease/acquire",
                             "tForward": start, "tUpstreamDone": start + 100,
                             "reqBody": #"{"clusterID":"bot"}"#,
                             "respBody": String(decoding: reply, as: UTF8.self)])
        }
        func decision(_ node: String, _ term: Int, _ start: Int) throws -> Data {
            try line(["ev": "grant", "action": "acquire", "cluster": "bot", "node": node, "term": term,
                      "decisionNs": start, "expiryNs": start + 10_000_000_000])
        }
        let expiry = 10_000_000_050
        try (proxy("A", 1, 0) + proxy("B", 2, expiry - 50)).write(to: dir.appendingPathComponent("proxy-a.jsonl"))
        let first = try decision("A", 1, 50)
        let second = try decision("B", 2, expiry)
        func analyse(_ data: Data) throws -> ChaosAnalysis {
            try data.write(to: dir.appendingPathComponent("authority.jsonl"))
            return ChaosAnalysis(logDir: dir, endNs: Int64(expiry + 200))
        }
        XCTAssertEqual(try analyse(first).authorityPossibleOverlaps.count, 1)
        XCTAssertEqual(try analyse(first + second + second).authorityPossibleOverlaps.count, 1)
        let safe = try analyse(first + second)
        XCTAssertEqual(safe.disjointByAuthority, 1)
        XCTAssertTrue(safe.authorityPossibleOverlaps.isEmpty)
        let overlap = try analyse(first + decision("B", 2, expiry - 1))
        XCTAssertEqual(overlap.authorityOverlaps.count, 1)
        XCTAssertFalse(overlap.safetyHolds)

        // A response fitting only the second decision forces the earlier one.
        try (proxy("A", 1, 0) + proxy("A", 1, 60)).write(to: dir.appendingPathComponent("proxy-a.jsonl"))
        let sameTerm = try first + decision("A", 1, 80)
        XCTAssertEqual(try analyse(sameTerm).matchedGrants, 2)
        XCTAssertEqual(try analyse(first).matchedGrants, 1)
        try (proxy("A", 1, 0) + proxy("A", 1, 5)).write(to: dir.appendingPathComponent("proxy-a.jsonl"))
        XCTAssertEqual(try analyse(sameTerm).matchedGrants, 0, "Two possible assignments must remain unverified")
        XCTAssertEqual(try analyse(first).matchedGrants, 0, "Never use one decision twice")

        // The second HTTP request starts before the first one completes.
        // Its serial authority decision must still expose an overlap.
        try (proxy("A", 1, 0) + proxy("B", 2, 20)).write(to: dir.appendingPathComponent("proxy-a.jsonl"))
        let concurrent = try analyse(first + decision("B", 2, 90))
        XCTAssertEqual(concurrent.authorityOverlaps.count, 1)
        XCTAssertFalse(concurrent.safetyHolds)
    }

    func testExpiryWithoutANewerTermIsStillUnsafe() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let lines = """
        {"inst":"A","term":1,"begin":1,"land":4,"deadline":5}
        {"inst":"A","term":1,"begin":4,"land":5,"deadline":5}
        {"inst":"A","term":1,"begin":4,"land":7,"deadline":5}

        """
        try Data(lines.utf8).write(to: dir.appendingPathComponent("effects.jsonl"))
        let result = ChaosAnalysis(logDir: dir, endNs: 12)
        XCTAssertEqual(result.effectsAfterDeadline, 2)
        XCTAssertEqual(result.fencedAcceptedAfterDeadline, 2)
        XCTAssertEqual(result.fencedRejected, 0)
        XCTAssertFalse(result.safetyHolds)
    }

    func testSuspendedEffectOnBothSidesOfHigherTermArrival() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let old = #"{"inst":"old","term":4,"begin":1,"land":12,"deadline":10}"#
        for replacement in [11, 13] {
            let next = #"{"inst":"new","term":5,"begin":10,"land":\#(replacement),"deadline":22}"#
            let ordered = replacement < 12 ? [next, old] : [old, next]
            try Data((ordered.joined(separator: "\n") + "\n").utf8)
                .write(to: dir.appendingPathComponent("effects.jsonl"))
            let result = ChaosAnalysis(logDir: dir, endNs: 24)
            XCTAssertEqual(result.effectsAfterDeadline, 1)
            XCTAssertEqual(result.fencedAcceptedAfterDeadline, replacement > 12 ? 1 : 0)
            XCTAssertEqual(result.fencedRejected, replacement < 12 ? 1 : 0)
            XCTAssertFalse(result.safetyHolds)
        }
    }

    func testApplicationConfirmedTakeover() async throws {
        let nodes = ["primary", "standby"].map { NodeTokenSpec(nodeID: $0, token: UUID().uuidString) }
        let run = try env("application-confirmed", services: [ServiceSpec(nodeTokens: nodes)])
        defer {
            let result = run.finish()
            assertSafe(result)
            XCTAssertTrue(result.authorityPossibleOverlaps.isEmpty)
            XCTAssertEqual(result.effectsAfterDeadline, 0)
            XCTAssertEqual(Set(result.grants.map(\.term)), [1, 2])
            XCTAssertEqual(result.matchedGrants, result.grants.count)
        }
        func wait(_ instance: String, event: String, timeout: Int) async throws -> Int64 {
            let deadline = ContinuousClock.now + .seconds(timeout)
            let log = run.logDir.appendingPathComponent("p-\(instance).jsonl")
            while ContinuousClock.now < deadline {
                if let line = ChaosEnv.readJSONL(log).first(where: { $0["ev"] as? String == event }),
                   let time = line["t"] as? NSNumber { return time.int64Value }
                await run.sleep(0.05)
            }
            throw RehearsalFailure.missingEvent(instance, event)
        }
        XCTAssertEqual(run.command("rehearsal")?["ok"] as? Bool, true)
        let a = try run.startParticipant("primary", token: nodes[0].token, confirmWork: true)
        _ = try await wait(a, event: "confirmed", timeout: 12)
        let b = try run.startParticipant("standby", token: nodes[1].token, confirmWork: true)
        _ = try await wait(b, event: "candidate", timeout: 8)
        _ = try await wait(b, event: "standby", timeout: 8)
        XCTAssertEqual(run.command("confirmations")?["confirmed"] as? [String], ["primary/1"])
        let crash = ChaosTime.nowNs()
        run.signal(a, SIGKILL)
        let owner = try await wait(b, event: "owner", timeout: 45)
        let confirmed = try await wait(b, event: "confirmed", timeout: 8)
        let effects = ChaosEnv.readJSONL(URL(fileURLWithPath: run.effectsPath))
        let first = try XCTUnwrap(effects.first { $0["inst"] as? String == b }?["land"] as? NSNumber)
        XCTAssertTrue(crash < owner && owner <= first.int64Value && first.int64Value <= confirmed)
        XCTAssertEqual(run.currentOwners(), [b])
        XCTAssertEqual(run.command("confirmations")?["confirmed"] as? [String], ["primary/1", "standby/2"])
        run.extra = ["crashToGrantSeconds": s(crash, owner), "crashToAcknowledgementSeconds": s(crash, confirmed)]
        run.stopGracefully(b)
    }

    private enum RehearsalFailure: Error { case missingEvent(String, String) }

    func test00Smoke() async throws {
        let env = try env("00-smoke")
        let a = try env.startParticipant("A")
        let owner = await env.waitForOwner(timeout: 10)
        XCTAssertEqual(owner?.0, a)
        await env.sleep(3)
        let analysis = env.finish()
        XCTAssertGreaterThan(analysis.effects.count, 10)
        #if DEBUG
        XCTAssertGreaterThan(analysis.matchedGrants, 0)
        #endif
        assertSafe(analysis)
    }

    /// Normal operation, 2 participants, renewal latency under no faults.
    func test01Baseline() async throws {
        for lease in [10.0, 30.0] {
            let env = try env("01-baseline-\(Int(lease))s", lease: lease)
            try env.startParticipant("A")
            _ = await env.waitForOwner(timeout: 10)
            try env.startParticipant("B")
            await env.sleep(lease == 10 ? 40 : 60)
            let a = env.finish()
            assertSafe(a)
            XCTAssertEqual(a.transitions, 0)
            XCTAssertEqual(a.ownershipLosses, 0)
        }
    }

    /// Owner SIGKILL; standby takes over after the server-side expiry.
    func runCrashFailover(_ name: String, lease: Double, retryMs: Int, cycles: Int, seed: UInt64) async throws {
        let env = try env(name, seed: seed, lease: lease)
        try env.startParticipant("A", retryMs: retryMs)
        _ = await env.waitForOwner(timeout: 10)
        try env.startParticipant("B", retryMs: retryMs)
        var failovers: [Double] = []
        var rng = SeededRNG(seed: seed)
        for _ in 0..<cycles {
            guard let (owner, _) = await env.waitForOwner(timeout: lease * 3) else { XCTFail("no owner"); break }
            await env.sleep(Double.random(in: 0...(lease / 3), using: &rng))
            let killed = ChaosTime.nowNs()
            env.signal(owner, SIGKILL)
            guard let (next, after) = await env.waitForOwner(excluding: [owner], timeout: lease * 3) else { XCTFail("no failover"); break }
            failovers.append(after + s(killed, ChaosTime.nowNs()) - after)
            env.mark("failover", ["from": owner, "to": next, "seconds": after])
            try env.startParticipant(label(owner), retryMs: retryMs)
            await env.sleep(1)
        }
        env.extra["failoverSeconds"] = failovers
        env.extra["failoverMean"] = failovers.reduce(0, +) / Double(max(1, failovers.count))
        env.extra["failoverMax"] = failovers.max() ?? 0
        let a = env.finish()
        assertSafe(a)
        for f in failovers { XCTAssertLessThan(f, lease + Double(retryMs) / 1000 * 1.2 + 2) }
    }

    func test02PrimaryCrash10s() async throws {
        try await runCrashFailover("02-primary-crash-10s-retry1s", lease: 10, retryMs: 1000, cycles: 5, seed: 2)
        try await runCrashFailover("02-primary-crash-10s-retry5s", lease: 10, retryMs: 5000, cycles: 4, seed: 3)
    }

    func test02PrimaryCrash30s() async throws {
        try await runCrashFailover("02-primary-crash-30s-retry5s", lease: 30, retryMs: 5000, cycles: 3, seed: 4)
    }

    func test03StandbyCrash() async throws {
        let env = try env("03-standby-crash")
        let a = try env.startParticipant("A")
        _ = await env.waitForOwner(timeout: 10)
        var standby = try env.startParticipant("B")
        for _ in 0..<4 {
            await env.sleep(4)
            env.signal(standby, SIGKILL)
            await env.sleep(2)
            standby = try env.startParticipant("B")
        }
        await env.sleep(5)
        let analysis = env.finish()
        assertSafe(analysis)
        XCTAssertEqual(analysis.transitions, 0)
        XCTAssertEqual(analysis.intervals.filter { $0.instance == a }.count, 1, "owner interrupted")
    }

    /// Authority crash/restart: quarantine must block grants for the full stored lease.
    func runAuthorityRestart(_ name: String, mode: String, restarts: Int, spacing: Double, lease: Double = 10) async throws {
        let env = try env(name, lease: lease)
        let primary = try env.startParticipant("A")
        _ = await env.waitForOwner(timeout: 10)
        try env.startParticipant("B")
        await env.sleep(3.3)
        var readyTimes: [Int64] = []
        let firstCrash = ChaosTime.nowNs()
        for k in 0..<restarts {
            // Hold only the owner's retry until we observe quarantine. Otherwise
            // A can resume first and B correctly gets ownership_held instead.
            env.proxy("A").configure { $0.requestMode = .reset }
            if mode == "sigkill" {
                env.signalAuthority(SIGKILL)
                XCTAssertTrue(try env.startAuthority())
            } else {
                XCTAssertEqual(env.command("reopen")?["ok"] as? Bool, true)
            }
            readyTimes.append(ChaosTime.nowNs())
            let probe = directHTTP(env.proxy("probe").port, leaseRequest("acquire", node: "standby"))
            env.proxy("A").reset()
            XCTAssertEqual(probe.status, 503, "quarantine after restart \(k + 1)")
            XCTAssertTrue(String(decoding: probe.body, as: UTF8.self).contains("authority_recovering"))
            if k < restarts - 1 { await env.sleep(spacing) }
        }
        guard let (owner, waited) = await env.waitForOwner(timeout: lease * 3 + 10) else { XCTFail("never recovered"); return }
        let lastReady = readyTimes.last!
        env.extra["recoveryAfterLastRestartS"] = s(lastReady, ChaosTime.nowNs())
        env.extra["interruptionFromFirstCrashS"] = s(firstCrash, ChaosTime.nowNs())
        env.extra["newOwner"] = owner
        env.extra["waitedS"] = waited
        await env.sleep(3)
        let a = env.finish()
        assertSafe(a)
        // No new session (acquire) may be granted within the quarantine after
        // the last restart. Since 0.2.1 the owner's own session resumes by renewal.
        let early = a.proxyRecords.filter {
            ($0["status"] as? NSNumber)?.intValue == 200 && ($0["path"] as? String ?? "") == "/v1/lease/acquire"
                && (($0["tForward"] as? NSNumber)?.int64Value ?? 0) > readyTimes.first!
                && (($0["tUpstreamDone"] as? NSNumber)?.int64Value ?? 0) < lastReady + Int64(lease * 1e9)
        }
        XCTAssertEqual(early.count, 0, "grant during quarantine: \(early.prefix(2))")
        let recovering = a.proxyRecords.filter { ($0["respBody"] as? String ?? "").contains("authority_recovering") }.count
        XCTAssertGreaterThan(recovering, 0, "the standby must still be held off by quarantine")
        // FO-06: the session owner resumes across authority restarts; nobody else owns.
        XCTAssertEqual(owner, primary, "ownership moved across an authority restart")
        XCTAssertEqual(a.transitions, 0, "ownership changed hands across authority restarts")
    }

    func test04AuthoritySIGKILL() async throws {
        try await runAuthorityRestart("04-authority-sigkill", mode: "sigkill", restarts: 1, spacing: 0)
        try await runAuthorityRestart("04-authority-sigkill-30s", mode: "sigkill", restarts: 1, spacing: 0, lease: 30)
    }

    func test05AuthorityReopenInProcess() async throws {
        try await runAuthorityRestart("05-authority-reopen-inprocess", mode: "reopen", restarts: 1, spacing: 0)
    }

    func test06RepeatedAuthorityRestarts() async throws {
        try await runAuthorityRestart("06-repeated-authority-sigkill", mode: "sigkill", restarts: 5, spacing: 3)
        try await runAuthorityRestart("06-repeated-authority-reopen", mode: "reopen", restarts: 4, spacing: 4)
    }

    func test07RuruUnreachableBoth() async throws {
        for mode in [FaultMode.blackhole, .reset] {
            let env = try env("07-ruru-unreachable-\(mode.rawValue)")
            try env.startParticipant("A")
            _ = await env.waitForOwner(timeout: 10)
            try env.startParticipant("B")
            await env.sleep(4)
            let cut = ChaosTime.nowNs()
            env.mark("partition_all")
            for p in env.proxies.values { p.configure { $0.requestMode = mode } }
            await env.sleep(20)
            for p in env.proxies.values { p.reset() }
            let healed = ChaosTime.nowNs()
            env.mark("heal")
            let recovered = await env.waitForOwner(timeout: 30)
            env.extra["recoveryAfterHealS"] = recovered.map { _ in s(healed, ChaosTime.nowNs()) } ?? -1
            await env.sleep(3)
            let a = env.finish()
            assertSafe(a)
            // The owner must stop believing within one lease of the cut.
            let lastEnd = a.intervals.filter { $0.start < cut }.map(\.end).max() ?? cut
            env.extra["ownerBeliefAfterCutS"] = s(cut, lastEnd)
            XCTAssertLessThan(s(cut, lastEnd), 10)
            print("07 \(mode) beliefAfterCut=\(s(cut, lastEnd)) recovery=\(env.extra["recoveryAfterHealS"]!)")
        }
    }

    /// The owner alone loses connectivity (both directions).
    func test08OwnerPartitioned() async throws {
        for mode in [FaultMode.blackhole, .reset] {
            let env = try env("08-owner-partition-\(mode.rawValue)")
            let a = try env.startParticipant("A")
            _ = await env.waitForOwner(timeout: 10)
            try env.startParticipant("B")
            await env.sleep(4)
            let cut = ChaosTime.nowNs()
            env.mark("partition_owner", ["inst": a])
            env.proxy("A").configure { $0.requestMode = mode }
            let takeover = await env.waitForOwner(excluding: [a], timeout: 25)
            env.extra["failoverS"] = takeover.map { _ in s(cut, ChaosTime.nowNs()) } ?? -1
            await env.sleep(8)
            env.proxy("A").reset()
            env.mark("heal")
            await env.sleep(10)
            let analysis = env.finish()
            assertSafe(analysis)
            XCTAssertNotNil(takeover)
            env.extra["ownerBeliefAfterCutS"] = s(cut, analysis.intervals.filter { $0.instance == a }.map(\.end).max() ?? cut)
        }
    }

    /// Asymmetric: the owner's requests reach Ruru, but every response is lost.
    /// Its renewals and acquires keep extending/re-creating server-side grants
    /// it never learns about ("phantom" ownership), which can starve a healthy standby.
    func test09AsymmetricResponsesLost() async throws {
        for (mode, retry) in [(FaultMode.reset, 1000), (FaultMode.blackhole, 1000), (FaultMode.reset, 250)] {
            let name = "09-owner-responses-lost-\(mode.rawValue)-retry\(retry)"
            let env = try env(name)
            let a = try env.startParticipant("A", retryMs: retry)
            _ = await env.waitForOwner(timeout: 10)
            try env.startParticipant("B", retryMs: 1000)
            await env.sleep(4)
            let cut = ChaosTime.nowNs()
            env.mark("responses_lost", ["inst": a])
            env.proxy("A").configure { $0.responseMode = mode }
            await env.sleep(60)
            let healed = ChaosTime.nowNs()
            env.proxy("A").reset()
            env.mark("heal")
            await env.sleep(10)
            let analysis = env.finish()
            assertSafe(analysis)
            let window = s(cut, healed)
            let phantom = analysis.proxyRecords.filter {
                $0["proxy"] as? String == "A" && ($0["status"] as? NSNumber)?.intValue == 200 &&
                    ($0["fault"] as? String ?? "").hasPrefix("response_") && ($0["path"] as? String) != "/v1/lease/release"
            }
            let phantomAcquires = phantom.filter { ($0["path"] as? String) == "/v1/lease/acquire" }
            var phantomTerms = Set<Int64>()
            for p in phantomAcquires { if let b = (p["respBody"] as? String)?.data(using: .utf8), let t = grantTerm(b) { phantomTerms.insert(t) } }
            env.extra["windowS"] = window
            env.extra["standbyValidS"] = analysis.validTime(of: nil, from: cut, to: healed)
            env.extra["availabilityPct"] = 100 * analysis.validTime(from: cut, to: healed) / window
            env.extra["phantomGrants"] = phantom.count
            env.extra["phantomAcquireNewTerms"] = phantomTerms.count
            let summary = ["availabilityPct": env.extra["availabilityPct"]!, "phantom": phantom.count, "newPhantomTerms": phantomTerms.count]
            print("09 \(name) \(summary)")
            // CH-01 (0.2.1): a node that never hears its answers gets at most one
            // further grant (a new session after its own lapsed), then the healthy
            // standby takes over. 0.2.0 starved the standby for the whole window.
            XCTAssertLessThanOrEqual(phantomTerms.count, 1, "\(name): repeated phantom grants")
            XCTAssertGreaterThan(env.extra["standbyValidS"] as? Double ?? 0, 0, "\(name): standby never owned")
            XCTAssertGreaterThan(env.extra["availabilityPct"] as? Double ?? 0, 50, "\(name): standby starved")
            let data = try JSONSerialization.data(withJSONObject: env.extra)
            try data.write(to: env.logDir.appendingPathComponent("extra.json"))
        }
    }

    func test11IntermittentLoss() async throws {
        let env = try env("11-intermittent-loss", seed: 11)
        for label in ["A", "B", "C"] {
            try env.startParticipant(label)
            env.proxy(label).configure { $0.requestLoss = 0.2; $0.responseLoss = 0.2; $0.lossMode = .reset }
        }
        await env.sleep(90)
        let a = env.finish()
        assertSafe(a)
        env.extra["note"] = "20% request + 20% response loss on all three"
    }

    /// Latency approaching and exceeding the client's margin (1 s at 10 s lease).
    func test12Latency() async throws {
        for delay in [0.5, 0.95, 1.5, 3.0, 8.5] {
            let env = try env("12-latency-response-\(delay)s", seed: 12)
            try env.startParticipant("A")
            _ = await env.waitForOwner(timeout: 10)
            try env.startParticipant("B")
            await env.sleep(2)
            for p in env.proxies.values { p.configure { $0.responseDelay = (delay * 0.8)...(delay * 1.2) } }
            await env.sleep(35)
            let a = env.finish()
            assertSafe(a)
        }
        let env = try env("12-latency-request-and-response-2s-jitter", seed: 13)
        for label in ["A", "B"] {
            try env.startParticipant(label)
            env.proxy(label).configure { $0.requestDelay = 0...2; $0.responseDelay = 0...2 }
        }
        await env.sleep(45)
        assertSafe(env.finish())
    }

    func test13LostSuccessfulResponses() async throws {
        for p in [0.5, 0.9] {
            let env = try env("13-lost-success-responses-\(p)", seed: 13)
            for label in ["A", "B"] {
                try env.startParticipant(label)
                env.proxy(label).configure { $0.successResponseLoss = p; $0.lossMode = .reset }
            }
            var rng = SeededRNG(seed: 1313)
            for _ in 0..<3 {
                await env.sleep(15)
                if let owner = env.currentOwners().first, Double.random(in: 0..<1, using: &rng) < 0.7 {
                    env.signal(owner, SIGKILL)
                    try env.startParticipant(label(owner))
                }
            }
            await env.sleep(10)
            assertSafe(env.finish())
        }
    }

    func test14DuplicateAndReorder() async throws {
        let env = try env("14-duplicate-reorder", seed: 14)
        for label in ["A", "B", "C"] {
            try env.startParticipant(label)
            env.proxy(label).configure {
                $0.duplicateProbability = 0.5; $0.duplicateDelay = 0...9
                $0.requestDelay = 0...1.5
            }
        }
        for _ in 0..<5 {
            await env.sleep(12)
            if let owner = env.currentOwners().first {
                env.stopGracefully(owner)   // releases: old duplicates may now land on a free lease
                try env.startParticipant(label(owner))
            }
        }
        await env.sleep(10)
        let a = env.finish()
        assertSafe(a)
        let duplicates = a.proxyRecords.filter { $0["dup"] as? Bool == true }
        env.extra["duplicatesSent"] = duplicates.count
        env.extra["duplicateGrants"] = duplicates.filter { ($0["status"] as? NSNumber)?.intValue == 200 }.count
        print("14 duplicates=\(duplicates.count) dupGrants=\(env.extra["duplicateGrants"]!)")
    }

    func test15SimultaneousParticipantRestarts() async throws {
        let env = try env("15-simultaneous-restarts", seed: 15)
        var a = try env.startParticipant("A"), b = try env.startParticipant("B")
        var gaps: [Double] = []
        for _ in 0..<3 {
            _ = await env.waitForOwner(timeout: 20)
            await env.sleep(3)
            let t = ChaosTime.nowNs()
            env.signal(a, SIGKILL); env.signal(b, SIGKILL)
            a = try env.startParticipant("A"); b = try env.startParticipant("B")
            _ = await env.waitForOwner(timeout: 25)
            gaps.append(s(t, ChaosTime.nowNs()))
        }
        env.extra["ownerlessAfterRestartS"] = gaps
        await env.sleep(3)
        assertSafe(env.finish())
    }

    /// GC-pause / process suspension: SIGSTOP the owner while a side effect is
    /// in flight, beyond the lease. Validity beliefs never overlap, but the
    /// resumed effect lands after the successor's: fenced resource rejects it,
    /// an unfenced one (Discord-like) accepts a duplicate/out-of-order effect.
    func test16SuspendedOwnerGCPause() async throws {
        let env = try env("16-sigstop-owner", seed: 16)
        try env.startParticipant("A", effectMs: 400, periodMs: 20, externalEffect: true)
        _ = await env.waitForOwner(timeout: 10)
        try env.startParticipant("B", effectMs: 400, periodMs: 20, externalEffect: true)
        var resumedLateness: [Double] = []
        for _ in 0..<3 {
            guard let (owner, _) = await env.waitForOwner(timeout: 30) else { break }
            await env.sleep(1.1)
            env.signal(owner, SIGSTOP)
            _ = await env.waitForOwner(excluding: [owner], timeout: 25)
            await env.sleep(2)
            env.signal(owner, SIGCONT)
            await env.sleep(3)
            resumedLateness.append(0)
        }
        await env.sleep(3)
        let a = env.finish()
        // Beliefs and the authority must stay safe; the hazard shows up only in effects.
        assertSafe(a, fencedToo: false, unfencedToo: false)
        XCTAssertGreaterThan(a.fencedRejected, 0, "expected stale in-flight effects after resume")
        XCTAssertGreaterThan(a.effectsAfterDeadline, 0)
        print("16 fencedRejected=\(a.fencedRejected) unfencedStale=\(a.unfencedStaleLandings) concurrent=\(a.unfencedConcurrentPairs) maxLateMs=\(a.maxEffectLatenessMs)")
    }

    /// Two participants with the same nodeID and token. LeaseStore's same-owner
    /// acquire path hands the second one the live grant (same term).
    func test17DuplicateIdentity() async throws {
        let env = try env("17-duplicate-identity", seed: 17)
        try env.startParticipant("A1", node: "A")
        _ = await env.waitForOwner(timeout: 10)
        try env.startParticipant("A2", node: "A")
        try env.startParticipant("B")
        await env.sleep(30)
        let a = env.finish()
        env.extra["overlapSeconds"] = a.overlaps.compactMap { $0["overlapMs"] as? Double }.reduce(0, +) / 1000
        print("17 overlaps=\(a.overlaps.count) overlapS=\(env.extra["overlapSeconds"]!) sameTerm=\(a.fencedSameTermOtherInstance) concurrent=\(a.unfencedConcurrentPairs)")
        // FO-01 (fixed in 0.2.1): a second process with the same node ID gets
        // its own session, which the authority refuses while the first is live.
        XCTAssertEqual(a.overlaps.count, 0, "duplicate identity shared ownership")
        XCTAssertEqual(a.fencedSameTermOtherInstance, 0, "two processes wrote at the same term")
        XCTAssertEqual(a.authorityOverlaps.count, 0)

        // Zombie restart: the owner is paused, a supervisor starts a fresh
        // process with the same identity, then the old one resumes.
        let zombie = try self.env("17b-zombie-restart-same-identity", seed: 171)
        let first = try zombie.startParticipant("A1", node: "A", effectMs: 5)
        _ = await zombie.waitForOwner(timeout: 10)
        try zombie.startParticipant("B")
        await zombie.sleep(2.5)
        zombie.signal(first, SIGSTOP)
        await zombie.sleep(1)
        try zombie.startParticipant("A2", node: "A")
        await zombie.sleep(1.5)
        zombie.signal(first, SIGCONT)
        await zombie.sleep(15)
        let z = zombie.finish()
        print("17b overlaps=\(z.overlaps.count) sameTerm=\(z.fencedSameTermOtherInstance) concurrent=\(z.unfencedConcurrentPairs)")
        XCTAssertEqual(z.overlaps.count, 0, "relaunch shared ownership with a frozen predecessor")
        XCTAssertEqual(z.fencedSameTermOtherInstance, 0)
    }

    /// Per-node tokens; rotate (with grace) and then revoke the owner's token mid-ownership.
    func test18CredentialRotationAndRevocation() async throws {
        let tokenA = "chaos-node-token-A-0123456789abcdefghijkl", tokenB = "chaos-node-token-B-0123456789abcdefghijkl"
        let rotatedA = "chaos-node-token-A2-0123456789abcdefghijk"
        var spec = ServiceSpec(leaseSeconds: 10, nodeTokens: [NodeTokenSpec(nodeID: "A", token: tokenA), NodeTokenSpec(nodeID: "B", token: tokenB)])
        let env = try env("18-credential-rotation-revocation", services: [spec])
        let a = try env.startParticipant("A", token: tokenA)
        _ = await env.waitForOwner(timeout: 10)
        try env.startParticipant("B", token: tokenB)
        await env.sleep(4)
        // Rotation with grace: the old token keeps working.
        spec.nodeTokens = [NodeTokenSpec(nodeID: "A", token: rotatedA, previousToken: tokenA), NodeTokenSpec(nodeID: "B", token: tokenB)]
        XCTAssertTrue(env.configure([spec]))
        await env.sleep(8)
        let rotationIntervals = env.currentOwners()
        XCTAssertEqual(rotationIntervals, [a], "rotation with grace disrupted the owner")
        // Revocation: remove A entirely while it owns.
        spec.nodeTokens = [NodeTokenSpec(nodeID: "B", token: tokenB)]
        let revokedAt = ChaosTime.nowNs()
        XCTAssertTrue(env.configure([spec]))
        let ack = ChaosTime.nowNs()
        let takeover = await env.waitForOwner(excluding: [a], timeout: 25)
        env.extra["revocationToStandbyValidS"] = takeover.map { _ in s(revokedAt, ChaosTime.nowNs()) } ?? -1
        await env.sleep(5)
        let analysis = env.finish()
        assertSafe(analysis)
        let after = analysis.proxyRecords.filter {
            $0["proxy"] as? String == "A" && ($0["status"] as? NSNumber)?.intValue == 200 &&
                (($0["tForward"] as? NSNumber)?.int64Value ?? 0) > ack
        }
        XCTAssertEqual(after.count, 0, "grant to revoked node")
        let ownerEnd = analysis.intervals.filter { $0.instance == a }.map(\.end).max() ?? revokedAt
        env.extra["revokedOwnerKeptBeliefS"] = s(revokedAt, ownerEnd)
        env.extra["grantsToRevokedAfterAck"] = after.count
        env.extra["revokedStatuses"] = analysis.proxyRecords.filter { $0["proxy"] as? String == "A" && (($0["tForward"] as? NSNumber)?.int64Value ?? 0) > ack }.compactMap { ($0["status"] as? NSNumber)?.intValue }.reduce(into: [String: Int]()) { $0["\($1)", default: 0] += 1 }
        let data = try JSONSerialization.data(withJSONObject: env.extra, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: env.logDir.appendingPathComponent("extra.json"))
        print("18 \(env.extra)")
    }

    /// Change the service's lease length while a participant owns it, then crash
    /// the owner and the authority. Outstanding permission must never be shortened.
    func test19LeaseDurationChange() async throws {
        let env = try env("19-lease-duration-change", lease: 30)
        let a = try env.startParticipant("A")
        _ = await env.waitForOwner(timeout: 10)
        try env.startParticipant("B")
        await env.sleep(3)
        XCTAssertTrue(env.configure([ServiceSpec(leaseSeconds: 10)]))
        await env.sleep(12)
        env.signal(a, SIGKILL)
        let killed = ChaosTime.nowNs()
        let next = await env.waitForOwner(excluding: [a], timeout: 40)
        env.extra["failoverAfterShorteningS"] = s(killed, ChaosTime.nowNs())
        // Lengthen to 30 s and SIGKILL the authority right after a 30 s grant.
        XCTAssertTrue(env.configure([ServiceSpec(leaseSeconds: 30)]))
        await env.sleep(9)
        env.signalAuthority(SIGKILL)
        XCTAssertTrue(try env.startAuthority())
        let opened = ChaosEnv.readJSONL(env.logDir.appendingPathComponent("authority.jsonl")).last { $0["ev"] as? String == "opened" }
        env.extra["quarantineAfterLengtheningS"] = opened?["recoverySeconds"] ?? -1
        XCTAssertEqual((opened?["recoverySeconds"] as? NSNumber)?.doubleValue ?? 0, 30, accuracy: 0.5)
        _ = await env.waitForOwner(timeout: 45)
        // Shorten again and crash the authority before any renewal under 10 s.
        XCTAssertTrue(env.configure([ServiceSpec(leaseSeconds: 10)]))
        env.signalAuthority(SIGKILL)
        XCTAssertTrue(try env.startAuthority())
        let reopened = ChaosEnv.readJSONL(env.logDir.appendingPathComponent("authority.jsonl")).last { $0["ev"] as? String == "opened" }
        env.extra["quarantineAfterShorteningNoRenewS"] = reopened?["recoverySeconds"] ?? -1
        _ = await env.waitForOwner(timeout: 45)
        await env.sleep(3)
        XCTAssertNotNil(next)
        let analysis = env.finish()
        assertSafe(analysis)
        print("19 \(env.extra)")
        let data = try JSONSerialization.data(withJSONObject: env.extra, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: env.logDir.appendingPathComponent("extra.json"))
    }
}
