import Foundation

func percentile(_ values: [Double], _ p: Double) -> Double? {
    guard !values.isEmpty else { return nil }
    let sorted = values.sorted()
    let index = min(sorted.count - 1, max(0, Int((p / 100 * Double(sorted.count - 1)).rounded())))
    return sorted[index]
}

func latencySummary(_ values: [Double]) -> [String: Any] {
    guard !values.isEmpty else { return ["n": 0] }
    return ["n": values.count, "p50ms": percentile(values, 50)!, "p95ms": percentile(values, 95)!,
            "p99ms": percentile(values, 99)!, "maxms": values.max()!]
}

private func i64(_ value: Any?) -> Int64? { (value as? NSNumber)?.int64Value }

/// Offline, exact analysis of one run's logs. Validity is checked over
/// continuous time (interval intersection), not by sampling.
final class ChaosAnalysis {
    struct Interval { let instance: String; let node: String; let start: Int64; var end: Int64; var terms: Set<Int64> }
    struct Effect { let instance: String; let node: String; let term: Int64; let begin: Int64; let land: Int64; let deadline: Int64 }
    struct Grant {
        let proxy: String; let node: String; let term: Int64; let expires: Double; let forward: Int64; let done: Int64
        let path: String; let duplicate: Bool; let cluster: String?
    }
    private struct Decision {
        let cluster: String, action: String, node: String
        let term: Int64, start: Int64, expiry: Int64
        func matches(_ g: Grant) -> Bool {
            cluster == g.cluster && node == g.node && term == g.term && g.path == "/v1/lease/" + action
                && g.forward <= start && start <= g.done && expiry > start
                && abs(Double(expiry - start) - g.expires * 1e9) <= 1
        }
    }

    let startNs: Int64
    let endNs: Int64
    private(set) var intervals: [Interval] = []
    private(set) var ownerEvents: [(t: Int64, instance: String, node: String, term: Int64)] = []
    private(set) var effects: [Effect] = []
    private(set) var grants: [Grant] = []
    private(set) var releases: [(cluster: String?, node: String, term: Int64, forward: Int64, done: Int64)] = []
    /// The authority's own serial order of transitions ("Acquired", "Released",
    /// "Resumed"), keyed by cluster, action, node and term.
    private(set) var transitionOrder: [String: Int64] = [:]
    private(set) var proxyRecords: [[String: Any]] = []
    private(set) var orchestrator: [[String: Any]] = []
    private(set) var participantEvents: [String: [[String: Any]]] = [:]

    // Results
    var overlaps: [[String: Any]] = []
    var termViolations: [[String: Any]] = []
    var authorityOverlaps: [[String: Any]] = []
    var releasesOrderedByAuthority = 0
    private var decisions: [Decision] = []
    private(set) var matchedGrants = 0
    private(set) var disjointByAuthority = 0
    var authorityPossibleOverlaps: [[String: Any]] = []
    var authorityTermReuse: [[String: Any]] = []
    var fencedAccepted = 0, fencedRejected = 0, fencedSameTermOtherInstance = 0
    var fencedAcceptedAfterDeadline = 0
    var unfencedStaleLandings = 0, unfencedConcurrentPairs = 0, effectsAfterDeadline = 0
    var localCommitRefusals: Int {
        participantEvents.values.reduce(0) { count, events in
            count + events.filter { $0["ev"] as? String == "commit_refused" }.count
        }
    }
    var maxEffectLatenessMs = 0.0
    var concurrentExamples: [[String: Any]] = []
    var transitions = 0
    var oscillations = 0
    var gaps: [(start: Int64, end: Int64)] = []
    var ownershipLosses = 0

    init(logDir: URL, endNs: Int64) {
        self.endNs = endNs
        orchestrator = ChaosEnv.readJSONL(logDir.appendingPathComponent("orchestrator.jsonl"))
        startNs = i64(orchestrator.first?["t"]) ?? 0
        let files = (try? FileManager.default.contentsOfDirectory(atPath: logDir.path)) ?? []
        var deaths: [String: Int64] = [:]
        for line in orchestrator where line["ev"] as? String == "participant_dead" {
            if let instance = line["inst"] as? String, let t = i64(line["t"]) { deaths[instance] = deaths[instance] ?? t }
        }
        for file in files.sorted() where file.hasPrefix("p-") && file.hasSuffix(".jsonl") {
            let events = ChaosEnv.readJSONL(logDir.appendingPathComponent(file))
            guard let instance = events.first?["inst"] as? String else { continue }
            participantEvents[instance] = events
            buildIntervals(instance: instance, events: events, death: deaths[instance])
        }
        for line in ChaosEnv.readJSONL(logDir.appendingPathComponent("effects.jsonl")) {
            guard let instance = line["inst"] as? String, let term = i64(line["term"]), let begin = i64(line["begin"]),
                  let land = i64(line["land"]), let deadline = i64(line["deadline"]) else { continue }
            effects.append(Effect(instance: instance, node: line["node"] as? String ?? "", term: term, begin: begin, land: land, deadline: deadline))
        }
        for file in files.sorted() where file.hasPrefix("proxy-") {
            for line in ChaosEnv.readJSONL(logDir.appendingPathComponent(file)) where line["ev"] as? String == "req" {
                proxyRecords.append(line)
                guard i64(line["status"]) == 200, let path = line["path"] as? String,
                      let forward = i64(line["tForward"]), let done = i64(line["tUpstreamDone"]),
                      let body = (line["respBody"] as? String)?.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { continue }
                if path == "/v1/lease/release" {
                    if let request = (line["reqBody"] as? String)?.data(using: .utf8),
                       let r = try? JSONSerialization.jsonObject(with: request) as? [String: Any],
                       let node = r["nodeID"] as? String, let term = i64(r["term"]) {
                        releases.append((r["clusterID"] as? String, node, term, forward, done))
                    }
                } else if let node = json["ownerNodeID"] as? String, let term = i64(json["term"]),
                          let expires = (json["expiresInSeconds"] as? NSNumber)?.doubleValue {
                    let request = (line["reqBody"] as? String)?.data(using: .utf8)
                    let fields = request.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                    grants.append(Grant(proxy: line["proxy"] as? String ?? "", node: node, term: term, expires: expires,
                                        forward: forward, done: done, path: path, duplicate: line["dup"] as? Bool ?? false,
                                        cluster: fields?["clusterID"] as? String))
                }
            }
        }
        for line in ChaosEnv.readJSONL(logDir.appendingPathComponent("authority.jsonl")) {
            if line["ev"] as? String == "grant", let cluster = line["cluster"] as? String,
               let node = line["node"] as? String, let action = line["action"] as? String,
               let term = i64(line["term"]), let start = i64(line["decisionNs"]), let expiry = i64(line["expiryNs"]) {
                decisions.append(Decision(cluster: cluster, action: action, node: node, term: term, start: start, expiry: expiry))
                continue
            }
            guard line["ev"] as? String == "transition" else { continue }
            guard let action = line["action"] as? String, let node = line["node"] as? String,
                  let term = i64(line["term"]), let id = i64(line["id"]) else { continue }
            let cluster = line["cluster"] as? String ?? ""
            let key = "\(cluster)/\(action)/\(node)/\(term)"
            transitionOrder[key] = min(transitionOrder[key] ?? id, id)
        }
        checkParticipants()
        checkEffects()
        checkAuthority()
    }

    private func buildIntervals(instance: String, events: [[String: Any]], death: Int64?) {
        var current: Interval?
        var wasOwner = false
        let limit = min(death ?? endNs, endNs)
        func close(at t: Int64) {
            if var interval = current {
                interval.end = min(interval.end, t)
                if interval.end > interval.start { intervals.append(interval) }
            }
            current = nil
        }
        for event in events {
            guard let t = i64(event["t"]), t <= limit else { continue }
            let node = event["node"] as? String ?? ""
            switch event["ev"] as? String {
            case "owner":
                guard let term = i64(event["term"]), let deadline = i64(event["deadline"]) else { continue }
                ownerEvents.append((t, instance, node, term))
                wasOwner = true
                if current != nil, t <= current!.end {
                    current!.end = deadline
                    current!.terms.insert(term)
                } else {
                    close(at: t)
                    current = Interval(instance: instance, node: node, start: t, end: deadline, terms: [term])
                }
            case "standby", "unavailable", "maintain_exit", "exit_graceful":
                if wasOwner, death == nil || t < death! { ownershipLosses += event["ev"] as? String == "exit_graceful" || event["ev"] as? String == "maintain_exit" ? 0 : 1 }
                wasOwner = false
                close(at: t)
            default: break
            }
        }
        close(at: limit)
    }

    private func checkParticipants() {
        intervals.sort { $0.start < $1.start }
        for i in intervals.indices {
            for j in (i + 1)..<intervals.count where intervals[j].start < intervals[i].end {
                let a = intervals[i], b = intervals[j]
                guard a.instance != b.instance else { continue }
                let overlap = min(a.end, b.end) - max(a.start, b.start)
                if overlap > 0 {
                    overlaps.append(["a": a.instance, "b": b.instance, "sameNode": a.node == b.node,
                                     "atS": Double(max(a.start, b.start) - startNs) / 1e9, "overlapMs": Double(overlap) / 1e6,
                                     "termsA": Array(a.terms).sorted(), "termsB": Array(b.terms).sorted()])
                }
            }
        }
        // Terms: a later owner belief must never carry a lower term, nor the
        // same term under a different instance.
        let sortedOwners = ownerEvents.sorted { $0.t < $1.t }
        var highest: (term: Int64, instance: String)?
        for event in sortedOwners {
            if let h = highest {
                if event.term < h.term {
                    termViolations.append(["kind": "lower_term_after_higher", "atS": Double(event.t - startNs) / 1e9,
                                           "inst": event.instance, "term": event.term, "highest": h.term, "highestInst": h.instance])
                } else if event.term == h.term, event.instance != h.instance {
                    termViolations.append(["kind": "same_term_other_instance", "atS": Double(event.t - startNs) / 1e9,
                                           "inst": event.instance, "term": event.term, "otherInst": h.instance])
                }
            }
            if highest == nil || event.term > highest!.term || (event.term == highest!.term) { highest = (event.term, event.instance) }
        }
        // Transitions and oscillation (A -> B -> A within 60 s).
        var sequence: [(String, Int64)] = []
        for interval in intervals where sequence.last?.0 != interval.instance { sequence.append((interval.instance, interval.start)) }
        transitions = max(0, sequence.count - 1)
        if sequence.count >= 3 {
            for k in 2..<sequence.count where sequence[k].0 == sequence[k - 2].0 && sequence[k].1 - sequence[k - 2].1 < 60_000_000_000 {
                oscillations += 1
            }
        }
        // Uncovered time after first ownership.
        if let first = intervals.first?.start {
            var cursor = first
            for interval in intervals {
                if interval.start > cursor { gaps.append((cursor, interval.start)) }
                cursor = max(cursor, interval.end)
            }
            if endNs > cursor { gaps.append((cursor, endNs)) }
        }
    }

    private func checkEffects() {
        var highest: Int64 = 0
        var highestInstances: Set<String> = []
        var landedMax: Int64 = 0
        // Multiple processes append to the journal. File order can differ from receipt order.
        for effect in effects.sorted(by: { $0.land < $1.land }) {
            if effect.term >= highest {
                fencedAccepted += 1
                // A term alone cannot detect expiry until a newer term lands.
                if effect.land >= effect.deadline { fencedAcceptedAfterDeadline += 1 }
                if effect.term > highest { highest = effect.term; highestInstances = [effect.instance] }
                else {
                    if !highestInstances.contains(effect.instance) { fencedSameTermOtherInstance += 1 }
                    highestInstances.insert(effect.instance)
                }
            } else { fencedRejected += 1 }
            if effect.term < landedMax { unfencedStaleLandings += 1 }
            landedMax = max(landedMax, effect.term)
            if effect.land >= effect.deadline {
                effectsAfterDeadline += 1
                maxEffectLatenessMs = max(maxEffectLatenessMs, Double(effect.land - effect.deadline) / 1e6)
            }
        }
        let byBegin = effects.sorted { $0.begin < $1.begin }
        var active: [Effect] = []
        for effect in byBegin {
            active.removeAll { $0.land < effect.begin }
            for other in active where other.instance != effect.instance {
                unfencedConcurrentPairs += 1
                if concurrentExamples.count < 5 {
                    concurrentExamples.append(["a": other.instance, "termA": other.term, "b": effect.instance, "termB": effect.term,
                                               "atS": Double(effect.begin - startNs) / 1e9,
                                               "aLandAfterDeadlineMs": Double(other.land - other.deadline) / 1e6])
                }
            }
            active.append(effect)
        }
    }

    private func checkAuthority() {
        let sorted = grants.sorted { $0.forward < $1.forward }
        // A duplicate can overlap two decisions, while its neighbour fits just
        // one. Resolve only forced one-to-one assignments. Never guess using
        // file order. On conflict or ambiguity retain the original conservative
        // bounds for every pair that lacks an independently unique match.
        let choices = sorted.map { grant in Set(decisions.indices.filter { decisions[$0].matches(grant) }) }
        var remaining = choices
        var resolved = [Int: Int]()
        while resolved.count < sorted.count {
            var forced = [Int: Int]()
            for i in remaining.indices where resolved[i] == nil && remaining[i].count == 1 {
                forced[i] = remaining[i].first
            }
            let used = Set(forced.values)
            guard !forced.isEmpty, used.count == forced.count else { break }
            for (index, decision) in forced { resolved[index] = decision }
            for i in remaining.indices where resolved[i] == nil { remaining[i].subtract(used) }
        }
        let exact: [Decision?] = sorted.indices.map { index in
            guard let chosen = resolved[index] else { return nil }
            if resolved.count != sorted.count {
                guard choices[index].count == 1,
                      !choices.indices.contains(where: { $0 != index && choices[$0].contains(chosen) }) else { return nil }
            }
            matchedGrants += 1
            return decisions[chosen]
        }
        for i in sorted.indices {
            let g1 = sorted[i]
            let lowerExpiry = g1.forward + Int64(g1.expires * 1e9)
            let upperExpiry = g1.done + Int64(g1.expires * 1e9)
            for j in sorted.indices where j != i {
                let g2 = sorted[j]
                if let c1 = g1.cluster, let c2 = g2.cluster, c1 != c2 { continue }
                guard g2.node != g1.node, g2.forward < upperExpiry else { continue }
                if g2.forward <= g1.done {
                    // Concurrent HTTP calls can commit in either order. Compare
                    // them only when both decisions establish which came first.
                    guard let first = exact[i], let second = exact[j], first.start < second.start else { continue }
                }
                if g2.term <= g1.term {
                    authorityTermReuse.append(["first": "\(g1.node)/\(g1.term)", "second": "\(g2.node)/\(g2.term)",
                                               "atS": Double(g2.forward - startNs) / 1e9])
                }
                let released = releases.contains { $0.cluster == g1.cluster && $0.node == g1.node && $0.term == g1.term && $0.done < g2.forward && $0.done > g1.forward }
                if released { continue }
                // A release still in flight when g2 was requested: the proxy
                // timestamps cannot order them, so ask the authority's own log.
                // Only a release it applied before granting g2 clears the pair.
                let inFlight = releases.contains { $0.cluster == g1.cluster && $0.node == g1.node && $0.term == g1.term && $0.forward < g2.done && $0.done > g1.forward }
                let cluster = g1.cluster ?? ""
                if inFlight, let releasedAt = transitionOrder["\(cluster)/Released/\(g1.node)/\(g1.term)"],
                   let grantedAt = transitionOrder["\(cluster)/Acquired/\(g2.node)/\(g2.term)"], releasedAt < grantedAt {
                    releasesOrderedByAuthority += 1
                    continue
                }
                let record: [String: Any] = ["first": "\(g1.node)/term\(g1.term)", "second": "\(g2.node)/term\(g2.term)",
                                             "atS": Double(g2.forward - startNs) / 1e9,
                                             "marginMs": Double(lowerExpiry - g2.done) / 1e6]
                if g2.done < lowerExpiry {
                    authorityOverlaps.append(record)
                } else if let first = exact[i], let second = exact[j] {
                    if second.start < first.expiry {
                        authorityOverlaps.append(record.merging([
                            "decisionOverlapNs": first.expiry - second.start
                        ]) { _, value in value })
                    } else {
                        disjointByAuthority += 1
                    }
                } else {
                    authorityPossibleOverlaps.append(record)
                }
            }
        }
    }

    // MARK: Metrics

    func renewLatencies(proxy: String? = nil, cleanOnly: Bool = true) -> (server: [Double], client: [Double], failures: Int, total: Int) {
        var server: [Double] = [], client: [Double] = []
        var failures = 0, total = 0
        for record in proxyRecords where record["path"] as? String == "/v1/lease/renew" && record["dup"] == nil {
            if let proxy, record["proxy"] as? String != proxy { continue }
            total += 1
            guard i64(record["status"]) == 200, let f = i64(record["tForward"]), let d = i64(record["tUpstreamDone"]) else {
                failures += 1; continue
            }
            if cleanOnly, record["requestDelay"] != nil || record["responseDelay"] != nil { continue }
            server.append(Double(d - f) / 1e6)
            if let a = i64(record["tAccept"]), let delivered = i64(record["tDelivered"]) { client.append(Double(delivered - a) / 1e6) }
        }
        return (server, client, failures, total)
    }

    func statusCounts() -> [String: Int] {
        var counts: [String: Int] = [:]
        for record in proxyRecords {
            let path = (record["path"] as? String ?? "?").replacingOccurrences(of: "/v1/lease/", with: "")
            let status = i64(record["status"]).map { "\($0)" } ?? (record["fault"] as? String ?? "none")
            counts["\(path):\(status)", default: 0] += 1
        }
        return counts
    }

    func firstOwnerStart(after t: Int64, excluding: Set<String> = []) -> Int64? {
        intervals.filter { $0.start >= t && !excluding.contains($0.instance) }.map(\.start).min()
    }

    func validTime(of instance: String? = nil, from: Int64? = nil, to: Int64? = nil) -> Double {
        let a = from ?? startNs, b = to ?? endNs
        return intervals.filter { instance == nil || $0.instance == instance }
            .reduce(0.0) { $0 + Double(max(0, min($1.end, b) - max($1.start, a))) / 1e9 }
    }

    var maxGapSeconds: Double { gaps.map { Double($0.end - $0.start) / 1e9 }.max() ?? 0 }

    var safetyHolds: Bool {
        overlaps.isEmpty && termViolations.isEmpty && authorityOverlaps.isEmpty
            && authorityPossibleOverlaps.isEmpty && fencedSameTermOtherInstance == 0
            && authorityTermReuse.isEmpty && fencedRejected == 0 && fencedAcceptedAfterDeadline == 0
    }

    func summary() -> [String: Any] {
        let renew = renewLatencies()
        return [
            "durationS": Double(endNs - startNs) / 1e9,
            "participantIntervals": intervals.count,
            "overlaps": overlaps.count, "overlapExamples": Array(overlaps.prefix(5)),
            "maxOverlapMs": overlaps.compactMap { $0["overlapMs"] as? Double }.max() ?? 0,
            "termViolations": termViolations.count, "termViolationExamples": Array(termViolations.prefix(5)),
            "authorityDefiniteOverlaps": authorityOverlaps.count, "authorityOverlapExamples": Array(authorityOverlaps.prefix(5)),
            "authorityMatchedGrants": matchedGrants,
            "authorityDisjointByDecision": disjointByAuthority,
            "authorityPossibleOverlaps": authorityPossibleOverlaps.count,
            "releasesOrderedByAuthority": releasesOrderedByAuthority,
            "authorityPossibleExamples": Array(authorityPossibleOverlaps.prefix(3)),
            "authorityTermReuse": authorityTermReuse.count,
            "grantsSeen": grants.count, "distinctTerms": Set(grants.map(\.term)).count,
            "localCommitRefusals": localCommitRefusals,
            "effects": effects.count, "fencedAccepted": fencedAccepted, "fencedRejected": fencedRejected,
            "fencedAcceptedAfterDeadline": fencedAcceptedAfterDeadline,
            "fencedSameTermOtherInstance": fencedSameTermOtherInstance,
            "unfencedStaleLandings": unfencedStaleLandings, "unfencedConcurrentPairs": unfencedConcurrentPairs,
            "unfencedConcurrentExamples": concurrentExamples,
            "effectsAfterDeadline": effectsAfterDeadline, "maxEffectLatenessMs": maxEffectLatenessMs,
            "transitions": transitions, "oscillations": oscillations, "ownershipLosses": ownershipLosses,
            "maxNoOwnerGapS": maxGapSeconds,
            "noOwnerTimeS": gaps.reduce(0.0) { $0 + Double($1.end - $1.start) / 1e9 },
            "validTimeS": validTime(),
            "renewServerLatency": latencySummary(renew.server), "renewClientLatency": latencySummary(renew.client),
            "renewFailures": renew.failures, "renewTotal": renew.total,
            "statusCounts": statusCounts(),
            "safetyHolds": safetyHolds,
        ]
    }

    func write(name: String, seed: UInt64, extra: [String: Any]) {
        var object = summary()
        object["scenario"] = name
        object["seed"] = seed
        for (k, v) in extra { object[k] = v }
        if let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: ChaosPaths.logs.appendingPathComponent(name).appendingPathComponent("summary.json"))
        }
        if let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) {
            let writer = JSONLWriter(path: ChaosPaths.logs.appendingPathComponent("all-summaries.jsonl").path)
            if let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { writer.write(o) }
        }
        print("CHAOS \(name): " + (String(data: (try? JSONSerialization.data(withJSONObject: ["overlaps": overlaps.count, "termViolations": termViolations.count, "authorityOverlaps": authorityOverlaps.count, "releasesOrderedByAuthority": releasesOrderedByAuthority, "fencedRejected": fencedRejected, "unfencedConcurrent": unfencedConcurrentPairs, "transitions": transitions, "maxGap": maxGapSeconds, "extra": extra.keys.sorted()], options: [.sortedKeys])) ?? Data(), encoding: .utf8) ?? ""))
    }
}
