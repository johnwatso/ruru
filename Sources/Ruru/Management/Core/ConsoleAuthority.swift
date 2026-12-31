import CryptoKit
import Foundation
import WebAuthn

extension Data {
    var web64: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    static func entropy() -> Data { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }
}

struct ConsoleAccount: Codable, Sendable {
    struct Key: Codable, Sendable {
        var ref = UUID().uuidString
        var name: String
        let raw: Data
        let publicKey: Data
        var counter: UInt32
        var lastUsed: Date?
        var principal: String?
        var member: String { principal ?? "owner" }
    }
    var version = 1
    let host: String
    var handle = Data.entropy()
    var keys = [Key]()
    var admins: [Admin]?
    var ownerName: String?

    static func load(_ data: Data, host: String) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: data)
        let admins = record.admins ?? []
        let members = ["owner"] + admins.map(\.id)
        switch record.version {
        case 1:
            guard record.admins == nil, record.ownerName == nil, record.keys.allSatisfy({ $0.principal == nil }) else {
                throw ConsoleError.denied
            }
        case 2:
            guard admins.count <= 7, Set(members).count == members.count,
                admins.allSatisfy({
                    UUID(uuidString: $0.id) != nil && $0.handle.count == 32 && Admin.valid($0.name)
                }),
                record.ownerName.map(Admin.valid) ?? true,
                Set(([record.name(for: "owner")] + admins.map(\.name)).map { $0.lowercased() }).count == members.count,
                Set([record.handle] + admins.map(\.handle)).count == members.count,
                record.keys.allSatisfy({ $0.principal != nil && members.contains($0.member) })
            else { throw ConsoleError.denied }
        default: throw ConsoleError.denied
        }
        guard record.host == host, record.handle.count == 32,
            members.allSatisfy({ id in (1...10).contains(record.keys.filter { $0.member == id }.count) }),
            Set(record.keys.map(\.raw)).count == record.keys.count,
            Set(record.keys.map(\.ref)).count == record.keys.count,
            record.keys.allSatisfy({ !$0.raw.isEmpty && !$0.publicKey.isEmpty })
        else { throw ConsoleError.denied }
        return record
    }
}

struct ConsoleCommand: Codable, Sendable {
    var id: UUID
    var action: String
    var target: String
    var revision: String
    var fields: [String: String]
    // Only server-side upload assembly can populate this property.
    var archive: Data? = nil
    enum CodingKeys: String, CodingKey { case id, action, target, revision, fields }
    subscript(_ name: String) -> String { fields[name] ?? "" }
    var sensitive: Bool {
        ![
            "switch", "start", "ack", "check", "testMonitor", "history", "inspect", "testAlert",
            "discover", "refresh",
            "logout", "sessionEnd", "status", "diagnostics",
        ].contains(action)
    }
}

struct ConsolePeriod: Sendable {
    let label: String
    let checks: Int
    let ok: Int
    let unknown: Int
    let latency: Int?

    var json: [String: Any] {
        var values: [String: Any] = ["label": label, "checks": checks, "ok": ok, "unknown": unknown]
        values["latency"] = latency
        return values
    }
}

struct ConsoleResult: Sendable {
    var periods: [ConsolePeriod]?
    var message = "Saved."
    var secret: String?
    var file: Data?
    var name: String?
}

struct ConsoleIdentity: Sendable {
    struct Key: Sendable {
        let ref: String
        let name: String
        let last: Date?
        let current: Bool
    }
    struct Login: Sendable {
        let ref: String
        let name: String
        let since: Date
        let current: Bool
    }
    var keys: [Key]
    var sessions: [Login]
    var audit: [String]
    var origin: String
    struct Person: Sendable, Equatable {
        let id: String
        let name: String
        let online: Int
    }
    var name = "Owner"
    var ownerName = "Owner"
    var isOwner = true
    var memberID = "owner"
    var people: [Person] = []
    var pending: (id: String, name: String, registering: Bool, secondsLeft: Int)?
}

struct ConsoleActions: Sendable {
    let render: @MainActor @Sendable (String, String, ConsoleIdentity) -> String
    let execute: @MainActor @Sendable (ConsoleCommand) async throws -> ConsoleResult
}

actor ConsoleAuthority {
    private static let epoch = ContinuousClock.now
    struct Session {
        let ref = UUID().uuidString
        let csrf = Data.entropy().web64
        let key: String
        let created = Date()
        let start: Duration
        var last: Duration
    }
    enum Purpose: Equatable {
        case owner, login
        case administrator(String)
        case approve(String, Data)
        case add(String, String)
    }
    struct Flow {
        let expires: Duration
        let challenge: [UInt8]
        let purpose: Purpose
        let generation: UUID
    }
    let origin: String
    let host: String
    let manager: WebAuthnManager
    private var save: @Sendable (Data) throws -> Void
    let actions: ConsoleActions
    let now: @Sendable () -> Duration
    var account: ConsoleAccount
    var generation = UUID()
    var enabled = true
    static let invitationLifetime: Duration = .seconds(600)
    private let addressTrial: Bool
    var invitation: (value: String, until: Duration)?
    var invitationAvailable: Bool {
        if let invitation, invitation.until > now() { return true }
        guard fullManagement, let inviteAdmin, inviteAdmin.token != nil else { return false }
        return inviteAdmin.until > now()
    }
    private var pendingRoute: (key: ConsoleAccount.Key, digits: String, until: Duration)?
    var flows = [String: Flow]()
    var sessions = [String: Session]()
    var permits = [String: (digest: Data, until: Duration)]()
    var attempts = [Duration]()
    var executed = [UUID: Duration]()
    struct Staged {
        let owner: String
        let expires: Duration
        var bytes = Data()
        var validated: String?
    }
    var upload: Staged?
    let journal: ConsoleAudit
    var inviteAdmin: Invitation?
    var fullManagement = false
    var busy = false
    var reading = 0
    var verifying = 0

    init(
        account: ConsoleAccount, actions: ConsoleActions,
        save: @escaping @Sendable (Data) throws -> Void,
        now: @escaping @Sendable () -> Duration = { ConsoleAuthority.epoch.duration(to: .now) },
        localTestPort: UInt16? = nil, journal: ConsoleAudit = ConsoleAudit(), addressTrial: Bool = false
    ) {
        self.account = account
        self.addressTrial = addressTrial
        self.journal = journal
        self.actions = actions
        self.save = save
        self.now = now
        #if CONSOLE_TESTS
            host = localTestPort.map { "localhost:\($0)" } ?? account.host
            origin = (localTestPort == nil ? "https://" : "http://") + host
        #else
            host = account.host
            origin = "https://" + host
        #endif
        manager = WebAuthnManager(
            configuration: .init(
                relyingPartyID: account.host,
                relyingPartyName: "Ruru", relyingPartyOrigin: origin))
    }

    func sweep() {
        let t = now()
        sessions = sessions.filter {
            t - $0.value.start < .seconds(43200) && t - $0.value.last < .seconds(1800)
        }
        flows = flows.filter { $0.value.expires > t }
        attempts.removeAll { t - $0 >= .seconds(60) }
        permits = permits.filter { $0.value.until > t && sessions[$0.key] != nil }
        if let upload, upload.expires <= t || sessions[upload.owner] == nil { self.upload = nil }
        if let invitation, invitation.until <= t { self.invitation = nil }
        if let inviteAdmin, inviteAdmin.until <= t {
            self.inviteAdmin = nil
            record("WebUI · Admin invitation expired · " + inviteAdmin.admin.name)
        }
        if let pendingRoute, pendingRoute.until <= t { self.pendingRoute = nil }
    }

    func invalidate() {
        generation = UUID()
        upload = nil
        permits.removeAll()
        flows.removeAll()
        invitation = nil
        pendingRoute = nil
    }
    func close() {
        enabled = false
        inviteAdmin = nil
        invalidate()
        sessions.removeAll()
    }
    func invite() throws -> String {
        guard enabled, account.keys.isEmpty else { throw ConsoleError.denied }
        invalidate()
        let token = Data.entropy().web64
        invitation = (token, now() + Self.invitationLifetime)
        return token
    }
    func cancel() { invalidate() }
    func status() -> (
        count: Int, routeDigits: String?, waiting: Bool, accepting: Bool, ownerName: String, registering: Bool
    ) {
        sweep()
        return (
            account.keys.count, pendingRoute?.digits, invitation != nil, enabled, account.name(for: "owner"),
            flows.values.contains { $0.purpose == .owner }
        )
    }
    func approveRoute(_ digits: String) throws {
        sweep()
        guard addressTrial, enabled, let pendingRoute, pendingRoute.digits == digits, account.keys.isEmpty else {
            throw ConsoleError.denied
        }
        var draft = account
        draft.keys.append(pendingRoute.key)
        try commit(draft)
        invalidate()
        record("Owner approved the new WebUI address passkey.")
    }

    /// Promote an isolated trial only after a passkey assertion on the new origin.
    func makePermanent(_ persist: @escaping @Sendable (Data) throws -> Void) throws {
        guard enabled, account.keys.contains(where: { $0.lastUsed != nil }) else {
            throw ConsoleError.denied
        }
        try persist(JSONEncoder().encode(account))
        save = persist
    }

    func commit(_ draft: ConsoleAccount) throws {
        do {
            var draft = draft
            draft.version = 2
            for i in draft.keys.indices where draft.keys[i].principal == nil {
                draft.keys[i].principal = "owner"
            }
            let data = try JSONEncoder().encode(draft)
            _ = try ConsoleAccount.load(data, host: draft.host)
            try save(data)
            account = draft
        } catch {
            close()
            record("Browser access locked after a credential storage failure.")
            throw ConsoleError.denied
        }
    }
    func record(_ message: String) {
        journal.record(message)
    }
    func identity(_ sid: String) -> ConsoleIdentity {
        let id = member(sid) ?? ""
        let keys = account.keys.filter { $0.member == id }.map {
            ConsoleIdentity.Key(
                ref: $0.ref, name: $0.name, last: $0.lastUsed, current: sessions[sid]?.key == $0.ref)
        }
        let logins = sessions.filter { member($0.key) == id }.map { id, item in
            ConsoleIdentity.Login(
                ref: item.ref, name: keys.first { $0.ref == item.key }?.name ?? "Passkey",
                since: item.created, current: id == sid)
        }.sorted { $0.since > $1.since }
        return .init(
            keys: keys, sessions: logins, audit: journal.entries, origin: origin,
            name: account.name(for: id), ownerName: account.name(for: "owner"),
            isOwner: id == "owner", memberID: id, people: directory(),
            pending: id == "owner"
                ? inviteAdmin.map {
                    ($0.admin.id, $0.admin.name, $0.token == nil, max(0, Int(($0.until - now()).components.seconds)))
                } : nil)
    }

    func begin(_ purpose: Purpose, invitationDeadline: Duration? = nil) throws -> ConsoleReply {
        guard flows.count < 48 else { throw ConsoleError("Try again shortly.", 429) }
        let token = Data.entropy().web64
        let challenge: [UInt8]
        var options: [String: Any]
        switch purpose {
        case .owner, .add, .administrator:
            let handle: Data
            let name: String
            let keys: [ConsoleAccount.Key]
            switch purpose {
            case .administrator(let id):
                guard let admin = inviteAdmin?.admin, admin.id == id else { throw ConsoleError.denied }
                handle = admin.handle
                name = admin.name
                keys = []
            case .add(let sid, _):
                guard let id = member(sid), let bytes = account.handle(for: id) else {
                    throw ConsoleError.denied
                }
                handle = bytes
                name = account.name(for: id)
                keys = account.keys.filter { $0.member == id }
            default:
                handle = account.handle
                name = "Owner"
                keys = []
            }
            guard keys.count < 10 else { throw ConsoleError("Up to ten passkeys are supported.") }
            let opts = manager.beginRegistration(
                user: .init(id: Array(handle), name: name, displayName: name),
                timeout: .seconds(120), publicKeyCredentialParameters: [.init(alg: .algES256)],
                authenticatorSelection: .init(residentKey: .required, userVerification: .required))
            challenge = opts.challenge
            options =
                try JSONSerialization.jsonObject(with: JSONEncoder().encode(opts)) as? [String: Any] ?? [:]
            options["excludeCredentials"] = keys.map { ["id": $0.raw.web64, "type": "public-key"] }
        default:
            let opts = manager.beginAuthentication(timeout: .seconds(120), userVerification: .required)
            challenge = opts.challenge
            options =
                try JSONSerialization.jsonObject(with: JSONEncoder().encode(opts)) as? [String: Any] ?? [:]
        }
        // Claim the invitation once. The WebAuthn challenge cannot extend its lifetime.
        let limit = now() + .seconds(120)
        let expires = min(invitationDeadline ?? limit, limit)
        flows[token] = Flow(expires: expires, challenge: challenge, purpose: purpose, generation: generation)
        var reply = ConsoleReply.json(["options": options], purpose.isApproval ? 428 : 200)
        reply.set("ruru-flow", token)
        return reply
    }

    private struct Client: Decodable {
        let type: String
        let origin: String
        let crossOrigin: Bool?
        let topOrigin: String?
    }
    func verifyClient(_ bytes: [UInt8], registration: Bool) throws {
        let client = try JSONDecoder().decode(Client.self, from: Data(bytes))
        guard client.origin == origin, client.crossOrigin != true, client.topOrigin == nil,
            client.type == (registration ? "webauthn.create" : "webauthn.get")
        else { throw ConsoleError.denied }
    }

    func finish(_ req: ConsoleRequest, sid: String) async throws -> ConsoleReply {
        guard let token = req.cookie("__Host-ruru-flow"), let flow = flows.removeValue(forKey: token),
            verifying < 3
        else { throw ConsoleError.denied }
        verifying += 1
        defer { verifying -= 1 }
        var reply = ConsoleReply()
        reply.set("ruru-flow", "")
        let obj = try JSONSerialization.jsonObject(with: req.body) as? [String: Any]
        guard let id = obj?["id"] as? String, id == obj?["rawId"] as? String,
            (1...1364).contains(id.count)
        else { throw ConsoleError.denied }
        switch flow.purpose {
        case .owner, .add, .administrator:
            let input = try JSONDecoder().decode(RegistrationCredential.self, from: req.body)
            try verifyClient(input.attestationResponse.clientDataJSON, registration: true)
            guard Data(input.rawID).web64 == id, !input.rawID.isEmpty,
                Self.matchesAttestation(input.attestationResponse.attestationObject, raw: input.rawID)
            else { throw ConsoleError.denied }
            let result = try await manager.finishRegistration(
                challenge: flow.challenge, credentialCreationData: input,
                requireUserVerification: true, supportedPublicKeyAlgorithms: [.init(alg: .algES256)],
                confirmCredentialIDNotRegisteredYet: { _ in true })
            sweep()
            guard enabled, flow.generation == generation, flow.expires > now(),
                !account.keys.contains(where: { $0.raw == Data(input.rawID) })
            else { throw ConsoleError.denied }
            var key = ConsoleAccount.Key(
                name: "Owner", raw: Data(input.rawID),
                publicKey: Data(result.publicKey), counter: result.signCount)
            if case .administrator(let id) = flow.purpose {
                guard let inviteAdmin, inviteAdmin.admin.id == id, inviteAdmin.token == nil,
                    fullManagement, (account.admins ?? []).count < 7
                else { throw ConsoleError.denied }
                key.name = inviteAdmin.admin.name
                key.principal = id
                var draft = account
                draft.admins = (draft.admins ?? []) + [inviteAdmin.admin]
                draft.keys.append(key)
                try commit(draft)
                self.inviteAdmin = nil
                record("WebUI · Admin registered · " + inviteAdmin.admin.name)
            } else if case .add(let owner, let label) = flow.purpose {
                guard sid == owner, sessions[sid]?.csrf == req.headers["x-ruru-csrf"], sessions[sid] != nil
                else { throw ConsoleError.denied }
                guard let id = member(sid), account.keys.filter({ $0.member == id }).count < 10 else {
                    throw ConsoleError.denied
                }
                key.principal = id
                key.name = label
                var draft = account
                draft.keys.append(key)
                try commit(draft)
                record("WebUI · " + account.name(for: id) + " · Additional passkey registered.")
            } else {
                guard account.keys.isEmpty, pendingRoute == nil else { throw ConsoleError.denied }
                if addressTrial {
                    // A move still needs confirmation on the existing, authenticated origin.
                    let digits = String(Int.random(in: 100000...999999))
                    pendingRoute = (key, digits, now() + .seconds(120))
                    reply.body = try JSONEncoder().encode(["digits": digits])
                } else {
                    var draft = account
                    draft.keys.append(key)
                    try commit(draft)
                    invalidate()
                    record("WebUI · Owner passkey registered.")
                }
            }
        case .login, .approve:
            let input = try JSONDecoder().decode(AuthenticationCredential.self, from: req.body)
            try verifyClient(input.response.clientDataJSON, registration: false)
            guard Data(input.rawID).web64 == id,
                input.response.authenticatorData.count >= 37,
                input.response.authenticatorData[32] & 0x40 == 0,
                let index = account.keys.firstIndex(where: { $0.raw == Data(input.rawID) })
            else { throw ConsoleError.denied }
            let key = account.keys[index]
            guard let handle = account.handle(for: key.member), input.response.userHandle == Array(handle)
            else { throw ConsoleError.denied }
            let verified = try manager.finishAuthentication(
                credential: input, expectedChallenge: flow.challenge,
                credentialPublicKey: Array(key.publicKey), credentialCurrentSignCount: key.counter,
                requireUserVerification: true)
            var draft = account
            draft.keys[index].counter = verified.newSignCount
            draft.keys[index].lastUsed = Date()
            if case .approve(let owner, let digest) = flow.purpose {
                guard sid == owner, sessions[sid]?.csrf == req.headers["x-ruru-csrf"],
                    sessions[sid]?.key == key.ref
                else { throw ConsoleError.denied }
                try commit(draft)
                permits[sid] = (digest, flow.expires)
            } else {
                try commit(draft)
                sessions.removeValue(forKey: sid)
                let own = sessions.filter { member($0.key) == key.member }
                if own.count >= 16, let oldest = own.min(by: { $0.value.last < $1.value.last })?.key {
                    sessions.removeValue(forKey: oldest)
                }
                let fresh = Data.entropy().web64
                sessions[fresh] = Session(key: key.ref, start: now(), last: now())
                reply.set("ruru", fresh)
                record("WebUI · " + account.name(for: key.member) + " signed in · " + key.ref.prefix(8))
            }
        }
        return reply
    }

    // Only accept the definite-length, none-attestation envelope produced by browsers.
    // Bind the reported raw ID to the authenticator's credential ID before storing it.
    static func matchesAttestation(_ bytes: [UInt8], raw: [UInt8]) -> Bool {
        var i = 0
        func read(_ major: UInt8) -> [UInt8]? {
            guard i < bytes.count, bytes[i] >> 5 == major else { return nil }
            var n = Int(bytes[i] & 31)
            i += 1
            if n >= 24 {
                guard n <= 25, i + n - 23 <= bytes.count else { return nil }
                let width = n - 23
                n = 0
                for _ in 0..<width {
                    n = n * 256 + Int(bytes[i])
                    i += 1
                }
            }
            guard i + n <= bytes.count else { return nil }
            defer { i += n }
            return Array(bytes[i..<(i + n)])
        }
        guard bytes.first == 0xa3 else { return false }
        i = 1
        var seen = Set<String>()
        for _ in 0..<3 {
            guard let key = read(3), let field = String(bytes: key, encoding: .utf8),
                seen.insert(field).inserted
            else {
                return false
            }
            switch field {
            case "fmt": guard read(3) == Array("none".utf8) else { return false }
            case "attStmt":
                guard i < bytes.count, bytes[i] == 0xa0 else { return false }
                i += 1
            case "authData":
                guard let data = read(2), data.count > 55 + raw.count, data[32] & 0x45 == 0x45,
                    Int(data[53]) * 256 + Int(data[54]) == raw.count,
                    Array(data[55..<(55 + raw.count)]) == raw
                else { return false }
            default: return false
            }
        }
        return i == bytes.count
    }
}

extension ConsoleAuthority.Purpose {
    var isApproval: Bool {
        if case .approve = self { return true }
        return false
    }
}

/// Host-selected rollout limits apply to app mutations. The owner can always
/// inspect observations, verify backup passkeys and revoke browser sessions.
enum ConsoleScope: String, CaseIterable {
    case read, service, monitoring, full

    var title: String {
        switch self {
        case .read: "Read only"
        case .service: "One service"
        case .monitoring: "Services and monitoring"
        case .full: "Full management"
        }
    }

    func permits(_ c: ConsoleCommand, serviceID: String?) -> Bool {
        permits(action: c.action, target: c.target, serviceID: serviceID)
    }

    func permits(action: String, target: String, serviceID: String?) -> Bool {
        if self == .full { return true }
        switch action {
        case "adminEnd", "adminRemove", "adminCancel", "history", "keyAdd", "keyRemove", "keyRename",
            "logout", "logoutAll", "sessionEnd":
            return true
        case "pair", "advisory", "rename", "priority", "failover", "failback", "maintenance", "switch",
            "start", "stop",
            "edit",
            "icon", "forget", "revoke", "rotateNode", "rotate", "endGrace", "sharing", "shareApprove",
            "shareReject":
            return self == .monitoring || (self == .service && target == serviceID)
        case "approve", "replace", "reject", "cancelPair":
            return self == .monitoring || (self == .service && serviceID != nil)
        case "invite", "create", "removeService", "monitor", "testMonitor", "pauseCheck", "check",
            "removeCheck",
            "heartbeat", "discover", "resolve", "addLocal", "sites", "devices", "addDevice", "ack",
            "testAlert",
            "notifications", "discord", "ntfy", "clearDiscord", "clearNtfy", "alert":
            return self == .monitoring
        default: return false
        }
    }
}

struct ConsolePermission: Sendable {
    let scope: ConsoleScope
    let selectedService: String?
    let pairingTargets: Set<String>

    func permits(_ action: String, target: String) -> Bool {
        let pairing = ["approve", "replace", "reject", "cancelPair"].contains(action)
        let id = pairing && !pairingTargets.contains(target) ? nil : selectedService
        return scope.permits(action: action, target: target, serviceID: id)
    }
}
