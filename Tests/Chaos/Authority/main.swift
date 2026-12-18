import Darwin
import Foundation
@_spi(Chaos) import WitnessKit

// Test-only authority process: the real LeaseStore + WitnessHTTPServer over a
// caller-supplied database path, bound to 127.0.0.1 on an ephemeral port.
// Never touches app settings, Keychain or production storage. Commands arrive
// one per line on stdin so the test can reconfigure, snapshot or reopen it.

let args = chaosArguments()
let databaseURL = URL(fileURLWithPath: args["db"]!)
let portFile = args["port-file"]!
let log = JSONLWriter(path: args["log"]!)

struct NodeSpec: Codable { let nodeID: String; let token: String; let previousToken: String? }
struct ServiceSpec: Codable {
    let clusterID: String
    let token: String
    let previousToken: String?
    let leaseSeconds: Double
    let nodeTokens: [NodeSpec]?
}

func credentials(from path: String) throws -> [WitnessServiceCredential] {
    let specs = try JSONDecoder().decode([ServiceSpec].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    return specs.map { spec in
        WitnessServiceCredential(clusterID: spec.clusterID, token: spec.token, previousToken: spec.previousToken,
                                 nodeTokens: (spec.nodeTokens ?? []).map {
                                     WitnessNodeToken(nodeID: $0.nodeID, token: $0.token, previousToken: $0.previousToken,
                                                      previousExpires: $0.previousToken == nil ? nil : Date().addingTimeInterval(3600))
                                 },
                                 leaseSeconds: spec.leaseSeconds)
    }
}

final class Authority: @unchecked Sendable {
    var store: LeaseStore?
    var server: WitnessHTTPServer?
    var services: [WitnessServiceCredential]
    var exporter: Task<Void, Never>?
    var lastTransition: Int64 = 0
    init(services: [WitnessServiceCredential]) { self.services = services }

    /// Exports the store's own transition log (ids assigned inside the same
    /// serial transaction as each grant or release), so the analyser can order
    /// a release and a grant whose requests were in flight together.
    func exportTransitions() async {
        guard let snapshot = try? await store?.snapshot() else { return }
        for event in snapshot.events.sorted(by: { $0.id < $1.id }) where event.id > lastTransition {
            log.write(["ev": "transition", "id": NSNumber(value: event.id), "action": event.action, "cluster": event.clusterID,
                       "node": event.nodeID, "term": NSNumber(value: event.term)])
            lastTransition = event.id
        }
    }

    func startExporter() {
        exporter?.cancel()
        exporter = Task { [weak self] in
            while !Task.isCancelled {
                await self?.exportTransitions()
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
        }
    }

    func open(retryFor seconds: Double) async throws {
        let started = ChaosTime.nowNs()
        var lastError: Error?
        while true {
            do {
                #if DEBUG
                // Keep store time relative to its own epoch, but use the same
                // monotonic clock as the proxies. Capture the instant used to
                // decide ownership, not when the commit or HTTP reply finished.
                let origin = ChaosTime.nowNs()
                let opened = try LeaseStore(databaseURL: databaseURL, clock: {
                    Double(ChaosTime.nowNs() - origin) / 1e9
                })
                await opened.observeGrants { cluster, action, grant, decision, expiry in
                    log.write(["ev": "grant", "cluster": cluster, "action": action.rawValue,
                               "node": grant.ownerNodeID, "term": grant.term,
                               "decisionNs": origin + Int64((decision * 1e9).rounded()),
                               "expiryNs": origin + Int64((expiry * 1e9).rounded())])
                }
                store = opened
                #else
                store = try LeaseStore(databaseURL: databaseURL)
                #endif
                break
            } catch {
                lastError = error
                if Double(ChaosTime.nowNs() - started) / 1e9 >= seconds { throw lastError! }
                try await Task.sleep(for: .milliseconds(25))
            }
        }
        let snapshot = try await store!.snapshot()
        log.write(["ev": "opened", "pid": Int(getpid()), "recoverySeconds": snapshot.recoverySeconds,
                   "terms": snapshot.leases.map { "\($0.clusterID)=\($0.term)" }])
        startExporter()
        try await startListener()
    }

    func startListener() async throws {
        server = try WitnessHTTPServer(store: store!, services: services, authorityVersion: "chaos", authorityBuild: "0")
        let port = try await server!.start(bindAddress: "127.0.0.1", port: 0)
        try "\(port)".write(toFile: portFile + ".tmp", atomically: false, encoding: .utf8)
        rename(portFile + ".tmp", portFile)
        log.write(["ev": "ready", "port": Int(port), "pid": Int(getpid())])
    }

    func close() async {
        exporter?.cancel()
        exporter = nil
        await exportTransitions()
        await server?.stop()
        server = nil
        store = nil
    }
}

let authority: Authority
do {
    authority = Authority(services: try credentials(from: args["services"]!))
    try await authority.open(retryFor: 0)
} catch {
    log.write(["ev": "open_failed", "error": "\(error)", "description": (error as? LocalizedError)?.errorDescription ?? ""])
    exit(3)
}

func handle(_ line: String) async {
    let parts = line.split(separator: " ", maxSplits: 2).map(String.init)
    guard parts.count >= 2 else { return }
    let sequence = parts[0], command = parts[1], argument = parts.count > 2 ? parts[2] : ""
    func ack(_ ok: Bool, _ extra: [String: Any] = [:]) {
        var line: [String: Any] = ["ev": "ack", "seq": sequence, "cmd": command, "ok": ok]
        for (k, v) in extra { line[k] = v }
        log.write(line)
    }
    do {
        switch command {
        case "configure":
            let services = try credentials(from: argument)
            try await authority.server!.configureServices(services)
            authority.services = services
            ack(true)
        case "snapshot":
            try await authority.store!.makeSnapshotData().write(to: URL(fileURLWithPath: argument))
            ack(true)
        case "rehearsal":
            // Only the disposable two-node fixture uses managed selection.
            _ = try await authority.store!.setControl(.init(priority: ["primary", "standby"]),
                                                      for: "bot", operationID: UUID())
            ack(true)
        case "confirmations":
            let snapshot = try await authority.store!.snapshot()
            let terms = snapshot.participantActivity.compactMap { event in
                event.confirmedTerm.map { event.nodeID + "/" + String($0) }
            }
            ack(true, ["confirmed": terms.sorted()])
        case "terms":
            let terms = try await authority.store!.checkpointedTerms()
            ack(true, ["terms": terms.mapValues { NSNumber(value: $0) }])
        case "status":
            let snapshot = try await authority.store!.snapshot()
            ack(true, ["recoverySeconds": snapshot.recoverySeconds,
                       "leases": snapshot.leases.map { ["cluster": $0.clusterID, "owner": $0.ownerNodeID, "term": $0.term, "remaining": $0.remainingSeconds] }])
        case "stop-listener":
            await authority.server?.stop()
            authority.server = nil
            ack(true)
        case "start-listener":
            try await authority.startListener()
            ack(true)
        case "reopen":
            await authority.close()
            try await authority.open(retryFor: 5)
            ack(true)
        case "exit":
            await authority.close()
            ack(true)
            exit(0)
        default:
            ack(false, ["error": "unknown"])
        }
    } catch {
        ack(false, ["error": "\(error)"])
    }
}

extension LeaseStore {
    func makeSnapshotData() async throws -> Data { try makeSnapshot().encoded() }
}

let input = Thread {
    while let line = readLine() {
        let done = DispatchSemaphore(value: 0)
        Task { await handle(line); done.signal() }
        done.wait()
    }
    // stdin closed: the test process went away. Exit rather than linger.
    log.write(["ev": "stdin_closed"])
    exit(0)
}
input.start()
while true { try await Task.sleep(for: .seconds(3600)) }
