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
        let name: String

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
        member == "owner" ? "Owner" : admins?.first { $0.id == member }?.name ?? "Unknown"
    }
}

extension ConsoleAuthority {
    struct Invitation {
        let admin: ConsoleAccount.Admin
        var token: String?
        var until: Duration
        var approval: (key: ConsoleAccount.Key, digits: String)?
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
        case "adminInvite":
            let name = c["name"].trimmingCharacters(in: .whitespacesAndNewlines)
            let admins = account.admins ?? []
            guard fullManagement, inviteAdmin == nil, admins.count < 7 else {
                throw ConsoleError.conflict
            }
            guard ConsoleAccount.Admin.valid(name),
                !admins.contains(where: { $0.name.lowercased() == name.lowercased() })
            else { throw ConsoleError("Use a distinct name of up to 40 letters or numbers.") }
            let token = Data.entropy().web64
            inviteAdmin = Invitation(admin: .init(name: name), token: token, until: now() + .seconds(300))
            return .json([
                "message": "Give this invitation privately to \(name). It expires in five minutes.",
                "secret": token,
            ])
        case "adminApprove", "adminCancel":
            guard let inviteAdmin, inviteAdmin.admin.id == c.target else { throw ConsoleError.conflict }
            if c.action == "adminApprove" {
                guard fullManagement, let approval = inviteAdmin.approval, approval.digits == c.revision,
                    !account.keys.contains(where: { $0.raw == approval.key.raw })
                else { throw ConsoleError.conflict }
                var draft = account
                draft.admins = (account.admins ?? []) + [inviteAdmin.admin]
                draft.keys.append(approval.key)
                try commit(draft)
            }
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
