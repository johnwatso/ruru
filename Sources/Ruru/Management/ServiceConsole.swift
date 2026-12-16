import AppKit
import CryptoKit
import WitnessKit

typealias UI = ConsolePage

extension WitnessAppModel {
    var consoleRevision: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(configuration)) ?? Data()
        return Data(SHA256.hash(data: data + Data(state.rawValue.utf8))).web64
    }

    func consoleNode(_ id: String, _ s: GuardedService) -> ConsoleService.Node {
        let cluster = s.clusterID
        let control = serviceControls[cluster]
        let status = candidateStatus[cluster]?[id]
        let paired = pairedNodes[cluster]?.first { $0.nodeID == id }
        let info = participant(for: id, clusterID: cluster)
        let report = operationalStatus(for: id, clusterID: cluster)
        let name = nodeDisplayName(
            for: id, reportedName: reportedName(for: id, clusterID: cluster) ?? paired?.name, clusterID: cluster)
        let reason: String
        var ready = false
        if paired == nil {
            reason = "Not paired"
        } else if control?.maintenance.contains(id) == true {
            reason = "In maintenance"
        } else if control?.priority.contains(id) != true {
            reason = "Outside priority list"
        } else if status == nil {
            reason = "Waiting for a fresh report"
        } else if status != true {
            reason = "Not ready to take over"
        } else if info?.fresh != true || info?.role != .standby {
            reason = "Standby role unconfirmed"
        } else if report?.fresh != true || report?.state != .ready {
            reason = "Readiness unconfirmed"
        } else {
            ready = true
            reason = info.map { "Last contact " + UI.age($0.ageSeconds) + " ago" } ?? "Readiness confirmed"
        }
        return .init(id: id, name: name, ready: ready, reason: reason)
    }

    func consoleEvent(_ event: WitnessEvent) -> String {
        let who = nodeDisplayName(for: event.nodeID, reportedName: event.nodeName, clusterID: event.clusterID)
        return UI.event(
            who + " · " + event.action, serviceName(for: event.clusterID) + " · Term \(event.term)",
            UI.age(-event.time.timeIntervalSinceNow) + " ago")
    }

    func serviceScreen(_ s: GuardedService, summaryRevision: String? = nil) -> ConsoleService {
        let cluster = s.clusterID
        let control = serviceControls[cluster]
        let lease = lease(for: cluster)
        let elapsed = consoleSample?.duration(to: .now) ?? .seconds(3600)
        let active = state == .running && snapshot != nil && elapsed < .seconds(8) && !recovering(cluster)
        let remaining = max(0, Int(ceil((lease?.remainingSeconds ?? 0) - Double(elapsed.components.seconds))))
        let owner = lease.flatMap { remaining > 0 && !$0.ownerNodeID.isEmpty ? consoleNode($0.ownerNodeID, s) : nil }
        let paired = pairedNodes[cluster] ?? []
        let priority = control?.priority ?? paired.map(\.nodeID)
        let others = priority.filter { $0 != owner?.id }.map { consoleNode($0, s) }
        let revision = [
            summaryRevision ?? consoleRevision, String(control?.revision ?? -1), String(lease?.term ?? 0),
            owner?.id ?? "",
            paired.map(\.nodeID).sorted().joined(separator: "|"),
        ].joined(separator: ".")
        var icon = s.kind == .swiftBot ? "/bot.png" : "/owl.png"
        if summaryRevision == nil, let image = serviceIcons[s.id],
            let data = try? RuruServiceIcons.normalizedPNG(from: image)
        {
            icon = "data:image/png;base64," + data.base64EncodedString()
        }
        return ConsoleService(
            id: s.id, name: s.name, rev: revision, icon: icon, running: control?.running ?? true,
            managed: control != nil, available: active, owner: owner,
            standby: others.first(where: \.ready) ?? others.first,
            preferred: priority.first.map { consoleNode($0, s).name } ?? "None", remaining: remaining,
            auto: control?.automaticFailover ?? false, failback: control?.automaticFailback ?? false,
            activity: summaryRevision == nil ? events(for: cluster).prefix(3).map(consoleEvent).joined() : "")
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
            title = "New grant observed"
            let report = operationalStatus(for: target.id, clusterID: service.clusterID)
            detail =
                report?.fresh == true
                ? "Reported state · \(report?.state.rawValue ?? "unknown")" : "Waiting for operational readiness."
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
        var order = control?.priority ?? []
        order += paired.map(\.nodeID).filter { !order.contains($0) }
        var nodes = ""
        var ranks = ""
        for (index, node) in order.enumerated() {
            let n = consoleNode(node, s)
            let h = UI.hidden("node", node)
            let maintenance = control?.maintenance.contains(node) == true
            ranks += UI.select("Priority \(index+1)", "rank\(index)", order.map { ($0, consoleNode($0, s).name) }, node)
            var fields = UI.form("rename", "Rename", id, rev, h + UI.field("Display name", "name", n.name))
            if control != nil {
                fields += UI.form(
                    "maintenance", maintenance ? "Leave maintenance" : "Enter maintenance", id, rev, h,
                    "Change eligibility for \(n.name)? A running owner may have to release its grant.")
                if n.ready && node != screen.owner?.id && screen.owner != nil {
                    fields += UI.form("switch", "Switch here", id, rev, h, "Move \(s.name) to \(n.name)?")
                }
            }
            fields += UI.form(
                "rotateNode", "Replace installation key", id, rev, h,
                "Replace the key for \(n.name)? The prior key works for 15 minutes.")
            fields += UI.form(
                "revoke", "Revoke", id, rev, h, "Remove \(n.name)’s access? An existing grant may still be valid.",
                css: "danger")
            nodes += UI.details("\(n.name) · \(n.reason)", "<small>\(node.escaped)</small>" + fields)
        }
        if !order.isEmpty {
            nodes =
                UI.form(
                    "priority", control == nil ? "Enable managed selection" : "Save priority", id, rev, ranks,
                    "Use this order for eligible installations? Managed selection requires individual pairing and lease sessions."
                ) + nodes
        }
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
        access += UI.form(
            "removeService", "Remove service", id, rev, "",
            "Remove \(s.name) and all its access? Stop it and wait for grants to expire first.", css: "danger")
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
        return UI.link("Services", "‹ Back to service", id) + pairingPanel(s) + UI.panel("Macs & priority", nodes)
            + UI.panel("Connection settings", access) + UI.panel("Resource sharing", sharing)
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
            guard let seconds = Int(c["seconds"]) else { throw ConsoleError() }
            try await updateService(
                id: id, name: c["name"], leaseSeconds: seconds, requireLeaseSessions: c["sessions"] == "on",
                allowsSharedToken: c["shared"] == "on")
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
