import Foundation
import RuruAlerting
import WitnessKit

extension WitnessAppModel {
    struct BackupContents {
        let url: URL
        let createdAt: Date?
        let configuration: WitnessConfiguration?
        let leases: LeaseSnapshot?
        let alertRules: AlertRulesFile?
    }

    var backupAvailable: Bool { !preview }

    /// Settings plus current terms and history. Never includes credentials.
    func exportBackup(to url: URL) async throws {
        guard !preview else { throw WitnessStorage.ConfigurationError.invalid }
        var leases = try await snapshotForBackup()
        if leases == nil, let latest = WitnessStorage.snapshotFiles().last {
            leases = try LeaseSnapshot.decode(Data(contentsOf: latest))
        }
        let rules = await backupAlertRules()
        try RuruBackup(configuration: configuration, leases: leases, alertRules: rules).encoded().write(to: url, options: .atomic)
        console.recordLocal("Exported backup")
    }

    func readBackup(at url: URL) throws -> BackupContents {
        let contents = try RuruBackup.read(Data(contentsOf: url))
        let created = (try? LeaseSnapshot.decoder.decode(RuruBackup.self, from: Data(contentsOf: url)))?.createdAt
            ?? contents.leases?.createdAt
        return BackupContents(url: url, createdAt: created, configuration: contents.configuration, leases: contents.leases,
                              alertRules: contents.alertRules)
    }

    func restoreSettings(_ imported: WitnessConfiguration, rules: AlertRulesFile?) async throws {
        // Migrate any older cluster-keyed material against the old
        // catalogue before replacing service identities.
        try migrateCredentialIndexes()
        try checkpointConfiguration(imported)
        applyDockVisibility()
        await monitor.configure(runtimeMonitorTargets(imported.monitorTargets))
        monitorStates = await monitor.snapshot()
        try restoreCredentials(for: imported)
        // Alert rules travel with the settings they refer to (monitor and service IDs).
        try await restoreAlertRules(rules)
    }
}
