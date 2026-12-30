import Darwin
import Foundation
import RuruClient

// A simulated participant that uses the published RuruClient `maintain` loop
// unchanged. It logs every ownership change with its local deadline on the
// shared monotonic timeline, and runs an exclusive worker that performs a
// side effect only while `now < lease.deadline` (the documented contract).
// SIGTERM = graceful stop (maintain drains and releases); SIGKILL = crash.

let args = chaosArguments()
let instance = args["instance"]!
let nodeID = args["node"]!
let log = JSONLWriter(path: args["log"]!)
let effects = JSONLWriter(path: args["effects"]!)
let retryMs = Int(args["retry-ms"] ?? "5000")!
let effectMs = Int(args["effect-ms"] ?? "5")!
let periodMs = Int(args["period-ms"] ?? "50")!
let external = args["external-effect"] == "yes"
let pauseBeforeCommit = args["pause-before-commit"] == "yes"

final class LeaseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var lease: RuruLease?
    func set(_ value: RuruLease?) { lock.lock(); lease = value; lock.unlock() }
    func get() -> RuruLease? { lock.lock(); defer { lock.unlock() }; return lease }
    func commit(_ captured: RuruLease, _ operation: () -> Void) -> Bool {
        lock.withLock { captured.commitIfCurrent(lease, operation) }
    }
}

let box = LeaseBox()
let configuration = RuruConfiguration(endpoint: URL(string: args["endpoint"]!)!, clusterID: args["cluster"] ?? "bot",
                                      nodeID: nodeID, nodeName: args["name"], token: args["token"]!)
let sessionConfiguration = URLSessionConfiguration.ephemeral
sessionConfiguration.httpMaximumConnectionsPerHost = 4
let client = RuruLeaseClient(configuration: configuration, session: URLSession(configuration: sessionConfiguration))

log.write(["ev": "start", "inst": instance, "node": nodeID, "pid": Int(getpid()), "retryMs": retryMs, "effectMs": effectMs])

let confirmWork = args["confirm-work"] == "yes"
if confirmWork {
    Task {
        while true {
            do {
                _ = try await client.reportCandidate(ready: true)
                try await client.reportPresence(role: box.get()?.isValid == true ? .active : .standby)
                try await client.reportOperationalStatus(state: .ready, components: [])
                log.write(["ev": "candidate", "inst": instance])
            } catch { log.write(["ev": "report_failed", "inst": instance]) }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
        }
    }
}

let maintainTask = Task {
    await client.maintain(retryInterval: .milliseconds(retryMs)) { state in
        let now = ChaosTime.nowNs()
        switch state {
        case .owner(let lease):
            box.set(lease)
            log.write(["t": now, "ev": "owner", "inst": instance, "node": nodeID, "term": lease.term,
                       "deadline": ChaosTime.ns(lease.deadline),
                       "durationMs": Int(lease.duration.components.seconds * 1000 + lease.duration.components.attoseconds / 1_000_000_000_000_000)])
        case .standby:
            box.set(nil)
            log.write(["t": now, "ev": "standby", "inst": instance, "node": nodeID])
        case .unavailable(let error):
            box.set(nil)
            log.write(["t": now, "ev": "unavailable", "inst": instance, "node": nodeID, "error": "\(error)"])
        }
    }
    log.write(["ev": "maintain_exit", "inst": instance, "node": nodeID])
}

// Prepare off the lease lock, then commit the local state under the lock.
// The external control has already dispatched and cannot retract a late write.
// Record every completed effect and every refusal, including after SIGCONT.
let worker = Thread {
    var sequence = 0
    var paused = false
    var reportedTerm: Int64?
    let required = Duration.milliseconds(effectMs) + .milliseconds(periodMs)
    while true {
        if let lease = box.get(), ContinuousClock.now + required < lease.deadline {
            let begin = ChaosTime.nowNs()
            if effectMs > 0 { usleep(useconds_t(effectMs * 1000)) }
            if pauseBeforeCommit, !paused, sequence == 1 {
                paused = true
                log.write(["ev": "pause_before_commit", "inst": instance, "begin": begin, "term": lease.term])
                raise(SIGSTOP)
            }
            var land: Int64?
            let apply = {
                sequence += 1
                land = ChaosTime.nowNs()
            }
            if external { apply() }
            else { _ = box.commit(lease, apply) }
            guard let land else {
                log.write(["ev": "commit_refused", "inst": instance, "node": nodeID, "begin": begin,
                           "term": lease.term, "deadline": ChaosTime.ns(lease.deadline)])
                usleep(useconds_t(periodMs * 1000))
                continue
            }
            effects.write(["t": land, "begin": begin, "land": land, "inst": instance, "node": nodeID,
                           "term": lease.term, "deadline": ChaosTime.ns(lease.deadline), "seq": sequence])
            // Only the worker can attest to a completed test effect. No HTTP
            // request blocks the lease maintenance callback or the worker.
            if confirmWork, reportedTerm != lease.term, lease.isValid {
                reportedTerm = lease.term
                Task {
                    do {
                        try await client.confirmApplicationReady(for: lease)
                        log.write(["ev": "confirmed", "inst": instance, "term": lease.term])
                    } catch { log.write(["ev": "confirmation_failed", "inst": instance]) }
                }
            }
        }
        usleep(useconds_t(periodMs * 1000))
    }
}
worker.start()

signal(SIGTERM, SIG_IGN)
let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
terminate.setEventHandler {
    log.write(["ev": "sigterm", "inst": instance, "node": nodeID])
    maintainTask.cancel()
    Task {
        await maintainTask.value
        log.write(["ev": "exit_graceful", "inst": instance, "node": nodeID])
        exit(0)
    }
}
terminate.resume()
dispatchMain()
