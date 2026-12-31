import Foundation
import RuruAlerting
import WitnessKit

extension WitnessAppModel {
    func associatedMonitors(_ service: GuardedService) -> [MonitorTarget] {
        guard let links = configuration.serviceMonitorLinks[service.id] else { return [] }
        return configuration.monitorTargets.filter { links[$0.id] != nil }
    }

    /// Distinguish same-named checks without exposing addresses or private HTTP paths.
    func monitorLabel(_ target: MonitorTarget) -> String {
        guard configuration.monitorTargets.contains(where: { $0.id != target.id && $0.name == target.name })
        else { return target.name }
        return target.name + " · " + ConsoleAudit.reference(target.id)
    }

    func monitorLinkEditor(_ service: GuardedService) -> String {
        guard consolePermission.permits("monitorLink", target: service.id),
              !configuration.monitorTargets.isEmpty else { return "" }
        let revision = consoleRevision
        let links = configuration.serviceMonitorLinks[service.id] ?? [:]
        func form(link: Bool) -> String {
            let options = configuration.monitorTargets.filter { (links[$0.id] == nil) == link }.map { target in
                let location = target.location.isEmpty ? "" : " · " + target.location
                return (target.id, monitorLabel(target) + location + " · " + target.purpose.rawValue)
            }
            guard !options.isEmpty else { return "" }
            let label = link ? "Link monitor" : "Unlink monitor"
            let fields = UI.hidden("operation", link ? "link" : "unlink")
                + UI.select(link ? "Available checks" : "Linked checks", "monitor", options)
            return UI.form("monitorLink", label, service.id, revision, fields, "\(label) for \(service.name)?")
        }
        let hint = "<p>Link only checks this service depends on. Links add context to this view. Alerts and failover continue unchanged.</p>"
        return UI.details("Manage linked monitors", hint + form(link: true) + form(link: false))
    }

    /// The normal command path checks scope, CSRF, replay and verification before execution.
    /// No await between the revision check and publishing the saved configuration.
    func changeMonitorLink(_ command: ConsoleCommand) throws -> ConsoleResult {
        let service = command.target, monitor = command["monitor"]
        guard consolePermission.scope == .full, command.revision == consoleRevision, !savingConfiguration, !shuttingDown,
              configuration.guardedServices.contains(where: { $0.id == service }),
              configuration.monitorTargets.contains(where: { $0.id == monitor }) else { throw ConsoleError.conflict }
        var draft = configuration
        var links = draft.serviceMonitorLinks[service] ?? [:]
        switch command["operation"] {
        case "link" where links[monitor] == nil: links[monitor] = Date()
        case "unlink" where links[monitor] != nil: links[monitor] = nil
        default: throw ConsoleError.conflict
        }
        draft.serviceMonitorLinks[service] = links.isEmpty ? nil : links
        guard draft.isValid else { throw ConsoleError.conflict }
        try checkpointConfiguration(draft)
        return .init(message: links[monitor] == nil ? "Monitor unlinked." : "Monitor linked.")
    }

    func inMaintenance(_ monitor: String, at time: Date) -> Bool {
        monitoredDuringMaintenance[monitor]?.contains(time) == true || alertSnapshot.maintenance[monitor]?.active(at: time) == true
    }
}

/// Correlation is a projection of retained observations. It has no state, alert or authority effects.
enum MonitorEvidence {
    struct ReportLoss {
        let event: ParticipantActivityRecord
        var restored: ParticipantActivityRecord?
    }

    struct Episode {
        enum Kind: String {
            case down = "Check reached its failure threshold"
            case cellular = "Mapped primary ISP changed to likely cellular"
        }
        let kind: Kind
        let sample: MonitorResult
        var restored: Date?
    }

    struct Group {
        let episode: Episode
        let losses: [ReportLoss]
    }

    private struct Node: Hashable {
        let cluster: String
        let node: String
    }

    /// Only a previously ready node whose reports became unavailable qualifies.
    /// Application faults, missing baselines and planned shutdowns do not qualify.
    static func interruptions(_ records: [ParticipantActivityRecord], now: Date) -> [ReportLoss] {
        let ordered = records.prefix(128).sorted { $0.time == $1.time ? $0.id < $1.id : $0.time < $1.time }
        var ready = Set<Node>()
        var pending: [Node: Int] = [:]
        var losses: [ReportLoss] = []
        for event in ordered where event.time <= now {
            let key = Node(cluster: event.clusterID, node: event.nodeID)
            switch ParticipantActivityKind(rawValue: event.kind) {
            case .operationalReady:
                if let index = pending.removeValue(forKey: key), losses[index].event.time < event.time {
                    losses[index].restored = event
                }
                ready.insert(key)
            case .operationalUnavailable:
                if ready.remove(key) != nil, now.timeIntervalSince(event.time) <= 3600 {
                    pending[key] = losses.count
                    losses.append(ReportLoss(event: event))
                }
            case .sessionEnding, .operationalSynchronizing, .operationalOutdated, .operationalDegraded, .operationalUnknown:
                ready.remove(key)
            case .onBattery, .lowBattery, .powerRestored, .applicationReady,
                 .failoverProtectionImpaired, .failoverProtectionRestored, nil: break
            }
        }
        return losses
    }

    static func episodes(_ target: MonitorTarget, state: MonitorState, now: Date,
                         maintenance: (Date) -> Bool) -> [Episode] {
        guard target.enabled, target.purpose == .internet, !maintenance(now) else { return [] }
        switch CheckDisplay(target, state, now: now) {
        case .down, .degraded, .healthy: break
        default: return []
        }
        let downs = Set(state.changes.lazy.filter { $0.status == .down }.map(\.time))
        let mapped = target.uniFiSite.map { !$0.primaryISP.isEmpty && !$0.cellularISP.isEmpty } ?? false
        var episodes: [Episode] = []
        var outage: Int?
        var backup: Int?
        var primary: Date?
        for sample in state.history where sample.time <= now {
            let periodAge = sample.siteReading?.period.map { sample.time.timeIntervalSince($0) } ?? 0
            guard !sample.inconclusive, !maintenance(sample.time), (0...600).contains(periodAge) else {
                primary = nil
                continue
            }
            let recent = now.timeIntervalSince(sample.time) <= 3600
            if sample.isFailure {
                primary = nil
                if recent, downs.contains(sample.time) {
                    outage = episodes.count
                    episodes.append(Episode(kind: .down, sample: sample))
                }
                continue
            }
            if let index = outage { episodes[index].restored = sample.time; outage = nil }
            guard mapped else { continue }
            if sample.uplink == .primary {
                if let index = backup { episodes[index].restored = sample.time; backup = nil }
                primary = sample.time
            } else {
                if sample.uplink == .likelyCellular, recent, let primary,
                   (0...600).contains(sample.time.timeIntervalSince(primary)) {
                    backup = episodes.count
                    episodes.append(Episode(kind: .cellular, sample: sample))
                }
                primary = nil
            }
        }
        return episodes
    }

    /// Each loss belongs to at most one transition per monitor. If episodes overlap,
    /// prefer the nearest detection time, then the earlier transition. Take the largest
    /// cohort of distinct services inside a 60-second span, with the earliest tie.
    static func groups(_ episodes: [Episode], losses: [ReportLoss], linkedSince: [String: Date]) -> [Group] {
        guard linkedSince.count >= 2, !episodes.isEmpty else { return [] }
        var buckets = Array(repeating: [ReportLoss](), count: episodes.count)
        for loss in losses {
            let event = loss.event
            guard let start = linkedSince[event.clusterID], event.time >= start else { continue }
            var best: Int?
            var difference: TimeInterval = 121
            for (index, episode) in episodes.enumerated() where episode.sample.time >= start {
                if let period = episode.sample.siteReading?.period, period < start { continue }
                let distance = abs(episode.sample.time.timeIntervalSince(event.time))
                if distance <= 120, distance < difference {
                    best = index
                    difference = distance
                }
            }
            if let best { buckets[best].append(loss) }
        }
        return buckets.enumerated().compactMap { index, bucket in
            guard bucket.count >= 2 else { return nil }
            var best: ArraySlice<ReportLoss> = []
            var count = 1
            for first in bucket.indices {
                let group = bucket[first...].prefix { $0.event.time.timeIntervalSince(bucket[first].event.time) <= 60 }
                let distinct = Set(group.map(\.event.clusterID)).count
                if distinct > count { count = distinct; best = group }
            }
            return best.isEmpty ? nil : Group(episode: episodes[index], losses: Array(best))
        }
    }
}

extension WitnessAppModel {
    func possibleSharedIssues(service: GuardedService? = nil) -> String {
        let links = configuration.serviceMonitorLinks
        guard links.count >= 2, service.map({ links[$0.id] != nil }) ?? true else { return "" }
        let now = Date()
        let losses = MonitorEvidence.interruptions(participantActivity, now: now)
        guard Set(losses.map(\.event.clusterID)).count >= 2 else { return "" }
        var eligible: [String: GuardedService] = [:]
        var nodes: [String: Set<String>] = [:]
        for item in configuration.guardedServices where links[item.id] != nil {
            let screen = serviceScreen(item, summaryRevision: "")
            guard screen.available, screen.running else { continue }
            eligible[item.clusterID] = item
            let paired = screen.otherNodes + [screen.owner].compactMap { $0 }
            nodes[item.clusterID] = Set(paired.filter { $0.paired && !$0.excluded }.map(\.id))
        }
        let eligibleLosses = losses.filter { nodes[$0.event.clusterID]?.contains($0.event.nodeID) == true }
        guard Set(eligibleLosses.map(\.event.clusterID)).count >= 2 else { return "" }
        var groups: [(MonitorTarget, MonitorEvidence.Group)] = []
        for target in configuration.monitorTargets where target.purpose == .internet {
            let since = eligible.compactMapValues { links[$0.id]?[target.id] }
            guard since.count >= 2, let state = monitorStates[target.id] else { continue }
            let episodes = MonitorEvidence.episodes(target, state: state, now: now) { inMaintenance(target.id, at: $0) }
            for group in MonitorEvidence.groups(episodes, losses: eligibleLosses, linkedSince: since) {
                if let service, !group.losses.contains(where: { $0.event.clusterID == service.clusterID }) { continue }
                groups.append((target, group))
            }
        }
        guard !groups.isEmpty else { return "" }
        groups.sort {
            let first = $0.1.episode.sample.time, second = $1.1.episode.sample.time
            return first == second ? $0.0.id < $1.0.id : first > second
        }
        let rows = groups.prefix(3).map { target, group in
            sharedIssue(group, target: target, services: eligible)
        }.joined()
        let limit = groups.count > 3 ? " Showing the latest 3 of \(groups.count)." : ""
        let detail = "<small>Last hour · Configured links and similar timing suggest a shared issue. Cause unconfirmed.\(limit)</small>"
        return UI.panel(groups.count == 1 ? "Possible shared connectivity issue" : "Possible shared connectivity issues", detail + rows)
    }

    private func sharedIssue(_ group: MonitorEvidence.Group, target: MonitorTarget, services: [String: GuardedService]) -> String {
        let episode = group.episode
        let sample = episode.sample
        let grouped = Dictionary(grouping: group.losses) { $0.event.clusterID }
        let restored = grouped.values.filter { $0.allSatisfy { $0.restored != nil } }.count
        let span = (group.losses.last?.event.time ?? sample.time).timeIntervalSince(group.losses.first?.event.time ?? sample.time)
        let summary = "\(grouped.count) services had node reports become unavailable within \(Int(ceil(span)))s. "
            + "\(restored) of \(grouped.count) reported ready again."
        let link = "<button class=link data-page=Monitors data-check='\(target.id.escaped)' data-ref='\(UI.routeID("Monitors", target.id))'>View monitor</button>"
        let criterion = "<small>Each report loss was within two minutes of this linked check transition. Times show when Ruru observed each change.</small>"
        var evidence = "<p>\(observation(sample, target: target).escaped)</p>"
        if let time = episode.restored {
            let label = episode.kind == .down ? "Check passed again" : "Primary ISP reported again"
            evidence += "<p>\(label) · \(time.formatted(date: .abbreviated, time: .standard))</p>"
        }
        for loss in group.losses {
            let event = loss.event
            guard let item = services[event.clusterID] else { continue }
            let title = UI.link("Services", item.name.escaped, item.id)
            let when = event.time.formatted(date: .abbreviated, time: .standard)
            evidence += "<p>\(title) · \(event.nodeName.escaped) · Report unavailable · \(when) · Event #\(event.id)"
            if let ready = loss.restored {
                evidence += "<small>Ready again · \(ready.time.formatted(date: .abbreviated, time: .standard)) · Event #\(ready.id)</small>"
            }
            evidence += "</p>"
        }
        let key = UI.routeID("Monitors", target.id + "/" + String(sample.time.timeIntervalSince1970))
        return """
            <div class=line><b>\(monitorLabel(target).escaped) · \(episode.kind.rawValue)</b><p>\(summary)</p>
            <details data-record='shared-\(key)'><summary>Inspect contributing events</summary>
            \(criterion)\(evidence)\(link)</details></div>
            """
    }
}
