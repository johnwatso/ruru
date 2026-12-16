import Foundation
import XCTest
@testable import WitnessKit

/// FO-01, FO-03, FO-06 and the shared-token force-release: ownership belongs to
/// one lease session of one process, never merely to a node ID.
final class LeaseSessionTests: XCTestCase {
    private func location() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RuruSession-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("leases.duckdb")
    }

    private static let instanceA1 = "instance-a1-0123456789", instanceA2 = "instance-a2-0123456789"
    private static func secret(_ tag: String) -> String { String(repeating: tag, count: 32 / tag.count + 1) }

    private func session(_ node: String, instance: String, lease: String, term: Int64 = 0) -> LeaseRequest {
        LeaseRequest(clusterID: "bot", nodeID: node, term: term, instanceID: instance, leaseID: Self.secret(lease))
    }

    private func legacy(_ node: String, term: Int64 = 0) -> LeaseRequest {
        LeaseRequest(clusterID: "bot", nodeID: node, term: term)
    }

    private func grant(_ reply: LeaseReply, file: StaticString = #filePath, line: UInt = #line) throws -> LeaseGrant {
        XCTAssertEqual(reply.status, 200, String(decoding: reply.body, as: UTF8.self), file: file, line: line)
        return try JSONDecoder().decode(LeaseGrant.self, from: reply.body)
    }

    // MARK: Duplicate identity (FO-01)

    func testSecondProcessWithTheSameNodeIDCannotShareRenewOrReleaseTheSession() async throws {
        let clock = TestClock(0)
        let store = try LeaseStore(databaseURL: try location(), clock: clock.now)
        let held = try grant(await store.apply(.acquire, request: session("A", instance: Self.instanceA1, lease: "a1")))
        XCTAssertEqual(held.leaseSessions, true)
        clock.advance(3)
        // 0.2.0 returned the live grant and term to the second process.
        let second = await store.apply(.acquire, request: session("A", instance: Self.instanceA2, lease: "a2"))
        XCTAssertEqual(second.status, 409)
        let renew = await store.apply(.renew, request: session("A", instance: Self.instanceA2, lease: "a2", term: held.term))
        XCTAssertEqual(renew.status, 409)
        let release = await store.apply(.release, request: session("A", instance: Self.instanceA2, lease: "a2", term: held.term))
        XCTAssertEqual(release.status, 409)
        // Even the right secret from the wrong process is refused.
        let wrongProcess = await store.apply(.renew, request: session("A", instance: Self.instanceA2, lease: "a1", term: held.term))
        XCTAssertEqual(wrongProcess.status, 409)
        // The holder is unaffected, and the attempt is visible in history.
        _ = try grant(await store.apply(.renew, request: session("A", instance: Self.instanceA1, lease: "a1", term: held.term)))
        let events = try await store.snapshot().events
        XCTAssertEqual(events.filter { $0.action == "DuplicateInstance" }.count, 1)
    }

    func testLegacyRequestsCannotRideRenewOrReleaseASessionLease() async throws {
        let store = try LeaseStore(databaseURL: try location(), clock: TestClock(0).now)
        let held = try grant(await store.apply(.acquire, request: session("A", instance: Self.instanceA1, lease: "a1")))
        let value1 = await store.apply(.acquire, request: legacy("A", term: held.term)).status
        XCTAssertEqual(value1, 409)
        let value2 = await store.apply(.renew, request: legacy("A", term: held.term)).status
        XCTAssertEqual(value2, 409)
        let value3 = await store.apply(.release, request: legacy("A", term: held.term)).status
        XCTAssertEqual(value3, 409)
    }

    func testLegacyBehaviourIsUnchangedBetweenLegacyClients() async throws {
        let clock = TestClock(0)
        let store = try LeaseStore(databaseURL: try location(), clock: clock.now)
        let first = try grant(await store.apply(.acquire, request: legacy("A")))
        XCTAssertNil(first.leaseSessions)
        clock.advance(2)
        let again = try grant(await store.apply(.acquire, request: legacy("A")))
        XCTAssertEqual(again.term, first.term)
        _ = try grant(await store.apply(.renew, request: legacy("A", term: first.term)))
        let value4 = await store.apply(.acquire, request: legacy("B")).status
        XCTAssertEqual(value4, 409)
        // A session client of the same node cannot take a legacy lease either.
        let value5 = await store.apply(.acquire, request: session("A", instance: Self.instanceA1, lease: "a1")).status
        XCTAssertEqual(value5, 409)
    }

    func testRequiredSessionsRefuseLegacyRequestsBeforeReadingState() async throws {
        let store = try LeaseStore(databaseURL: try location(), clock: TestClock(0).now)
        // A legacy lease granted before the operator required sessions.
        let old = try grant(await store.apply(.acquire, request: legacy("A")))
        for action in [LeaseAction.acquire, .renew, .release] {
            let refused = await store.apply(action, request: legacy("A", term: old.term), requireSessions: true)
            XCTAssertEqual(refused.status, 403)
            XCTAssertEqual(String(decoding: refused.body, as: UTF8.self), #"{"error":"lease_session_required"}"#)
        }
        let unrelated = await store.apply(.acquire, request: LeaseRequest(clusterID: "other", nodeID: "Z", term: 0), requireSessions: true)
        XCTAssertEqual(unrelated.status, 403)
        _ = try grant(await store.apply(.acquire, request: LeaseRequest(clusterID: "other", nodeID: "Z", term: 0, instanceID: Self.instanceA1,
                                                                        leaseID: Self.secret("z")), requireSessions: true))
    }

    func testMalformedSessionFieldsAreRejected() async throws {
        let store = try LeaseStore(databaseURL: try location())
        for request in [
            LeaseRequest(clusterID: "bot", nodeID: "A", term: 0, instanceID: Self.instanceA1, leaseID: nil),
            LeaseRequest(clusterID: "bot", nodeID: "A", term: 0, instanceID: nil, leaseID: Self.secret("a")),
            LeaseRequest(clusterID: "bot", nodeID: "A", term: 0, instanceID: "short", leaseID: Self.secret("a")),
            LeaseRequest(clusterID: "bot", nodeID: "A", term: 0, instanceID: Self.instanceA1, leaseID: "too-short-secret"),
            LeaseRequest(clusterID: "bot", nodeID: "A", term: 0, instanceID: Self.instanceA1, leaseID: String(repeating: "ä", count: 40)),
        ] {
            let value6 = await store.apply(.acquire, request: request).status
            XCTAssertEqual(value6, 400)
        }
    }

    // MARK: Lost responses and delayed requests (FO-03)

    func testLostAcquireResponseRecoversTheSameSessionWithoutExtendingIt() async throws {
        let clock = TestClock(0)
        let store = try LeaseStore(databaseURL: try location(), clock: clock.now)
        let first = try grant(await store.apply(.acquire, request: session("A", instance: Self.instanceA1, lease: "a1")))
        clock.advance(4)
        let retry = try grant(await store.apply(.acquire, request: session("A", instance: Self.instanceA1, lease: "a1")))
        XCTAssertEqual(retry.term, first.term)
        XCTAssertEqual(retry.expiresInSeconds, first.expiresInSeconds - 4, accuracy: 1e-9)
    }

    func testDelayedReleaseCannotEndANewerSessionOfTheSameNode() async throws {
        let clock = TestClock(0)
        let store = try LeaseStore(databaseURL: try location(), clock: clock.now)
        let first = try grant(await store.apply(.acquire, request: session("A", instance: Self.instanceA1, lease: "s1")))
        // The client sends release(s1), which is delayed in the network, and
        // starts a new logical acquire with a fresh secret s2.
        let value7 = await store.apply(.acquire, request: session("A", instance: Self.instanceA1, lease: "s2")).status
        XCTAssertEqual(value7, 409,
                       "a new session cannot start while the old one may be live")
        // The delayed release arrives and ends s1.
        let value8 = await store.apply(.release, request: session("A", instance: Self.instanceA1, lease: "s1", term: first.term)).status
        XCTAssertEqual(value8, 200)
        let second = try grant(await store.apply(.acquire, request: session("A", instance: Self.instanceA1, lease: "s2", term: first.term)))
        XCTAssertGreaterThan(second.term, first.term)
        // A duplicate of the old release (or renew) arrives even later.
        let value9 = await store.apply(.release, request: session("A", instance: Self.instanceA1, lease: "s1", term: first.term)).status
        XCTAssertEqual(value9, 409)
        let value10 = await store.apply(.renew, request: session("A", instance: Self.instanceA1, lease: "s1", term: first.term)).status
        XCTAssertEqual(value10, 409)
        // Even a reused secret is bound to its term.
        let value11 = await store.apply(.release, request: session("A", instance: Self.instanceA1, lease: "s2", term: first.term)).status
        XCTAssertEqual(value11, 409)
        _ = try grant(await store.apply(.renew, request: session("A", instance: Self.instanceA1, lease: "s2", term: second.term)))
        let value12 = await store.apply(.acquire, request: session("B", instance: Self.instanceA2, lease: "b")).status
        XCTAssertEqual(value12, 409)
    }

    func testCancelledRequestChangesNothing() async throws {
        let store = try LeaseStore(databaseURL: try location())
        let request = session("A", instance: Self.instanceA1, lease: "a")
        let task = Task { () -> LeaseReply in
            withUnsafeCurrentTask { $0?.cancel() }
            return await store.apply(.acquire, request: request)
        }
        let reply = await task.value
        XCTAssertEqual(reply.status, 503)
        let state = try await store.status(for: "bot")
        XCTAssertNil(state.lease)
    }

    // MARK: Restart and resume (FO-06), reconciled with the high-water record

    private func restartedStore(_ url: URL, _ clock: TestClock,
                                build: (LeaseStore) async throws -> Void) async throws -> LeaseStore {
        do {
            let store = try LeaseStore(databaseURL: url, clock: clock.now)
            try await build(store)
        }
        return try LeaseStore(databaseURL: url, clock: clock.now)
    }

    func testOnlyTheLastSessionResumesDuringQuarantine() async throws {
        let url = try location(), clock = TestClock(0)
        var held: LeaseGrant!
        let store = try await restartedStore(url, clock) { store in
            held = try self.grant(await store.apply(.acquire, request: self.session("A", instance: Self.instanceA1, lease: "a1")))
        }
        let value13 = try await store.snapshot().recoverySeconds
        XCTAssertEqual(value13, LeaseStore.leaseDuration)
        // Refused during quarantine: other nodes, legacy renewals, the wrong
        // process, the wrong secret, the wrong term, and new acquires.
        for (action, request) in [
            (LeaseAction.acquire, session("B", instance: Self.instanceA2, lease: "b")),
            (.renew, legacy("A", term: held.term)),
            (.renew, session("A", instance: Self.instanceA2, lease: "a1", term: held.term)),
            (.renew, session("A", instance: Self.instanceA1, lease: "xx", term: held.term)),
            (.renew, session("A", instance: Self.instanceA1, lease: "a1", term: held.term - 1)),
            (.acquire, session("A", instance: Self.instanceA1, lease: "a1")),
        ] {
            let value14 = await store.apply(action, request: request).status
            XCTAssertEqual(value14, 503, "\(action) \(request)")
        }
        let resumed = try grant(await store.apply(.renew, request: session("A", instance: Self.instanceA1, lease: "a1", term: held.term)))
        XCTAssertEqual(resumed.term, held.term, "resume keeps the term: no term is reissued or skipped")
        let value15 = try await store.snapshot().recoverySeconds
        XCTAssertEqual(value15, 0)
        let value16 = await store.apply(.acquire, request: session("B", instance: Self.instanceA2, lease: "b")).status
        XCTAssertEqual(value16, 409)
        _ = try grant(await store.apply(.renew, request: session("A", instance: Self.instanceA1, lease: "a1", term: held.term)))
    }

    func testResumeNeverShortensAnOutstandingLongerGrant() async throws {
        let url = try location(), clock = TestClock(0)
        var held: LeaseGrant!
        let store = try await restartedStore(url, clock) { store in
            held = try self.grant(await store.apply(.acquire, request: self.session("A", instance: Self.instanceA1, lease: "a1"),
                                                    leaseDuration: 300))
        }
        // The operator shortened the lease to 10 s while Ruru was down.
        let resumed = try grant(await store.apply(.renew, request: session("A", instance: Self.instanceA1, lease: "a1", term: held.term),
                                                  leaseDuration: 10))
        XCTAssertEqual(resumed.expiresInSeconds, 300)
    }

    func testReleaseDuringQuarantineEndsItWithoutReissuingTheTerm() async throws {
        let url = try location(), clock = TestClock(0)
        var held: LeaseGrant!
        let store = try await restartedStore(url, clock) { store in
            held = try self.grant(await store.apply(.acquire, request: self.session("A", instance: Self.instanceA1, lease: "a1")))
        }
        let value17 = await store.apply(.release, request: session("A", instance: Self.instanceA1, lease: "a1", term: held.term)).status
        XCTAssertEqual(value17, 200)
        let next = try grant(await store.apply(.acquire, request: session("B", instance: Self.instanceA2, lease: "b")))
        XCTAssertGreaterThan(next.term, held.term)
    }

    func testLegacyOwnerWaitsOutQuarantineAsBefore() async throws {
        let url = try location(), clock = TestClock(0)
        var held: LeaseGrant!
        let store = try await restartedStore(url, clock) { store in
            held = try self.grant(await store.apply(.acquire, request: self.legacy("A")))
        }
        let value18 = await store.apply(.renew, request: legacy("A", term: held.term)).status
        XCTAssertEqual(value18, 503)
        clock.advance(LeaseStore.leaseDuration + 0.01)
        let value19 = await store.apply(.renew, request: legacy("A", term: held.term)).status
        XCTAssertEqual(value19, 409)
        let value20 = try grant(await store.apply(.acquire, request: legacy("B"))).term
        XCTAssertGreaterThan(value20, held.term)
    }

    func testQuarantineSurvivesRepeatedRestartsUntilResumed() async throws {
        let url = try location(), clock = TestClock(0)
        var held: LeaseGrant!
        do {
            let store = try LeaseStore(databaseURL: url, clock: clock.now)
            held = try grant(await store.apply(.acquire, request: session("A", instance: Self.instanceA1, lease: "a1")))
        }
        for _ in 0..<3 {
            clock.advance(LeaseStore.leaseDuration - 1)
            let store = try LeaseStore(databaseURL: url, clock: clock.now)
            let value21 = await store.apply(.acquire, request: session("B", instance: Self.instanceA2, lease: "b")).status
            XCTAssertEqual(value21, 503)
        }
        let store = try LeaseStore(databaseURL: url, clock: clock.now)
        _ = try grant(await store.apply(.renew, request: session("A", instance: Self.instanceA1, lease: "a1", term: held.term)))
    }
}
