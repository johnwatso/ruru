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

final class LeaseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var lease: RuruLease?
    func set(_ value: RuruLease?) { lock.lock(); lease = value; lock.unlock() }
    func get() -> RuruLease? { lock.lock(); defer { lock.unlock() }; return lease }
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

// Reserve the known operation time plus one scheduling interval. Once sent,
// always record the outcome, including late arrivals after a process pause.
let worker = Thread {
    var sequence = 0
    var reportedTerm: Int64?
    let required = Duration.milliseconds(effectMs) + .milliseconds(periodMs)
    while true {
        if let lease = box.get(), ContinuousClock.now + required < lease.deadline {
            let begin = ChaosTime.nowNs()
            if effectMs > 0 { usleep(useconds_t(effectMs * 1000)) }
            let land = ChaosTime.nowNs()
            sequence += 1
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
