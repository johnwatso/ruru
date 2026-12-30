import Foundation
import WitnessKit

/// Local operational journal, independent of lease decisions and the durable ownership log.
struct HandoverAttempt {
    let cluster: String
    let serviceID: String
    let destination: String
    let name: String
    let origin: String
    let priorTerm: Int64?
    let preferred: Bool
    let requested: Date
    let started: ContinuousClock.Instant
    var outcome: String?

    mutating func observe(_ lease: LeaseStatus?, now: ContinuousClock.Instant, failed: Bool = false) {
        guard outcome == nil else { return }
        let elapsed = started.duration(to: now)
        guard elapsed >= .zero, elapsed < .seconds(60) else {
            outcome = "Unconfirmed · observation window ended"
            return
        }
        if failed {
            outcome = "Authority reported an unsuccessful transfer to this target"
        } else if let lease, lease.clusterID == cluster, lease.remainingSeconds > 0,
            lease.ownerNodeID == destination, let priorTerm, lease.term > priorTerm
        {
            let seconds = elapsed.components.seconds
            let duration = seconds == 0 ? "under 1s" : "about \(seconds)s"
            outcome =
                "Target grant observed · term \(lease.term) · \(duration) from request to observation"
        }
    }
}

struct RecoveryRecord {
    let time: Date
    let title: String
    let detail: String

    static func ownership(_ grant: WitnessEvent, previous: WitnessEvent?, name: String)
        -> RecoveryRecord
    {
        var detail = "Term \(grant.term)"
        if grant.action == "Acquired", let prior = previous, prior.action == "Released",
            prior.clusterID == grant.clusterID, prior.term > 0, grant.term > 1,
            grant.term - 1 == prior.term,
            grant.id > prior.id, grant.time >= prior.time
        {
            let interval = grant.time.timeIntervalSince(prior.time)
            if interval < 86400 {
                let gap = interval < 1 ? "under 1s (\(Int((interval * 1000).rounded())) ms)" : "\(Int(interval))s"
                detail += " · Release of term \(prior.term) to grant · \(gap)"
                detail += prior.nodeID == grant.nodeID ? " · Same node" : " · Different node"
                detail += " · Workload impact unknown"
            }
        }
        let verb =
            grant.action == "Acquired" ? "acquired" : grant.action == "Released" ? "released" : "resumed"
        return RecoveryRecord(time: grant.time, title: "\(name) \(verb) lease", detail: detail)
    }

    /// An initial start is not a recovery. Only label a change of holder when
    /// the preceding term is present and identifies another node.
    static func confirmation(_ event: ParticipantActivityRecord, grants: [WitnessEvent]) -> RecoveryRecord? {
        guard let term = event.confirmedTerm else { return nil }
        let grant = grants.first {
            $0.clusterID == event.clusterID && $0.action == "Acquired" && $0.term == term && $0.nodeID == event.nodeID
        }
        var title = "Application confirmed ready"
        var detail = "\(event.nodeName) · Term \(term)"
        if let grant {
            if grants.contains(where: {
                $0.clusterID == event.clusterID && $0.term == term - 1 && $0.id < grant.id
                    && $0.nodeID != event.nodeID && $0.action == "Acquired"
            }) {
                title = "Application confirmed ready after transfer"
            }
            let elapsed = event.time.timeIntervalSince(grant.time)
            if elapsed >= 0 && elapsed < 86400 {
                let interval = elapsed < 1 ? "under 1s" : "about \(Int(elapsed))s"
                detail += " · Grant to confirmation \(interval)"
            }
        }
        return .init(time: event.time, title: title, detail: detail)
    }

    static let note =
        "Only the active application can confirm workload readiness. Grant timings measure ownership only. Manual requests are shown for this Ruru session."
}

extension WitnessAppModel {
    func recoveryHistory(_ service: GuardedService) -> [RecoveryRecord] {
        let grants = events(for: service.clusterID).filter {
            ["Acquired", "Released", "Resumed"].contains($0.action)
        }
        .sorted { $0.id > $1.id }
        var rows = [RecoveryRecord]()
        for (index, event) in grants.prefix(30).enumerated() {
            let name = nodeDisplayName(
                for: event.nodeID, reportedName: event.nodeName, clusterID: service.clusterID)
            rows.append(
                .ownership(event, previous: index + 1 < grants.count ? grants[index + 1] : nil, name: name))
        }
        for attempt in console.attempts
        where attempt.serviceID == service.id && attempt.cluster == service.clusterID {
            let action = attempt.preferred ? "Return to preferred" : "Manual switch"
            let prior = attempt.priorTerm.map { " · term \($0)" } ?? ""
            let outcome =
                attempt.outcome
                ?? (attempt.started.duration(to: .now) < .seconds(60)
                    ? "Requested · awaiting evidence" : "Unconfirmed")
            rows.append(
                .init(
                    time: attempt.requested, title: "\(action) · \(attempt.origin) → \(attempt.name)",
                    detail: "Prior holder\(prior) · \(outcome)"))
        }
        for event in participantActivity where event.clusterID == service.clusterID {
            guard let kind = ParticipantActivityKind(rawValue: event.kind) else { continue }
            switch kind {
            case .applicationReady:
                if let record = RecoveryRecord.confirmation(event, grants: grants) { rows.append(record) }
            case .failoverProtectionImpaired, .failoverProtectionRestored, .operationalReady,
                .operationalDegraded, .operationalUnknown, .operationalUnavailable:
                rows.append(
                    .init(time: event.time, title: kind.title, detail: event.nodeName + " · " + kind.source))
            default: break
            }
        }
        return Array(rows.sorted { $0.time > $1.time }.prefix(30))
    }
}
