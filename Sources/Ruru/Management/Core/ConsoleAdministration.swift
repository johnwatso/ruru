import CryptoKit
import Foundation
import Synchronization

/// One local journal across listeners, address trials and host operations.
/// Persist under the same lock so overlapping writes can't replace newer entries.
final class ConsoleAudit: Sendable {
    @TaskLocal static var browser: String?
    static func reference(_ target: String) -> String {
        String(Data(SHA256.hash(data: Data(target.utf8))).web64.prefix(8))
    }
    private let rows: Mutex<[String]>
    private let persist: @Sendable ([String]) -> Void
    static let limit = 500

    init(history: [String] = [], persist: @escaping @Sendable ([String]) -> Void = { _ in }) {
        rows = Mutex(Array(history.prefix(Self.limit)))
        self.persist = persist
    }

    var entries: [String] { rows.withLock { $0 } }

    func record(_ message: String) {
        rows.withLock {
            $0.insert(Date().ISO8601Format() + "  " + message, at: 0)
            if $0.count > Self.limit { $0.removeLast() }
            persist($0)
        }
    }
}

extension ConsoleAccount {
    struct Admin: Codable, Sendable {
        var id = UUID().uuidString
        var handle = Data.entropy()
        var name: String

        static func valid(_ name: String) -> Bool {
            (1...40).contains(name.count) && name.utf8.count <= 100
                && name.lowercased() != "owner" && !name.trimmingCharacters(in: .whitespaces).isEmpty
                && name.unicodeScalars.allSatisfy {
                    CharacterSet.alphanumerics.union(.init(charactersIn: " .'-")).contains($0)
                }
        }
    }

    func handle(for member: String) -> Data? {
        member == "owner" ? handle : admins?.first { $0.id == member }?.handle
    }

    func name(for member: String) -> String {
        member == "owner" ? ownerName ?? "Owner" : admins?.first { $0.id == member }?.name ?? "Unknown"
    }
}

extension ConsoleAuthority {
    struct Invitation {
        let admin: ConsoleAccount.Admin
        var token: String?
        var until: Duration
    }

    func setFullManagement(_ allowed: Bool) {
        fullManagement = allowed
        if !allowed { inviteAdmin = nil }
    }

    func member(_ sid: String) -> String? {
        guard let session = sessions[sid] else { return nil }
        return account.keys.first { $0.ref == session.key }?.member
    }

    func directory() -> [ConsoleIdentity.Person] {
        sweep()
        return (account.admins ?? []).map { admin in
            .init(
                id: admin.id, name: admin.name,
                online: sessions.keys.filter { member($0) == admin.id }.count)
        }
    }

    /// Shared by Mac settings and an authenticated owner with Full management.
    /// WebAuthn handles, passkeys, sessions and roles stay bound to the member ID.
    func renameMember(_ id: String, to input: String, actor: String = "Ruru Mac") throws {
        sweep()
        guard enabled, !account.keys.isEmpty, account.handle(for: id) != nil else {
            throw ConsoleError.conflict
        }
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if name == account.name(for: id) { return }
        let others = (account.admins ?? []).filter { $0.id != id }.map(\.name)
        guard ConsoleAccount.Admin.valid(name),
            !others.contains(where: { $0.lowercased() == name.lowercased() }),
            id == "owner" || account.name(for: "owner").lowercased() != name.lowercased(),
            inviteAdmin?.admin.name.lowercased() != name.lowercased()
        else { throw ConsoleError("Choose a unique name of up to 40 characters. Owner is reserved.") }
        var draft = account
        if id == "owner" {
            draft.ownerName = name
        } else if let index = draft.admins?.firstIndex(where: { $0.id == id }) {
            draft.admins?[index].name = name
        }
        let previous = account.name(for: id)
        try commit(draft)
        record("\(actor) · Renamed \(previous) to \(name)")
    }

    func endSessions(_ id: String) {
        let stale = Set(sessions.keys.filter { member($0) == id })
        sessions = sessions.filter { !stale.contains($0.key) }
        flows = flows.filter {
            switch $0.value.purpose {
            case .approve(let sid, _), .add(let sid, _): !stale.contains(sid)
            default: true
            }
        }
        sweep()
    }

    func manage(_ c: ConsoleCommand, session: String) throws -> ConsoleReply {
        sweep()
        guard enabled, member(session) == "owner" else { throw ConsoleError.denied }
        switch c.action {
        case "adminRename":
            guard fullManagement else { throw ConsoleError.denied }
            guard c.fields.count == 1, let name = c.fields["name"] else { throw ConsoleError() }
            guard account.handle(for: c.target) != nil, c.revision == account.name(for: c.target) else {
                throw ConsoleError("This user changed. Refresh Users before renaming.", 409)
            }
            let actor = "WebUI · " + account.name(for: "owner") + " · " + String(c.id.uuidString.prefix(8))
            try renameMember(c.target, to: name, actor: actor)
            return .json(["message": "Display name saved."])
        case "adminInvite":
            let admins = account.admins ?? []
            guard fullManagement, inviteAdmin == nil, admins.count < 7 else {
                throw ConsoleError.conflict
            }
            guard c.fields.isEmpty else { throw ConsoleError("Rename the user after they finish registering.") }
            let used = Set(([account.name(for: "owner")] + admins.map(\.name)).map { $0.lowercased() })
            guard let name = (1...8).map({ "Admin \($0)" }).first(where: { !used.contains($0.lowercased()) })
            else { throw ConsoleError.conflict }
            let token = Data.entropy().web64
            inviteAdmin = Invitation(admin: .init(name: name), token: token, until: now() + Self.invitationLifetime)
            return .json([
                "message": "Single-use admin invitation · expires in 10 minutes",
                "secret": token,
            ])
        case "adminCancel":
            guard let inviteAdmin, inviteAdmin.admin.id == c.target else { throw ConsoleError.conflict }
            flows = flows.filter { $0.value.purpose != .administrator(inviteAdmin.admin.id) }
            self.inviteAdmin = nil
        case "adminRemove", "adminEnd":
            guard account.admins?.contains(where: { $0.id == c.target }) == true else {
                throw ConsoleError.conflict
            }
            endSessions(c.target)
            if c.action == "adminRemove" {
                var draft = account
                draft.admins?.removeAll { $0.id == c.target }
                draft.keys.removeAll { $0.member == c.target }
                try commit(draft)
            }
        default: throw ConsoleError.denied
        }
        return ConsoleReply()
    }
}
