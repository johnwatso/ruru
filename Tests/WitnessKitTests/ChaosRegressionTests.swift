import Foundation
import XCTest
@testable import WitnessKit

/// Deterministic regressions distilled from the December 2026 chaos campaign
/// (Documentation/Audit/2026-12). Each was first written to reproduce the 0.2.0
/// behaviour; these versions assert the 0.2.1 behaviour. Where the legacy
/// protocol necessarily keeps the old behaviour, the test shows that requiring
/// lease sessions closes it.
final class ChaosRegressionTests: XCTestCase {
    private func store(_ clock: TestClock) throws -> LeaseStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("RuruChaosRegression-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return try LeaseStore(databaseURL: url.appendingPathComponent("leases.duckdb"), clock: clock.now)
    }

    private func grant(_ reply: LeaseReply) -> LeaseGrant? {
        reply.status == 200 ? try? JSONDecoder().decode(LeaseGrant.self, from: reply.body) : nil
    }

    private func legacy(_ node: String, _ term: Int64 = 0) -> LeaseRequest {
        LeaseRequest(clusterID: "bot", nodeID: node, term: term)
    }

    private func session(_ node: String, _ instance: String, _ secret: String, _ term: Int64 = 0) -> LeaseRequest {
        LeaseRequest(clusterID: "bot", nodeID: node, term: term, instanceID: instance + "-instance-0123456789",
                     leaseID: String(repeating: secret, count: 32 / secret.count + 1))
    }

    /// Chaos 17 / FO-01. 0.2.0: a second process with the same node ID received
    /// the live grant and term, and both renewed it indefinitely.
    func testDuplicateProcessIsRefusedTheLiveGrant() async throws {
        let clock = TestClock()
        let store = try store(clock)
        let reply1 = await store.apply(.acquire, request: session("A", "one", "a"), leaseDuration: 10)
        let first = try XCTUnwrap(grant(reply1))
        clock.advance(3)
        let second = await store.apply(.acquire, request: session("A", "two", "b"), leaseDuration: 10)
        XCTAssertEqual(second.status, 409)
        for _ in 0..<5 {
            clock.advance(3)
            let value1 = grant(await store.apply(.renew, request: session("A", "one", "a", first.term), leaseDuration: 10))
            XCTAssertNotNil(value1)
            let other = await store.apply(.renew, request: session("A", "two", "b", first.term), leaseDuration: 10)
            XCTAssertEqual(other.status, 409)
        }
    }

    /// Legacy clients cannot be told apart, so the 0.2.0 behaviour remains for
    /// them; requiring sessions refuses them before any state is read.
    func testLegacyDuplicateIdentityIsClosedByRequiringSessions() async throws {
        let clock = TestClock()
        let store = try store(clock)
        let reply2 = await store.apply(.acquire, request: legacy("A"), leaseDuration: 10)
        let first = try XCTUnwrap(grant(reply2))
        clock.advance(3)
        let reply3 = await store.apply(.acquire, request: legacy("A"), leaseDuration: 10)
        let shared = try XCTUnwrap(grant(reply3))
        XCTAssertEqual(shared.term, first.term, "legacy residual: documented in LEASE_REFERENCES.md")
        let refused = await store.apply(.acquire, request: legacy("A"), leaseDuration: 10, requireSessions: true)
        XCTAssertEqual(refused.status, 403)
    }

    /// Chaos 09 / CH-01. 0.2.0: an owner whose responses were lost but whose
    /// requests arrived re-captured every expiry and starved a healthy standby.
    func testOneWayResponseLossCannotStarveAHealthyStandby() async throws {
        let clock = TestClock(0)
        let store = try store(clock)
        var phantomTerms = Set<Int64>()
        var standbyGrants = 0
        // A polls on whole seconds with the same pending secret (it never sees an
        // answer, so it never retires it); B polls on half seconds.
        for tick in 0..<240 {
            if tick.isMultiple(of: 2) {
                if let g = grant(await store.apply(.acquire, request: session("A", "one", "a"), leaseDuration: 10)) { phantomTerms.insert(g.term) }
            } else if grant(await store.apply(.acquire, request: session("B", "two", "b"), leaseDuration: 10)) != nil {
                standbyGrants += 1
            }
            clock.advance(0.5)
        }
        XCTAssertEqual(phantomTerms.count, 1, "the partitioned node got one grant, never a second")
        XCTAssertGreaterThan(standbyGrants, 0, "the standby took over after that grant expired")
    }

    func testEndedSessionCannotAcquireAgain() async throws {
        let clock = TestClock(0)
        let store = try store(clock)
        let reply4 = await store.apply(.acquire, request: session("A", "one", "a"), leaseDuration: 10)
        let first = try XCTUnwrap(grant(reply4))
        // After a release, a delayed duplicate of the original acquire arrives.
        _ = await store.apply(.release, request: session("A", "one", "a", first.term))
        let revived = await store.apply(.acquire, request: session("A", "one", "a"), leaseDuration: 10)
        XCTAssertEqual(revived.status, 409)
        XCTAssertEqual(String(decoding: revived.body, as: UTF8.self), #"{"error":"lease_session_ended"}"#)
        // And after expiry.
        let reply5 = await store.apply(.acquire, request: session("A", "one", "c"), leaseDuration: 10)
        let second = try XCTUnwrap(grant(reply5))
        clock.advance(10.01)
        let expired = await store.apply(.acquire, request: session("A", "one", "c"), leaseDuration: 10)
        XCTAssertEqual(expired.status, 409)
        let reply6 = await store.apply(.acquire, request: session("A", "one", "d"), leaseDuration: 10)
        let fresh = try XCTUnwrap(grant(reply6))
        XCTAssertGreaterThan(fresh.term, second.term)
    }

    /// Chaos 18 / SEC-N-01. Revocation never shortens the owner's lease, the
    /// standby then gets a greater term, and once the shared token is turned off
    /// nothing can act as the revoked node.
    func testRevocationNeverGrantsAgainAndSharedTokenCanBeTurnedOff() async throws {
        let clock = TestClock()
        let store = try store(clock)
        let shared = String(repeating: "shared-", count: 6)
        let tokenA = String(repeating: "node-a-", count: 6), tokenB = String(repeating: "node-b-", count: 6)
        func router(_ nodes: [WitnessNodeToken], sharedAllowed: Bool = true) throws -> WitnessRouter {
            try WitnessRouter(store: store, services: [WitnessServiceCredential(clusterID: "bot", token: shared, nodeTokens: nodes,
                                                                                leaseSeconds: 10, allowsSharedToken: sharedAllowed)])
        }
        func lease(_ router: WitnessRouter, _ action: String, _ node: String, _ term: Int64, _ token: String) async throws -> (Int, Int64?) {
            let reply = await router.route(HTTPRequest(method: "POST", path: "/v1/lease/\(action)", headers: ["authorization": "Bearer " + token],
                                                       body: try JSONEncoder().encode(LeaseRequest(clusterID: "bot", nodeID: node, term: term))))
            return (reply.status, grant(reply)?.term)
        }
        let paired = try router([.init(nodeID: "A", token: tokenA), .init(nodeID: "B", token: tokenB)])
        let (s1, t1) = try await lease(paired, "acquire", "A", 0, tokenA)
        XCTAssertEqual(s1, 200)
        // 0.2.0: the shared token could release A's lease while A still held it.
        let forged = try await lease(paired, "release", "A", t1!, shared)
        XCTAssertEqual(forged.0, 403)
        let revoked = try router([.init(nodeID: "B", token: tokenB)])
        let renew = try await lease(revoked, "renew", "A", t1!, tokenA)
        XCTAssertEqual(renew.0, 401)
        let standby = try await lease(revoked, "acquire", "B", 0, tokenB)
        XCTAssertEqual(standby.0, 409, "the revoked owner's lease is never shortened")
        clock.advance(10.01)
        let (s2, t2) = try await lease(revoked, "acquire", "B", 0, tokenB)
        XCTAssertEqual(s2, 200)
        XCTAssertGreaterThan(t2!, t1!)
        let closed = try router([.init(nodeID: "B", token: tokenB)], sharedAllowed: false)
        clock.advance(10.01)
        let impersonation = try await lease(closed, "acquire", "A", 0, shared)
        XCTAssertEqual(impersonation.0, 401, "with the shared token off, nothing can act as the revoked node")
    }
}
