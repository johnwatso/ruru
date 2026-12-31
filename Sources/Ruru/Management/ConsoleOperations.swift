import CryptoKit
import Foundation
import RuruAlerting
import WitnessKit

extension WitnessAppModel {
    var consolePermission: ConsolePermission {
        guard console.scope == .service,
            let selected = configuration.guardedServices.first(where: { $0.id == console.serviceID })
        else {
            return ConsolePermission(scope: console.scope, selectedService: nil, pairingTargets: [])
        }
        let requests = pairingRequests.filter {
            $0.clusterID == selected.clusterID && $0.proposedService == nil
        }.map(
            \.id)
        let invitations = pairingCodes.filter {
            $0.clusterID == selected.clusterID && !$0.createsService
        }
        .map { Data(SHA256.hash(data: Data($0.code.utf8))).web64 }
        return ConsolePermission(
            scope: .service, selectedService: selected.id, pairingTargets: Set(requests + invitations))
    }

    func executeConsole(_ c: ConsoleCommand) async throws -> ConsoleResult {
        guard consolePermission.permits(c.action, target: c.target) else {
            throw ConsoleError("This action is disabled in the host’s Remote Access settings.", 403)
        }
        guard !busy, !internetBusy else { throw ConsoleError("Ruru is busy. Retry shortly.", 409) }
        switch c.action {
        case "trialRoute":
            guard c.revision == consoleRevision, let port = Int(c["port"]) else {
                throw ConsoleError.conflict
            }
            return try await console.stage(c["host"].lowercased(), port)
        case "approveRoute":
            try await console.approveTrial(c)
            return .init(message: "Approved. Sign in at the new address to complete the move.")
        case "cancelRoute":
            guard console.trial?.id.uuidString == c.target else { throw ConsoleError.conflict }
            await console.discardTrial()
            return .init(message: "Trial cancelled. Your address is unchanged.")
        case "ack":
            guard alertSnapshot.openIncidents.contains(where: { $0.id == c.target }) else {
                throw ConsoleError.conflict
            }
            await acknowledgeIncident(c.target)
            return .init(message: "Acknowledgement requested.")
        case "diagnostics":
            let report = RuruDiagnostics.buildReport(diagnosticSnapshot())
            return .init(
                message: "Report generated.", file: Data(report.utf8), name: "Ruru-diagnostics.txt")
        case "testAlert":
            await sendTestAlert()
            return .init(
                message: alertDeliveryError == nil
                    ? "Test sent." : "A destination failed. Check its settings.")
        case "monitorLink":
            return try changeMonitorLink(c)
        case "planWindow", "cancelWindow":
            guard configuration.monitorTargets.contains(where: { $0.id == c.target }),
                  c.revision == windowRevision(c.target, base: consoleRevision) else { throw ConsoleError.conflict }
            let previous = alertSnapshot.maintenance[c.target]
            if c.action == "cancelWindow" {
                guard previous != nil else { throw ConsoleError.conflict }
                try await setMonitorWindow(c.target, window: nil, expected: previous)
                return .init(message: "Maintenance cancelled.")
            }
            guard previous == nil, let minutes = Int(c["minutes"]), [15, 30, 60, 240, 1440, 10080].contains(minutes),
                  MonitorWindow.reasons.contains(c["reason"]) else { throw ConsoleError("Choose a valid duration and reason.") }
            var start = Date()
            if !c["start"].isEmpty {
                let format = DateFormatter()
                format.locale = Locale(identifier: "en_US_POSIX")
                format.timeZone = TimeZone(secondsFromGMT: 0)
                format.dateFormat = "yyyy-MM-dd'T'HH:mm"
                guard let date = format.date(from: c["start"]), format.string(from: date) == c["start"],
                      date > start, date <= start + 90 * 86400 else {
                    throw ConsoleError("Choose a future UTC time within 90 days or leave the start blank.")
                }
                start = date
            }
            let window = MonitorWindow(monitor: c.target, start: start, end: start + Double(minutes * 60), reason: c["reason"])
            try await setMonitorWindow(c.target, window: window, expected: nil)
            return .init(message: "Monitor maintenance saved.")
        case "alert":
            guard c.revision == String(alertSnapshot.revision),
                var item = alertSnapshot.rules.first(where: { $0.id.uuidString == c.target })
            else { throw ConsoleError.conflict }
            item.enabled = c["on"] == "on"
            item.notifyOnRecovery = c["recover"] == "on"
            guard c["repeat"].isEmpty || Int(c["repeat"]) != nil else { throw ConsoleError("Choose a reminder interval in seconds.") }
            item.repeatSeconds = Int(c["repeat"])
            if c.fields["escalate"] != nil {
                guard c["escalate"].isEmpty || Int(c["escalate"]) != nil else { throw ConsoleError("Choose an escalation delay in seconds.") }
                item.escalateSeconds = Int(c["escalate"])
            }
            if item.trigger == .protectionImpaired, c.fields["grace"] != nil {
                guard let seconds = Int(c["grace"]), seconds == 0 || Threshold.secondsRange.contains(seconds) else {
                    throw ConsoleError("Use zero or a delay of 5 to 86400 seconds.")
                }
                item.threshold = seconds == 0 ? .immediately : .after(seconds)
            }
            if c["quiet"] == "on" {
                guard let start = Self.minute(c["from"]), let end = Self.minute(c["to"]), start != end
                else {
                    throw ConsoleError("Choose a start and end time.")
                }
                item.quietHours = .init(startMinute: start, endMinute: end, allowCritical: true)
            } else {
                item.quietHours = nil
            }
            let destinations = Set(AlertDestination.allCases.filter { c[$0.rawValue] == "on" })
            if item.delivery.destinations.contains(.retiredNotify), destinations.isEmpty,
                c["defaults"] != "on"
            {
                throw ConsoleError(
                    "Select a new destination or confirm using the defaults for this retired delivery rule.")
            }
            item.delivery =
                destinations.isEmpty
                ? .followSettings : .init(useAllEnabled: false, destinations: destinations)
            _ = try await saveAlertRule(item)
            return .init()
        case "notifications", "discord", "ntfy", "clearDiscord", "clearNtfy", "pauseListener",
            "startListener",
            "listener",
            "inspect", "setupRoute", "resumeRoute", "pauseRoute", "startup", "loginItem", "completeSetup",
            "updates",
            "updateCheck",
            "backup", "snapshot", "restore", "validate", "legacy":
            guard c.revision == consoleRevision else { throw ConsoleError.conflict }
        case "monitor", "testMonitor", "pauseCheck", "check", "removeCheck", "heartbeat", "discover",
            "resolve",
            "addLocal", "sites", "devices", "addDevice", "replaceUniFi", "history":
            guard c.revision == consoleRevision else { throw ConsoleError.conflict }
            return try await executeMonitor(c)
        default: return try await executeService(c)
        }
        var settings = configuration
        switch c.action {
        case "notifications":
            settings.alerts.notifications = c["local"] == "on"
            settings.alerts.discord = c["discord"] == "on"
            settings.alerts.ntfy = c["ntfy"] == "on"
            try await saveConfiguration(settings)
            console.includeAlertLinks = c["links"] == "on"
        case "discord": try await setDiscordWebhook(c["token"])
        case "ntfy":
            guard let destination = RuruNtfy(topic: c["topic"], token: c["token"]) else {
                throw ConsoleError("Check the topic and access token.")
            }
            try await setNtfyDestination(destination)
        case "clearDiscord": try await removeDiscordWebhook()
        case "clearNtfy": try await setNtfyDestination(nil)
        case "pauseListener": await stop()
        case "startListener":
            await start()
            guard state == .running else {
                throw ConsoleError("Unable to start. Check storage, binding and host status.")
            }
        case "listener":
            guard let port = Int(c["port"]), port >= 1024, port != console.port,
                port != console.trial?.port
            else {
                throw ConsoleError("Choose an unused client port above 1023.")
            }
            settings.port = port
            settings.bindAddress = c["bind"]
            let restart = state == .running
            try await saveConfiguration(settings)
            if restart && state != .running {
                throw ConsoleError(
                    "Settings saved. Listener failed to restart. Review the port and binding.")
            }
        case "setupRoute":
            try await setupInternetAccess(hostname: c["host"], tokenDraft: c["token"])
        case "pauseRoute": try await pauseInternetAccess()
        case "resumeRoute": try await resumeInternetAccess()
        case "inspect":
            await inspectInternetAccess()
            return .init(
                message: internetError == nil
                    ? "Inspection finished. Review client status." : "Client route needs attention.")
        case "startup":
            settings.startAutomatically = c["auto"] == "on"
            try await saveConfiguration(settings)
        case "loginItem":
            await setLaunchAtLogin(c["value"] == "on")
            refreshLoginStatus()
            return .init(
                message: loginNeedsApproval
                    ? "macOS approval required." : launchAtLogin ? "Login enabled." : "Login disabled.")
        case "completeSetup":
            try await updateSetup {
                $0.completed = true
                $0.localOnly = settings.publicEndpoint.isEmpty
            }
        case "updates":
            guard let u = console.updater, u.isConfigured,
                let channel = AppUpdater.UpdateChannel(rawValue: c["channel"])
            else { throw ConsoleError() }
            u.apply(
                channel: channel, automaticChecks: c["checks"] == "on",
                automaticDownloads: c["downloads"] == "on")
        case "updateCheck":
            guard let u = console.updater, u.canCheckForUpdates else { throw ConsoleError() }
            u.checkForUpdates()
            return .init(message: "Check requested. Installation requires Sparkle approval on the Mac.")
        case "legacy": try await replaceLegacyStorage()
        case "snapshot":
            guard state == .running else { throw ConsoleError("Start the client listener first.") }
            await takeSnapshot()
            guard snapshotError == nil else { throw ConsoleError("Snapshot failed. Check disk space.") }
        case "backup", "validate", "restore":
            return try await consoleBackup(c)
        default: throw ConsoleError()
        }
        return .init(message: "Completed. Listener · " + statusText)
    }

    private func consoleBackup(_ c: ConsoleCommand) async throws -> ConsoleResult {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: folder) }
        let url = folder.appendingPathComponent("backup.json")
        if c.action == "backup" {
            guard configuration.monitorTargets.allSatisfy({ Self.portable($0) }) else {
                throw ConsoleError("Remove secret-bearing monitor URLs before browser export.")
            }
            try await exportBackup(to: url)
            let file = try Data(contentsOf: url)
            guard file.count < 8_000_000 else {
                throw ConsoleError("Use host export for backups over 8 MB.")
            }
            return .init(message: "Backup created.", file: file, name: "Ruru-backup.json")
        }
        guard let data = c.archive else { throw ConsoleError("Choose a backup.") }
        try data.write(to: url)
        let contents = try readBackup(at: url)
        if c.action == "validate" {
            return .init(
                message:
                    "Created \(contents.createdAt?.formatted() ?? "unknown") · \(contents.configuration?.services.count ?? 0) services · \(contents.configuration?.monitorTargets.count ?? 0) checks · \(contents.leases == nil ? "No leases":"Includes lease state"). Select this file again within five minutes to restore."
            )
        }
        let include = c["settings"] == "on"
        guard c["exclusive"] == "on", state == .stopped,
            contents.leases != nil || (include && contents.configuration != nil)
        else {
            throw ConsoleError("Pause the client listener first and select a compatible backup.")
        }
        if include, let imported = contents.configuration {
            guard imported.port == configuration.port, imported.bindAddress == configuration.bindAddress,
                imported.publicEndpoint.isEmpty || imported.publicEndpoint == configuration.publicEndpoint,
                imported.monitorTargets.allSatisfy({ target in
                    configuration.monitorTargets.contains(target) || Self.safeMonitor(target)
                })
            else {
                throw ConsoleError(
                    "Restore leases only. Network settings or local targets require host review.")
            }
        }
        try await restoreBackup(contents, includeSettings: include)
        return .init(
            message: "Restore complete. Review credentials before restarting. Lease quarantine applies.")
    }

    static func minute(_ text: String) -> Int? {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0...23).contains(h),
            (0...59).contains(m)
        else { return nil }
        return h * 60 + m
    }

    func notificationsPage() -> String {
        let rev = consoleRevision
        let prefs = configuration.alerts
        var channels = UI.form(
            "notifications", "Save destinations", "", rev,
            UI.check("macOS", "local", prefs.notifications)
                + UI.check("Discord", "discord", prefs.discord)
                + UI.check("ntfy", "ntfy", prefs.ntfy)
                + UI.check(
                    "Include the management address in Discord and ntfy alerts", "links",
                    console.includeAlertLinks))
        channels += UI.details(
            discordConfigured ? "Replace Discord webhook" : "Connect Discord",
            UI.form("discord", "Save webhook", "", rev, UI.field("Webhook", "token", type: "password"))
                + (discordConfigured
                    ? UI.form("clearDiscord", "Disconnect", "", rev, "", "Disconnect Discord?") : ""))
        channels += UI.details(
            ntfyConfigured ? "Replace ntfy destination" : "Connect ntfy",
            UI.form(
                "ntfy", "Save destination", "", rev,
                "<p>Use a private topic on ntfy.sh. For a self-hosted server use Settings on the Mac. Send a test after saving.</p>"
                    + UI.field("Topic", "topic", type: "password")
                    + UI.field("Access token (optional)", "token", type: "password"))
                + (ntfyConfigured
                    ? UI.form("clearNtfy", "Disconnect", "", rev, "", "Disconnect ntfy?") : ""))
        channels += UI.form("testAlert", "Send test alert")
        var alerts =
            "<p>Leave individual destinations unchecked to use your defaults. Critical alerts can bypass quiet hours.</p>"
        for item in alertSnapshot.rules {
            var fields = UI.check("Enabled", "on", item.enabled)
            if item.trigger == .protectionImpaired {
                fields += "<p>Stale standby reports already have a 60-second grace period. This adds a delay after a confirmed loss.</p>"
                fields += UI.field("Additional delay · seconds, 0 for immediate", "grace", String(item.threshold.value), type: "number")
            }
            if item.descriptor?.supportsRecovery == true {
                fields += UI.check("Notify on recovery", "recover", item.notifyOnRecovery)
                fields += UI.field("Reminder interval · 60–86400 seconds, blank for none", "repeat",
                                   item.repeatSeconds.map(String.init) ?? "", type: "number")
                fields += UI.field("Escalate once after · 60–86400 seconds, blank for none", "escalate",
                                   item.escalateSeconds.map(String.init) ?? "", type: "number")
                fields += "<small>Send one critical reminder to the same destinations if still open and unacknowledged. Quiet hours and any monitor notification mute still apply.</small>"
            }
            fields += UI.check("Quiet hours · Ruru Mac time", "quiet", item.quietHours != nil)
            let start = item.quietHours?.startMinute ?? 1320
            let end = item.quietHours?.endMinute ?? 420
            fields += UI.field(
                "From", "from", String(format: "%02d:%02d", start / 60, start % 60), type: "time")
            fields += UI.field("To", "to", String(format: "%02d:%02d", end / 60, end % 60), type: "time")
            if item.delivery.destinations.contains(.retiredNotify) {
                fields += UI.check(
                    "Replace retired destination with defaults if none selected", "defaults", false)
            }
            for d in AlertDestination.allCases {
                fields += UI.check(d.title, d.rawValue, item.delivery.destinations.contains(d))
            }
            alerts += UI.details(
                item.name + (item.enabled ? " · On" : " · Off"),
                UI.form("alert", "Save", item.id.uuidString, String(alertSnapshot.revision), fields))
        }
        return UI.panel("Destinations", channels) + UI.panel("When to notify me", alerts)
    }
}
