import Foundation
import XCTest
@testable import WitnessKit

/// FO-02: storage damage, rollback or power loss must never reissue an
/// acknowledged term or skip restart quarantine. The high-water record is the
/// only state these guarantees depend on; DuckDB rows may be lost.
final class HighWaterRecordTests: XCTestCase {
    private func location() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RuruHighWater-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("leases.duckdb")
    }

    private func request(_ node: String, term: Int64 = 0) -> LeaseRequest {
        LeaseRequest(clusterID: "bot", nodeID: node, term: term)
    }

    private func grant(_ reply: LeaseReply, file: StaticString = #filePath, line: UInt = #line) throws -> LeaseGrant {
        XCTAssertEqual(reply.status, 200, file: file, line: line)
        return try JSONDecoder().decode(LeaseGrant.self, from: reply.body)
    }

    /// Copies the database (and WAL, if present) aside: a later "rollback"
    /// puts this older copy back, as WAL loss or an old file copy would.
    private func copyDatabase(_ url: URL) throws -> URL {
        let aside = url.deletingLastPathComponent().appendingPathComponent("aside-\(UUID().uuidString.prefix(6))", isDirectory: true)
        try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
        for path in [url, url.appendingPathExtension("wal")] where FileManager.default.fileExists(atPath: path.path) {
            try FileManager.default.copyItem(at: path, to: aside.appendingPathComponent(path.lastPathComponent))
        }
        return aside
    }

    private func rollBack(_ url: URL, to aside: URL) throws {
        for path in [url, url.appendingPathExtension("wal")] where FileManager.default.fileExists(atPath: path.path) {
            try FileManager.default.removeItem(at: path)
        }
        for name in try FileManager.default.contentsOfDirectory(atPath: aside.path) {
            try FileManager.default.copyItem(at: aside.appendingPathComponent(name),
                                             to: url.deletingLastPathComponent().appendingPathComponent(name))
        }
    }

    func testDatabaseRollbackCannotReissueTermsOrSkipQuarantine() async throws {
        let url = try location(), clock = TestClock(0)
        var store: LeaseStore? = try LeaseStore(databaseURL: url, clock: clock.now)
        let first = try grant(await store!.apply(.acquire, request: request("A")))
        _ = await store!.apply(.release, request: request("A", term: first.term))
        store = nil
        // The database now says: released at term 1, nothing outstanding.
        let aside = try copyDatabase(url)
        store = try LeaseStore(databaseURL: url, clock: clock.now)
        let acknowledged = try grant(await store!.apply(.acquire, request: request("B", term: first.term)))
        XCTAssertEqual(acknowledged.term, 2)
        store = nil
        // Lose every row written after the copy, keeping the record.
        try rollBack(url, to: aside)
        let reopened = try LeaseStore(databaseURL: url, clock: clock.now)
        let recovery = try await reopened.snapshot().recoverySeconds
        XCTAssertEqual(recovery, LeaseStore.leaseDuration, "B's grant may still be outstanding; 0.2.0 waited 0 s here")
        let blocked = await reopened.apply(.acquire, request: request("C"))
        XCTAssertEqual(blocked.status, 503)
        clock.advance(LeaseStore.leaseDuration + 0.01)
        let next = try grant(await reopened.apply(.acquire, request: request("C")))
        XCTAssertGreaterThan(next.term, acknowledged.term, "0.2.0 reissued term 2 here")
    }

    func testRepeatedRollbacksNeverRegressTerms() async throws {
        let url = try location(), clock = TestClock(0)
        var store: LeaseStore? = try LeaseStore(databaseURL: url, clock: clock.now)
        _ = try grant(await store!.apply(.acquire, request: request("A")))
        store = nil
        let aside = try copyDatabase(url)
        var highest: Int64 = 1
        for round in 0..<5 {
            clock.advance(LeaseStore.leaseDuration + 1)
            store = try LeaseStore(databaseURL: url, clock: clock.now)
            clock.advance(LeaseStore.leaseDuration + 1)
            let granted = try grant(await store!.apply(.acquire, request: request("N\(round)")))
            XCTAssertGreaterThan(granted.term, highest)
            highest = granted.term
            store = nil
            try rollBack(url, to: aside)
        }
    }

    func testReleasedServicesAreNotQuarantinedButOutstandingOnesAre() async throws {
        let url = try location(), clock = TestClock(0)
        var store: LeaseStore? = try LeaseStore(databaseURL: url, clock: clock.now)
        let quiet = try grant(await store!.apply(.acquire, request: LeaseRequest(clusterID: "quiet", nodeID: "A", term: 0)))
        _ = await store!.apply(.release, request: LeaseRequest(clusterID: "quiet", nodeID: "A", term: quiet.term))
        _ = try grant(await store!.apply(.acquire, request: request("A"), leaseDuration: 120))
        store = nil
        let reopened = try LeaseStore(databaseURL: url, clock: clock.now)
        let free = await reopened.apply(.acquire, request: LeaseRequest(clusterID: "quiet", nodeID: "B", term: 0))
        XCTAssertGreaterThan(try grant(free).term, quiet.term)
        let held = await reopened.apply(.acquire, request: request("B"))
        XCTAssertEqual(held.status, 503)
        XCTAssertFalse(reopened.health.isReady(clusterIDs: ["bot"]))
        XCTAssertTrue(reopened.health.isReady(clusterIDs: ["quiet"]))
    }

    func testMissingRecordFailsClosed() async throws {
        let url = try location()
        do {
            let store = try LeaseStore(databaseURL: url)
            _ = try grant(await store.apply(.acquire, request: request("A")))
        }
        try FileManager.default.removeItem(at: LeaseHighWaterFile(databaseURL: url).url)
        XCTAssertThrowsError(try LeaseStore(databaseURL: url)) {
            XCTAssertEqual($0 as? LeaseHighWaterError, .missing)
        }
    }

    func testDamagedRecordFailsClosedAndIsPreserved() async throws {
        let url = try location()
        do {
            let store = try LeaseStore(databaseURL: url)
            _ = try grant(await store.apply(.acquire, request: request("A")))
        }
        let file = LeaseHighWaterFile(databaseURL: url).url
        var bytes = try Data(contentsOf: file)
        bytes[bytes.count - 3] ^= 0x20
        try bytes.write(to: file)
        XCTAssertThrowsError(try LeaseStore(databaseURL: url)) {
            XCTAssertEqual($0 as? LeaseHighWaterError, .damaged)
        }
        XCTAssertEqual(try Data(contentsOf: file), bytes, "a damaged record must never be replaced")
    }

    /// Chaos 20 (sigkill/highwater-flip): with commits still in the WAL, as a
    /// SIGKILL leaves them, a refused start must not replay and checkpoint the
    /// WAL into the database. Every durable file stays byte for byte.
    func testRefusedStartAfterCrashLeavesDatabaseAndWALUntouched() async throws {
        let url = try location()
        let crashed = url.deletingLastPathComponent().appendingPathComponent("crashed", isDirectory: true)
        try FileManager.default.createDirectory(at: crashed, withIntermediateDirectories: true)
        do {
            let store = try LeaseStore(databaseURL: url)
            _ = try grant(await store.apply(.acquire, request: request("A")))
            // Copy while the authority is still open: the image a crash leaves.
            let folder = url.deletingLastPathComponent()
            for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name != "crashed" {
                try FileManager.default.copyItem(at: folder.appendingPathComponent(name), to: crashed.appendingPathComponent(name))
            }
        }
        let copy = crashed.appendingPathComponent("leases.duckdb")
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.appendingPathExtension("wal").path),
                      "the crash image should still have its commits in the WAL")
        let record = LeaseHighWaterFile(databaseURL: copy).url
        var bytes = try Data(contentsOf: record)
        bytes[bytes.count - 3] ^= 0x20
        try bytes.write(to: record)
        func evidence() -> [String: Data] {
            var files: [String: Data] = [:]
            for name in ["leases.duckdb", "leases.duckdb.wal", "leases.highwater"] {
                files[name] = try? Data(contentsOf: crashed.appendingPathComponent(name))
            }
            return files
        }
        let before = evidence()
        XCTAssertThrowsError(try LeaseStore(databaseURL: copy)) { XCTAssertEqual($0 as? LeaseHighWaterError, .damaged) }
        XCTAssertEqual(evidence(), before, "a refused start changed durable storage")
    }

    func testRecordOlderThanDatabaseFailsClosed() async throws {
        let url = try location(), clock = TestClock(0)
        let file = LeaseHighWaterFile(databaseURL: url)
        var store: LeaseStore? = try LeaseStore(databaseURL: url, clock: clock.now)
        _ = try grant(await store!.apply(.acquire, request: request("A")))
        let old = try Data(contentsOf: file.url)
        clock.advance(31)
        _ = try grant(await store!.apply(.acquire, request: request("B", term: 1)))
        store = nil
        try old.write(to: file.url)
        XCTAssertThrowsError(try LeaseStore(databaseURL: url, clock: clock.now)) {
            XCTAssertEqual($0 as? LeaseHighWaterError, .rolledBack)
        }
    }

    func testRecordFromAnotherAuthorityFailsClosed() async throws {
        let url = try location(), other = try location()
        do {
            let a = try LeaseStore(databaseURL: url), b = try LeaseStore(databaseURL: other)
            _ = await a.apply(.acquire, request: request("A"))
            _ = await b.apply(.acquire, request: request("A"))
        }
        let target = LeaseHighWaterFile(databaseURL: url).url
        try FileManager.default.removeItem(at: target)
        try FileManager.default.copyItem(at: LeaseHighWaterFile(databaseURL: other).url, to: target)
        XCTAssertThrowsError(try LeaseStore(databaseURL: url)) {
            XCTAssertEqual($0 as? LeaseHighWaterError, .lineageMismatch)
        }
    }

    func testDeletedDatabaseCannotRestartTermsWhileItsRecordSurvives() async throws {
        let url = try location()
        do {
            let store = try LeaseStore(databaseURL: url)
            _ = try grant(await store.apply(.acquire, request: request("A")))
        }
        let folder = url.deletingLastPathComponent()
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path)
        where name.hasSuffix(".duckdb") || name.hasSuffix(".wal") || name.hasSuffix(".initialized") {
            try FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        XCTAssertThrowsError(try LeaseStore(databaseURL: url)) {
            XCTAssertEqual($0 as? LeaseHighWaterError, .databaseReplaced)
        }
    }

    /// Simulates a database written by 0.2.0: no record and no lineage stamp.
    private func makeLegacyDatabase(_ url: URL, term: Int64) async throws {
        do {
            let store = try LeaseStore(databaseURL: url)
            var held: Int64 = 0
            while held < term {
                let reply = await store.apply(.acquire, request: request("A", term: held))
                held = try grant(reply).term
                _ = await store.apply(.release, request: request("A", term: held))
            }
        }
        let database = try DuckDBDatabase(url: url)
        try database.open { try database.execute($0, "DROP TABLE authority_meta") }
        try FileManager.default.removeItem(at: LeaseHighWaterFile(databaseURL: url).url)
    }

    func testFirstStartOn020DatabaseRaisesTermsAndQuarantinesTheLongestLease() async throws {
        let url = try location(), clock = TestClock(0)
        try await makeLegacyDatabase(url, term: 5)
        let store = try LeaseStore(databaseURL: url, clock: clock.now)
        let recovery = try await store.snapshot().recoverySeconds
        XCTAssertEqual(recovery, LeaseStore.leaseDurationRange.upperBound)
        clock.advance(LeaseStore.leaseDurationRange.upperBound + 0.01)
        let next = try grant(await store.apply(.acquire, request: request("B")))
        XCTAssertEqual(next.term, 5 + LeaseStore.migrationTermMargin + 1)
        let record = try XCTUnwrap(try LeaseHighWaterFile(databaseURL: url).load())
        XCTAssertEqual(record.origin, .migration)
        XCTAssertEqual(record.clusters["bot"]?.term, next.term)
    }

    func testInterruptedMigrationCompletesOnNextStart() async throws {
        let url = try location()
        try await makeLegacyDatabase(url, term: 3)
        // The record was written but the database was never stamped.
        var record = LeaseHighWater.fresh(origin: .migration)
        record.sequence = 1
        record.clusters["bot"] = .init(term: 3 + LeaseStore.migrationTermMargin, outstanding: true,
                                       maxExpiresIn: 300, session: nil)
        try LeaseHighWaterFile(databaseURL: url).write(record)
        XCTAssertNoThrow(try LeaseStore(databaseURL: url))
        // And now the stamp exists, so a missing record would fail closed.
        try FileManager.default.removeItem(at: LeaseHighWaterFile(databaseURL: url).url)
        XCTAssertThrowsError(try LeaseStore(databaseURL: url))
    }

    func testFailedRecordWriteGrantsNothing() async throws {
        let url = try location(), clock = TestClock(0)
        let store = try LeaseStore(databaseURL: url, clock: clock.now)
        LeaseHighWaterFile.testWriteHook = { _ in false }
        defer { LeaseHighWaterFile.testWriteHook = nil }
        let refused = await store.apply(.acquire, request: request("A"))
        XCTAssertEqual(refused.status, 503)
        XCTAssertFalse(store.health.isReady(clusterIDs: ["bot"]), "health must reflect the failed durable write")
        let state = try await store.status(for: "bot")
        XCTAssertNil(state.lease, "no lease row may be written without the record")
        LeaseHighWaterFile.testWriteHook = nil
        let granted = try grant(await store.apply(.acquire, request: request("A")))
        XCTAssertEqual(granted.term, 1)
        XCTAssertTrue(store.health.isReady(clusterIDs: ["bot"]), "a later durable write clears the failure")
    }

    func testRecordIsWrittenBeforeEveryNewTermButNotOnRenewal() async throws {
        let url = try location(), clock = TestClock(0)
        let store = try LeaseStore(databaseURL: url, clock: clock.now)
        let writes = WriteCounter()
        LeaseHighWaterFile.testWriteHook = { record in writes.add(record); return true }
        defer { LeaseHighWaterFile.testWriteHook = nil }
        let first = try grant(await store.apply(.acquire, request: request("A")))
        XCTAssertEqual(writes.terms.last, first.term)
        for _ in 0..<5 {
            clock.advance(5)
            _ = try grant(await store.apply(.renew, request: request("A", term: first.term)))
        }
        XCTAssertEqual(writes.count, 1, "renewals must not flush the record")
        _ = await store.apply(.release, request: request("A", term: first.term))
        XCTAssertEqual(writes.count, 2)
        XCTAssertEqual(writes.last?.clusters["bot"]?.outstanding, false)
    }
}

final class WriteCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var records: [LeaseHighWater] = []
    func add(_ record: LeaseHighWater) { lock.withLock { records.append(record) } }
    var count: Int { lock.withLock { records.count } }
    var last: LeaseHighWater? { lock.withLock { records.last } }
    var terms: [Int64] { lock.withLock { records.compactMap { $0.clusters["bot"]?.term } } }
}
