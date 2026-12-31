import Foundation
import RuruAlerting
import WitnessKit

extension WitnessAppModel {
    var monitorDownCount: Int { configuration.monitorTargets.filter { monitorStates[$0.id]?.status == .down }.count }

    /// Enhanced monitoring is deliberately unavailable in Release builds. A
    /// Debug build also requires the explicit developer preference.
    var enhancedMonitoringEnabled: Bool {
#if DEBUG
        enhancedMonitoringDeveloperEnabled
#else
        false
#endif
    }

    private func runtimeMonitorTarget(_ target: MonitorTarget) -> MonitorTarget {
        guard !enhancedMonitoringEnabled, target.enhancedStatus else { return target }
        var target = target
        target.enhancedStatus = false
        return target
    }

    func runtimeMonitorTargets(_ targets: [MonitorTarget]) -> [MonitorTarget] {
        targets.map(runtimeMonitorTarget)
    }

    func monitorAddress(_ target: MonitorTarget) -> String {
        runtimeMonitorTarget(target).address
    }

#if DEBUG
    func setEnhancedMonitoringDeveloperEnabled(_ enabled: Bool) {
        guard enhancedMonitoringDeveloperEnabled != enabled else { return }
        UserDefaults.standard.set(enabled, forKey: "RuruDeveloperEnhancedMonitoring")
        enhancedMonitoringDeveloperEnabled = enabled
        let monitor = monitor, targets = runtimeMonitorTargets(configuration.monitorTargets)
        Task { await monitor.configure(targets) }
    }
#endif

    func refreshHeartbeatTokens() async {
        guard !preview else { return }
        var tokens = [String: String]()
        for target in configuration.monitorTargets where target.purpose == .heartbeat && target.enabled {
            if let token = try? WitnessKeychain.read("heartbeat-" + target.id) { tokens[target.id] = token }
        }
        await inbox.configure(tokens)
        await inbox.setListening(state == .running)
    }

    func issueHeartbeatToken(_ id: String) async throws {
        copy(try await replaceHeartbeatToken(id))
    }

    func replaceHeartbeatToken(_ id: String) async throws -> String {
        guard !preview, configuration.monitorTargets.contains(where: { $0.id == id && $0.purpose == .heartbeat }) else {
            throw WitnessStorage.ConfigurationError.invalid
        }
        let token = try WitnessKeychain.randomToken()
        try WitnessKeychain.save(token, account: "heartbeat-" + id)
        await refreshHeartbeatTokens()
        console.recordLocal("Issued heartbeat key", target: id)
        return token
    }

    func addUniFiMonitor(console: String, key: String, site: UniFiReader.Item, device: UniFiReader.Item) async throws {
        guard !preview else { throw WitnessStorage.ConfigurationError.invalid }
        let selected = UniFiPresence(console: console, site: site.id, client: device.id)
        guard !configuration.monitorTargets.contains(where: { $0.presence == selected }) else {
            throw RuruBackup.Failure("This client is already monitored.")
        }
        var target = MonitorTarget(name: WitnessNodeName.normalized(device.name) ?? "UniFi client", kind: .tcp,
                                   location: WitnessNodeName.normalized(site.name) ?? "", purpose: .device)
        target.presence = selected
        guard target.isValid else { throw WitnessStorage.ConfigurationError.invalid }
        try WitnessKeychain.save(key, account: "unifi-" + console)
        try await saveMonitorTarget(target)
    }

    func saveUniFiSite(_ target: MonitorTarget, replacing original: MonitorTarget?, key: String) async throws {
        guard !preview, target.isValid, let site = target.uniFiSite,
              original == nil || original?.id == target.id else { throw WitnessStorage.ConfigurationError.invalid }
        if !key.isEmpty {
            guard let list = try? await uniFi.sites(key: key),
                  list.contains(where: { $0.hostID == site.hostID && $0.siteID == site.siteID }) else {
                throw RuruBackup.Failure("Check that the UniFi key can read this site.")
            }
        } else if original == nil {
            throw RuruBackup.Failure("Enter a Site Manager API key.")
        }
        guard configuration.monitorTargets.first(where: { $0.id == target.id }) == original,
              original == nil || (original?.uniFiSite?.hostID == site.hostID && original?.uniFiSite?.siteID == site.siteID)
        else { throw RuruBackup.Failure("This monitor changed. Open it again.") }
        guard !configuration.monitorTargets.contains(where: {
            $0.id != target.id && $0.uniFiSite?.hostID == site.hostID && $0.uniFiSite?.siteID == site.siteID
        }) else { throw RuruBackup.Failure("This site is already monitored.") }

        let account = "unifi.site." + target.id
        let previous = key.isEmpty ? nil : try WitnessKeychain.read(account)
        if !key.isEmpty { try WitnessKeychain.save(key, account: account) }
        do {
            try await saveMonitorTarget(target)
        } catch {
            if !key.isEmpty {
                if let previous { try WitnessKeychain.save(previous, account: account) }
                else { try WitnessKeychain.delete(account) }
            }
            throw error
        }
        if target.enabled && original == target && !key.isEmpty { await checkMonitorNow(target.id) }
    }

    /// Adds a target, or replaces the one with the same ID. Never touches leases or listeners.
    func saveMonitorTarget(_ target: MonitorTarget) async throws {
        guard !busy, !savingConfiguration, !shuttingDown, target.isValid else { throw WitnessStorage.ConfigurationError.invalid }
        var saved = configuration
        let old = saved.monitorTargets.first { $0.id == target.id }
        let isNew = !saved.monitorTargets.contains { $0.id == target.id }
        if let index = saved.monitorTargets.firstIndex(where: { $0.id == target.id }) { saved.monitorTargets[index] = target }
        else { saved.monitorTargets.append(target) }
        guard saved.isValid else { throw WitnessStorage.ConfigurationError.invalid }
        try checkpointConfiguration(saved)
        if !preview {
            if old?.purpose == .heartbeat && target.purpose != .heartbeat { try? WitnessKeychain.delete("heartbeat-" + target.id) }
            await refreshHeartbeatTokens()
            await monitor.configure(runtimeMonitorTargets(saved.monitorTargets))
        }
        // The Debug-only prototype needs no app-specific setup. Look once when
        // an HTTP(S) target is added while its developer gate is enabled.
        if enhancedMonitoringEnabled, isNew, !preview, target.kind == .http, target.purpose == .application, !target.enhancedStatus {
            Task { await enableStatusDocumentIfServed(targetID: target.id) }
        }
        console.recordLocal("Saved monitor", target: target.id)
    }

    /// One same-origin request, with the target's own restrictions. Turns on
    /// app status only when a valid document comes back; otherwise nothing changes.
    private func enableStatusDocumentIfServed(targetID: String) async {
        guard var probe = configuration.monitorTargets.first(where: { $0.id == targetID }) else { return }
        probe.enhancedStatus = true
        guard case .document = await MonitorProbe.run(probe).status,
              // The operator may have edited or removed the target meanwhile.
              var current = configuration.monitorTargets.first(where: { $0.id == targetID }),
              current.kind == .http, !current.enhancedStatus, current.url == probe.url else { return }
        current.enhancedStatus = true
        try? await saveMonitorTarget(current)
    }

    func removeMonitorTarget(id: String) async throws {
        guard !busy, !savingConfiguration, !shuttingDown,
              configuration.monitorTargets.contains(where: { $0.id == id }) else { throw WitnessStorage.ConfigurationError.invalid }
        var saved = configuration
        let old = saved.monitorTargets.first { $0.id == id }
        saved.removeMonitor(id: id)
        try checkpointConfiguration(saved)
        if !preview {
            await refreshHeartbeatTokens()
            if old?.purpose == .heartbeat { try? WitnessKeychain.delete("heartbeat-" + id) }
            if old?.uniFiSite != nil { try? WitnessKeychain.delete("unifi.site." + id) }
            if let console = old?.presence?.console, !saved.monitorTargets.contains(where: { $0.presence?.console == console }) {
                try? WitnessKeychain.delete("unifi-" + console)
            }
        }
        monitorStates[id] = nil
        setServiceIcon(nil, for: id)
        if !preview { await monitor.configure(runtimeMonitorTargets(saved.monitorTargets)) }
        console.recordLocal("Removed monitor", target: id)
    }

    func rememberMaintenance() {
        guard !alertSnapshot.maintenance.isEmpty || !monitoredDuringMaintenance.isEmpty else { return }
        var retained: [String: Set<Date>] = [:]
        for (id, state) in monitorStates {
            let window = alertSnapshot.maintenance[id]
            let previous = monitoredDuringMaintenance[id]
            guard window != nil || previous != nil else { continue }
            for sample in state.history where window?.active(at: sample.time) == true || previous?.contains(sample.time) == true {
                retained[id, default: []].insert(sample.time)
            }
        }
        monitoredDuringMaintenance = retained
    }

    func checkMonitorNow(_ id: String) async {
        guard !preview else { return }
        await monitor.checkNow(id)
        monitorStates = await monitor.snapshot()
    }

    /// Publishes monitor results independently of the authority poll loop.
    func beginMonitoring() -> Task<Void, Never> {
        Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshMonitoring()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    private func refreshMonitoring() async {
        guard !preview, !shuttingDown else { return }
        if state != .running { await inbox.setListening(false) }
        let updatedStates = await monitor.snapshot()
        if monitorStates != updatedStates { monitorStates = updatedStates }
        let observations = await monitor.drainObservations()
        let transitions = await monitor.drainTransitions()
        await evaluateMonitorAlerts(observations, transitions: transitions)
    }
}
