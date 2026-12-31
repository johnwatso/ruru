import Foundation
import RuruClient
import XCTest
@testable import WitnessKit

/// Runs the published RuruClient against the real server: the behaviour every
/// client must handle. See Documentation/INTEGRATIONS.md for the checklist.
final class ClientConformanceTests: XCTestCase {
    private let token = String(repeating: "conformance-", count: 4)

    private func authority(leaseSeconds: Double = 10, clock: (@Sendable () -> Double)? = nil,
                           url: URL? = nil) async throws -> (WitnessHTTPServer, URL, URL) {
        let database: URL
        if let url { database = url } else {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RuruConformance-\(UUID().uuidString)")
            addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
            database = folder.appendingPathComponent("leases.duckdb")
        }
        let store = try LeaseStore(databaseURL: database, clock: clock)
        let server = try WitnessHTTPServer(store: store, services: [
            WitnessServiceCredential(clusterID: "bot", token: token, leaseSeconds: leaseSeconds)
        ])
        let port = try await server.start(port: 0)
        return (server, URL(string: "http://127.0.0.1:\(port)")!, database)
    }

    private func client(_ endpoint: URL, node: String, token: String? = nil) -> RuruLeaseClient {
        RuruLeaseClient(configuration: .init(endpoint: endpoint, clusterID: "bot", nodeID: node,
                                             nodeName: node.capitalized + " Mac", token: token ?? self.token),
                        session: URLSession(configuration: .ephemeral))
    }

    func testApplicationConfirmationIsOptInAndFollowsTheGrant() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = try LeaseStore(databaseURL: folder.appendingPathComponent("recovery.duckdb"))
        let nodes = ["one", "two"].map { WitnessNodeToken(nodeID: $0, token: UUID().uuidString) }
        let server = try WitnessHTTPServer(store: store, services: [
            .init(clusterID: "bot", token: token, nodeTokens: nodes, requireLeaseSessions: true)
        ])
        let port = try await server.start(bindAddress: "127.0.0.1", port: 0)
        defer { Task { await server.stop() } }
        let endpoint = URL(string: "http://127.0.0.1:\(port)")!
        let a = client(endpoint, node: "one", token: nodes[0].token)
        let b = client(endpoint, node: "two", token: nodes[1].token)
        let description = try await a.describe()
        XCTAssertTrue(description.supports("applicationConfirmation"))
        let first = try await a.acquire()
        try await b.reportOperationalStatus(state: .ready, components: [])
        try await a.release(first)
        let second = try await b.acquire()
        let before = try await store.snapshot()
        XCTAssertTrue(before.participantActivity.isEmpty)
        for client in [a, b] {
            do { try await client.confirmApplicationReady(for: first); XCTFail("Accepted stale grant") }
            catch { XCTAssertEqual(error as? RuruError, .invalidRequest) }
        }
        try await b.confirmApplicationReady(for: second)
        let renewed = try await b.renew(second)
        try await b.confirmApplicationReady(for: renewed)
        try await b.release(renewed)
        let after = try await store.snapshot()
        XCTAssertEqual(after.participantActivity.map(\.nodeID), ["two"])
        XCTAssertEqual(after.participantActivity.first?.confirmedTerm, second.term)
    }

    func testStandbyEvidenceRequiresFreshPairedCandidateWithStandbyRole() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = try LeaseStore(databaseURL: folder.appendingPathComponent("standby.duckdb"))
        let nodes = ["one", "two"].map { WitnessNodeToken(nodeID: $0, token: UUID().uuidString) }
        let server = try WitnessHTTPServer(store: store, services: [
            .init(clusterID: "bot", token: token, nodeTokens: nodes, requireLeaseSessions: true)
        ])
        let port = try await server.start(bindAddress: "127.0.0.1", port: 0)
        defer { Task { await server.stop() } }
        let endpoint = URL(string: "http://127.0.0.1:\(port)")!
        let a = client(endpoint, node: "one", token: nodes[0].token)
        let b = client(endpoint, node: "two", token: nodes[1].token)
        _ = try await store.setControl(.init(priority: ["one", "two"]), for: "bot", operationID: UUID())
        _ = try await a.reportCandidate(ready: true)
        let grant = try await a.acquire()
        let initial = try await a.describe()
        XCTAssertTrue(initial.supports("standbyEvidence"))
        XCTAssertEqual(initial.standbyEvidence?.readyCount, 0)
        _ = try await b.reportCandidate(ready: true)
        try await b.reportPresence(role: .standby)
        try await b.reportOperationalStatus(state: .ready, components: [])
        let protected = try await a.describe()
        XCTAssertEqual(protected.standbyEvidence?.readyCount, 1)
        XCTAssertLessThanOrEqual(try XCTUnwrap(protected.standbyEvidence).validForSeconds, 30)
        _ = try await b.reportCandidate(ready: false)
        let withdrawn = try await a.describe()
        XCTAssertEqual(withdrawn.standbyEvidence?.readyCount, 0)
        try await a.release(grant)
        let released = try await b.describe()
        XCTAssertNil(released.standbyEvidence)
    }

    func testPairedDiagnosticsAreDiscoverablePrivateAndCannotSubstituteForReadinessOrAuthority() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = try LeaseStore(databaseURL: folder.appendingPathComponent("diagnostics.duckdb"))
        let nodes = ["one", "two"].map { WitnessNodeToken(nodeID: $0, token: UUID().uuidString) }
        let server = try WitnessHTTPServer(store: store, services: [
            .init(clusterID: "bot", token: token, nodeTokens: nodes, requireLeaseSessions: true)
        ])
        let port = try await server.start(bindAddress: "127.0.0.1", port: 0)
        defer { Task { await server.stop() } }
        let endpoint = URL(string: "http://127.0.0.1:\(port)")!
        let a = client(endpoint, node: "one", token: nodes[0].token)
        let b = client(endpoint, node: "two", token: nodes[1].token)
        let fallback = try await client(endpoint, node: "legacy", token: token).describe()
        XCTAssertTrue(fallback.supports("operationalStatus"))
        XCTAssertFalse(fallback.supports("applicationDiagnostics"))
        let service = try await b.describe()
        XCTAssertTrue(service.supports("applicationDiagnostics"))
        _ = try await store.setControl(.init(priority: ["one", "two"]), for: "bot", operationID: UUID())
        _ = try await a.reportCandidate(ready: true)
        let grant = try await a.acquire()
        _ = try await b.reportCandidate(ready: true)
        try await b.reportPresence(role: .standby)
        try await b.reportOperationalStatus(document: .init(
            app: .init(id: "app.worker", name: "Queue Worker"), state: .degraded,
            components: [.init(id: "storage", name: "Archive storage", state: .ready)],
            metrics: [.init(id: "jobs", name: "Pending jobs", value: 3, unit: "count")]), dependencies: ["storage"])
        let unready = try await a.describe()
        XCTAssertEqual(unready.standbyEvidence?.readyCount, 0)
        XCTAssertEqual(unready.lease?.term, grant.term)
        XCTAssertEqual(unready.lease?.ownerNodeID, "one")
        let reports = await server.operationalStatus.snapshot()
        let detail = try XCTUnwrap(reports.first { $0.nodeID == "two" }?.diagnostics)
        XCTAssertEqual(detail.app.name, "Queue Worker")
        XCTAssertEqual(detail.labels.first?.dependency, true)
        XCTAssertEqual(detail.metrics.first?.value, 3)
        var request = URLRequest(url: endpoint.appendingPathComponent("v1/service"))
        request.setValue("Bearer " + nodes[0].token, forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Queue Worker"))
        try await b.reportOperationalStatus(document: .init(app: .init(id: "app.worker", name: "Queue Worker"),
            state: .ready, components: [.init(id: "storage", name: "Archive storage", state: .degraded)]))
        let ready = try await a.describe()
        XCTAssertEqual(ready.standbyEvidence?.readyCount, 1)
        let after = try await store.snapshot()
        XCTAssertTrue(after.participantActivity.isEmpty)
        XCTAssertEqual(after.leases.first?.ownerNodeID, "one")
        XCTAssertEqual(after.leases.first?.term, grant.term)
        try await a.release(grant)
    }

    func testPublicHealthIsUnauthenticatedAndContainsReadinessOnly() async throws {
        let (server, endpoint, _) = try await authority()
        defer { Task { await server.stop() } }
        var request = URLRequest(url: endpoint.appendingPathComponent("health"))
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)

        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: data) as? [String: Bool], ["ready": true])
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }

    func testOneOwnerAtATimeWithRisingFencingTerms() async throws {
        let (server, endpoint, _) = try await authority(leaseSeconds: 20)
        defer { Task { await server.stop() } }
        let home = client(endpoint, node: "home"), backup = client(endpoint, node: "backup")
        let first = try await home.acquire()
        XCTAssertEqual(first.duration, .seconds(20))
        do { _ = try await backup.acquire(); XCTFail("Two owners") } catch { XCTAssertEqual(error as? RuruError, .ownershipHeld) }
        let renewed = try await home.renew(first)
        XCTAssertEqual(renewed.term, first.term)
        try await home.release(renewed)
        do { _ = try await home.renew(renewed); XCTFail("Renewed a released lease") }
        catch { XCTAssertEqual(error as? RuruError, .ownershipLost) }
        let second = try await backup.acquire()
        XCTAssertGreaterThan(second.term, first.term)
        let description = try await backup.describe()
        XCTAssertEqual(description.lease?.ownerNodeID, "backup")
        XCTAssertTrue(description.supports("lease"))
        do { _ = try await client(endpoint, node: "x", token: String(repeating: "wrong-token-", count: 4)).acquire(); XCTFail() }
        catch { XCTAssertEqual(error as? RuruError, .unauthorized) }
    }

    func testMinimumTermReleasesAnInsufficientRealServerGrant() async throws {
        let (server, endpoint, _) = try await authority(leaseSeconds: 20)
        defer { Task { await server.stop() } }
        let home = client(endpoint, node: "home")
        let original = try await home.acquire()

        do { _ = try await home.acquire(minimumTerm: original.term + 1); XCTFail("Accepted an insufficient term") }
        catch { XCTAssertEqual(error as? RuruError, .ownershipLost) }

        let description = try await home.describe()
        XCTAssertNil(description.lease?.ownerNodeID)
        XCTAssertEqual(description.lease?.term, original.term)
        let successor = try await client(endpoint, node: "backup").acquire()
        XCTAssertGreaterThan(successor.term, original.term)
    }

    func testOwnerLocationThroughPublicClient() async throws {
        let (server, endpoint, _) = try await authority(leaseSeconds: 30)
        defer { Task { await server.stop() } }
        let owner = client(endpoint, node: "home"), backup = client(endpoint, node: "backup")
        let description = try await backup.describe()
        XCTAssertTrue(description.supports("ownerLocation"))
        let empty = try await backup.ownerLocation()
        XCTAssertEqual(empty.state, .noOwner)
        let lease = try await owner.acquire()
        try await owner.reportPresence(role: .active, webUIURL: URL(string: "https://home.example.com"))
        let location = try await backup.ownerLocation()
        XCTAssertEqual(location.state, .located)
        XCTAssertEqual(location.ownerNodeID, "home")
        XCTAssertEqual(location.term, lease.term)
        XCTAssertEqual(location.origin?.absoluteString, "https://home.example.com")
        XCTAssertEqual(location.nodeBoundReport, false)
        XCTAssertGreaterThan(try XCTUnwrap(location.validForSeconds), 0)
        try await owner.release(lease)
        let released = try await backup.ownerLocation()
        XCTAssertEqual(released.state, .noOwner)
    }

    func testStandbyPresenceIsVisibleWithoutChangingOwnerOrTerm() async throws {
        let (server, endpoint, _) = try await authority(leaseSeconds: 30)
        defer { Task { await server.stop() } }
        let primary = client(endpoint, node: "home"), backup = client(endpoint, node: "backup")
        let lease = try await primary.acquire()
        let discovery = try await backup.describe()
        XCTAssertTrue(discovery.supports("participantPresence"))
        try await primary.reportPresence(role: .active)
        try await backup.reportPresence(role: .standby, webUIURL: URL(string: "https://failover.example.com"),
                                        powerSource: .ups, externalPower: false,
                                        batteryPercent: 87, batteryTimeRemaining: 3_600)
        let participants = await server.participants.snapshot()
        XCTAssertEqual(Set(participants.map(\.nodeID)), ["home", "backup"])
        XCTAssertEqual(participants.first { $0.nodeID == "backup" }?.role, .standby)
        XCTAssertEqual(participants.first { $0.nodeID == "backup" }?.webUIURL, "https://failover.example.com")
        let backupPresence = try XCTUnwrap(participants.first { $0.nodeID == "backup" })
        XCTAssertEqual(backupPresence.powerSource, .ups)
        XCTAssertEqual(backupPresence.externalPower, false)
        XCTAssertEqual(backupPresence.batteryPercent, 87)
        XCTAssertEqual(backupPresence.batteryTimeRemaining, 3_600)
        XCTAssertNil(participants.first { $0.nodeID == "home" }?.webUIURL)
        let unchanged = try await backup.describe()
        XCTAssertEqual(unchanged.lease?.ownerNodeID, "home")
        XCTAssertEqual(unchanged.lease?.term, lease.term)
        let renewed = try await primary.renew(lease)
        XCTAssertEqual(renewed.term, lease.term)
        try await server.configureServices([])
        let cleared = await server.participants.snapshot()
        XCTAssertTrue(cleared.isEmpty)
        do { try await backup.reportPresence(role: .standby); XCTFail("Removed service reported") }
        catch { XCTAssertEqual(error as? RuruError, .unauthorized) }
    }

    func testOperationalStatusIsVisibleWithoutChangingOwnerOrTerm() async throws {
        let (server, endpoint, _) = try await authority(leaseSeconds: 30)
        defer { Task { await server.stop() } }
        let primary = client(endpoint, node: "home"), backup = client(endpoint, node: "backup")
        let lease = try await primary.acquire()
        let discovery = try await backup.describe()
        XCTAssertTrue(discovery.supports("operationalStatus"))
        try await backup.reportOperationalStatus(state: .degraded, components: [
            .init(namespace: "swiftbot", id: "peer-sync", state: .degraded, reasonCode: "peer_unreachable")
        ])
        let observations = await server.operationalStatus.snapshot()
        let observation = try XCTUnwrap(observations.first)
        XCTAssertEqual(observation.nodeID, "backup")
        XCTAssertEqual(observation.state, .degraded)
        let unchanged = try await backup.describe()
        XCTAssertEqual(unchanged.lease?.ownerNodeID, "home")
        XCTAssertEqual(unchanged.lease?.term, lease.term)
    }

    func testMaintainHandsOverWhenTheOwnerStops() async throws {
        let (server, endpoint, _) = try await authority()
        defer { Task { await server.stop() } }
        let states = StateLog()
        let homeClient = client(endpoint, node: "home"), backupClient = client(endpoint, node: "backup")
        let home = Task { await homeClient.maintain(retryInterval: .milliseconds(100)) { await states.add("home", $0) } }
        try await states.wait { $0.contains { $0.0 == "home" && $0.1.isOwner } }
        let backup = Task { await backupClient.maintain(retryInterval: .milliseconds(100)) { await states.add("backup", $0) } }
        try await states.wait { $0.contains { $0.0 == "backup" && $0.1 == .standby } }
        home.cancel()
        await home.value
        try await states.wait { $0.contains { $0.0 == "backup" && $0.1.isOwner } }
        backup.cancel()
        await backup.value
        let terms = await states.entries.compactMap { entry -> Int64? in
            if case .owner(let lease) = entry.1 { return lease.term } else { return nil }
        }
        XCTAssertEqual(terms, terms.sorted())
    }

    func testRestartQuarantineIsReportedAsRecovering() async throws {
        let clock = TestClock(0)
        var first: (WitnessHTTPServer, URL, URL)? = try await authority(clock: clock.now)
        let database = first!.2
        let primary = client(first!.1, node: "home")
        let held = try await primary.acquire()
        await first!.0.stop()
        first = nil
        // NWListener cancellation releases its closures asynchronously on its
        // background queue; allow the previous LeaseStore to deinit its lock.
        var restarted: (WitnessHTTPServer, URL, URL)?
        let deadline = ContinuousClock.now + .seconds(2)
        while restarted == nil {
            do {
                restarted = try await authority(clock: clock.now, url: database)
            } catch WitnessError.alreadyRunning where ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(25))
            }
        }
        let (server, endpoint, _) = try XCTUnwrap(restarted)
        defer { Task { await server.stop() } }
        // The loopback fixture receives a new ephemeral port after restart;
        // production clients retain the same public endpoint. Rebuild only the
        // transport binding while preserving the lease granted before restart.
        let restartedPrimary = client(endpoint, node: "home")
        // Restart quarantine refuses every new grant. The holder of the one
        // session that may be outstanding (proven by its secret) resumes it
        // (FO-06); no other node can take ownership meanwhile.
        XCTAssertTrue(held.isSessionBound)
        do { _ = try await client(endpoint, node: "backup").acquire(); XCTFail() }
        catch { XCTAssertEqual(error as? RuruError, .recovering) }
        let resumed = try await restartedPrimary.renew(held)
        XCTAssertEqual(resumed.term, held.term)
        do { _ = try await client(endpoint, node: "backup").acquire(); XCTFail() }
        catch { XCTAssertEqual(error as? RuruError, .ownershipHeld) }
        try await restartedPrimary.release(resumed)
        let lease = try await client(endpoint, node: "backup").acquire()
        XCTAssertEqual(lease.term, held.term + 1)
    }
}

private actor StateLog {
    private(set) var entries: [(String, RuruLeaseState)] = []
    func add(_ node: String, _ state: RuruLeaseState) { entries.append((node, state)) }
    func wait(timeout: Duration = .seconds(5), until condition: @Sendable ([(String, RuruLeaseState)]) -> Bool) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition(entries) {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out; states: \(entries.map { "\($0.0)=\($0.1)" })")
                throw POSIXError(.ETIMEDOUT)
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

private extension RuruLeaseState {
    var isOwner: Bool { if case .owner = self { true } else { false } }
}
