import Foundation
import RuruAlerting
import WitnessKit

/// Non-UI state belongs to one model. Delivery credentials stay in this file.
@MainActor
final class AppAlertState {
    fileprivate var announcedPairings: Set<String> = []

    fileprivate var alertMonitor = RuruAlertMonitor()
    fileprivate var participantAlertMonitor = ParticipantAlertMonitor()
    fileprivate var operationalAlertMonitor = OperationalAlertMonitor()
    fileprivate let alertDelivery = RuruAlertDelivery()
    /// Legacy-path alerts waiting for delivery. Delivery runs on its own task so
    /// a slow destination never delays the refresh loop or anything lease related.
    fileprivate var pendingLegacyAlerts: [RuruAlert] = []
    fileprivate var legacyDeliveryTask: Task<Void, Never>?

    /// Rule-based alerting. Independent of the lease authority: it has its own
    /// storage, queue and delivery, and starts even when authority storage fails.
    fileprivate var alertService: AlertService?

    fileprivate var alertEngineReady = false
    fileprivate var ownershipTransferMonitor = OwnershipTransferMonitor()
    fileprivate var lastAlertSync: AlertSync?
    fileprivate struct AlertSync: Equatable {
        var capabilities: AlertCapabilities
        var monitors: Set<String>
        var allMonitors: Set<String>
        var mappedSites: Set<String>
        var services: Set<String>
        var standbyTargets: Set<String>
    }
    fileprivate var discordWebhook: URL?
    fileprivate var ntfyDestination: RuruNtfy?
}

extension WitnessAppModel {
    func configureAlertLinks() {
        alertState.alertDelivery.managementLink = { [weak console] in
            guard let console, console.enabled, console.includeAlertLinks else { return nil }
            return RuruAlertLink(host: console.hostname)
        }
    }

    func loadAlertDestinations() {
        alertState.discordWebhook = (try? WitnessKeychain.read(RuruDiscordWebhook.keychainAccount)).flatMap { $0 }
            .flatMap(RuruDiscordWebhook.validated)
        discordConfigured = alertState.discordWebhook != nil
        if let stored = try? WitnessKeychain.read(RuruNtfy.keychainAccount) {
            alertState.ntfyDestination = try? JSONDecoder().decode(RuruNtfy.self, from: Data(stored.utf8))
        }
        ntfyConfigured = alertState.ntfyDestination != nil
    }

    func cancelAlertDelivery() {
        alertState.legacyDeliveryTask?.cancel()
    }

    func backupAlertRules() async -> AlertRulesFile? {
        await alertState.alertService?.rulesFile()
    }

    func restoreAlertRules(_ rules: AlertRulesFile?) async throws {
        if let rules {
            guard alertRulesActive, let alertService = alertState.alertService else {
                throw RuruBackup.Failure("Settings restored, but the alert engine is unavailable. Ruru remains stopped.")
            }
            do { try await alertService.restoreRules(rules) }
            catch { throw RuruBackup.Failure("Settings restored, but notification rules could not be restored. Ruru remains stopped.") }
            alertSnapshot = await alertService.snapshot()
        }
        alertState.lastAlertSync = nil
        alertingInputsChanged()
    }

    func evaluateMonitorAlerts(_ observations: [MonitorObservation], transitions: [MonitorTransition]) async {
        guard alertState.alertEngineReady else { return }
        await evaluateUnavailableAuthority()
        if alertRulesActive, let alertService = alertState.alertService {
            let now = Date()
            if !observations.isEmpty {
                await alertService.recordMonitoring(observations.map {
                    RollupSample(targetID: $0.targetID, time: $0.result.time, ok: $0.result.ok,
                                 inconclusive: $0.result.inconclusive, latencyMilliseconds: $0.result.latencyMilliseconds)
                })
                await alertService.ingest(observations.flatMap { observation in
                    var signals = [RuruAlertSignals.monitor(observation, at: now), RuruAlertSignals.monitorLatency(observation, at: now)]
                    if let cellular = RuruAlertSignals.cellular(observation, at: now) { signals.append(cellular) }
                    return signals
                })
            }
            await alertService.tick()
            let snapshot = await alertService.snapshot()
            if snapshot.revision != alertSnapshot.revision { alertSnapshot = snapshot }
        } else {
            // Earlier fixed-toggle alerts, used only if rules could not be saved.
            var alerts: [RuruAlert] = []
            for transition in transitions where transition.change.status != .unknown {
                let down = transition.change.status == .down
                alerts.append(RuruAlert(kind: down ? .monitorDown : .monitorRecovered,
                                        key: "monitor|\(transition.targetID)|\(down ? "down" : "up")",
                                        title: down ? "\(transition.name) is unreachable" : "\(transition.name) is reachable again",
                                        detail: down ? "\(transition.address): \(transition.change.detail)" : transition.address,
                                        context: .init(service: "Monitoring")))
            }
            enqueueLegacyDelivery(alerts)
        }
    }

    // MARK: Alert engine

    /// If the authority could not open at launch, the normal poll loop never starts and
    /// would never report it. Say so here, using the monitoring loop, which does run.
    /// Only the "Ruru's service stopped" condition is evaluated; ownership needs the authority.
    private func evaluateUnavailableAuthority() async {
        guard !isPolling, state == .failed, !hasAuthority, !shuttingDown else { return }
        let now = Date()
        let observation = RuruAlertMonitor.Observation(
            serviceRunning: false, recovering: false, serviceFailure: error ?? "The ownership database is unavailable.",
            tunnelError: nil, snapshotError: nil, owners: [:],
            services: Dictionary(configuration.services.map { ($0.clusterID, $0.name) }, uniquingKeysWith: { first, _ in first }),
            releases: [])
        let alerts = alertState.alertMonitor.observe(observation, at: now)
        guard alertRulesActive, let alertService = alertState.alertService else { enqueueLegacyDelivery(alerts); return }
        let subjects = RuruAlertSubjects(services: configuration.guardedServices)
        await alertService.ingest(alertState.alertMonitor.conditionSignals(subjects: subjects, at: now).filter { $0.subject.source == .authority })
    }

    private var cellularSites: Set<String> {
        Set(configuration.monitorTargets.filter { $0.uniFiSite?.cellularISP.isEmpty == false }.map(\.id))
    }

    private var alertCapabilities: AlertCapabilities {
        AlertCapabilities(monitoring: !configuration.monitorTargets.isEmpty, guarding: !configuration.services.isEmpty,
                          internetAccess: configuration.tunnel.isConfigured,
                          cellularMonitoring: !cellularSites.isEmpty)
    }

    private var legacyAlertPreferences: LegacyAlertPreferences {
        let alerts = configuration.alerts
        return LegacyAlertPreferences([.serviceDown: alerts.serviceDown, .failover: alerts.failover,
                                       .authorityProblems: alerts.authorityProblems, .participantStatus: alerts.participantStatus,
                                       .operationalStatus: alerts.operationalStatus, .monitoring: alerts.monitoring])
    }

    /// Destinations that are set up and switched on in Settings.
    var enabledAlertDestinations: Set<AlertDestination> {
        var destinations: Set<AlertDestination> = []
        if configuration.alerts.notifications { destinations.insert(.macOS) }
        if configuration.alerts.discord, discordConfigured { destinations.insert(.discord) }
        if configuration.alerts.ntfy, ntfyConfigured { destinations.insert(.ntfy) }
        return destinations
    }

    func startAlerting() {
        let directory = WitnessStorage.directory
        let delivery = alertState.alertDelivery
        let service = AlertService(.init(
            rulesURL: directory.appendingPathComponent("alert-rules.json"),
            databaseURL: directory.appendingPathComponent("Alerts", isDirectory: true).appendingPathComponent("alerts.duckdb"),
            transport: RuruAlertTransport(delivery: delivery, credentials: { [weak self] in
                RuruAlertDelivery.Credentials(webhook: self?.alertState.discordWebhook, ntfy: self?.alertState.ntfyDestination)
            }),
            enabledDestinations: { [weak self] in await MainActor.run { self?.enabledAlertDestinations ?? [] } }))
        alertState.alertService = service
        let capabilities = alertCapabilities, legacy = legacyAlertPreferences
        let monitors = Set(configuration.monitorTargets.filter(\.enabled).map(\.id))
        let mappedSites = cellularSites
        let allMonitors = Set(configuration.monitorTargets.map(\.id))
        let services = Set(configuration.services.map(\.id))
        let targets = standbyTargetIDs
        Task { [weak self] in
            let report = await service.start(capabilities: capabilities, legacy: legacy)
            guard let self, !self.shuttingDown else { return }
            self.alertRulesActive = report.rulesActive
            self.alertState.lastAlertSync = AppAlertState.AlertSync(capabilities: capabilities, monitors: monitors, allMonitors: allMonitors, mappedSites: mappedSites, services: services, standbyTargets: targets)
            if report.rulesActive {
                await service.pruneSubjects(source: .monitoring, kind: "monitor", keeping: monitors)
                await service.pruneGroups(source: .monitoring, keeping: mappedSites)
                await service.forgetMonitoringHistory(keeping: allMonitors)
                await service.pruneSubjects(source: .guarding, kind: "service", keeping: services)
                await service.pruneSubjects(source: .guarding, kind: "standbyTarget", keeping: targets)
                await service.pruneGroups(source: .operationalStatus, keeping: services)
            }
            self.alertSnapshot = await service.snapshot()
            self.alertState.alertEngineReady = true
            if report.rulesActive, self.hasAuthority, capabilities.guarding {
                await service.ingest([AlertSignal(
                    trigger: .authorityRestarted, subject: RuruAlertSubjects.authority, shape: .event,
                    title: "Ruru restarted", detail: "Ruru started and is waiting out any earlier leases before granting ownership.",
                    basis: .ruruObserved, observedAt: Date())])
            }
        }
    }

    var operationalDetectorSummary: String {
        let detector = alertState.operationalAlertMonitor
        return "\(detector.trackedNodeCount) now · \(detector.highWaterCount) peak"
    }

    private var standbyTargetIDs: Set<String> {
        Set(configuration.services.filter { $0.minimumReadyStandbys > 0 }.map(\.id))
    }

    /// Keeps default rules and open incidents in step with what is configured: a
    /// newly added capability gets its default rules, and a removed or paused
    /// monitor or service has its open incidents archived (not "recovered").
    func alertingInputsChanged() {
        guard alertState.alertEngineReady, alertRulesActive, !preview, let service = alertState.alertService else { return }
        let sync = AppAlertState.AlertSync(capabilities: alertCapabilities,
                             monitors: Set(configuration.monitorTargets.filter(\.enabled).map(\.id)),
                             allMonitors: Set(configuration.monitorTargets.map(\.id)),
                             mappedSites: cellularSites,
                             services: Set(configuration.services.map(\.id)), standbyTargets: standbyTargetIDs)
        guard sync != alertState.lastAlertSync else { return }
        alertState.lastAlertSync = sync
        let legacy = legacyAlertPreferences
        Task { [weak self] in
            await service.provision(capabilities: sync.capabilities, legacy: legacy)
            await service.pruneSubjects(source: .monitoring, kind: "monitor", keeping: sync.monitors)
            await service.pruneGroups(source: .monitoring, keeping: sync.mappedSites)
            await service.forgetMonitoringHistory(keeping: sync.allMonitors)
            await service.pruneSubjects(source: .guarding, kind: "service", keeping: sync.services)
            await service.pruneSubjects(source: .guarding, kind: "standbyTarget", keeping: sync.standbyTargets)
            await service.pruneGroups(source: .operationalStatus, keeping: sync.services)
            if let self { self.alertSnapshot = await service.snapshot() }
        }
    }

    // MARK: Alert rules (used by the Alerts page)

    func setMonitorWindow(_ id: String, window: MonitorWindow?, expected: MonitorWindow?) async throws {
        guard configuration.monitorTargets.contains(where: { $0.id == id }),
              alertRulesActive, let service = alertState.alertService else { throw AlertServiceError.notStarted }
        try await service.setMaintenance(window, monitor: id, expected: expected)
        alertSnapshot = await service.snapshot()
        let action = window.map { "Monitor maintenance · \($0.reason) · \($0.start.ISO8601Format()) to \($0.end.ISO8601Format())" }
        console.recordLocal(action ?? "Cancelled monitor maintenance", target: id)
    }

    func saveAlertRule(_ rule: AlertRule) async throws -> AlertRule {
        guard let alertService = alertState.alertService else { throw AlertServiceError.notStarted }
        let saved = try await alertService.saveRule(rule)
        alertSnapshot = await alertService.snapshot()
        console.recordLocal("Saved alert rule", target: saved.id.uuidString)
        return saved
    }

    func deleteAlertRule(_ id: UUID) async throws {
        guard let alertService = alertState.alertService else { throw AlertServiceError.notStarted }
        try await alertService.deleteRule(id)
        alertSnapshot = await alertService.snapshot()
        console.recordLocal("Deleted alert rule", target: id.uuidString)
    }

    func acknowledgeIncident(_ id: String) async {
        guard let alertService = alertState.alertService else { return }
        await alertService.acknowledge(id)
        alertSnapshot = await alertService.snapshot()
        console.recordLocal("Requested acknowledgement", target: id)
    }

    func setAlertRule(_ id: UUID, enabled: Bool) async throws {
        guard let alertService = alertState.alertService else { throw AlertServiceError.notStarted }
        try await alertService.setRuleEnabled(id, enabled)
        alertSnapshot = await alertService.snapshot()
        console.recordLocal("Updated alert rule", target: id.uuidString)
    }

    func addAlertRule(fromTemplate id: String) async throws -> AlertRule {
        guard let alertService = alertState.alertService else { throw AlertServiceError.notStarted }
        let rule = try await alertService.addRule(fromTemplate: id)
        alertSnapshot = await alertService.snapshot()
        return rule
    }

    func duplicateAlertRule(_ id: UUID) async throws -> AlertRule {
        guard let alertService = alertState.alertService else { throw AlertServiceError.notStarted }
        let rule = try await alertService.duplicateRule(id)
        alertSnapshot = await alertService.snapshot()
        return rule
    }

    func alertHistory(ruleID: UUID?) async -> [AlertHistoryEntry] {
        await alertState.alertService?.history(ruleID: ruleID, limit: 100) ?? []
    }

    func alertIncidents(subjectKey: String?) async -> [AlertIncident] {
        await alertState.alertService?.incidents(subjectKey: subjectKey, limit: 25) ?? []
    }

    func monitorUptime(_ targetID: String) async -> [(label: String, summary: UptimeSummary)] {
        await alertState.alertService?.uptime(targetID: targetID) ?? []
    }

    // MARK: Alerts

    func evaluateAlerts() async {
        guard !preview, !shuttingDown, alertState.alertEngineReady else { return }
        let leases = snapshot?.leases ?? []
        let monitored = configuration.services.filter { !recovering($0.clusterID) && serviceControls[$0.clusterID]?.running != false }
        let monitoredIDs = Set(monitored.map(\.clusterID))
        let observation = RuruAlertMonitor.Observation(
            serviceRunning: state == .running, recovering: false,
            serviceFailure: state == .failed ? (error ?? "The service is unavailable.") : nil,
            tunnelError: internetStatus.state == .error ? internetStatus.detail : nil,
            snapshotError: snapshotError,
            owners: Dictionary(leases.filter { monitoredIDs.contains($0.clusterID) && $0.remainingSeconds > 0 && !$0.ownerNodeID.isEmpty }.map {
                let contact = participant(for: $0.ownerNodeID, clusterID: $0.clusterID)
                return ($0.clusterID, RuruAlertMonitor.Owner(nodeID: $0.ownerNodeID,
                    name: nodeDisplayName(for: $0.ownerNodeID, reportedName: $0.ownerNodeName, clusterID: $0.clusterID),
                    webUIURL: contact?.fresh == true ? contact?.webUIURL : nil))
            }, uniquingKeysWith: { first, _ in first }),
            services: Dictionary(monitored.map { ($0.clusterID, $0.name) }, uniquingKeysWith: { first, _ in first }),
            releases: Set((snapshot?.events ?? []).filter { $0.action == "Released" }.map { "\($0.clusterID)|\($0.id)" }),
            managed: Set(serviceControls.keys))
        let now = Date()
        var alerts = alertState.alertMonitor.observe(observation, at: now)
        let transfers = alertState.ownershipTransferMonitor.observe(owners: observation.owners, serving: alertState.alertMonitor.serving, services: monitoredIDs)
        for move in transfers {
            let planned = console.moves[move.clusterID].map {
                $0.start.duration(to: .now) < .seconds(180) && $0.node == observation.owners[move.clusterID]?.nodeID
            } == true
            let failedOver = alerts.contains { $0.kind == .failover && $0.key == "failover|" + move.clusterID }
            let detail = planned ? "Requested handover observed" : failedOver ? "Failover observed" : "Ownership changed"
            console.journal.record("Ruru · " + detail + " · target " + ConsoleAudit.reference(service(for: move.clusterID)?.id ?? move.clusterID))
        }
        let activeNames = observation.serviceRunning ? observation.services : [:]
        let participantTransitions = alertState.participantAlertMonitor.observe(
            participantObservations,
            serviceNames: activeNames,
            at: now)
        alerts.append(contentsOf: participantTransitions.alerts)
        // Consume the same sampled grant, policy and node evidence as both consoles.
        // Skip image conversion and configuration hashing on the polling path.
        let screens = Dictionary(monitored.map { ($0.clusterID, serviceScreen($0, summaryRevision: "")) },
                                 uniquingKeysWith: { first, _ in first })
        let operationalTransitions = alertState.operationalAlertMonitor.observe(
            operationalObservations, participants: participantObservations,
            owners: observation.serviceRunning ? observation.owners.mapValues(\.nodeID) : [:],
            serviceNames: activeNames,
            at: now, eligibleStandbys: screens.mapValues { Set($0.eligible.map(\.id)) },
            assessments: screens)
        alerts.append(contentsOf: operationalTransitions.alerts)
        for transition in participantTransitions.events + operationalTransitions.events {
            do {
                try await recordParticipantActivity(transition)
            } catch {
                alertDeliveryError = "Operational activity could not be saved to DuckDB."
            }
        }
        for request in pairingRequests where !alertState.announcedPairings.contains(request.id) {
            alertState.announcedPairings.insert(request.id)
            let server = request.nodeName ?? request.nodeID
            let service = request.proposedService ?? serviceName(for: request.clusterID)
            alerts.append(RuruAlert(kind: .pairingRequest, key: "pair|" + request.id,
                                    title: "\(server) wants to pair with \(service)",
                                    detail: "Approve or reject it in Ruru → Services → \(service).",
                                    context: .init(service: service, server: server)))
        }
        alertState.announcedPairings.formIntersection(pairingRequests.map(\.id))
        guard alertRulesActive, let alertService = alertState.alertService else {
            enqueueLegacyDelivery(alerts)
            return
        }
        // Rules decide what is notified. The detectors above stay as they were: they
        // are read for their current conditions and events, never for delivery. Only
        // Ruru's own built-in notices (pairing requests) bypass the rules.
        let subjects = RuruAlertSubjects(services: configuration.guardedServices)
        var signals = alertState.alertMonitor.conditionSignals(subjects: subjects, at: now)
        if observation.serviceRunning, let failures = await failedTransfers() {
            for i in console.attempts.indices where console.attempts[i].outcome == nil {
                let attempt = console.attempts[i]
                if failures[attempt.cluster] == attempt.destination {
                    console.attempts[i].observe(nil, now: .now, failed: true)
                }
            }
            for (id, subject) in subjects.services where monitoredIDs.contains(id) && serviceControls[id] != nil {
                if let node = failures[id] {
                    let name = nodeDisplayName(for: node, reportedName: reportedName(for: node, clusterID: id), clusterID: id)
                    signals.append(AlertSignal(trigger: .handoverFailed, subject: subject,
                        shape: .condition(.active(.init(since: nil, confirmed: true, maxGap: 30))),
                        title: "\(subject.name) could not switch to \(name)",
                        detail: "Check sync and readiness, then retry the switch. Current owner: \(guardOwner(for: id)).",
                        basis: .authoritativeLease, observedAt: now))
                } else if observation.owners[id] != nil {
                    signals.append(AlertSignal(trigger: .handoverFailed, subject: subject, shape: .condition(.clear),
                        title: "\(subject.name) has an owner", detail: guardOwner(for: id),
                        basis: .authoritativeLease, observedAt: now))
                }
            }
        }
        signals += alertState.operationalAlertMonitor.conditionSignals(subjects: subjects, at: now)
        signals += alertState.participantAlertMonitor.conditionSignals(subjects: subjects, at: now)
        signals += alerts.compactMap { RuruAlertSignals.failover($0, subjects: subjects, at: now) }
        signals += RuruAlertSignals.participantEvents(participantTransitions.events, subjects: subjects, at: now)
        signals += RuruAlertSignals.ownership(transfers, subjects: subjects, at: now)
        await alertService.ingest(signals)
        enqueueLegacyDelivery(alerts.filter { $0.kind == .pairingRequest })
    }

    /// Hands alerts to a serial delivery task and returns immediately.
    private func enqueueLegacyDelivery(_ alerts: [RuruAlert]) {
        guard !alerts.isEmpty else { return }
        alertState.pendingLegacyAlerts.append(contentsOf: alerts)
        if alertState.pendingLegacyAlerts.count > 64 { alertState.pendingLegacyAlerts.removeFirst(alertState.pendingLegacyAlerts.count - 64) }
        guard alertState.legacyDeliveryTask == nil else { return }
        alertState.legacyDeliveryTask = Task { [weak self] in
            while let self, !Task.isCancelled, !self.alertState.pendingLegacyAlerts.isEmpty {
                let batch = self.alertState.pendingLegacyAlerts
                self.alertState.pendingLegacyAlerts = []
                if let failure = await self.alertState.alertDelivery.deliver(
                    batch, preferences: self.configuration.alerts, webhook: self.alertState.discordWebhook,
                    ntfy: self.alertState.ntfyDestination) {
                    self.alertDeliveryError = failure
                }
            }
            self?.alertState.legacyDeliveryTask = nil
        }
    }

    /// Saves a Discord webhook to Keychain and turns Discord alerts on.
    func setDiscordWebhook(_ text: String) async throws {
        guard !preview else { throw WitnessStorage.ConfigurationError.invalid }
        guard let url = RuruDiscordWebhook.validated(text) else {
            throw RuruBackup.Failure("Paste a Discord webhook URL, such as https://discord.com/api/webhooks/….")
        }
        try WitnessKeychain.save(url.absoluteString, account: RuruDiscordWebhook.keychainAccount)
        alertState.discordWebhook = url
        discordConfigured = true
        alertDeliveryError = nil
        var draft = configuration
        draft.alerts.discord = true
        try await saveConfiguration(draft)
        console.recordLocal("Saved Discord destination")
    }

    func removeDiscordWebhook() async throws {
        guard !preview else { return }
        try WitnessKeychain.delete(RuruDiscordWebhook.keychainAccount)
        alertState.discordWebhook = nil
        discordConfigured = false
        alertDeliveryError = nil
        var draft = configuration
        draft.alerts.discord = false
        try await saveConfiguration(draft)
        console.recordLocal("Removed Discord destination")
    }

    func setNtfyDestination(_ value: RuruNtfy?) async throws {
        guard !preview, !busy, !internetBusy, !savingConfiguration else { throw WitnessStorage.ConfigurationError.invalid }
        let previous = alertState.ntfyDestination
        func store(_ item: RuruNtfy?) throws {
            if let item {
                try WitnessKeychain.save(String(decoding: JSONEncoder().encode(item), as: UTF8.self),
                                         account: RuruNtfy.keychainAccount)
            } else {
                try WitnessKeychain.delete(RuruNtfy.keychainAccount)
            }
        }
        try store(value)
        var draft = configuration
        draft.alerts.ntfy = value != nil
        do { try await saveConfiguration(draft) }
        catch { try store(previous); throw error }
        alertState.ntfyDestination = value
        ntfyConfigured = value != nil
        console.recordLocal(value == nil ? "Removed ntfy destination" : "Saved ntfy destination")
        alertDeliveryError = nil
    }

    func notifyConsoleReset() {
        guard !preview else { return }
        enqueueLegacyDelivery([RuruAlert(kind: .authorityProblem, key: "management-reset",
            title: "Ruru browser access reset", detail: "The host revoked all browser passkeys for this address. Review Remote Access if this was unexpected.")])
    }

    /// Sends one test alert to every configured destination.
    func sendTestAlert() async {
        guard !preview else { return }
        let alert = RuruAlert(kind: .test, key: "test", title: "Ruru alerts are working",
                              detail: "You'll be told here when a service goes down or fails over.")
        var preferences = configuration.alerts
        preferences.discord = alertState.discordWebhook != nil
        preferences.ntfy = ntfyConfigured
        alertDeliveryError = await alertState.alertDelivery.deliver([alert], preferences: preferences, webhook: alertState.discordWebhook,
                                                        ntfy: alertState.ntfyDestination)
    }
}
