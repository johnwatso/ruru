import Foundation
import RuruClient
import XCTest
@testable import WitnessKit

final class ServiceControlTests: XCTestCase {
    private func location() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("test.duckdb")
    }

    func testServiceReplacementCannotInheritNodeOrGraceCredentials() throws {
        let old = GuardedService(name: "Original", clusterID: "bot")
        let new = GuardedService(name: "Replacement", clusterID: "bot")
        let legacy = #"{"bot":"previous"}"#
        var saved = ""
        let live = try ServiceTokenIndex<String>.load(legacy, services: [old]) { saved = $0 }
        XCTAssertEqual(live["bot"], "previous")
        let restored = try ServiceTokenIndex<String>.load(saved, services: [new]) { _ in XCTFail() }
        XCTAssertTrue(restored.isEmpty)
        XCTAssertThrowsError(try ServiceTokenIndex<String>.load(legacy, services: [old]) { _ in
            throw CocoaError(.fileWriteUnknown)
        })
    }

    func testStopIsDurableAndCannotBeUndoneByARetriedStart() async throws {
        let url = location()
        var store: LeaseStore? = try LeaseStore(databaseURL: url, clock: { 0 })
        let startID = UUID()
        var policy = try await store!.setControl(.init(priority: ["A"]), for: "bot", operationID: startID)
        let repeated = try await store!.setControl(.init(priority: ["A"]), for: "bot", operationID: startID)
        XCTAssertEqual(policy, repeated)
        let instance = String(repeating: "a", count: 16)
        _ = await store!.reportCandidate(cluster: "bot", node: "A", instance: instance, ready: true)
        func request(_ term: Int64) -> LeaseRequest {
            .init(clusterID: "bot", nodeID: "A", term: term, instanceID: instance, leaseID: String(repeating: "b", count: 32))
        }
        let initial = await store!.apply(.acquire, request: request(0), paired: true)
        XCTAssertEqual(initial.status, 200)
        policy.running = false
        policy = try await store!.setControl(policy, for: "bot", operationID: UUID())
        let denied = await store!.apply(.renew, request: request(1), paired: true)
        XCTAssertEqual(denied.status, 403)
        let other = await store!.apply(.acquire, request: .init(clusterID: "other", nodeID: "B", term: 0))
        XCTAssertEqual(other.status, 200)
        store = nil
        let reopened = try LeaseStore(databaseURL: url, clock: { 0 })
        let stopped = await reopened.apply(.renew, request: request(1), paired: true)
        XCTAssertEqual(stopped.status, 403)
        do {
            try await reopened.setControl(.init(priority: ["A"]), for: "bot", operationID: startID)
            XCTFail("An old Start was accepted")
        } catch ServiceControlError.stale {}
        policy.running = true
        try await reopened.setControl(policy, for: "bot", operationID: UUID())
        let old = await reopened.apply(.renew, request: request(1), paired: true)
        XCTAssertEqual(old.status, 409)
        let ended = await reopened.apply(.release, request: request(1), paired: true)
        XCTAssertEqual(ended.status, 200)
        let fresh = location()
        let backup = try await reopened.makeSnapshot()
        _ = try LeaseRestore.restore(databaseURL: fresh, snapshot: LeaseSnapshot.decode(backup.encoded()))
        let restored = try LeaseStore(databaseURL: fresh, clock: { 0 })
        let controls = await restored.serviceControls()
        XCTAssertEqual(controls["bot"]?.running, false)
    }

    func testApplicationConfirmationSurvivesRestartWithoutEndingQuarantine() async throws {
        let url = location()
        let instance = UUID().uuidString, secret = UUID().uuidString
        let session = LeaseRequest(clusterID: "app", nodeID: "A", term: 1, instanceID: instance, leaseID: secret)
        do {
            let store = try LeaseStore(databaseURL: url, clock: { 0 })
            let grant = await store.apply(.acquire, request: .init(
                clusterID: "app", nodeID: "A", term: 0, instanceID: instance, leaseID: secret), paired: true)
            XCTAssertEqual(grant.status, 200)
            let confirmed = try await store.recordApplicationReady(session)
            XCTAssertTrue(confirmed)
        }
        let reopened = try LeaseStore(databaseURL: url, clock: { 0 })
        let before = try await reopened.snapshot()
        XCTAssertGreaterThan(before.recoverySeconds, 0)
        let blocked = try await reopened.recordApplicationReady(session)
        XCTAssertFalse(blocked)
        let after = try await reopened.snapshot()
        XCTAssertEqual(before.recoverySeconds, after.recoverySeconds)
        XCTAssertEqual(before.leases, after.leases)
        let renewed = await reopened.apply(.renew, request: session, paired: true)
        XCTAssertEqual(renewed.status, 200)
        let duplicate = try await reopened.recordApplicationReady(session)
        XCTAssertTrue(duplicate)
        let resumed = try await reopened.snapshot()
        XCTAssertEqual(resumed.participantActivity.compactMap(\.confirmedTerm), [1])
        let released = await reopened.apply(.release, request: session, paired: true)
        XCTAssertEqual(released.status, 200)
        let stale = try await reopened.recordApplicationReady(session)
        XCTAssertFalse(stale)
    }

    func testApplicationConfirmationRequiresTheCurrentNodeSession() async throws {
        let clock = TestClock(0)
        let store = try LeaseStore(databaseURL: location(), clock: clock.now)
        let token = UUID().uuidString, previous = UUID().uuidString, secret = UUID().uuidString
        let other = UUID().uuidString, shared = UUID().uuidString, instance = UUID().uuidString
        let router = try WitnessRouter(store: store, services: [
            .init(clusterID: "bot", token: shared, nodeTokens: [
                .init(nodeID: "A", token: token, previousToken: previous, previousExpires: Date() + 600),
                .init(nodeID: "B", token: other)
            ])
        ])
        let grant = await store.apply(.acquire, request: .init(clusterID: "bot", nodeID: "A",
            term: 0, instanceID: instance, leaseID: secret), paired: true)
        XCTAssertEqual(grant.status, 200)
        func check(_ expected: Int, credential: String, node: String = "A", cluster: String = "bot",
                   term: Int64 = 1, session: String? = nil, process: String? = nil) async throws {
            let body = LeaseRequest(clusterID: cluster, nodeID: node, term: term,
                                    instanceID: process ?? instance, leaseID: session ?? secret)
            let result = await router.route(.init(method: "POST", path: "/v1/operational-status/application-ready",
                headers: ["authorization": "Bearer " + credential], body: try JSONEncoder().encode(body)))
            XCTAssertEqual(result.status, expected)
            XCTAssertFalse(String(decoding: result.body, as: UTF8.self).contains(secret))
        }
        try await check(401, credential: UUID().uuidString)
        try await check(403, credential: previous)
        try await check(403, credential: shared)
        try await check(403, credential: other)
        try await check(403, credential: token, cluster: "elsewhere")
        try await check(409, credential: other, node: "B")
        try await check(409, credential: token, term: 2)
        try await check(400, credential: token, session: "bad")
        try await check(409, credential: token, session: UUID().uuidString)
        try await check(409, credential: token, process: UUID().uuidString)
        clock.advance(5)
        let before = try await store.snapshot()
        XCTAssertTrue(before.participantActivity.isEmpty)
        try await check(200, credential: token)
        try await check(200, credential: token)
        let after = try await store.snapshot()
        XCTAssertEqual(after.leases, before.leases)
        XCTAssertEqual(after.events, before.events)
        XCTAssertEqual(after.participantActivity.compactMap(\.confirmedTerm), [1])
        let backup = try await store.makeSnapshot()
        try backup.validate()
        XCTAssertFalse(String(decoding: try backup.encoded(), as: UTF8.self).contains(secret))
        clock.advance(31)
        try await check(409, credential: token)
    }

    func testSelectionAcrossTheRealClientAndListener() async throws {
        let clock = TestClock(0)
        let store = try LeaseStore(databaseURL: location(), clock: clock.now)
        let secret = String(repeating: "s", count: 40)
        let nodes = ["akl", "ivc"].map { WitnessNodeToken(nodeID: $0, token: secret + $0) }
        let server = try WitnessHTTPServer(store: store, services: [.init(clusterID: "bot", token: secret, nodeTokens: nodes)])
        let port = try await server.start(port: 0)
        func client(_ node: String) -> RuruLeaseClient {
            RuruLeaseClient(configuration: .init(endpoint: URL(string: "http://127.0.0.1:\(port)")!,
                clusterID: "bot", nodeID: node, token: secret + node))
        }
        let a = client("akl"), b = client("ivc")
        let capabilities = try await a.describe()
        XCTAssertTrue(capabilities.supports("serviceControl"))
        let initial = try await a.reportCandidate(ready: true)
        XCTAssertNil(initial)
        try await store.setControl(.init(priority: ["akl", "ivc"]), for: "bot", operationID: UUID())
        _ = try await a.reportCandidate(ready: true)
        let selection = try await b.reportCandidate(ready: true)
        XCTAssertEqual(selection?.selectedNodeID, "akl")
        do { _ = try await b.acquire(); XCTFail("The first request won") } catch RuruError.ownershipHeld {}
        clock.advance(21)
        let grant = try await b.acquire()
        XCTAssertEqual(grant.term, 1)
        let owner = try await a.reportCandidate(ready: true)
        XCTAssertEqual(owner?.selectedNodeID, "ivc")
        try await b.release(grant)
        clock.advance(50)
        let expired = await store.candidateObservations()["bot"]?["akl"]
        XCTAssertEqual(expired?.age, 50)
        XCTAssertEqual(expired?.validForSeconds, 0)
        XCTAssertEqual(expired?.ready, false)
        let current = await store.candidateStatus()
        XCTAssertNil(current["bot"]?["akl"])
        do { _ = try await a.acquire(); XCTFail("A stale candidate was selected") } catch RuruError.ownershipHeld {}
        await server.stop()
    }

    func testLargeBodiesRequirePairedRelayAdmission() {
        func result(_ path: String, _ length: Int, paired: Bool) -> HTTPParseResult {
            let head = "POST \(path) HTTP/1.1\r\nContent-Length: \(length)\r\n\r\n"
            return HTTPParser.parse(Data(head.utf8), allowLargeRelay: { _ in paired })
        }
        let limit = HTTPParser.relayBodyBytes
        guard case .reject(413) = result("/v1/service/relay", limit, paired: false),
              case .reject(413) = result("/v1/lease/renew", 4097, paired: true),
              case .reject(413) = result("/v1/service/relay", limit + 1, paired: true),
              case .incomplete = result("/v1/service/relay", limit, paired: true) else {
            return XCTFail("Body limits must stay scoped to paired relay traffic")
        }
    }

    func testEncryptedRelayThroughRealListener() async throws {
        let store = try LeaseStore(databaseURL: location())
        let nodes = ["akl", "ivc", "other", "unapproved"]
        let secret = String(repeating: "x", count: 40)
        let keys = try (1...4).map { try RuruTransferIdentity(seed: Data(repeating: UInt8($0), count: 32)) }
        let tokens = zip(nodes, keys).map { name, identity in
            WitnessNodeToken(nodeID: name, token: secret + name, transferKey: name == "unapproved" ? nil : identity.publicKey)
        }
        func service(_ tokens: [WitnessNodeToken]) -> WitnessServiceCredential {
            .init(clusterID: "bot", token: secret, nodeTokens: tokens, requireLeaseSessions: true, allowsSharedToken: false)
        }
        let server = try WitnessHTTPServer(store: store, services: [service(tokens)])
        let port = try await server.start(port: 0)
        defer { Task { await server.stop() } }
        let clients = nodes.map { name in
            RuruLeaseClient(configuration: .init(endpoint: URL(string: "http://127.0.0.1:\(port)")!,
                clusterID: "bot", nodeID: name, token: secret + name))
        }
        let lease = try await clients[0].acquire()
        let directory = try await clients[0].relayDirectory(lease: lease)
        XCTAssertEqual(directory.keys.count, 3)
        do { _ = try await clients[3].relayDirectory(); XCTFail("missing approval") } catch RuruError.forbidden {}
        XCTAssertEqual(directory.chunkBytes, 32 * 1024)
        let legacy = try JSONDecoder().decode(RuruRelayDirectory.self, from: JSONSerialization.data(withJSONObject: [
            "owner": directory.owner, "term": directory.term, "receipts": [String: String](),
            "keys": directory.keys.mapValues { $0.base64EncodedString() }
        ]))
        XCTAssertNil(legacy.chunkBytes)
        let payload = Data(repeating: 94, count: 65_536)
        for (sender, receiver) in [(directory, legacy), (legacy, directory)] {
            _ = try await clients[0].publish(payload, to: "ivc", using: keys[0], directory: sender, lease: lease)
            let copy = try await clients[1].receive(using: keys[1], directory: receiver)
            XCTAssertEqual(copy?.payload, payload)
        }
        do {
            _ = try await clients[0].publish(Data(count: 2 * 1024 * 1024 - 27), to: "ivc",
                                             using: keys[0], directory: directory, lease: lease)
            XCTFail("Oversize checkpoint accepted")
        } catch RuruError.invalidRequest {}
        let id = try await clients[0].publish(payload, to: "ivc", using: keys[0], directory: directory, lease: lease)
        let other = try await clients[2].receive(using: keys[2], directory: directory)
        XCTAssertNil(other)
        do { _ = try await clients[1].receive(using: keys[2], directory: directory); XCTFail("wrong key") } catch {}
        let inbound = try await clients[1].receive(using: keys[1], directory: directory)
        let transfer = try XCTUnwrap(inbound)
        XCTAssertEqual(transfer.payload, payload)
        XCTAssertEqual(transfer.id, id)
        try await clients[1].acknowledge(transfer)
        let confirmation = try await clients[0].relayDirectory(lease: lease)
        XCTAssertEqual(confirmation.receipts["ivc"], id)
        let replay = try await clients[1].receive(using: keys[1], directory: directory)
        XCTAssertNil(replay)
        let cancelled = try await clients[0].publish(payload, to: "ivc", using: keys[0], directory: directory, lease: lease)
        try await clients[0].cancelTransfer(cancelled, recipient: "ivc", term: lease.term, lease: lease)
        let afterCancel = try await clients[1].receive(using: keys[1], directory: directory)
        XCTAssertNil(afterCancel)
        _ = try await clients[0].publish(payload, to: "ivc", using: keys[0], directory: directory, lease: lease)
        try await server.configureServices([service(tokens.filter { $0.nodeID != "ivc" })])
        do { _ = try await clients[1].receive(using: keys[1], directory: directory); XCTFail("revoked") } catch RuruError.unauthorized {}
        let renewed = try await clients[0].renew(lease)
        XCTAssertTrue(renewed.isValid)
    }

    func testPreferredCandidateArrivesBeforeFirstAcquireAndFallbackGetsFullTurn() {
        var reports = CandidateReports()
        let policy = ServiceControl(priority: ["akl", "ivc"])
        reports.update(node: "ivc", instance: "b", ready: true, now: 0)
        XCTAssertEqual(reports.select(policy, owner: nil, now: 0).selectedNodeID, "ivc")
        reports.update(node: "akl", instance: "a", ready: true, now: 1)
        XCTAssertEqual(reports.select(policy, owner: nil, now: 1).selectedNodeID, "akl")
        XCTAssertEqual(reports.select(policy, owner: nil, now: 21).selectedNodeID, "ivc")
        XCTAssertEqual(reports.select(policy, owner: nil, now: 22).selectedNodeID, "ivc")
        XCTAssertEqual(reports.select(policy, owner: nil, now: 41).selectedNodeID, "akl")
    }

    func testOnlyConfirmedBriefRefreshRestoresReturnTimer() {
        let policy = ServiceControl(priority: ["a", "b"], automaticFailback: true)
        // No lastGrant simulates a same-session renewal after authority restart.
        for interval in [20, 120] {
            var reports = CandidateReports()
            for tick in stride(from: 0, through: 600, by: 20) {
                let now = Double(tick)
                if tick > 0, tick.isMultiple(of: interval) {
                    let id = UUID()
                    reports.downloaded(node: "a", transfer: id, term: 1, now: now)
                    reports.update(node: "a", instance: "same", ready: false, now: now)
                    XCTAssertNil(reports.select(policy, owner: "b", now: now).transferTo)
                    XCTAssertNil(reports.reports["a"])
                    reports.update(node: "a", instance: "same", ready: true, now: now + 1)
                    XCTAssertNil(reports.select(policy, owner: "b", now: now + 1).transferTo)
                    reports.acknowledged(node: "a", transfer: id, term: 1, now: now + 2)
                } else {
                    reports.update(node: "a", instance: "same", ready: true, now: now)
                }
                XCTAssertEqual(reports.select(policy, owner: "b", now: now + 2).transferTo, tick == 600 ? "a" : nil)
            }
        }
    }

    func testWithdrawalInterruptedOrUnverifiedRefreshResetsReturnTimer() {
        for scenario in ["withdrawal", "repeat", "expired", "stale", "different", "replaced", "term", "unconfirmed"] {
            var reports = CandidateReports()
            let transfer = UUID()
            reports.update(node: "a", instance: "one", ready: true, now: 0)
            let at: Double = scenario == "stale" ? 44 : 20
            if scenario != "withdrawal" { reports.downloaded(node: "a", transfer: transfer, term: 1, now: at) }
            reports.update(node: "a", instance: "one", ready: false, now: at)
            if scenario == "repeat" { reports.update(node: "a", instance: "one", ready: false, now: at) }
            reports.update(node: "a", instance: scenario == "replaced" ? "two" : "one", ready: true, now: at + 1)
            if scenario != "unconfirmed" {
                reports.acknowledged(node: "a", transfer: scenario == "different" ? UUID() : transfer,
                                     term: scenario == "term" ? 2 : 1, now: at + (scenario == "expired" ? 11 : 2))
            }
            XCTAssertEqual(reports.reports["a"]?.readySince, at + 1, scenario)
        }
    }

    func testEncryptedRefreshRequiresReceiptBeforeAutomaticReturn() async throws {
        let clock = TestClock(0)
        let store = try LeaseStore(databaseURL: location(), clock: clock.now)
        let keys = try [UInt8(31), 32].map { try RuruTransferIdentity(seed: Data(repeating: $0, count: 32)) }
        let nodes = zip(["a", "b"], keys).map { id, key in
            WitnessNodeToken(nodeID: id, token: String(repeating: id, count: 40), transferKey: key.publicKey)
        }
        let server = try WitnessHTTPServer(store: store, services: [
            .init(clusterID: "bot", token: String(repeating: "s", count: 40), nodeTokens: nodes,
                  leaseSeconds: 300, requireLeaseSessions: true, allowsSharedToken: false, maximumCheckpointAgeSeconds: 10)
        ])
        let port = try await server.start(port: 0)
        defer { Task { await server.stop() } }
        let clients = nodes.map { node in
            RuruLeaseClient(configuration: .init(endpoint: URL(string: "http://127.0.0.1:\(port)")!,
                clusterID: "bot", nodeID: node.nodeID, token: node.token))
        }
        try await store.setControl(.init(priority: ["a", "b"], automaticFailback: true), for: "bot", operationID: UUID())
        let backup = clients[0], owner = clients[1]
        _ = try await owner.reportCandidate(ready: true)
        var grant = try await owner.acquire()
        for _ in 0..<3 {
            clock.advance(180)
            grant = try await owner.renew(grant)
        }
        _ = try await backup.reportCandidate(ready: true)
        try await backup.reportPresence(role: .standby)
        try await backup.reportOperationalStatus(state: .ready, components: [])
        let missing = try await owner.describe()
        XCTAssertEqual(missing.standbyEvidence?.readyCount, 0)
        for _ in 0..<3 {
            clock.advance(9)
            let directory = try await owner.relayDirectory(lease: grant)
            try await owner.publish(Data(count: 35_000), to: "a", using: keys[1], directory: directory, lease: grant)
            let received = try await backup.receive(using: keys[0], directory: directory)
            let transfer = try XCTUnwrap(received)
            let veto = try await backup.reportCandidate(ready: false)
            XCTAssertNil(veto?.transferTo)
            let resumed = try await backup.reportCandidate(ready: true)
            XCTAssertNil(resumed?.transferTo)
            try await backup.acknowledge(transfer)
            let fresh = try await owner.describe()
            XCTAssertEqual(fresh.standbyEvidence?.readyCount, 1)
            XCTAssertLessThanOrEqual(try XCTUnwrap(fresh.standbyEvidence).validForSeconds, 10)
            clock.advance(11)
            try await backup.acknowledge(transfer)
            let stale = try await owner.describe()
            XCTAssertEqual(stale.standbyEvidence?.readyCount, 0, "A replay must not refresh a checkpoint.")
        }
        let decision = try await owner.reportCandidate(ready: true)
        XCTAssertEqual(decision?.selectedNodeID, "b")
        XCTAssertEqual(decision?.transferTo, "a")
    }

    func testPriorityMaintenanceAndAutomaticReturn() {
        var reports = CandidateReports()
        var policy = ServiceControl(priority: ["akl", "ivc"], automaticFailback: true)
        reports.lastGrant = 0
        for time in stride(from: 530.0, through: 590.0, by: 20.0) {
            reports.update(node: "akl", instance: "active", ready: true, now: time)
            XCTAssertNil(reports.select(policy, owner: "ivc", now: time).transferTo)
        }
        XCTAssertEqual(reports.select(policy, owner: "ivc", now: 601).transferTo, "akl")
        XCTAssertEqual(reports.select(policy, owner: nil, now: 602).selectedNodeID, "akl")
        policy.maintenance = ["akl"]
        XCTAssertNil(reports.select(policy, owner: nil, now: 603).selectedNodeID)
        policy.maintenance = []
        policy.automaticFailback = false
        XCTAssertNil(reports.select(policy, owner: "ivc", now: 604).transferTo)
        reports.update(node: "akl", instance: "replacement", ready: true, now: 605)
        policy.automaticFailback = true
        XCTAssertNil(reports.select(policy, owner: "ivc", now: 605).transferTo)
    }

    func testSwitchWhileFinalSyncTemporarilyWithdrawsReadiness() async throws {
        let store = try LeaseStore(databaseURL: location())
        let pair = try [UInt8(11), 12].map { try RuruTransferIdentity(seed: Data(repeating: $0, count: 32)) }
        let nodes = zip(["akl", "ivc"], pair).map { id, key in
            WitnessNodeToken(nodeID: id, token: String(repeating: id, count: 20), transferKey: key.publicKey)
        }
        let server = try WitnessHTTPServer(store: store, services: [
            .init(clusterID: "bot", token: String(repeating: "s", count: 40),
                  nodeTokens: nodes, leaseSeconds: 60, requireLeaseSessions: true, allowsSharedToken: false)
        ])
        let port = try await server.start(port: 0)
        defer { Task { await server.stop() } }
        let clients = nodes.map { node in
            RuruLeaseClient(configuration: .init(endpoint: URL(string: "http://127.0.0.1:\(port)")!,
                clusterID: "bot", nodeID: node.nodeID, token: node.token))
        }
        let akl = clients[0], ivc = clients[1]
        var intent = try await store.setControl(.init(priority: ["akl", "ivc"]), for: "bot", operationID: UUID())
        _ = try await akl.reportCandidate(ready: true)
        let active = try await akl.acquire()
        _ = try await ivc.reportCandidate(ready: true)
        try await store.requestTransfer(cluster: "bot", to: "ivc", revision: intent.revision)
        let directory = try await akl.relayDirectory(lease: active)
        let data = Data(repeating: 42, count: 2 * 1024 * 1024 - 28)
        async let checkpoint = akl.publish(data, to: "ivc", using: pair[0], directory: directory, lease: active)
        let renewal = try await akl.renew(active)
        let sent = try await checkpoint
        XCTAssertEqual(renewal.term, active.term)
        let receiving = try await ivc.reportCandidate(ready: false)
        XCTAssertNil(receiving?.transferTo)
        let transfer = try await ivc.receive(using: pair[1], directory: directory)
        let received = try XCTUnwrap(transfer)
        XCTAssertEqual(received.payload, data)
        let confirmed = try await ivc.reportCandidate(ready: true)
        XCTAssertEqual(confirmed?.transferTo, "ivc")
        try await ivc.acknowledge(received)
        let receipt = try await akl.relayDirectory(lease: renewal)
        XCTAssertEqual(receipt.receipts["ivc"], sent)
        do { _ = try await ivc.acquire(); XCTFail("A receipt cannot bypass the grant") } catch RuruError.ownershipHeld {}
        try await akl.release(renewal)
        let promoted = try await ivc.acquire()
        XCTAssertGreaterThan(promoted.term, active.term)
        let failures = await store.failedTransfers()
        XCTAssertNil(failures["bot"])
        let controls = await store.serviceControls()
        intent = try XCTUnwrap(controls["bot"])
        intent.running = false
        _ = try await store.setControl(intent, for: "bot", operationID: UUID())
        do { _ = try await ivc.renew(promoted); XCTFail("Stop permitted renewal") } catch RuruError.forbidden {}
        do { _ = try await akl.acquire(); XCTFail("Stop permitted acquisition") } catch RuruError.forbidden {}
    }

    func testDepartureReservationAndFailedTransferTimeout() async throws {
        let clock = TestClock(0)
        let store = try LeaseStore(databaseURL: location(), clock: clock.now)
        let keys = ["akl", "ivc"].map { WitnessNodeToken(nodeID: $0, token: String(repeating: $0, count: 20)) }
        let server = try WitnessHTTPServer(store: store, services: [.init(clusterID: "bot", token: String(repeating: "x", count: 40), nodeTokens: keys)])
        let port = try await server.start(port: 0)
        defer { Task { await server.stop() } }
        let clients = keys.map { key in
            RuruLeaseClient(configuration: .init(endpoint: URL(string: "http://127.0.0.1:\(port)")!,
                clusterID: "bot", nodeID: key.nodeID, token: key.token))
        }
        let intent = try await store.setControl(.init(priority: ["akl", "ivc"]), for: "bot", operationID: UUID())
        _ = try await clients[0].reportCandidate(ready: true)
        _ = try await clients[1].reportCandidate(ready: true)
        let first = try await clients[0].acquire()
        let target = try await clients[0].planDeparture(lease: first)
        XCTAssertEqual(target, "ivc")
        try await clients[0].release(first)
        do { _ = try await clients[0].acquire(); XCTFail("departing writer regained ownership") } catch RuruError.ownershipHeld {}
        let second = try await clients[1].acquire()
        XCTAssertGreaterThan(second.term, first.term)
        let operation = UUID()
        try await store.requestTransfer(cluster: "bot", to: "akl", revision: intent.revision, operationID: operation)
        try await store.requestTransfer(cluster: "bot", to: "akl", revision: intent.revision, operationID: operation)
        clock.advance(61)
        let failed = await store.failedTransfers()
        XCTAssertEqual(failed["bot"], "akl")
    }

    func testHeartbeatThroughRealListenerAndRevocation() async throws {
        let store = try LeaseStore(databaseURL: location())
        let server = try WitnessHTTPServer(store: store, services: [])
        let port = try await server.start(port: 0)
        defer { Task { await server.stop() } }
        let target = MonitorTarget(name: "WAN job", kind: .http, purpose: .heartbeat)
        XCTAssertTrue(target.isValid)
        XCTAssertFalse(target.isWebPermitted)
        let token = String(repeating: "t", count: 40)
        await server.heartbeats.configure([target.id: token])
        await server.heartbeats.setListening(true)
        let initial = await server.heartbeats.read(target)
        XCTAssertTrue(initial.inconclusive)
        let endpoint = URL(string: "http://127.0.0.1:\(port)")!
        try await RuruHeartbeat.checkIn(endpoint: endpoint, token: token)
        let fresh = await server.heartbeats.read(target)
        XCTAssertTrue(fresh.ok)
        let overdue = await server.heartbeats.read(target, now: .now + .seconds(125))
        XCTAssertTrue(overdue.isFailure)
        await server.heartbeats.configure([:])
        do { try await RuruHeartbeat.checkIn(endpoint: endpoint, token: token); XCTFail("revoked") } catch RuruError.unauthorized {}
    }

    func testUniFiSelectionCannotBecomeAnAddressOrWebTarget() {
        XCTAssertFalse(UniFiPresence.validConsole("../admin"))
        XCTAssertFalse(UniFiPresence.validConsole("host?key=value"))
        var target = MonitorTarget(name: "AKL", kind: .tcp, purpose: .device)
        target.presence = .init(console: "ABC:123", site: UUID(), client: UUID())
        XCTAssertTrue(target.isValid)
        XCTAssertFalse(target.isWebPermitted)
        target.requiresNumericHost = true
        XCTAssertFalse(target.isValid)
    }
}
