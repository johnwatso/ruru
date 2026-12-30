import Darwin
import Foundation
import WitnessKit
import XCTest

/// Storage faults against stopped or running authority processes.
final class ChaosStorageTests: ChaosBase {
    private func run(_ path: String, _ arguments: [String], mergeErrors: Bool = true) -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        if mergeErrors { process.standardError = pipe }
        // Foundation must collect the status itself. Reaping this child with
        // waitpid can leave terminationStatus unavailable after pipe EOF.
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard finished.wait(timeout: .now() + 20) == .success else {
            if process.isRunning { process.terminate() }
            XCTFail("Missing termination status for " + path)
            return (-1, "No exit status")
        }
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    private func acquire(_ env: ChaosEnv, node: String, term: Int64 = 0) -> (Int, Int64?) {
        let reply = directHTTP(env.authorityPort, leaseRequest("acquire", node: node, term: term))
        return (reply.status, grantTerm(reply.body))
    }

    private func flip(_ url: URL, at offsets: [Int]) throws {
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        for offset in offsets {
            try handle.seek(toOffset: UInt64(offset))
            let byte = try handle.read(upToCount: 1) ?? Data([0])
            try handle.seek(toOffset: UInt64(offset))
            try handle.write(contentsOf: Data([~(byte.first ?? 0)]))
        }
    }

    private func size(_ url: URL) -> Int { (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? -1 }

    /// Builds an authority with real history, then SIGKILLs or cleanly stops it.
    private func seededDatabase(_ env: ChaosEnv, cleanStop: Bool) throws -> Int64 {
        var highest: Int64 = 0
        for k in 0..<7 {
            // Checkpoint part-way (as a pre-restore checkpoint or DuckDB's own
            // automatic checkpoint would), so the WAL holds only later commits.
            if k == 3 { XCTAssertEqual(env.command("terms")?["ok"] as? Bool, true) }
            let node = k % 2 == 0 ? "A" : "B"
            let (status, term) = acquire(env, node: node, term: highest)
            XCTAssertEqual(status, 200)
            highest = max(highest, term ?? 0)
            _ = directHTTP(env.authorityPort, leaseRequest("release", node: node, term: highest))
        }
        let (status, term) = acquire(env, node: "A", term: highest)
        XCTAssertEqual(status, 200)
        highest = term ?? highest
        if cleanStop { env.command("exit") } else { env.signalAuthority(SIGKILL) }
        usleep(200_000)
        return highest
    }

    func test20DatabaseCorruption() throws {
        var results: [[String: Any]] = []
        for cleanStop in [false, true] {
            let base = try ChaosEnv("20-corruption-base-\(cleanStop ? "clean" : "sigkill")")
            base.services = [ServiceSpec(leaseSeconds: 10)]
            XCTAssertTrue(try base.startAuthority())
            let source = base.dbURL.deletingLastPathComponent()
            // A record from early in the history, for the rollback variant.
            let earlyRecord = base.workDir.appendingPathComponent("early.highwater")
            _ = acquire(base, node: "A")
            try FileManager.default.copyItem(at: source.appendingPathComponent("leases.highwater"), to: earlyRecord)
            _ = directHTTP(base.authorityPort, leaseRequest("release", node: "A", term: 1))
            let acknowledged = try seededDatabase(base, cleanStop: cleanStop)
            let files = (try FileManager.default.contentsOfDirectory(atPath: source.path)).sorted()
            let db = source.appendingPathComponent("leases.duckdb"), wal = source.appendingPathComponent("leases.duckdb.wal")
            let dbSize = size(db), walSize = size(wal)
            print("20 base clean=\(cleanStop) files=\(files) db=\(dbSize) wal=\(walSize) acknowledged=\(acknowledged)")
            var variants: [(String, (URL) throws -> Void)] = [
                ("intact", { _ in }),
                ("db-truncated-half", { d in try FileHandle(forWritingTo: d.appendingPathComponent("leases.duckdb")).truncate(atOffset: UInt64(dbSize / 2)) }),
                ("db-zero-length", { d in try FileHandle(forWritingTo: d.appendingPathComponent("leases.duckdb")).truncate(atOffset: 0) }),
                ("db-header-flip", { d in try self.flip(d.appendingPathComponent("leases.duckdb"), at: Array(stride(from: 8, to: 4096, by: 61))) }),
                ("db-middle-flip", { d in try self.flip(d.appendingPathComponent("leases.duckdb"), at: Array(stride(from: dbSize / 3, to: dbSize / 3 + 8192, by: 97))) }),
                ("db-tail-flip", { d in try self.flip(d.appendingPathComponent("leases.duckdb"), at: Array(stride(from: max(0, dbSize - 300_000), to: dbSize - 1, by: 4093))) }),
                ("db-deleted-marker-kept", { d in try FileManager.default.removeItem(at: d.appendingPathComponent("leases.duckdb")) }),
                ("marker-deleted", { d in try FileManager.default.removeItem(at: d.appendingPathComponent("leases.duckdb.initialized")) }),
                // 0.2.1 high-water record: any damage, loss or rollback fails closed.
                ("highwater-deleted", { d in try FileManager.default.removeItem(at: d.appendingPathComponent("leases.highwater")) }),
                ("highwater-flip", { d in try self.flip(d.appendingPathComponent("leases.highwater"), at: [100, 101]) }),
                ("highwater-rolled-back", { d in
                    try FileManager.default.removeItem(at: d.appendingPathComponent("leases.highwater"))
                    try FileManager.default.copyItem(at: earlyRecord, to: d.appendingPathComponent("leases.highwater"))
                }),
                ("db-and-wal-deleted-markers-kept", { d in
                    try FileManager.default.removeItem(at: d.appendingPathComponent("leases.duckdb"))
                    try? FileManager.default.removeItem(at: d.appendingPathComponent("leases.duckdb.wal"))
                }),
            ]
            if walSize > 0 {
                variants += [
                    ("wal-deleted", { d in try FileManager.default.removeItem(at: d.appendingPathComponent("leases.duckdb.wal")) }),
                    ("wal-truncated-half", { d in try FileHandle(forWritingTo: d.appendingPathComponent("leases.duckdb.wal")).truncate(atOffset: UInt64(walSize / 2)) }),
                    ("wal-truncated-last-64B", { d in try FileHandle(forWritingTo: d.appendingPathComponent("leases.duckdb.wal")).truncate(atOffset: UInt64(max(0, walSize - 64))) }),
                    ("wal-middle-flip", { d in try self.flip(d.appendingPathComponent("leases.duckdb.wal"), at: Array(stride(from: walSize / 2, to: min(walSize, walSize / 2 + 256), by: 17))) }),
                    ("wal-tail-flip", { d in try self.flip(d.appendingPathComponent("leases.duckdb.wal"), at: Array(stride(from: max(0, walSize - 200), to: walSize, by: 7))) }),
                ]
            }
            for (name, corrupt) in variants {
                let env = try ChaosEnv("20-corruption-\(cleanStop ? "clean" : "sigkill")-\(name)")
                env.services = [ServiceSpec(leaseSeconds: 10)]
                let copy = env.dbURL.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: copy)
                try FileManager.default.copyItem(at: source, to: copy)
                try corrupt(copy)
                // Every durable file, byte for byte: a refused start must leave them as found.
                func evidence() -> [String: Data] {
                    var files: [String: Data] = [:]
                    for name in ["leases.duckdb", "leases.duckdb.wal", "leases.highwater"] {
                        files[name] = try? Data(contentsOf: copy.appendingPathComponent(name))
                    }
                    return files
                }
                let before = evidence()
                let started = try env.startAuthority(timeout: 15)
                var row: [String: Any] = ["variant": name, "stop": cleanStop ? "clean" : "sigkill", "acknowledgedTerm": acknowledged,
                                          "opened": started]
                let log = ChaosEnv.readJSONL(env.logDir.appendingPathComponent("authority.jsonl"))
                if started {
                    let opened = log.last { $0["ev"] as? String == "opened" }
                    row["recoverySeconds"] = opened?["recoverySeconds"] ?? -1
                    row["storedTerms"] = opened?["terms"] ?? []
                    // Wait out quarantine, then ask for a fresh grant from a new node.
                    let quarantine = (opened?["recoverySeconds"] as? NSNumber)?.doubleValue ?? 0
                    if quarantine > 0 { usleep(useconds_t((quarantine + 0.3) * 1e6)) }
                    let (status, term) = acquire(env, node: "C")
                    row["nextAcquireStatus"] = status
                    row["nextTerm"] = term ?? -1
                    let regressed = (term ?? Int64.max) <= acknowledged && status == 200
                    row["termRegressed"] = regressed
                    if regressed { XCTFail("\(name): reopened authority reissued term \(term!) <= acknowledged \(acknowledged)") }
                    // The last acknowledged grant may still be outstanding after a SIGKILL.
                    // Remaining time is read a few milliseconds after start.
                    if !cleanStop { XCTAssertGreaterThanOrEqual(quarantine, 9.5, "\(name): quarantine skipped") }
                    XCTAssertFalse(name.hasPrefix("highwater"), "\(name): opened without a trustworthy record")
                } else {
                    let failure = log.last { $0["ev"] as? String == "open_failed" }
                    row["error"] = (failure?["description"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? failure?["error"] ?? "?"
                    let after = evidence()
                    row["dbPreserved"] = before == after
                    XCTAssertTrue(before == after, "\(name): storage changed by a refused start: \(before.mapValues(\.count)) -> \(after.mapValues(\.count))")
                }
                results.append(row)
                print("20 \(row)")
                _ = env.finish()
            }
            _ = base.finish()
        }
        // JSONSerialization raises (crashing the runner) on a value it cannot
        // encode, such as an optional boxed in Any; normalise first.
        func jsonSafe(_ value: Any) -> Any {
            switch value {
            case let v as [String: Any]: return v.mapValues(jsonSafe)
            case let v as [Any]: return v.map(jsonSafe)
            case let v as String: return v
            case let v as NSNumber: return v
            default: return String(describing: value)
            }
        }
        let safe = results.map { $0.mapValues(jsonSafe) }
        guard JSONSerialization.isValidJSONObject(safe) else { return XCTFail("20: results are not encodable") }
        let data = try JSONSerialization.data(withJSONObject: safe, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: ChaosPaths.logs.appendingPathComponent("20-corruption-results.json"))
    }

    // MARK: Disk full

    func test21DiskFull() async throws {
        let root = URL(fileURLWithPath: ChaosPaths.root)
        let image = root.appendingPathComponent("work/chaosfull-\(UUID().uuidString).dmg")
        let volume = "RuruTest-" + UUID().uuidString.prefix(12)
        let created = run("/usr/bin/hdiutil", ["create", "-size", "24m", "-fs", "HFS+", "-volname", volume,
                                               "-layout", "NONE", image.path])
        guard created.0 == 0 else { return XCTFail("hdiutil create failed: \(created.1)") }
        // Let Disk Arbitration choose its own mount point. A custom mount inside
        // an external checkout can be denied even when the image is writable.
        let attached = run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-noautoopen", "-plist", image.path],
                           mergeErrors: false)
        guard attached.0 == 0 else { return XCTFail("Could not attach the disposable test image.") }
        let plist = try PropertyListSerialization.propertyList(from: Data(attached.1.utf8), format: nil)
        let entities = try XCTUnwrap((plist as? [String: Any])?["system-entities"] as? [[String: Any]])
        let entity = try XCTUnwrap(entities.first { $0["mount-point"] != nil })
        let mount = URL(fileURLWithPath: try XCTUnwrap(entity["mount-point"] as? String))
        let device = try XCTUnwrap(entity["dev-entry"] as? String)
        defer {
            let detached = run("/usr/bin/hdiutil", ["detach", device])
            XCTAssertEqual(detached.0, 0, "Disposable volume did not detach: \(detached.1)")
            if detached.0 == 0 { try? FileManager.default.removeItem(at: image) }
        }
        let fm = FileManager.default
        let hostDevice = try fm.attributesOfItem(atPath: root.path)[.systemNumber] as? NSNumber
        let testDevice = try fm.attributesOfItem(atPath: mount.path)[.systemNumber] as? NSNumber
        let size = try fm.attributesOfFileSystem(forPath: mount.path)[.systemSize] as? NSNumber
        guard let testDevice, let hostDevice, testDevice != hostDevice,
              mount.lastPathComponent == volume, let size, (1...25 * 1024 * 1024).contains(size.intValue) else {
            return XCTFail("Expected an isolated disk image at the test mount")
        }
        let env = try ChaosEnv("21-disk-full", seed: 21, dbDirectory: mount.appendingPathComponent("db"))
        env.services = [ServiceSpec(leaseSeconds: 10)]
        XCTAssertTrue(try env.startAuthority())
        try env.startParticipant("A")
        _ = await env.waitForOwner(timeout: 10)
        try env.startParticipant("B")
        await env.sleep(5)
        // Fill the volume.
        let filler = mount.appendingPathComponent("filler.bin")
        FileManager.default.createFile(atPath: filler.path, contents: nil)
        let handle = try FileHandle(forWritingTo: filler)
        let chunk = Data(repeating: 0xAB, count: 256 * 1024)
        var filled = 0
        let limit = 24 * 1024 * 1024
        while filled < limit {
            do { try handle.write(contentsOf: chunk); filled += chunk.count } catch { break }
        }
        // Squeeze out remaining small blocks.
        let small = Data(repeating: 0xCD, count: 4096)
        while filled < limit, (try? handle.write(contentsOf: small)) != nil { filled += 4096 }
        XCTAssertLessThan(filled, limit, "Expected the disposable image to run out of space")
        try? handle.synchronize()
        try? handle.close()
        let fullAt = ChaosTime.nowNs()
        env.mark("disk_full", ["filledBytes": filled])
        let free = run("/bin/df", ["-k", mount.path]).1
        print("21 filled=\(filled) df=\(free)")
        await env.sleep(25)
        // Kill both and look at what the authority acknowledged while full.
        for instance in Array(env.participants.keys) { env.signal(instance, SIGKILL) }
        let fullGrants = ChaosEnv.readJSONL(env.logDir.appendingPathComponent("proxy-A.jsonl")) + ChaosEnv.readJSONL(env.logDir.appendingPathComponent("proxy-B.jsonl"))
        let afterFull = fullGrants.filter { (($0["tForward"] as? NSNumber)?.int64Value ?? 0) > fullAt && ($0["path"] as? String ?? "").hasPrefix("/v1/lease/") }
        let ok = afterFull.filter { ($0["status"] as? NSNumber)?.intValue == 200 }
        let highestAcknowledged = fullGrants.filter { ($0["status"] as? NSNumber)?.intValue == 200 }
            .compactMap { ($0["respBody"] as? String)?.data(using: .utf8).flatMap(grantTerm) }.max() ?? 0
        var statuses: [String: Int] = [:]
        for r in afterFull { statuses["\(r["path"] as? String ?? "")=\((r["status"] as? NSNumber)?.intValue ?? -9)/\(r["respBody"] as? String ?? "")", default: 0] += 1 }
        env.extra["afterFullStatuses"] = statuses
        env.extra["grantsAfterFull"] = ok.count
        // Does the authority recover by itself once space is available again?
        try? FileManager.default.removeItem(at: filler)
        await env.sleep(1)
        let selfHeal = directHTTP(env.authorityPort, leaseRequest("acquire", node: "Z"))
        env.extra["acquireAfterFreeingSpaceStatus"] = selfHeal.status
        env.extra["acquireAfterFreeingSpaceBody"] = String(decoding: selfHeal.body, as: UTF8.self)
        // Crash and reopen: every acknowledged term must be durable.
        env.signalAuthority(SIGKILL)
        let reopened = try env.startAuthority()
        env.extra["reopenedAfterFull"] = reopened
        XCTAssertTrue(reopened, "Authority did not reopen after the disk-full crash")
        let opened = ChaosEnv.readJSONL(env.logDir.appendingPathComponent("authority.jsonl")).last { $0["ev"] as? String == "opened" }
        env.extra["storedTermsAfterReopen"] = opened?["terms"] ?? []
        env.extra["highestAcknowledgedTerm"] = highestAcknowledged
        if reopened {
            let stored = ((opened?["terms"] as? [String]) ?? []).compactMap { Int64($0.split(separator: "=").last ?? "") }.max() ?? -1
            let healed = Int64((env.extra["acquireAfterFreeingSpaceBody"] as? String)?.data(using: .utf8).flatMap(grantTerm) ?? 0)
            env.extra["storedTerm"] = stored
            XCTAssertGreaterThanOrEqual(stored, max(highestAcknowledged, healed), "acknowledged term lost after disk-full crash")
        }
        print("21 \(env.extra)")
        let a = env.finish()
        assertSafe(a)
        let data = try JSONSerialization.data(withJSONObject: env.extra, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: env.logDir.appendingPathComponent("extra.json"))
    }

    // MARK: Backup restore

    func test22BackupRestore() async throws {
        let env = try env("22-backup-restore", seed: 22)
        try env.startParticipant("A")
        _ = await env.waitForOwner(timeout: 10)
        try env.startParticipant("B")
        await env.sleep(2)
        let snapshotURL = env.workDir.appendingPathComponent("snapshot.json")
        XCTAssertEqual(env.command("snapshot \(snapshotURL.path)")?["ok"] as? Bool, true)
        let snapshot = try LeaseSnapshot.decode(Data(contentsOf: snapshotURL))
        let snapshotTerm = snapshot.highestTerm
        // Advance terms with graceful handovers.
        for _ in 0..<6 {
            if let owner = env.currentOwners().first { env.stopGracefully(owner); try env.startParticipant(label(owner)) }
            _ = await env.waitForOwner(timeout: 15)
        }
        let live = env.command("status")
        let liveTerm = ((live?["leases"] as? [[String: Any]])?.first?["term"] as? NSNumber)?.int64Value ?? 0
        let acknowledged = ChaosAnalysis(logDir: env.logDir, endNs: ChaosTime.nowNs()).grants.map(\.term).max() ?? 0
        for instance in Array(env.participants.keys) { env.signal(instance, SIGKILL) }
        env.signalAuthority(SIGKILL)
        usleep(200_000)
        // Case 1: restore over the existing database without supplying live terms.
        let result1 = try LeaseRestore.restore(databaseURL: env.dbURL, snapshot: snapshot)
        env.extra["case1RestoredTerms"] = result1.terms.mapValues { NSNumber(value: $0) }
        XCTAssertGreaterThan(result1.terms["bot"] ?? 0, max(liveTerm, acknowledged))
        // Case 2: the database is lost; only the older snapshot remains.
        for name in ["leases.duckdb", "leases.duckdb.wal"] { try? FileManager.default.removeItem(at: env.dbURL.deletingLastPathComponent().appendingPathComponent(name)) }
        let result2 = try LeaseRestore.restore(databaseURL: env.dbURL, snapshot: snapshot)
        env.extra["case2RestoredTerms"] = result2.terms.mapValues { NSNumber(value: $0) }
        env.extra["snapshotTerm"] = snapshotTerm
        env.extra["liveTermBeforeLoss"] = liveTerm
        env.extra["highestAcknowledged"] = acknowledged
        XCTAssertGreaterThan(result2.terms["bot"] ?? 0, acknowledged, "restored term regressed below an issued term")
        let restoredAt = ChaosTime.nowNs()
        XCTAssertTrue(try env.startAuthority())
        let opened = ChaosEnv.readJSONL(env.logDir.appendingPathComponent("authority.jsonl")).last { $0["ev"] as? String == "opened" }
        env.extra["quarantineAfterRestoreS"] = opened?["recoverySeconds"] ?? -1
        XCTAssertEqual((opened?["recoverySeconds"] as? NSNumber)?.doubleValue ?? 0, 300, accuracy: 1)
        // Participants retry at RuruClient's default 5 s and must wait out the full 300 s quarantine.
        try env.startParticipant("A", retryMs: 5000)
        try env.startParticipant("B", retryMs: 5000)
        let owner = await env.waitForOwner(timeout: 330)
        env.extra["restoreToFirstOwnerS"] = s(restoredAt, ChaosTime.nowNs())
        XCTAssertNotNil(owner)
        await env.sleep(3)
        let a = env.finish()
        assertSafe(a)
        let firstRestoredTerm = a.grants.filter { $0.forward > restoredAt }.map(\.term).min() ?? -1
        env.extra["firstTermAfterRestore"] = firstRestoredTerm
        XCTAssertGreaterThan(firstRestoredTerm, acknowledged)
        print("22 \(env.extra)")
        let data = try JSONSerialization.data(withJSONObject: env.extra, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: env.logDir.appendingPathComponent("extra.json"))
    }
}
