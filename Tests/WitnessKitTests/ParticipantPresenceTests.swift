import Foundation
import XCTest
@testable import WitnessKit

final class ParticipantPresenceTests: XCTestCase {
    private let token = String(repeating: "test-only-", count: 4)
    private var services: [WitnessServiceCredential] {
        [.init(clusterID: "app", token: token), .init(clusterID: "other", token: String(repeating: "other-only-", count: 4))]
    }
    private func request(_ node: String = "backup", cluster: String = "app", token: String? = nil,
                         name: String? = "Backup Mac", version: Int = 1, webUIURL: String? = nil) throws -> HTTPRequest {
        .init(method: "POST", path: "/v1/participants/report", headers: ["authorization": "Bearer " + (token ?? self.token)],
              body: try JSONEncoder().encode(ParticipantReport(clusterID: cluster, nodeID: node, nodeName: name, role: .standby, version: version, webUIURL: webUIURL)))
    }

    func testWebsiteValidationFreshnessAndWithdrawal() async throws {
        let clock = TestClock(0)
        let presence = ParticipantPresence(clock: clock.now)
        try await presence.configureServices(services)
        let accepted = await presence.route(try request(webUIURL: "https://Failover.Example.com:443/"))
        XCTAssertEqual(accepted.status, 200)
        for value in ["http://example.com", "https://user:secret@example.com", "https://example.com?token=secret",
                      "https://example.com#secret", "https://example.com/login", "https://example.com)/[link]",
                      "https://example.com\n", String(repeating: "a", count: 257)] {
            let rejected = await presence.route(try request(webUIURL: value))
            XCTAssertEqual(rejected.status, 400, value)
        }
        var snapshot = await presence.snapshot()
        XCTAssertEqual(snapshot.first?.webUIURL, "https://failover.example.com")
        clock.advance(45)
        snapshot = await presence.snapshot()
        XCTAssertNil(snapshot.first?.webUIURL, "Stale reports must not advertise a current website")
        _ = await presence.route(try request(webUIURL: "https://new.example.com"))
        snapshot = await presence.snapshot()
        XCTAssertEqual(snapshot.first?.webUIURL, "https://new.example.com")
        _ = await presence.route(try request())
        snapshot = await presence.snapshot()
        XCTAssertNil(snapshot.first?.webUIURL, "Omitting the website withdraws the prior address")
    }

    func testOwnerObservationDistinguishesWithdrawalAndStaleness() async throws {
        let clock = TestClock(0)
        let presence = ParticipantPresence(clock: clock.now)
        try await presence.configureServices(services)
        _ = await presence.route(try request(webUIURL: "https://backup.example.com"))
        let fresh = await presence.ownerObservation(clusterID: "app", nodeID: "backup")
        XCTAssertEqual(fresh?.origin, "https://backup.example.com")
        XCTAssertEqual(fresh?.nodeBound, false)
        clock.advance(45)
        let stale = await presence.ownerObservation(clusterID: "app", nodeID: "backup")
        XCTAssertEqual(stale?.age, 45)
        _ = await presence.route(try request())
        let withdrawn = await presence.ownerObservation(clusterID: "app", nodeID: "backup")
        XCTAssertNil(withdrawn?.origin)
        XCTAssertEqual(withdrawn?.age, 0)
    }

    func testOwnerLocationRouterFreshStaleAndNoOrigin() async throws {
        let clock = TestClock(1)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RuruLocation-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = try LeaseStore(databaseURL: folder.appendingPathComponent("leases.duckdb"), clock: clock.now)
        let service = WitnessServiceCredential(clusterID: "app", token: token, leaseSeconds: 300)
        let presence = ParticipantPresence(clock: clock.now)
        try await presence.configureServices([service])
        let router = try WitnessRouter(store: store, services: [service], participants: presence, lookupClock: clock.now)
        let lookup = HTTPRequest(method: "GET", path: "/v1/participants/owner-location",
                                 headers: ["authorization": "Bearer " + token], body: Data())
        let grant = await store.apply(.acquire, request: LeaseRequest(clusterID: "app", nodeID: "backup", term: 0), leaseDuration: 300)
        XCTAssertEqual(grant.status, 200)
        func body(_ result: LeaseReply) throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: result.body) as? [String: Any])
        }
        let absent = try body(await router.route(lookup))
        XCTAssertEqual(absent["unavailableReason"] as? String, "noReport")
        _ = await router.route(try request(webUIURL: "https://backup.example.com"))
        let located = try body(await router.route(lookup))
        XCTAssertEqual(located["state"] as? String, "located")
        XCTAssertEqual(located["validForSeconds"] as? Double, 45)
        clock.advance(45)
        let stale = try body(await router.route(lookup))
        XCTAssertEqual(stale["unavailableReason"] as? String, "stale")
        XCTAssertNil(stale["origin"])
        _ = await router.route(try request())
        let withdrawn = try body(await router.route(lookup))
        XCTAssertEqual(withdrawn["unavailableReason"] as? String, "noOrigin")
        XCTAssertNil(withdrawn["origin"])
    }

    func testOwnerLocationShowsRestartQuarantine() async throws {
        let clock = TestClock(1)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RuruLocationRestart-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("leases.duckdb")
        var store: LeaseStore? = try LeaseStore(databaseURL: url, clock: clock.now)
        _ = await store!.apply(.acquire, request: LeaseRequest(clusterID: "app", nodeID: "backup", term: 0))
        store = nil
        let restarted = try LeaseStore(databaseURL: url, clock: clock.now)
        let service = WitnessServiceCredential(clusterID: "app", token: token)
        let router = try WitnessRouter(store: restarted, services: [service], lookupClock: clock.now)
        let lookup = HTTPRequest(method: "GET", path: "/v1/participants/owner-location",
                                 headers: ["authorization": "Bearer " + token], body: Data())
        let response = await router.route(lookup)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: response.body) as? [String: Any])
        XCTAssertEqual(json["state"] as? String, "recovering")
        XCTAssertNil(json["origin"])
    }

    func testOwnerLocationReturnsConflictWhenOwnerChangesTwice() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RuruLocationRace-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = try LeaseStore(databaseURL: folder.appendingPathComponent("leases.duckdb"))
        let service = WitnessServiceCredential(clusterID: "app", token: token)
        _ = await store.apply(.acquire, request: LeaseRequest(clusterID: "app", nodeID: "a", term: 0))
        let router = try WitnessRouter(store: store, services: [service], lookupObservationHook: {
            guard let lease = try? await store.status(for: "app").lease, !lease.ownerNodeID.isEmpty else { return }
            _ = await store.apply(.release, request: LeaseRequest(clusterID: "app", nodeID: lease.ownerNodeID, term: lease.term))
            let next = lease.ownerNodeID == "a" ? "b" : "a"
            _ = await store.apply(.acquire, request: LeaseRequest(clusterID: "app", nodeID: next, term: lease.term))
        })
        let lookup = HTTPRequest(method: "GET", path: "/v1/participants/owner-location",
                                 headers: ["authorization": "Bearer " + token], body: Data())
        let reply = await router.route(lookup)
        XCTAssertEqual(reply.status, 409)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: reply.body) as? [String: String])
        XCTAssertEqual(json["error"], "owner_changed")
    }

    func testAuthenticationValidationAndServiceIsolation() async throws {
        let presence = ParticipantPresence()
        try await presence.configureServices(services)
        for (request, status) in [
            (try request(token: "wrong"), 401), (try request(cluster: "other"), 403),
            (try request(version: 2), 409), (try request(""), 400),
            (try request(name: "invalid\nname"), 400), (try request(String(repeating: "x", count: 129)), 400)
        ] {
            let reply = await presence.route(request)
            XCTAssertEqual(reply.status, status)
        }
        let empty = await presence.snapshot()
        XCTAssertTrue(empty.isEmpty)
        let accepted = await presence.route(try request())
        XCTAssertEqual(accepted.status, 200)
        let snapshot = await presence.snapshot()
        XCTAssertEqual(snapshot.count, 1)
        XCTAssertEqual(snapshot.first?.role, .standby)
        XCTAssertEqual(snapshot.first?.nodeName, "Backup Mac")
        let oversized = await presence.route(.init(method: "POST", path: "/v1/participants/report",
            headers: ["authorization": "Bearer " + token], body: Data(repeating: 32, count: 4097)))
        XCTAssertEqual(oversized.status, 400)
    }

    func testFreshStaleExpiredAndRestartWithoutDurableOwnership() async throws {
        let clock = TestClock(0)
        let presence = ParticipantPresence(clock: clock.now)
        try await presence.configureServices(services)
        _ = await presence.route(try request())
        clock.advance(44)
        var snapshot = await presence.snapshot()
        XCTAssertTrue(try XCTUnwrap(snapshot.first).fresh)
        clock.advance(1)
        snapshot = await presence.snapshot()
        XCTAssertFalse(try XCTUnwrap(snapshot.first).fresh)
        XCTAssertEqual(snapshot.first?.ageSeconds, 45)
        _ = await presence.route(try request(name: "Renamed Backup"))
        snapshot = await presence.snapshot()
        XCTAssertTrue(try XCTUnwrap(snapshot.first).fresh)
        XCTAssertEqual(snapshot.first?.nodeName, "Renamed Backup")
        clock.advance(600)
        snapshot = await presence.snapshot()
        XCTAssertTrue(snapshot.isEmpty)
        let restarted = ParticipantPresence(clock: clock.now)
        try await restarted.configureServices(services)
        let empty = await restarted.snapshot()
        XCTAssertTrue(empty.isEmpty)
    }

    func testBoundsRefreshAndCredentialRevocation() async throws {
        let presence = ParticipantPresence()
        try await presence.configureServices(services)
        for index in 0..<ParticipantPresence.maxNodesPerService {
            let reply = await presence.route(try request("node-\(index)"))
            XCTAssertEqual(reply.status, 200)
        }
        let full = await presence.route(try request("overflow"))
        XCTAssertEqual(full.status, 429)
        let refreshed = await presence.route(try request("node-0"))
        XCTAssertEqual(refreshed.status, 200)
        try await presence.configureServices(services)
        let retained = await presence.snapshot()
        XCTAssertEqual(retained.count, ParticipantPresence.maxNodesPerService)
        try await presence.configureServices([.init(clusterID: "app", token: String(repeating: "new-only-", count: 4))])
        let cleared = await presence.snapshot()
        XCTAssertTrue(cleared.isEmpty)
        let revoked = await presence.route(try request())
        XCTAssertEqual(revoked.status, 401)
        try await presence.configureServices([])
        let removed = await presence.route(try request(token: String(repeating: "new-only-", count: 4)))
        XCTAssertEqual(removed.status, 401)
    }
}
