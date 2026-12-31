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

    private func usersPage(_ user: ConsoleIdentity) -> String {
        var content = ""
        if user.isOwner {
            if let pending = user.pending {
                let status = pending.registering ? "Creating passkey" : "Waiting for recipient"
                let remaining = String(format: "%d:%02d", pending.secondsLeft / 60, pending.secondsLeft % 60)
                content += UI.panel(
                    "Pending invitation",
                    UI.row(pending.name, "\(status) · \(remaining) left")
                        + UI.form("adminCancel", "Revoke invitation", pending.id, "", "",
                                  "Cancel this invitation and any registration in progress?", css: "danger"))
            } else if user.people.count >= 7 {
                content += UI.panel("Invitations", "<p>All seven admin places are in use.</p>")
            } else if console.scope == .full {
                let guidance = "<p>Admins can change services, pair devices, manage alerts and restore backups.</p>"
                    + "<p>Share the single-use code privately. Whoever uses it first can register within 10 minutes.</p>"
                content += UI.panel(
                    "Invite an administrator", guidance + UI.form(
                        "adminInvite", "Invite User", "", "", "",
                        "Create a single-use invitation for a trusted administrator?", css: "primary"))
            } else {
                content += UI.panel("Invitations", "<p>To invite someone, choose Full management in Settings → WebUI on the Ruru Mac. This applies to everyone.</p>")
            }
        }
        let canRename = user.isOwner && console.scope == .full
        func person(_ id: String, _ name: String, _ role: String, actions: String = "") -> String {
            let current = user.isOwner ? id == "owner" : id != "owner" && id == user.memberID
            let label = role + (current ? " · You" : "")
            let rename = canRename ? """
                <details class=rename data-record='rename-\(id.escaped)'>
                <summary>Rename<span class=sr> \(name.escaped)</span></summary>
                \(UI.form("adminRename", "Save name", id, name,
                    "<label>Display name<input name=name required autocomplete=off value='\(name.escaped)'></label>",
                    css: "primary"))
                <button type=button class=link data-cancel-rename>Cancel</button></details>
                """ : ""
            return """
                <div class='person line'><div class=row><span><b>\(name.escaped)</b><small>\(label.escaped)</small></span>
                <div class=actions>\(actions)</div></div>\(rename)</div>
                """
        }
        var people = person("owner", user.ownerName, "Owner")
        for admin in user.people {
            var actions = ""
            var role = "Admin"
            if user.isOwner {
                if admin.online > 0 {
                    role += " · \(admin.online) active " + (admin.online == 1 ? "session" : "sessions")
                    actions += UI.form(
                        "adminEnd", "Sign out", admin.id, "", "", "Sign \(admin.name) out of all browsers?")
                }
                actions += UI.form(
                    "adminRemove", "Remove access", admin.id, "", "",
                    "Remove all passkeys and end every session for \(admin.name)?", css: "danger")
            }
            people += person(admin.id, admin.name, role, actions: actions)
        }
        if canRename {
            people += "<small>Use a unique name of up to 40 characters. Owner is reserved. Changing the name keeps the same role and passkeys.</small>"
        } else if user.isOwner {
            people += "<p>Rename users in Settings → WebUI → Administrators on the Ruru Mac, or enable Full management there.</p>"
        } else {
            people += "<p>Only the owner can invite, rename or remove users in this console.</p>"
        }
        return UI.panel("People with access", people) + content
    }

    private func consoleContent(_ requested: String, _ selection: String, _ user: ConsoleIdentity) -> String {
        let page =
            (UI.names + ["Audit Log", "More", "Manage", "Choose", "Notifications", "Passkeys", "Storage"])
                .contains(requested)
            ? requested : "Overview"
        let services = configuration.guardedServices
        let id = selection.hasPrefix("@")
            ? services.first(where: { "@" + UI.routeID("Services", $0.id) == selection })?.id ?? selection : selection
        let current = id.isEmpty ? services.first : services.first(where: { $0.id == id })
        let rev = consoleRevision
        var html = "<div class=title><h1>\(page.escaped)</h1></div>"
        switch page {
        case "Overview": html = overviewPage()
        case "Services", "Choose", "Manage":
            if let current, page == "Services", services.count == 1 || current.id == id {
                var view = serviceScreen(current)
                let history = recoveryHistory(current)
                view.recoveryRows = history.isEmpty ? "<p>No recent recovery or ownership records.</p>" : history.map {
                    UI.event($0.title, $0.detail, $0.time.formatted(date: .abbreviated, time: .standard), 6)
                }.joined()
                let entries = operationalEvents(current, includeAlerts: true)
                view.activity = UI.eventFeed(entries, service: current.id)
                let incidents = alertSnapshot.openIncidents.filter { $0.relatedService == current.id }
                    .sorted { $0.attentionOrder < $1.attentionOrder }
                func activity(_ id: String) -> String {
                    entries.lazy.filter { $0.node == id }.prefix(6).map { $0.html(compact: false) }.joined()
                }
                if let owner = view.owner { view.owner?.activity = activity(owner.id) }
                for i in view.nodes.indices { view.nodes[i].activity = activity(view.nodes[i].id) }
                return UI.shell(
                    page,
                    UI.service(view, transfer: transferProgress(current, screen: view),
                               switching: pendingHandover(current, screen: view), incidents: incidents,
                               monitors: monitorOverview(associatedMonitors(current), linked: true),
                               links: monitorLinkEditor(current), shared: possibleSharedIssues(service: current), choices: services) + pairingPanel(current)
                        + pairingPanel(nil), title: current.name, user: user, incidents: alertSnapshot.openIncidents.count)
            }
            if let current, page == "Manage", current.id == id {
                html = "<div class=title><h1>Manage \(current.name.escaped)</h1></div>" + manageService(current)
                break
            }
            var list = ""
            for s in services {
                list += UI.serviceCard(serviceScreen(s, summaryRevision: rev)) + pairingPanel(s)
            }
            html = "<div class=title><h1>Services</h1></div>" + pairingPanel(nil)
            if !id.isEmpty && current == nil { html += "<p>This service is no longer listed. Choose a current service.</p>" }
            if !list.isEmpty { html += UI.panel("Guarded services", UI.filters("Search services", ["Running", "Protected", "Unprotected", "Unverified"]) + list) }
            else { html += UI.empty("No services configured", "Invite an installation or create a custom service below.", 1) }
            html += UI.panel(
                "Add Service",
                UI.form("invite", "Invite SwiftBot", css: "primary")
                    + UI.details(
                        "Custom service",
                        UI.form(
                            "create", "Create", "", "\(rev)",
                            UI.field("Name", "name") + UI.field("Cluster identifier", "cluster")
                                + UI.field("Lease seconds", "seconds", "30", type: "number"))))
        case "Incidents": html += incidentsPage()
        case "Activity": html += activityPage(id)
        case "Audit Log":
            html += UI.link("Activity", UI.icon(22) + "Back to Activity")
            html += UI.filters("Search audit log", [])
            html += UI.panel(
                "Recent changes",
                "<p>Last 500 entries on this Mac. Accepted requests may still need confirmation in Services.</p>"
                    + (user.audit.isEmpty ? "<p>No audit entries yet.</p>" : "")
                    + auditRows(user.audit).map { row in
                        let parts = row.components(separatedBy: "  ")
                        return UI.event(parts.dropFirst().joined(separator: "  "), parts.first ?? "", "", 19)
                    }.joined())
        case "Monitors", "Internet", "Locations": html += monitorPage(page)
        case "Users":
            html += usersPage(user)
        case "Remote Access":
            let selected = services.first { $0.id == console.serviceID }
            let scope = console.scope == .service ? selected.map { "Only " + $0.name } ?? "No selected service" : console.scope.title
            html += UI.panel("Browser permissions",
                UI.row("Mac policy", UI.badge(scope, .accent))
                + "<p>Only the Ruru Mac can change this limit. It applies to every browser. Only the owner can manage membership and address trials.</p>"
                + "<p>Service controls and host maintenance depend on this policy. Your own passkeys and sessions remain available.</p>")
            html += UI.panel(
                "Management",
                "<p>\(user.origin.escaped) · Passkeys only</p><p>Dedicated loopback port \(console.port) · \(console.scope.title). Use the Mac or an existing SSH session to repair this route.</p>"
                    + UI.link("Passkeys", UI.passkeyIcon + "Manage passkeys"))
            html += UI.link("Users", UI.icon(20) + "Users and invitations")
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
                func probe(_ hop: WitnessTransportDiagnostics.Hop) -> String {
                    guard let date = hop.checkedAt else { return "Not checked" }
                    return hop.detail.escaped + " · " + date.formatted().escaped
                }
                if let authority = checks.authority { route += UI.row("Local authority", probe(authority)) }
                route += UI.row("Operational nodes tracked", operationalDetectorSummary.escaped)
                route += UI.row("Activity writes failed this run", String(operationalHistoryWriteFailures))
                route += UI.row("Last local test", probe(checks.localListener))
                route += UI.row("Last public test", probe(checks.publicHealth))
                route += UI.row("Connector retries", String(checks.connector.retryAttempts)
                    + (checks.connector.retryExhausted ? " · exhausted" : ""))
                if !checks.connector.transitions.isEmpty {
                    let activity = checks.connector.transitions.reversed().map {
                        UI.row($0.date.formatted() + " · #" + String($0.child), $0.detail.escaped)
                    }.joined()
                    route += UI.details("Recent connector activity", activity)
                }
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
            html += UI.panel("Display", UI.appearance)
            let links = ["Passkeys", "Users", "Notifications", "Remote Access", "Storage"].map {
                UI.row($0, UI.link($0, ($0 == "Passkeys" ? UI.passkeyIcon : "") + "Manage"))
            }.joined()
            html += UI.panel(
                user.name == "Owner" ? "Owner" : user.name + (user.isOwner ? " · Owner" : " · Admin"), links + UI.form("logout", "Sign out"))
            var startup = UI.form(
                "startup", "Save startup settings", "", rev,
                UI.check(
                    "Start the client listener automatically", "auto", configuration.startAutomatically))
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
                        item.current ? "This browser" : UI.form("sessionEnd", "End session", item.ref, "", "", "Sign out this browser session?"))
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
            html += "<nav class=more aria-label=More>\(UI.nav(page,more:true))</nav>" + UI.form("logout", "Sign out")
        }
        return UI.shell(page, html, user: user, incidents: alertSnapshot.openIncidents.count)
    }
}
