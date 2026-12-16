import Darwin
import Foundation
import WitnessKit

/// Standalone Release fixture. Run from a private scratch directory.
/// No app model, Keychain, production paths or persistent service registration.
@main
struct RuruEndurance {
    enum Failure: Error { case usage, unexpectedStatus(Int), invalidGrant, unsafeRecovery, diskLimit }
    static let cluster = "isolated-endurance"

    struct Participant {
        let node: String
        let instance = UUID().uuidString
        var secret = UUID().uuidString
        let session = URLSession(configuration: .ephemeral)

        func request(_ action: LeaseAction, term: Int64, port: UInt16, token: String,
                     expecting status: Int = 200) async throws -> Int64 {
            let url = URL(string: "http://127.0.0.1:\(port)/v1/lease/\(action.rawValue)")!
            var request = URLRequest(url: url, timeoutInterval: 5)
            request.httpMethod = "POST"
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(LeaseRequest(clusterID: cluster, nodeID: node,
                term: term, instanceID: instance, leaseID: secret))
            let (data, response) = try await session.data(for: request)
            let actual = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard actual == status else { throw Failure.unexpectedStatus(actual) }
            guard actual == 200, action != .release else { return term }
            let grant = try JSONDecoder().decode(LeaseGrant.self, from: data)
            guard grant.ownerNodeID == node, grant.leaseSessions == true, grant.expiresInSeconds > 0,
                  action == .renew ? grant.term == term : grant.term > term else { throw Failure.invalidGrant }
            return grant.term
        }
    }

    static func report(_ message: String) {
        print("\(Date().ISO8601Format()) \(message)")
        fflush(stdout)
    }

    static func main() async {
        do {
            let args = CommandLine.arguments
            guard args.count == 2, let seconds = Int(args[1]), (0...2_592_000).contains(seconds) else {
                throw Failure.usage
            }
            let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("run-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                     attributes: [.posixPermissions: 0o700])
            report("start seconds=\(seconds) directory=\(dir.lastPathComponent)")
            let db = dir.appendingPathComponent("leases.duckdb")
            if seconds == 0 { try await recover(db) }
            else { try await exercise(db, seconds: seconds) }
            report("complete")
        } catch {
            report("FAIL \(error)")
            exit(1)
        }
    }

    static func exercise(_ db: URL, seconds: Int) async throws {
        let store = try LeaseStore(databaseURL: db)
        let token = UUID().uuidString + UUID().uuidString
        let service = WitnessServiceCredential(clusterID: cluster, token: token, leaseSeconds: 10)
        let listener = try WitnessHTTPServer(store: store, services: [service])
        let port = try await listener.start(bindAddress: "127.0.0.1", port: 0)
        var primary = Participant(node: "a"), standby = Participant(node: "b")
        defer { primary.session.invalidateAndCancel(); standby.session.invalidateAndCancel() }
        let start = ContinuousClock.now
        let end = start + .seconds(seconds)
        var term = try await primary.request(.acquire, term: 0, port: port, token: token)
        var cycles = 0, transfers = 0
        var slowest = Duration.zero
        var nextTransfer = start + .seconds(min(600, max(3, seconds / 2)))
        let interval = min(600, max(3, seconds / 2))
        while ContinuousClock.now < end {
            let before = ContinuousClock.now
            term = try await primary.request(.renew, term: term, port: port, token: token)
            slowest = max(slowest, before.duration(to: .now))
            _ = try await standby.request(.acquire, term: term, port: port, token: token, expecting: 409)
            guard let row = try await store.snapshot().leases.first, row.term == term,
                  row.ownerNodeID == primary.node, row.remainingSeconds > 0 else { throw Failure.invalidGrant }
            cycles += 1
            if ContinuousClock.now >= nextTransfer {
                _ = try await primary.request(.release, term: term, port: port, token: token)
                primary.secret = UUID().uuidString
                swap(&primary, &standby)
                term = try await primary.request(.acquire, term: term, port: port, token: token)
                nextTransfer = .now + .seconds(interval)
                transfers += 1
            }
            let final = before + .seconds(2) >= end
            if cycles == 1 || cycles % 30 == 0 || final || transfers > 0 && cycles < 30 {
                let files = try FileManager.default.contentsOfDirectory(at: db.deletingLastPathComponent(),
                                                                       includingPropertiesForKeys: [.fileSizeKey])
                let bytes = try files.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
                guard bytes < 512 * 1024 * 1024 else { throw Failure.diskLimit }
                var usage = rusage()
                getrusage(RUSAGE_SELF, &usage)
                report("cycles=\(cycles) transfers=\(transfers) term=\(term) maxRenew=\(slowest) peakRSS=\(usage.ru_maxrss) cpuSeconds=\(Double(clock()) / Double(CLOCKS_PER_SEC)) bytes=\(bytes)")
            }
            try await Task.sleep(until: min(end, before + .seconds(2)), clock: .continuous)
        }
        _ = try await primary.request(.release, term: term, port: port, token: token)
        await listener.stop()
        guard try await store.checkpointedTerms()[cluster] == term else { throw Failure.invalidGrant }
        report("released cycles=\(cycles) transfers=\(transfers) term=\(term)")
    }

    static func recover(_ db: URL) async throws {
        let a = LeaseRequest(clusterID: cluster, nodeID: "a", term: 0)
        let b = LeaseRequest(clusterID: cluster, nodeID: "b", term: 0)
        let backup = db.deletingLastPathComponent().appendingPathComponent("snapshot.json")
        var store: LeaseStore? = try LeaseStore(databaseURL: db)
        let first = await store!.apply(.acquire, request: a, leaseDuration: 10)
        let initial = try JSONDecoder().decode(LeaseGrant.self, from: first.body)
        try await store!.makeSnapshot().encoded().write(to: backup, options: .atomic)
        store = nil
        store = try LeaseStore(databaseURL: db)
        let wait = try await store!.status(for: cluster).recoverySeconds
        guard wait > 0, await store!.apply(.acquire, request: b, leaseDuration: 10).status == 503 else {
            throw Failure.unsafeRecovery
        }
        report("restart blocked seconds=\(wait)")
        try await Task.sleep(for: .seconds(wait + 0.1))
        let second = await store!.apply(.acquire, request: b, leaseDuration: 10)
        let next = try JSONDecoder().decode(LeaseGrant.self, from: second.body)
        guard next.term > initial.term else { throw Failure.unsafeRecovery }
        let floor = try await store!.checkpointedTerms()
        store = nil
        let restored = try LeaseRestore.restore(databaseURL: db, snapshot: LeaseSnapshot.decode(Data(contentsOf: backup)),
                                                knownTerms: floor)
        store = try LeaseStore(databaseURL: db)
        let state = try await store!.status(for: cluster)
        guard restored.archive != nil, let row = state.lease, row.ownerNodeID.isEmpty,
              row.term >= next.term + LeaseRestore.termMargin, state.recoverySeconds > 0,
              await store!.apply(.acquire, request: a, leaseDuration: 10).status == 503 else {
            throw Failure.unsafeRecovery
        }
        report("restored ownerless term=\(row.term) seconds=\(state.recoverySeconds)")
        try await Task.sleep(for: .seconds(state.recoverySeconds + 0.1))
        let third = await store!.apply(.acquire, request: a, leaseDuration: 10)
        let last = try JSONDecoder().decode(LeaseGrant.self, from: third.body)
        guard last.term > row.term else { throw Failure.unsafeRecovery }
        report("recovered terms=\(initial.term),\(next.term),\(last.term)")
    }
}
