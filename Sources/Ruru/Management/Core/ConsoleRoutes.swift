import CryptoKit
import Foundation

extension ConsoleAuthority {
    func handle(_ req: ConsoleRequest) async -> ConsoleReply {
        do { return try await dispatch(req) } catch let error as ConsoleError {
            return .json(["error": error.message], error.status)
        } catch {
            return .json(
                ["error": "Unable to complete the request. Check the current state and try again."], 400)
        }
    }

    private func dispatch(_ req: ConsoleRequest) async throws -> ConsoleReply {
        if enabled, req.headers["host"] == host, req.method == "GET", req.path == "/",
            req.headers["sec-fetch-mode"] == "navigate", req.headers["sec-fetch-dest"] == "document"
        {
            return ConsolePage.asset("/", invitationAvailable: invitationAvailable)
        }
        guard enabled, req.headers["host"] == host,
            req.headers["origin"].map({ $0 == origin }) ?? true,
            req.headers["sec-fetch-site"].map({ ["none", "same-origin"].contains($0) }) ?? true
        else { throw ConsoleError("Access denied.", 403) }
        if req.method == "GET" {
            return ConsolePage.asset(req.path, invitationAvailable: invitationAvailable)
        }
        guard req.method == "POST", req.headers["origin"] == origin,
            req.headers["content-type"] == "application/json", req.headers["x-ruru"] == "1"
        else { throw ConsoleError("Access denied.", 403) }
        sweep()
        let sid = req.cookie("__Host-ruru") ?? ""
        switch req.path {
        case "/login":
            if let old = req.cookie("__Host-ruru-flow"), flows[old]?.purpose == .login {
                flows[old] = nil
            }
            guard attempts.count < 30, flows.values.filter({ $0.purpose == .login }).count < 24
            else { throw ConsoleError("Please wait a minute before trying again.", 429) }
            attempts.append(now())
            return try begin(.login)
        case "/enrol":
            guard
                let token = try JSONDecoder().decode([String: String].self, from: req.body)["invitation"]
            else { throw ConsoleError.denied }
            if let inviteAdmin, inviteAdmin.token == token, fullManagement {
                let reply = try begin(.administrator(inviteAdmin.admin.id), invitationDeadline: inviteAdmin.until)
                self.inviteAdmin?.token = nil
                self.inviteAdmin?.until = min(inviteAdmin.until, now() + .seconds(120))
                return reply
            }
            guard let invitation, account.keys.isEmpty, invitation.value == token else {
                throw ConsoleError.denied
            }
            let reply = try begin(.owner, invitationDeadline: invitation.until)
            self.invitation = nil
            return reply
        case "/finish":
            do { return try await finish(req, sid: sid) } catch { throw ConsoleError.denied }
        default: break
        }
        guard let session = sessions[sid], let id = member(sid) else { throw ConsoleError.denied }
        if req.path == "/view" {
            guard reading < 4 else { throw ConsoleError("Busy. Retry shortly.", 429) }
            reading += 1
            defer { reading -= 1 }
            let query = try JSONDecoder().decode([String: String].self, from: req.body)
            let html = await actions.render(query["page"] ?? "", query["service"] ?? "", identity(sid))
            sweep()
            guard enabled, sessions[sid] != nil else { throw ConsoleError.denied }
            return .json(["html": html, "csrf": session.csrf])
        }
        guard req.headers["x-ruru-csrf"] == session.csrf else { throw ConsoleError.denied }
        if req.path == "/upload" { return try appendUpload(req, sid) }
        guard req.path == "/command" else { throw ConsoleError() }
        var command = try JSONDecoder().decode(ConsoleCommand.self, from: req.body)
        guard command.action.count <= 40, command.action.allSatisfy(\.isLetter),
            command.target.utf8.count <= 256
        else { throw ConsoleError() }
        let actor =
            "WebUI · " + account.name(for: id)
            + (id == "owner" ? "" : " · Admin " + String(id.prefix(8))) + " · key "
            + session.key.prefix(8)
        let membership = ["adminInvite", "adminCancel", "adminEnd", "adminRemove", "adminRename"]
            .contains(command.action)
        if id != "owner"
            && (membership
                || ["trialRoute", "approveRoute", "cancelRoute", "activateRoute"].contains(command.action))
        {
            record(actor + " · " + command.action + " · denied")
            throw ConsoleError("Only the owner can do this.", 403)
        }
        if command.action == "adminRename" && !fullManagement {
            record(actor + " · adminRename · denied")
            throw ConsoleError("Renaming users requires Full management on the Ruru Mac.", 403)
        }
        guard !busy else { throw ConsoleError("An operation is still running. Check Activity.", 409) }
        guard executed[command.id] == nil else { throw ConsoleError.conflict }
        let digest = Data(SHA256.hash(data: req.body))
        if command.sensitive, permits.removeValue(forKey: sid)?.digest != digest {
            flows = flows.filter {
                if case .approve(let owner, _) = $0.value.purpose { return owner != sid }
                return true
            }
            return try begin(.approve(sid, digest))
        }
        if ["validate", "restore"].contains(command.action) {
            guard let upload, upload.owner == sid, !upload.bytes.isEmpty else {
                throw ConsoleError("Validate a backup in this browser first.")
            }
            let fingerprint = Data(SHA256.hash(data: upload.bytes)).web64
            guard fingerprint == command["digest"],
                command.action == "validate" || upload.validated == fingerprint
            else {
                throw ConsoleError("This backup changed or expired. Validate it again.")
            }
            command.archive = upload.bytes
            if command.action == "restore" { self.upload = nil }
        }
        if executed.count >= 512, let oldest = executed.min(by: { $0.value < $1.value })?.key {
            executed[oldest] = nil
        }
        executed[command.id] = now()
        sessions[sid]?.last = now()
        busy = true
        defer { busy = false }
        let ref = ConsoleAudit.reference(command.target)
        let person =
            account.admins?.first { $0.id == command.target }?.name
            ?? (inviteAdmin?.admin.id == command.target ? inviteAdmin?.admin.name : nil)
        let target = command.target.isEmpty ? "" : " · " + (person ?? "target \(ref)")
        let actionLabel = command.action.replacingOccurrences(
            of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
        let relation = command.action == "monitorLink"
            ? " · \(command["operation"] == "unlink" ? "remove" : "add") monitor \(ConsoleAudit.reference(command["monitor"]))"
            : ""
        let entry = "\(actor) · \(actionLabel)\(target)\(relation) · \(command.id.uuidString.prefix(8))"
        do {
            var response = ConsoleReply()
            switch command.action {
            case "adminInvite", "adminCancel", "adminEnd", "adminRemove", "adminRename":
                response = try manage(command, session: sid)
                if command.action == "adminInvite", let inviteAdmin {
                    record(actor + " · Invited admin · " + inviteAdmin.admin.name)
                    return response
                }
            case "logout", "logoutAll":
                if command.action == "logoutAll" {
                    endSessions(id)
                }
                sessions[sid] = nil
                response.set("ruru", "")
            case "sessionEnd":
                guard let other = sessions.first(where: { $0.value.ref == command.target })?.key,
                    member(other) == id
                else { throw ConsoleError.conflict }
                sessions[other] = nil
                sweep()
            case "keyAdd":
                response = try begin(.add(sid, try label(command)))
            case "keyRename", "keyRemove":
                var draft = account
                guard let i = draft.keys.firstIndex(where: { $0.ref == command.target && $0.member == id })
                else {
                    throw ConsoleError.conflict
                }
                if command.action == "keyRemove" {
                    draft.keys.remove(at: i)
                    guard draft.keys.contains(where: { $0.member == id && $0.lastUsed != nil }) else {
                        throw ConsoleError("Sign in with a different passkey before removing this one.")
                    }
                } else {
                    draft.keys[i].name = try label(command)
                }
                try commit(draft)
                if command.action == "keyRemove" {
                    sessions = sessions.filter { $0.value.key != command.target }
                }
            default:
                record(entry + " · requested")
                let result = try await ConsoleAudit.$browser.withValue(actor) {
                    try await actions.execute(command)
                }
                sweep()
                guard enabled, sessions[sid] != nil else { throw ConsoleError.denied }
                if command.action == "validate" { upload?.validated = command["digest"] }
                var payload: [String: Any] = ["message": result.message]
                if command.action == "history" { payload["periods"] = result.periods?.map(\.json) }
                payload["secret"] = result.secret
                payload["file"] = result.file?.base64EncodedString()
                payload["name"] = result.name
                response = .json(payload)
            }
            record(entry + " · accepted")
            return response
        } catch {
            record(entry + " · rejected or incomplete")
            throw error
        }
    }

    private func appendUpload(_ req: ConsoleRequest, _ sid: String) throws -> ConsoleReply {
        struct Chunk: Decodable {
            let offset: Int
            let bytes: Data
        }
        let chunk = try JSONDecoder().decode(Chunk.self, from: req.body)
        guard !busy, !chunk.bytes.isEmpty, chunk.bytes.count <= 32768 else { throw ConsoleError() }
        if chunk.offset == 0 {
            guard upload == nil || upload?.owner == sid else {
                throw ConsoleError("Another backup is being reviewed.", 409)
            }
            upload = Staged(owner: sid, expires: now() + .seconds(300))
        }
        guard upload?.owner == sid, upload?.bytes.count == chunk.offset,
            chunk.offset + chunk.bytes.count <= 8_000_000,
            upload?.validated == nil
        else { throw ConsoleError.conflict }
        upload?.bytes.append(chunk.bytes)
        return ConsoleReply()
    }

    private func label(_ command: ConsoleCommand) throws -> String {
        let name = command["name"].trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...60).contains(name.count) else {
            throw ConsoleError("Enter a name for this passkey.")
        }
        return name
    }
}
