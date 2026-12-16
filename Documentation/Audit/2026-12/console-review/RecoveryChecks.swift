import Foundation
import XCTest
@testable import WitnessKit

final class Audit: XCTestCase {
    func location() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("test.duckdb")
    }

    func testRollbackOfReleasePreservesQuarantine() async throws {
        let url = try location()
        var store: LeaseStore? = try LeaseStore(databaseURL: url, clock: { 0 })
        let acquired = await store!.apply(.acquire, request: .init(clusterID: "first", nodeID: "A", term: 0))
        XCTAssertEqual(acquired.status, 200)
        // Force the name cleanup statement to fail after staging a release, then undo the fixture change.
        try await store!.executeStorageSQL("ALTER TABLE node_names RENAME TO parked_names")
        let failed = await store!.apply(.release, request: .init(clusterID: "first", nodeID: "A", term: 1))
        XCTAssertEqual(failed.status, 503)
        try await store!.executeStorageSQL("ALTER TABLE parked_names RENAME TO node_names")
        let before = try await store!.status(for: "first")
        XCTAssertEqual(before.lease?.remainingSeconds, 30)
        let other = await store!.apply(.acquire, request: .init(clusterID: "second", nodeID: "B", term: 0))
        XCTAssertEqual(other.status, 200)
        store = nil
        let reopened = try LeaseStore(databaseURL: url, clock: { 0 })
        let after = try await reopened.status(for: "first")
        XCTAssertEqual(after.recoverySeconds, 30)
    }

    func testBackupIncludesClusterMissingFromDatabase() async throws {
        let url = try location()
        var store: LeaseStore? = try LeaseStore(databaseURL: url, clock: { 0 })
        let acquired = await store!.apply(.acquire, request: .init(clusterID: "first", nodeID: "A", term: 0))
        XCTAssertEqual(acquired.status, 200)
        // Simulate a missing lease row with its authoritative high-water record intact.
        try await store!.executeStorageSQL("DELETE FROM leases")
        store = nil
        let reopened = try LeaseStore(databaseURL: url, clock: { 0 })
        let terms = try await reopened.checkpointedTerms()
        XCTAssertEqual(terms["first"], 1)
        let snapshot = try await reopened.makeSnapshot()
        let freshURL = try location()
        _ = try LeaseRestore.restore(databaseURL: freshURL, snapshot: snapshot)
        let restored = try LeaseStore(databaseURL: freshURL, clock: { 0 })
        let restoredStatus = try await restored.status(for: "first")
        XCTAssertEqual(restoredStatus.recoverySeconds, 300)
        let restoredTerms = try await restored.checkpointedTerms()
        XCTAssertEqual(restoredTerms["first"], 1 + LeaseRestore.termMargin)
        XCTAssertEqual(snapshot.leases.first(where: { $0.clusterID == "first" })?.term, 1)
    }
}
