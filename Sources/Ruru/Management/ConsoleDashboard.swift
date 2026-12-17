import Foundation
import RuruAlerting
import WitnessKit

extension WitnessAppModel {
    /// Resolve only known references for display. Never persist request fields or
    /// copy destinations into management history. Deleted targets retain their reference.
    func auditRows(_ entries: [String]) -> [String] {
        var labels = [String: String]()
        for service in configuration.guardedServices {
            labels[ConsoleAudit.reference(service.id)] = service.name
        }
        for monitor in configuration.monitorTargets {
            labels[ConsoleAudit.reference(monitor.id)] = monitor.name
        }
        return entries.map { entry in
            guard let marker = entry.range(of: " · target ") else { return entry }
            let ref = String(entry[marker.upperBound...].prefix(8))
            guard let name = labels[ref] else { return entry }
            return entry.replacingOccurrences(of: " · target " + ref, with: " · " + name + " (" + ref + ")")
        }
    }

    func renderConsole(_ requested: String, _ id: String, _ user: ConsoleIdentity) -> String {
        UI.$permission.withValue(consolePermission) {
            consoleContent(requested, id, user)
        }
    }

    private func administrators(_ user: ConsoleIdentity) -> String {
        var content = UI.row("Owner", user.isOwner ? "You" : "Owner")
        for admin in user.people {
            var controls = "Admin"
            if user.isOwner {
                if admin.online > 0 {
                    controls += UI.form(
                        "adminEnd", "Sign out", admin.id, "", "", "Sign \(admin.name) out of all browsers?")
                }
                controls += UI.form(
                    "adminRemove", "Remove access", admin.id, "", "",
                    "Remove all passkeys and end every session for \(admin.name)?", css: "danger")
            }
            content += UI.row(admin.name, controls)
        }
        if user.isOwner {
            if let pending = user.pending {
                let status = pending.digits.map { "Compare " + $0 } ?? "Waiting for passkey"
                var controls = UI.form("adminCancel", "Cancel invitation", pending.id)
                if let digits = pending.digits {
                    controls += UI.form(
                        "adminApprove", "Approve", pending.id, digits, "",
                        "Does \(pending.name) see \(digits)? Approve only after comparing directly.")
                }
                content += UI.row(pending.name + " · " + status, controls)
            } else if console.scope == .full && user.people.count < 7 {
                content +=
                    "<p>Admins can change services, pair devices, manage alerts and restore backups. Only you manage people and the WebUI address.</p>"
                content += UI.form(
                    "adminInvite", "Invite Admin", "", "", UI.field("Administrator name", "name"),
                    "Invite a trusted administrator with full management access?")
            } else if console.scope != .full {
                content += "<p>Choose Full management on the Ruru Mac to invite someone.</p>"
            }
        } else {
            content += "<p>The owner manages invitations and the WebUI address.</p>"
        }
        return UI.panel("Administrators", content)
    }

    private func consoleContent(_ requested: String, _ id: String, _ user: ConsoleIdentity) -> String {
        let page =
            (UI.names + ["Audit Log", "More", "Manage", "Choose", "Notifications", "Passkeys", "Storage"])
                .contains(requested)
            ? requested : "Overview"
        let services = configuration.guardedServices
        let current = services.first(where: { $0.id == id }) ?? services.first
        let rev = consoleRevision
        let incidents = alertSnapshot.openIncidents
        var html = "<div class=title><h1>\(page.escaped)</h1></div>"
        switch page {
        case "Overview":
            var attention = ""
            if console.scope != .full {
                html +=
                    "<p>Browser controls · " + console.scope.title
                    + ". The Mac’s Remote Access settings control which actions are available.</p>"
            }
            if state != .running || isRecovering {
                attention += UI.row("Client listener · " + statusText, UI.link("Remote Access", "Review"))
            }
            if legacyStorageNeedsReplacement || snapshotError != nil {
                attention += UI.row("Storage needs attention", UI.link("Storage", "Review"))
            }
            if alertDeliveryError != nil || !alertSnapshot.deliveryProblems.isEmpty {
                attention += UI.row("Alert delivery failed", UI.link("Notifications", "Review"))
            }
            if !incidents.isEmpty {
                attention += UI.row("\(incidents.count) open incidents", UI.link("Incidents", "Review"))
            }
            if !pairingRequests.isEmpty {
                attention += UI.row("Pairing requests", UI.link("Choose", "Review"))
            }
            if !attention.isEmpty { html += UI.panel("Needs attention", attention) }
            var list = ""
            for s in services {
                let v = serviceScreen(s, summaryRevision: rev)
                list +=
                    UI.row(s.name, UI.link("Services", UI.observation(v.status), s.id))
                    + "<small>\(v.available && v.running ? "Active" : "Last grant") · \(v.owner?.name.escaped ?? "None")　 Standby · \(v.standby?.name.escaped ?? "None")</small>"
            }
            html += UI.panel("Services", list + UI.link("Choose", "Manage services"))
            let down = monitorStates.values.filter { $0.status == .down }.count
            html += UI.panel(
                "Monitors",
                UI.row(
                    "\(configuration.monitorTargets.count) checks · \(down) down",
                    UI.link("Monitors", "View all")))
            html += UI.panel(
                "Ruru Mac",
                UI.row("Authority · \(statusText)", UI.link("Settings", "Settings"))
                    + "<p>Client route · \(internetStatus.state.rawValue)　 Management · Connected</p>")
        case "Services", "Choose", "Manage":
            if let current, page == "Services" {
                let view = serviceScreen(current)
                return UI.shell(
                    page,
                    UI.service(view) + transferProgress(current, screen: view) + pairingPanel(current)
                        + pairingPanel(nil), title: current.name, user: user)
            }
            if let current, page == "Manage", current.id == id {
                html += manageService(current)
                break
            }
            var list = ""
            for s in services {
                list +=
                    UI.row(s.name, UI.link("Services", "View", s.id) + UI.link("Manage", "Manage", s.id))
                    + pairingPanel(s)
            }
            html = "<div class=title><h1>Services</h1></div>" + pairingPanel(nil)
            if !list.isEmpty { html += UI.panel("Guarded services", list) }
            html += UI.panel(
                "Add Service",
                UI.form("invite", "Invite SwiftBot", css: "primary")
                    + UI.details(
                        "Custom service",
                        UI.form(
                            "create", "Create", "", "\(rev)",
                            UI.field("Name", "name") + UI.field("Cluster identifier", "cluster")
                                + UI.field("Lease seconds", "seconds", "30", type: "number"))))
        case "Incidents":
            if incidents.isEmpty {
                html += UI.panel("No open incidents", "<p>Check Activity for past recoveries.</p>")
            }
            for item in incidents {
                let ack =
                    item.acknowledgedAt == nil
                    ? UI.form(
                        "ack", "Acknowledge", item.id, "", "",
                        "Stop reminders? The incident stays open until recovery."
                    ) : "Acknowledged"
                html += UI.panel(
                    item.ruleName,
                    "<p>\(item.subject.name.escaped) · \(item.verification.rawValue)</p>"
                        + "<p>Check the latest report, the device and its network. Acknowledge to stop reminders.</p>"
                        + ack)
            }
        case "Activity":
            html += UI.link("Audit Log", "View Audit Log →")
            html += UI.field("Search recent activity", "query").replacingOccurrences(
                of: "<input", with: "<input id=filter")
            let ownershipEvents =
                current.flatMap { $0.id == id ? self.events(for: $0.clusterID) : nil } ?? snapshot?.events ?? []
            html += UI.panel("Ownership", ownershipEvents.prefix(80).map(consoleEvent).joined())
            html += UI.panel(
                "Monitoring & notifications",
                alertSnapshot.history.prefix(60).map {
                    UI.event(
                        $0.subjectName, $0.ruleName + " · " + $0.kind.title,
                        UI.age(-$0.time.timeIntervalSinceNow), 5)
                }.joined())
        case "Audit Log":
            html += UI.link("Activity", "← Activity")
            html += UI.field("Search audit log", "query").replacingOccurrences(
                of: "<input", with: "<input id=filter")
            html += UI.panel(
                "Recent changes",
                "<p>Last 500 entries on this Mac. Accepted requests may still need confirmation in Services.</p>"
                    + auditRows(user.audit).map { row in
                        let parts = row.components(separatedBy: "  ")
                        return UI.event(parts.dropFirst().joined(separator: "  "), parts.first ?? "", "", 19)
                    }.joined())
        case "Monitors", "Internet", "Locations": html += monitorPage(page)
        case "Remote Access":
            html += UI.panel(
                "Management",
                "<p>\(user.origin.escaped) · Passkeys only</p><p>Dedicated loopback port \(console.port) · \(console.scope.title). Use the Mac or an existing SSH session to repair this route.</p>"
                    + UI.link("Passkeys", UI.passkeyIcon + "Manage passkeys"))
            html += administrators(user)
            if user.isOwner {
                if let trial = console.trial {
                    var details =
                        "<p>Forward https://\(trial.name.escaped) to 127.0.0.1:\(trial.port) and sign in there before the ten-minute trial expires. The current address stays active until confirmed.</p>"
                    if let digits = trial.digits {
                        details += UI.form(
                            "approveRoute", "Approve \(digits)", trial.id.uuidString, digits, "",
                            "Confirm matching digits on \(trial.name)?")
                    }
                    details += UI.form("cancelRoute", "Cancel trial", trial.id.uuidString)
                    html += UI.panel("Address trial", details)
                } else {
                    let setup =
                        UI.field("New HTTPS hostname", "host")
                        + UI.field("New loopback port", "port", "38992", type: "number")
                    html += UI.details(
                        "Move management to a new address",
                        UI.form(
                            "trialRoute", "Stage address", "", rev, setup,
                            "Open an isolated trial listener for ten minutes? Configure its separate HTTPS proxy before testing."
                        ))
                }
            }
            let running = state == .running
            let affected = services.map(\.name).joined(separator: ", ")
            let impact =
                "Interrupt renewals and the client route for \(affected.isEmpty ? "all clients" : affected)? Management stays available."
            var client = UI.form(
                running ? "pauseListener" : "startListener",
                running ? "Pause client listener" : "Start client listener", "", rev, "",
                running ? impact : "Start serving clients?", css: running ? "danger" : "primary")
            client += UI.form(
                "listener", "Apply listener settings", "", rev,
                UI.select(
                    "Binding", "bind", ["127.0.0.1", "::1", "0.0.0.0"].map { ($0, $0) },
                    configuration.bindAddress)
                    + UI.field("Port", "port", String(configuration.port), type: "number"), impact)
            html += UI.panel("Client listener · " + statusText, client)
            var route =
                "<p>\(configuration.publicEndpoint.escaped) · \(internetStatus.state.rawValue)</p>"
            if let checks = transportDiagnostics {
                route += UI.row("Local listener", checks.localListener.health.rawValue)
                route += UI.row("Public health", checks.publicHealth.health.rawValue)
                route += UI.row("Connector retries", String(checks.connector.retryAttempts))
            }
            route += UI.form("inspect", "Test route", "", rev)
            if configuration.tunnel.isConfigured {
                let paused = !configuration.tunnel.enabled
                route += UI.form(
                    paused ? "resumeRoute" : "pauseRoute", paused ? "Resume" : "Pause", "", rev, "",
                    paused ? "Resume client access?" : impact)
            }
            route += UI.details(
                "Set up or replace client route",
                UI.form(
                    "setupRoute", "Apply client route", "", rev,
                    UI.field("Client hostname", "host", configuration.tunnel.hostname)
                        + UI.field("Cloudflare API token", "token", type: "password"), impact))
            html += UI.panel("Client Internet Access", route)
        case "Settings":
            let links = ["Passkeys", "Notifications", "Remote Access", "Storage"].map {
                UI.row($0, UI.link($0, ($0 == "Passkeys" ? UI.passkeyIcon : "") + "Manage"))
            }.joined()
            html += UI.panel(
                user.name + (user.isOwner ? " · Owner" : " · Admin"), links + UI.form("logout", "Sign out"))
            var startup = UI.form(
                "startup", "Save startup settings", "", rev,
                UI.check(
                    "Start the client listener automatically", "auto", configuration.startAutomatically)
                    + UI.check("Show Ruru in the Dock", "dock", configuration.showInDock))
            startup += UI.form(
                "loginItem", launchAtLogin ? "Disable launch at login" : "Request launch at login", "", rev,
                UI.hidden("value", launchAtLogin ? "off" : "on"),
                "Change login registration on the Ruru Mac?")
            if loginNeedsApproval { startup += "<p>Waiting for macOS approval in Login Items.</p>" }
            if !configuration.setup.completed {
                startup += UI.form(
                    "completeSetup", "Finish local setup", "", rev, "",
                    "Complete setup with the current settings?")
            }
            html += UI.panel("Startup", startup)
            let version =
                Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            var update = "<p>macOS \(ProcessInfo.processInfo.operatingSystemVersionString.escaped)</p>"
            if let u = console.updater, u.isConfigured {
                update += UI.form(
                    "updates", "Save update preferences", "", rev,
                    UI.select(
                        "Channel", "channel", AppUpdater.UpdateChannel.allCases.map { ($0.rawValue, $0.label) },
                        u.selectedChannel.rawValue)
                        + UI.check("Automatic checks", "checks", u.automaticallyChecksForUpdates)
                        + UI.check("Automatic downloads", "downloads", u.automaticallyDownloadsUpdates))
                if u.canCheckForUpdates {
                    update += UI.form(
                        "updateCheck", "Check for updates on Mac", "", rev, "",
                        "Sparkle may require approval on the Mac.")
                }
            } else {
                update += "<p>Signed updates unavailable on this build.</p>"
            }
            html += UI.panel("Ruru \(version)", update)
        case "Passkeys":
            var keys =
                "<p>Test a backup passkey from a separate device or provider before removing a key.</p>"
            for key in user.keys {
                keys += UI.details(
                    key.name + (key.current ? " · This login" : ""),
                    "<p>Last used · \(key.last?.formatted() ?? "Untested")</p>"
                        + UI.form("keyRename", "Rename", key.ref, "", UI.field("Label", "name", key.name))
                        + UI.form(
                            "keyRemove", "Remove passkey", key.ref, "", "",
                            "Revoke this passkey on every synced device and end its sessions?", css: "danger"))
            }
            keys += UI.form(
                "keyAdd", UI.passkeyIcon + "Add passkey", "", "", UI.field("New passkey label", "name"),
                css: "primary")
            html += UI.panel("Passkeys", keys)
            html += UI.panel(
                "Signed-in browsers",
                user.sessions.map { item in
                    UI.row(
                        item.name + " · " + item.since.formatted(),
                        item.current ? "This browser" : UI.form("sessionEnd", "End session", item.ref))
                }.joined()
                    + UI.form(
                        "logoutAll", "Sign out everywhere", "", "", "", "End every session including this one?")
            )
        case "Storage":
            var backup = "<p>Last snapshot · \(lastSnapshotDate?.formatted() ?? "None")</p>"
            backup +=
                UI.form("snapshot", "Snapshot now", "", rev) + UI.form("backup", "Download backup", "", rev)
            backup += UI.form(
                "validate", "Validate backup", "", rev, UI.field("Backup JSON", "file", type: "file"))
            backup += UI.form(
                "restore", "Restore backup", "", rev,
                UI.field("Validated backup JSON", "file", type: "file")
                    + UI.check("Restore compatible settings", "settings", false)
                    + UI.check("All other authorities and writers are stopped", "exclusive", false),
                "Archive current storage and restore this backup? Restart quarantine applies.",
                css: "danger")
            if legacyStorageNeedsReplacement {
                backup += UI.form(
                    "legacy", "Archive legacy storage", "", rev, "",
                    "Archive legacy storage and create a new database?", css: "danger")
            }
            html +=
                UI.panel("Backups", backup)
                + UI.panel("Support", UI.form("diagnostics", "Download redacted report"))
        case "Notifications": html += notificationsPage()
        default:
            html += UI.panel(
                "Ruru", UI.names.map { UI.link($0, $0) }.joined() + UI.form("logout", "Sign out"))
        }
        return UI.shell(page, html, user: user)
    }
}
