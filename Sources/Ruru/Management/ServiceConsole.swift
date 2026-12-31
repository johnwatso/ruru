import AppKit
import CryptoKit
import WitnessKit

typealias UI = ConsolePage

extension ServiceControl {
    /// Preview only. Never alter live policy when credentials are revoked.
    func reconciled(with paired: [String]) -> Self {
        let roster = Set(paired)
        var draft = self
        draft.priority = priority.filter(roster.contains) + paired.filter { !priority.contains($0) }
        draft.maintenance.formIntersection(roster)
        return draft
    }

    func reconciliationNotice(paired: [String]) -> String? {
        let removed = priority.filter { !paired.contains($0) }
        guard !removed.isEmpty else { return nil }
        if paired.isEmpty { return "No paired installations remain. Pair a Mac before replacing the saved priority." }
        return "Saving priority will remove revoked installations and their exclusions · " + removed.joined(separator: ", ")
    }
}

extension WitnessAppModel {
    var consoleRevision: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(configuration)) ?? Data()
        return Data(SHA256.hash(data: data + Data(state.rawValue.utf8))).web64
    }

    func consoleNode(_ id: String, _ s: GuardedService, diagnosticsElapsed: Double? = nil) -> ConsoleService.Node {
        let cluster = s.clusterID
        let control = serviceControls[cluster]
        let status = candidateStatus[cluster]?[id]
        let paired = pairedNodes[cluster]?.first { $0.nodeID == id }
        let info = participant(for: id, clusterID: cluster)
        let report = operationalStatus(for: id, clusterID: cluster)
        let name = nodeDisplayName(
            for: id, reportedName: reportedName(for: id, clusterID: cluster) ?? paired?.name, clusterID: cluster)
        let candidate = candidateObservations[cluster]?[id]
        let checkpointAge = checkpointAges[cluster]?[id]
        let ageLimit = s.maximumCheckpointAgeSeconds
        let checkpointWindow = ageLimit > 0 ? Double(ageLimit) - (checkpointAge ?? .infinity) : .infinity
        let reason: String
        var ready = false
        if paired == nil {
            reason = "Not paired"
        } else if control?.maintenance.contains(id) == true {
            reason = "Excluded by failover policy"
        } else if control?.priority.contains(id) != true {
            reason = "Outside priority list"
        } else if status == nil {
            reason = "Waiting for a fresh report"
        } else if status != true {
            reason = "Not ready to take over"
        } else if info?.fresh != true || info?.role != .standby || info?.sessionEnding == true {
            reason = "Standby role unconfirmed"
        } else if report?.fresh != true {
            reason = "Application readiness unconfirmed"
        } else if checkpointWindow <= 0 {
            reason = checkpointAge.map { "Checkpoint \(UI.age($0)) old · limit \(ageLimit)s" } ?? "No confirmed checkpoint this term"
        } else if report?.state != .ready {
            reason = "Standby application \(report?.state.rawValue ?? "unknown")"
        } else {
            ready = true
            reason = info.map { "Last contact " + UI.age($0.ageSeconds) + " ago" } ?? "Readiness confirmed"
        }
        let contact = info.map {
            ($0.fresh ? "Heartbeat " : "Stale heartbeat ") + UI.age($0.ageSeconds) + " ago"
        } ?? "Presence unknown"
        let reported = report.map { ($0.fresh ? "" : "Stale · ") + $0.state.rawValue.capitalized }
        let presenceWindow = info.flatMap { $0.fresh ? ParticipantPresence.freshSeconds - $0.ageSeconds : nil }
        let reportWindow = report.flatMap { $0.fresh ? OperationalStatusRegistry.freshSeconds - $0.ageSeconds : nil }
        var node = ConsoleService.Node(id: id, name: name, ready: ready, reason: reason, contact: contact,
                     active: info?.fresh == true && info?.role == .active, report: reported,
                     reportIssue: report.map { !$0.fresh || $0.state != .ready } ?? false,
                     freshFor: min(presenceWindow ?? .infinity, reportWindow ?? .infinity, ready ? min(checkpointWindow, candidate?.validForSeconds ?? .infinity) : .infinity),
                     priority: control?.priority.firstIndex(of: id).map { $0 + 1 }, paired: paired != nil)
        node.role = info.map { $0.fresh ? $0.role.rawValue.capitalized : "Unverified" } ?? "Unknown"
        node.contactFresh = info?.fresh == true
        node.standbyRole = info?.role == .standby
        node.heartbeatSeen = info != nil
        node.reportFresh = report?.fresh
        node.reportUnknown = report?.fresh == true && report?.state == .unknown
        node.candidate = status
        if let candidate { node.candidateContact = "Last candidate report \(UI.age(candidate.age)) ago. " }
        node.excluded = control?.maintenance.contains(id) == true
        node.reportAge = report.map { " · " + UI.age($0.ageSeconds) + " ago" } ?? ""
        if let checkpointAge { node.reportAge += " · Confirmed upload \(UI.age(checkpointAge)) ago" }
        if let info, info.fresh, let power = info.powerSource, power != .unknown {
            node.power = power.rawValue.uppercased() + (info.batteryPercent.map { " · \($0)%" } ?? "")
        }
        if let diagnosticsElapsed, let report {
            let evidence = ApplicationEvidence(report: report, elapsed: diagnosticsElapsed)
            if evidence.retained { node.diagnostics = evidence }
        }
        return node
    }

    func serviceScreen(_ s: GuardedService, summaryRevision: String? = nil) -> ConsoleService {
        let cluster = s.clusterID
        let control = serviceControls[cluster]
        let lease = lease(for: cluster)
        let elapsed = consoleSample?.duration(to: .now) ?? .seconds(3600)
        let age = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        // Only a selected service needs the richer application detail. Overview
        // and the alert detector consume the same ordinary readiness snapshot.
        func selectedNode(_ id: String) -> ConsoleService.Node {
            consoleNode(id, s, diagnosticsElapsed: summaryRevision == nil ? age : nil)
        }
        let currentGrant = lease.map { $0.remainingSeconds <= 0 || $0.remainingSeconds > age } ?? true
        let active = state == .running && snapshot != nil && elapsed < .seconds(8) && !recovering(cluster) && currentGrant
        let remaining = max(0, Int(ceil((lease?.remainingSeconds ?? 0) - Double(elapsed.components.seconds))))
        let owner = lease.flatMap { remaining > 0 && !$0.ownerNodeID.isEmpty ? selectedNode($0.ownerNodeID) : nil }
        let paired = pairedNodes[cluster] ?? []
        let pairedIDs = paired.map(\.nodeID)
        let priority = control?.priority ?? pairedIDs
        let others = priority.filter { $0 != owner?.id }.map(selectedNode)
        var visible = pairedIDs
        for participant in participantObservations where participant.clusterID == cluster && participant.fresh {
            if !visible.contains(participant.nodeID) { visible.append(participant.nodeID) }
        }
        let additional = visible.filter { !priority.contains($0) && $0 != owner?.id }
        let policyRevision = String(control?.revision ?? -1)
        let leaseTerm = String(lease?.term ?? 0)
        let roster = pairedIDs.sorted().joined(separator: "|")
        let revisionParts: [String] = [
            summaryRevision ?? consoleRevision, policyRevision, leaseTerm, owner?.id ?? "", roster,
        ]
        let revision = revisionParts.joined(separator: ".")
        var icon = s.kind == .swiftBot ? "/bot.png" : ""
        if summaryRevision == nil, let image = serviceIcons[s.id],
            let data = try? RuruServiceIcons.normalizedPNG(from: image)
        {
            icon = "data:image/png;base64," + data.base64EncodedString()
        }
        var view = ConsoleService(
            id: s.id, name: s.name, rev: revision, icon: icon, running: control?.running ?? true,
            managed: control != nil, available: active, owner: owner,
            standby: others.first(where: \.ready) ?? others.first,
            preferred: priority.first.map { consoleNode($0, s).name } ?? "None", remaining: remaining,
            auto: control?.automaticFailover ?? false, failback: control?.automaticFailback ?? false,
            activity: "",
            nodes: others + additional.map(selectedNode),
            term: lease.map { String($0.term) } ?? "", duration: s.leaseSeconds)
        view.minimumReadyStandbys = s.minimumReadyStandbys
        if view.granted, let lease {
            view.applicationConfirmation = participantActivity.first {
                $0.clusterID == cluster && $0.nodeID == lease.ownerNodeID && $0.confirmedTerm == lease.term
            }?.time
        }
        // Bound display freshness using the original sample, without changing command eligibility or revision.
        let grant = owner == nil ? Double.infinity : lease?.remainingSeconds ?? 0
        let standbyFreshness = view.eligible.map { $0.freshFor }.min() ?? Double.infinity
        let evidence = min(8.0, grant, owner?.freshFor ?? Double.infinity, standbyFreshness)
        view.evidenceSeconds = max(0, floor((evidence - age) * 10) / 10)
        view.authority = active ? "Listener running" : state == .running ? "Evidence unavailable" : statusText
        return view
    }

    func pendingHandover(_ service: GuardedService, screen: ConsoleService) -> Bool {
        guard let move = console.moves[service.clusterID] else { return false }
        return screen.running && screen.owner?.id != move.node && move.start.duration(to: .now) < .seconds(60)
    }

    func transferProgress(_ service: GuardedService, screen: ConsoleService) -> String {
        guard let move = console.moves[service.clusterID], move.start.duration(to: .now) < .seconds(180) else {
            return ""
        }
        let target = consoleNode(move.node, service)
        let title: String
        let detail: String
        if !screen.available {
            title = "Handover unconfirmed"
            detail = "Waiting for fresh authority evidence."
        } else if screen.owner?.id == target.id {
            title = "Target grant observed"
            detail = "Role · \(target.role). Application · \(target.report ?? "unverified"). Verify service availability independently."
        } else if move.start.duration(to: .now) >= .seconds(60) || !screen.running {
            title = "Handover not confirmed"
            detail = "Review the current owner and the destination’s readiness before trying again."
        } else {
            title = screen.owner == nil ? "Waiting for a new grant" : "Waiting for the prior grant to end"
            detail =
                "Drain, final sync and receipt are not reported separately. The authority will wait for release or expiry."
        }
        return UI.panel("Switch to " + target.name, UI.row(title, "") + "<p>\(detail.escaped)</p>")
    }

    func pairingPanel(_ service: GuardedService?) -> String {
        let cluster = service?.clusterID
        var html = ""
        for request in pairingRequests
        where request.proposedService != nil ? cluster == nil : request.clusterID == cluster {
            let info = "Compare \(request.verification) with \(request.nodeName ?? request.nodeID)."
            let replacing = pairedNode(replacedBy: request) != nil
            let impact =
                request.transferKey == nil
                ? "Grant this installation service access."
                : "Allow encrypted sync of service settings and approved bot credentials."
            html += "<p>\(info.escaped) \(impact)</p><div class=actions>"
            html += UI.form(
                replacing ? "replace" : "approve",
                replacing ? "Replace installation" : "Approve " + (request.proposedService ?? "Mac").escaped,
                request.id, request.verification, "",
                info + " " + impact + (replacing ? " Revoke the existing installation?" : ""), css: "primary")
            html += UI.form("reject", "Reject", request.id, request.verification) + "</div>"
        }
        for code in pairingCodes where code.createsService ? cluster == nil : code.clusterID == cluster {
            let ref = Data(SHA256.hash(data: Data(code.code.utf8))).web64
            html += UI.row("Invitation · \(UI.age(code.expiresIn)) left", UI.form("cancelPair", "Cancel", ref))
        }
        return html.isEmpty ? "" : UI.panel("Pairing", html)
    }

    func manageService(_ s: GuardedService) -> String {
        let screen = serviceScreen(s)
        let rev = screen.rev
        let id = s.id
        let cluster = s.clusterID
        let paired = pairedNodes[cluster] ?? []
        let control = serviceControls[cluster]
        let roster = paired.map(\.nodeID)
        let order = control?.reconciled(with: roster).priority ?? roster
        var nodes = ""
        var ranks = ""
        for (index, node) in order.enumerated() {
            let n = consoleNode(node, s)
            let h = UI.hidden("node", node)
            let maintenance = control?.maintenance.contains(node) == true
            ranks += UI.select("Priority \(index+1)", "rank\(index)", order.map { ($0, consoleNode($0, s).name) }, node)
            var fields = UI.form("rename", "Rename", id, rev, h + UI.field("Display name", "name", n.name))
            if control != nil && screen.available {
                fields += UI.form(
                    "maintenance", maintenance ? "Restore eligibility" : "Exclude from failover", id, rev, h,
                    "Change eligibility for \(n.name)? A running owner may have to release its grant.")
                if screen.granted && n.ready && node != screen.owner?.id && !pendingHandover(s, screen: screen) {
                    fields += "<div data-window='\(screen.displayWindow)'>" + UI.switchForm(screen, n) + "</div>"
                }
            }
            fields += UI.form(
                "rotateNode", "Replace installation key", id, rev, h,
                "Replace the key for \(n.name)? The prior key works for 15 minutes.")
            fields += UI.form(
                "revoke", "Revoke", id, rev, h, "Remove \(n.name)’s access? An existing grant may still be valid.",
                css: "danger")
            let role = node == screen.owner?.id ? (screen.granted ? "Lease holder" : "Prior grant") : n.reason
            nodes += UI.details("\(n.name) · \(role)", "<small>\(node.escaped)</small>" + fields)
        }
        if !order.isEmpty && screen.available {
            nodes =
                UI.form(
                    "priority", control == nil ? "Enable managed selection" : "Save priority", id, rev, ranks,
                    "Use this order for eligible installations? Managed selection requires individual pairing and lease sessions."
                ) + nodes
        }
        if let notice = control?.reconciliationNotice(paired: roster) {
            nodes = "<p class=warningText>" + notice.escaped + "</p>" + nodes
        }
        if !screen.available { nodes += "<p>Priority and failover exclusions require fresh authority data.</p>" }
        nodes += UI.form("pair", "Pair a Mac", id, rev, css: "primary")
        let earlier = groupedKnownNodes(for: cluster).earlier
        if !earlier.isEmpty {
            nodes += UI.details(
                "Earlier identities",
                earlier.map { $0.escaped }.joined(separator: ", ")
                    + UI.form("forget", "Hide earlier identities", id, rev, "", "Reporting devices can appear again."))
        }
        if control == nil {
            let preferred = configuration.primaryPreference(for: id).preferredPrimaryNodeID ?? ""
            let known = Set(knownNodes(for: cluster) + paired.map(\.nodeID)).sorted()
            let options = [("", "No preference")] + known.map { ($0, consoleNode($0, s).name) }
            nodes += UI.details(
                "Legacy preference",
                "<p>Advisory only. Legacy clients decide how to use this preference.</p>"
                    + UI.form(
                        "advisory", "Save preference", id, rev,
                        UI.select("Preferred installation", "node", options, preferred)))
        }
        var settings =
            UI.field("Service name", "name", s.name)
            + UI.field("Lease seconds · 10–300", "seconds", String(s.leaseSeconds), type: "number")
        if control != nil {
            settings += UI.field("Minimum ready standbys · warn after 105s · 0 disables target", "standbys",
                                 String(s.minimumReadyStandbys), type: "number")
            settings += UI.field("Maximum confirmed checkpoint age · seconds from upload · 0 disables age check",
                                 "checkpointAge", String(s.maximumCheckpointAgeSeconds), type: "number")
        }
        settings += UI.check("Require lease sessions", "sessions", s.requireLeaseSessions)
        settings += UI.check("Allow a shared service key", "shared", s.allowsSharedToken)
        var access = "<p>\(configuration.publicEndpoint.escaped) · \(cluster.escaped)</p>"
        access += UI.form(
            "edit", "Save service", id, rev, settings, "Apply these access requirements on the next renewal?")
        access += UI.form(
            "icon", "Update icon", id, rev,
            UI.field("PNG icon · up to 45 KB", "file", type: "file") + UI.check("Use default icon", "clear", false))
        if s.allowsSharedToken {
            access += UI.form(
                "rotate", "Replace shared key", id, rev,
                UI.select(
                    "Previous key grace", "grace",
                    Self.serviceRotationGraceOptions.map { (String(Int($0.seconds)), $0.label) }),
                "Replace the current shared key?")
        }
        if let previous = previousServiceTokens[cluster] {
            access += UI.form(
                "endGrace", "End key grace", id, rev, "<p>Previous key expires \(previous.expires.formatted())</p>",
                "Invalidate the previous service key now?")
        }
        let removal = screen.available && screen.remaining == 0 && (!screen.managed || !screen.running)
            ? UI.form(
                "removeService", "Remove service", id, rev, "",
                "Remove \(s.name) and all its access? Stop it and wait for grants to expire first.", css: "danger")
            : "<p>Removal requires fresh evidence, no remaining grant and a stopped managed service.</p>"
        let policy = configuration.coordinationPolicy(for: id)
        var sharing = UI.form(
            "sharing", "Update sharing", id, rev,
            UI.check("Allow resource sharing", "enabled", policy.enabled)
                + UI.field(
                    "Allowed HTTPS origins, comma separated", "origins", policy.allowedOrigins.joined(separator: ", ")))
        for item in coordinationEnrollments where item.clusterID == cluster {
            sharing += UI.row(
                item.origin,
                UI.form(
                    "shareApprove", "Approve", id, rev, UI.hidden("request", item.id.uuidString),
                    "Trust \(item.origin)?")
                    + UI.form("shareReject", "Reject", id, rev, UI.hidden("request", item.id.uuidString)))
        }
        for item in coordinationLocations.filter({ $0.clusterID == cluster }).prefix(50) {
            let resource = item.resource
            var location = "<small>\(item.fresh ? "Current":"Stale") · \(UI.age(item.ageSeconds)) ago</small>"
            if policy.enabled, item.fresh, var parts = URLComponents(string: resource.url) {
                parts.percentEncodedPath = ""
                if let base = parts.string.flatMap(CoordinationPolicy.normalizedOrigin),
                    policy.allowedOrigins.contains(base),
                    resource.url.hasPrefix(base + "/"), !resource.url.contains("\\")
                {
                    location +=
                        "<a rel='noreferrer noopener' target='_blank' href='\(resource.url.escaped)'>\(base.escaped) ↗</a>"
                }
            }
            sharing += UI.row(resource.title + " · " + (item.nodeName ?? item.nodeID), location)
        }
        return UI.link("Services", UI.icon(22) + "Back to " + s.name.escaped, id)
            + transferProgress(s, screen: screen) + pairingPanel(s) + UI.panel("Macs & priority", nodes)
            + UI.panel("Connection settings", access) + UI.panel("Resource sharing", sharing)
            + UI.panel("Remove service", removal)
    }

    func executeService(_ c: ConsoleCommand) async throws -> ConsoleResult {
        let id = c.target
        switch c.action {
        case "invite":
            let code = try await inviteNewService()
            return .init(message: "Create & Pair · expires in 10 minutes", secret: code.code)
        case "create":
            guard c.revision == consoleRevision, let secs = Int(c["seconds"]) else { throw ConsoleError.conflict }
            try await addGuardedService(
                name: c["name"], clusterID: c["cluster"], kind: .custom, leaseSeconds: secs, pairedOnly: true)
            return .init(message: "Service created. Pair the first installation.")
        case "cancelPair":
            guard let code = pairingCodes.first(where: { Data(SHA256.hash(data: Data($0.code.utf8))).web64 == id })
            else { throw ConsoleError.conflict }
            await cancelPairingCode(code.code)
            return .init(message: "Invitation cancelled.")
        case "approve", "reject", "replace":
            guard let request = pairingRequests.first(where: { $0.id == id && $0.verification == c.revision })
            else { throw ConsoleError.conflict }
            if c.action == "reject" {
                await rejectPairing(request)
            } else if request.proposedService != nil {
                try await approveNewService(request)
            } else {
                try await approvePairing(request, replacing: c.action == "replace")
            }
            return .init(message: "Pairing request processed.")
        default: break
        }
        guard let s = configuration.guardedServices.first(where: { $0.id == id }) else { throw ConsoleError.conflict }
        let screen = serviceScreen(s)
        guard screen.rev == c.revision else {
            if c.action == "priority", let order = serviceControls[s.clusterID]?.priority {
                let names = order.map { consoleNode($0, s).name }.joined(separator: " → ")
                throw ConsoleError("Priority changed. Current order is \(names). Your choices are still here. Reopen Edit Priority to make a new change.", 409)
            }
            throw ConsoleError.conflict
        }
        let cluster = s.clusterID
        let node = c["node"]
        let paired = (pairedNodes[cluster] ?? []).map(\.nodeID)
        if ["rename", "rotateNode", "maintenance", "switch", "revoke"].contains(c.action), !paired.contains(node) {
            throw ConsoleError.conflict
        }
        switch c.action {
        case "pair":
            let code = try await createPairingCode(for: cluster)
            return .init(message: "Pair a Mac · expires in 10 minutes", secret: code.code)
        case "priority", "maintenance", "failover", "failback", "stop", "start", "switch":
            guard screen.available || c.action == "stop", screen.managed || c.action == "priority" else {
                throw ConsoleError.conflict
            }
            var control = serviceControls[cluster] ?? ServiceControl()
            switch c.action {
            case "priority":
                let order = paired.indices.map { c["rank\($0)"] }
                guard !order.isEmpty, Set(order) == Set(paired) else {
                    throw ConsoleError("Choose each installation once.")
                }
                control = control.reconciled(with: paired)
                control.priority = order
            case "maintenance":
                if !control.maintenance.insert(node).inserted { control.maintenance.remove(node) }
            case "failover": control.automaticFailover = c["value"] == "on"
            case "failback": control.automaticFailback = c["value"] == "on"
            case "stop":
                guard control.running else { throw ConsoleError.conflict }
                control.running = false
            case "start":
                guard !control.running, screen.remaining == 0 else { throw ConsoleError.conflict }
                control.running = true
            default:
                guard control.running, let owner = screen.owner, owner.id != node, consoleNode(node, s).ready else {
                    throw ConsoleError.conflict
                }
                try await transfer(cluster, to: node, revision: control.revision, operation: c.id)
                return .init(message: "Handover requested. Watch the active Mac for the new grant.")
            }
            try await changeControl(control, service: s, operation: c.id)
            return .init(
                message: control.running
                    ? "Policy saved. Waiting for client reports." : "Stop saved. Existing grants must expire.")
        case "rename": try saveNodeDisplayName(c["name"], for: node, clusterID: cluster)
        case "revoke": try await revokeNode(clusterID: cluster, nodeID: node)
        case "forget": try await forgetEarlierIdentities(for: cluster)
        case "advisory":
            guard !screen.managed, node.isEmpty || knownNodes(for: cluster).contains(node) || paired.contains(node)
            else {
                throw ConsoleError.conflict
            }
            try await setPreferredPrimary(node.isEmpty ? nil : node, for: id)
        case "edit":
            guard let seconds = Int(c["seconds"]),
                  let target = Int(c.fields["standbys"] ?? String(s.minimumReadyStandbys)),
                  let maximumAge = Int(c.fields["checkpointAge"] ?? String(s.maximumCheckpointAgeSeconds)),
                  GuardedService.checkpointAgeRange.contains(maximumAge), screen.managed || maximumAge == 0,
                  GuardedService.standbyRange.contains(target), screen.managed || target == 0
            else { throw ConsoleError() }
            try await updateService(
                id: id, name: c["name"], leaseSeconds: seconds, requireLeaseSessions: c["sessions"] == "on",
                allowsSharedToken: c["shared"] == "on", minimumReadyStandbys: target, maximumCheckpointAgeSeconds: maximumAge)
        case "removeService":
            guard screen.available, screen.remaining == 0, !screen.managed || !screen.running else {
                throw ConsoleError("Wait for a stopped service with no outstanding grants.")
            }
            try await removeGuardedService(id: id)
        case "rotate":
            guard s.allowsSharedToken, let grace = Double(c["grace"]) else { throw ConsoleError() }
            return .init(
                message: "Copy the new service key now",
                secret: try await rotateServiceKey(clusterID: cluster, graceSeconds: grace))
        case "rotateNode":
            guard
                case .issued(let token, _) = await rotateCredential(
                    clusterID: cluster, nodeID: node, usedPrevious: false)
            else { throw ConsoleError("Rotation unavailable. Check installation status and wait before retrying.") }
            return .init(message: "Copy the new installation key now", secret: token)
        case "endGrace": await endServiceKeyGrace(clusterID: cluster)
        case "icon":
            if c["clear"] == "on" {
                setServiceIcon(nil, for: id)
                break
            }
            guard let data = c.upload, data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]), data.count > 24,
                data[16...19].reduce(0, { $0 * 256 + Int($1) }) <= 2048,
                data[20...23].reduce(0, { $0 * 256 + Int($1) }) <= 2048, let image = NSImage(data: data)
            else { throw ConsoleError("Choose a PNG up to 2048 × 2048.") }
            setServiceIcon(try RuruServiceIcons.normalizedPNG(from: image), for: id)
        case "sharing":
            let origins = c["origins"].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            try await setCoordinationPolicy(.init(enabled: c["enabled"] == "on", allowedOrigins: origins), for: id)
        case "shareApprove", "shareReject":
            guard
                let request = coordinationEnrollments.first(where: {
                    $0.clusterID == cluster && $0.id.uuidString == c["request"]
                })
            else { throw ConsoleError.conflict }
            if c.action == "shareApprove" {
                try await approveCoordinationEnrollment(id: request.id, serviceID: id)
            } else {
                await rejectCoordinationEnrollment(id: request.id)
            }
        default: throw ConsoleError()
        }
        return .init()
    }
}

extension ConsoleCommand {
    var upload: Data? {
        let text = self["file"].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: text + String(repeating: "=", count: (4 - text.count % 4) % 4))
    }
}
