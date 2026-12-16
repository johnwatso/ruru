import CryptoKit
import SwiftUI
import WitnessKit

/// UserDefaults is thread-safe. Credentials are accessed only through sendable
/// closures so model tests can use disposable storage without touching Keychain.
struct ConsoleStorage: @unchecked Sendable {
    let preferences: UserDefaults
    let folder: URL
    let read: @Sendable (String) throws -> String?
    let save: @Sendable (String, String) throws -> Void
    let delete: @Sendable (String) throws -> Void

    static let preview = Self(
        preferences: UserDefaults(suiteName: "ruru.preview." + UUID().uuidString)!,
        folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
        read: { _ in nil }, save: { _, _ in throw ConsoleError.denied },
        delete: { _ in throw ConsoleError.denied })

    static let live = Self(
        preferences: .standard,
        folder: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ruru-control"),
        read: { try WitnessKeychain.read($0) }, save: { try WitnessKeychain.save($0, account: $1) },
        delete: { try WitnessKeychain.delete($0) })

    func store(_ data: Data, key: String) throws {
        let incoming = try JSONDecoder().decode(ConsoleAccount.self, from: data)
        if let current = try read(key) {
            let prior = try ConsoleAccount.load(Data(current.utf8), host: incoming.host)
            guard prior.handle == incoming.handle else { throw ConsoleError.denied }
        } else if preferences.bool(forKey: key) {
            throw ConsoleError.denied
        }
        try save(String(decoding: data, as: UTF8.self), key)
        preferences.set(true, forKey: key)
    }
}

@MainActor
final class ConsoleHost: ObservableObject {
    @Published private(set) var state = "Disabled"
    @Published private(set) var invitation = ""
    @Published private(set) var digits = ""
    @Published private(set) var count = 0
    @Published private(set) var hostname = ""
    @Published private(set) var port = 38991
    private weak var model: WitnessAppModel?
    weak var updater: AppUpdater?
    let discovery = LocalSuggestions()
    var discoveryExpires: ContinuousClock.Instant?
    var sites = [UniFiReader.Item]()
    var devices = [UniFiReader.Item]()
    var unifiConsole = ""
    var siteID: UUID?
    var moves = [String: (node: String, start: ContinuousClock.Instant)]()
    struct Trial {
        let id: UUID
        let name: String
        let port: Int
        let server: ManagementHTTP
        let auth: ConsoleAuthority
        let expires: ContinuousClock.Instant
        var digits: String?
        var bound = false
    }
    private(set) var trial: Trial?
    private var listener: ManagementHTTP?
    private var authority: ConsoleAuthority?
    private var watch: Task<Void, Never>?
    private var changing = false
    private let storage: ConsoleStorage
    private var prefs: UserDefaults { storage.preferences }
    private var folder: URL { storage.folder }
    let journal: ConsoleAudit
    @Published private(set) var admins: [ConsoleIdentity.Person] = []

    init(storage: ConsoleStorage = .live) {
        self.storage = storage
        journal = ConsoleAudit(
            history: storage.preferences.stringArray(forKey: "management.history") ?? []
        ) {
            storage.preferences.set($0, forKey: "management.history")
        }
    }
    func recordLocal(_ action: String, target: String? = nil) {
        guard live else { return }
        let ref = target.map { " · target " + ConsoleAudit.reference($0) } ?? ""
        journal.record((ConsoleAudit.browser ?? "Ruru Mac") + " · " + action + ref)
    }
    @Published private(set) var scope = ConsoleScope.read
    @Published private(set) var serviceID: String?
    var services: [GuardedService] { model?.configuration.guardedServices ?? [] }
    var choices: [(String, String)] {
        [("read", "Read only")] + services.map { ("service:" + $0.id, "Only " + $0.name) } + [
            ("monitoring", ConsoleScope.monitoring.title), ("full", ConsoleScope.full.title),
        ]
    }
    var choice: String { scope == .service ? "service:" + (serviceID ?? "") : scope.rawValue }
    private var live = false
    var enabled: Bool { listener != nil }
    func reservesClientRoute(_ address: String, port clientPort: Int) -> Bool {
        guard enabled else { return false }
        if clientPort == port || clientPort == trial?.port { return true }
        guard
            let name = WitnessInternetSetup.normalizedHostname(address)
                ?? URL(string: address)?.host?.lowercased()
        else { return false }
        return name == hostname || name == trial?.name
    }

    private func resetAccessScope() {
        scope = .read
        serviceID = nil
        prefs.set(scope.rawValue, forKey: "management.scope")
        prefs.removeObject(forKey: "management.service")
        includeAlertLinks = false
    }

    var includeAlertLinks: Bool {
        get { prefs.bool(forKey: "management.notificationLinks") }
        set { prefs.set(newValue, forKey: "management.notificationLinks") }
    }
    var status: String {
        "\(state) · \(hostname) · 127.0.0.1:\(port) · \(count) passkeys · \(scope.title)"
    }

    func attach(_ model: WitnessAppModel) {
        self.model = model
        scope = ConsoleScope(rawValue: prefs.string(forKey: "management.scope") ?? "") ?? .read
        serviceID = prefs.string(forKey: "management.service")
        live = true
        hostname = prefs.string(forKey: "management.host") ?? ""
        if prefs.integer(forKey: "management.port") > 0 {
            port = prefs.integer(forKey: "management.port")
        }
        watch = Task { [weak self] in
            guard let self else { return }
            if prefs.bool(forKey: "management.enabled") {
                _ = await command(["resume", hostname, String(port)])
            }
            while !Task.isCancelled {
                await poll()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func shutdown() async {
        live = false
        watch?.cancel()
        watch = nil
        await stopListener()
    }

    private func stopListener() async {
        await discardTrial()
        discovery.stop()
        discoveryExpires = nil
        sites = []
        devices = []
        let old = authority
        authority = nil
        listener?.stop()
        listener = nil
        invitation = ""
        digits = ""
        count = 0
        admins = []
        state = "Disabled"
        await old?.close()
    }

    private func validate(_ name: String, _ number: Int, resuming: Bool = false) throws {
        if !resuming, model?.clientRouteBusy == true {
            throw ConsoleError("Wait for the current host operation to finish.")
        }
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        guard let model, name.count <= 253, labels.count >= 2, labels.last?.first?.isLetter == true,
            labels.allSatisfy({
                (1...63).contains($0.count) && $0.first != "-" && $0.last != "-"
                    && $0.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") })
            }),
            name != URL(string: model.configuration.publicEndpoint)?.host?.lowercased(),
            name != WitnessInternetSetup.normalizedHostname(model.configuration.publicEndpoint),
            (1024...65535).contains(number), number != model.configuration.port
        else {
            throw ConsoleError("Use a separate DNS hostname and an unused port from 1024 to 65535.")
        }
    }

    private func listen(_ name: String, _ number: Int, reset: Bool, resume: Bool) async throws {
        try validate(name, number, resuming: resume)
        guard let model else { throw ConsoleError.denied }
        let key = "management.v1." + name
        var record = ConsoleAccount(host: name)
        if reset {
            await stopListener()
            try storage.delete(key)
            prefs.set(false, forKey: key)
            recordLocal("Reset WebUI accounts")
            model.notifyConsoleReset()
        } else if let text = try storage.read(key) {
            record = try ConsoleAccount.load(Data(text.utf8), host: name)
        } else if resume || prefs.bool(forKey: key) {
            throw ConsoleError("Passkey store missing. Use an explicit host reset.")
        }
        await stopListener()
        if let current = try storage.read(key) {
            record = try ConsoleAccount.load(Data(current.utf8), host: name)
        } else if !record.keys.isEmpty {
            throw ConsoleError.denied
        }
        let actions = ConsoleActions(
            render: { [weak model] page, id, user in
                model?.renderConsole(page, id, user) ?? ""
            },
            execute: { [weak model] command in
                guard let model else { throw ConsoleError.denied }
                return try await model.executeConsole(command)
            })
        let auth = ConsoleAuthority(
            account: record, actions: actions,
            save: { [storage] data in try storage.store(data, key: key) },
            journal: journal)
        await auth.setFullManagement(!reset && name == hostname && scope == .full)
        guard live else { throw ConsoleError.denied }
        let server = try ManagementHTTP(port: UInt16(number)) { request in await auth.handle(request) }
        if reset || name != hostname { resetAccessScope() }
        hostname = name
        port = number
        listener = server
        authority = auth
        count = record.keys.count
        prefs.set(name, forKey: "management.host")
        prefs.set(number, forKey: "management.port")
        prefs.set(true, forKey: "management.enabled")
        state = "Starting"
        server.start { [weak self, weak server] bound in
            Task { @MainActor in
                guard let self, let server, self.listener === server else { return }
                self.state = bound == nil ? "Unable to bind port" : "Listening"
            }
        }
        if record.keys.isEmpty { invitation = try await auth.invite() }
    }

    func stage(_ name: String, _ number: Int) async throws -> ConsoleResult {
        try validate(name, number)
        let key = "management.v1." + name
        guard live, !changing, trial == nil, name != hostname, number != port,
            !prefs.bool(forKey: key), try storage.read(key) == nil
        else {
            throw ConsoleError("Use an unused management name and a different loopback port.")
        }
        changing = true
        defer { changing = false }
        let id = UUID()
        let actions = ConsoleActions(
            render: { [weak self] page, service, user in
                guard let self else { return "" }
                if self.hostname == name { return self.model?.renderConsole(page, service, user) ?? "" }
                return "<main><div class=title><h1>Confirm new address</h1></div>"
                    + UI.panel(
                        name,
                        "<p>You signed in with a passkey at the new address. Switching closes all sessions on the old address.</p>"
                            + UI.form(
                                "activateRoute", "Use this address", id.uuidString, "", "",
                                "End access on the previous hostname?", css: "primary")) + "</main>"
            },
            execute: { [weak self] command in
                guard let self, let model = self.model, self.live else { throw ConsoleError.denied }
                if self.hostname == name { return try await model.executeConsole(command) }
                guard command.action == "activateRoute", command.target == id.uuidString else {
                    throw ConsoleError.denied
                }
                return try await self.promote(id)
            })
        let auth = ConsoleAuthority(
            account: .init(host: name), actions: actions, save: { _ in },
            journal: journal)
        let invitation = try await auth.invite()
        guard live else { throw ConsoleError.denied }
        let server = try ManagementHTTP(port: UInt16(number)) { req in await auth.handle(req) }
        trial = Trial(
            id: id, name: name, port: number, server: server, auth: auth,
            expires: .now.advanced(by: .seconds(600)))
        server.start { [weak self] port in
            Task { @MainActor in
                guard let self, self.trial?.id == id else { return }
                if port == nil { await self.discardTrial() } else { self.trial?.bound = true }
            }
        }
        return .init(
            message: "Enter at https://\(name) within five minutes. Approve matching digits here.",
            secret: invitation)
    }

    func approveTrial(_ command: ConsoleCommand) async throws {
        guard let t = trial, t.id.uuidString == command.target, t.digits == command.revision,
            t.bound, t.expires > .now
        else { throw ConsoleError.conflict }
        try await t.auth.approve(command.revision)
    }

    private func promote(_ id: UUID) async throws -> ConsoleResult {
        guard live, !changing, let t = trial, t.id == id, t.bound, t.expires > .now else {
            throw ConsoleError.conflict
        }
        changing = true
        defer { changing = false }
        try validate(t.name, t.port)
        let key = "management.v1." + t.name
        try await t.auth.makePermanent { [storage] data in try storage.store(data, key: key) }
        guard live, trial?.id == id else { throw ConsoleError.conflict }
        let previous = authority
        listener?.stop()
        listener = t.server
        authority = t.auth
        trial = nil
        hostname = t.name
        port = t.port
        prefs.set(hostname, forKey: "management.host")
        prefs.set(port, forKey: "management.port")
        state = "Listening"
        await previous?.close()
        await t.auth.setFullManagement(scope == .full)
        return .init(message: "Management moved. Add a backup passkey for this address.")
    }

    func discardTrial() async {
        let old = trial
        trial = nil
        old?.server.stop()
        await old?.auth.close()
    }

    @discardableResult
    func command(_ args: [String]) async -> String {
        guard live, !changing else { return "Unavailable" }
        changing = true
        defer { changing = false }
        do {
            switch args.first {
            case "status": return status + (digits.isEmpty ? "" : " · Compare " + digits)
            case "scope":
                guard args.count >= 2, let value = ConsoleScope(rawValue: args[1]) else {
                    return "Unknown rollout stage"
                }
                var id: String?
                if value == .service {
                    guard args.count == 3,
                        let s = services.first(where: { $0.id == args[2] || $0.clusterID == args[2] })
                    else { return "Unknown service" }
                    id = s.id
                }
                prefs.set(id, forKey: "management.service")
                prefs.set(value.rawValue, forKey: "management.scope")
                await authority?.setFullManagement(value == .full)
                scope = value
                recordLocal("WebUI permissions · " + value.title)
                serviceID = id
                await discardTrial()
            case "enable", "resume", "reset":
                guard args.count == 3, let n = Int(args[2]) else { throw ConsoleError() }
                try await listen(
                    args[1].lowercased(), n, reset: args[0] == "reset", resume: args[0] == "resume")
                recordLocal("WebUI listener enabled · " + scope.title)
                return status + (invitation.isEmpty ? "" : "\nInvitation " + invitation)
            case "disable":
                recordLocal("WebUI disabled")
                prefs.set(false, forKey: "management.enabled")
                await stopListener()
            case "invite":
                guard let authority else { throw ConsoleError() }
                invitation = try await authority.invite()
                return "Invitation " + invitation
            case "approve":
                guard let authority, args.count == 2 else { throw ConsoleError() }
                try await authority.approve(args[1])
                digits = ""
                count = 1
            case "cancel":
                await authority?.cancel()
                digits = ""
                invitation = ""
            default: throw ConsoleError()
            }
            return status
        } catch {
            state = (error as? ConsoleError)?.message ?? "Access locked. Check the Keychain and hostname."
            return state
        }
    }

    // Same-user control only. No proxy, TCP endpoint, service bearer or second authority.
    private func poll() async {
        guard !changing else { return }
        if let t = trial {
            if t.expires <= .now {
                await discardTrial()
            } else {
                let pending = await t.auth.status()
                if trial?.id == t.id { trial?.digits = pending.digits }
            }
        }
        if let authority {
            let result = await authority.status()
            let directory = await authority.directory()
            if authority === self.authority {
                if !result.accepting {
                    await stopListener()
                    state = "Access locked. Check the Keychain."
                    return
                }
                if !result.waiting && !invitation.isEmpty { invitation = "" }
                if admins != directory { admins = directory }
                if count != result.count { count = result.count }
                if digits != (result.digits ?? "") { digits = result.digits ?? "" }
            }
        }
        let fm = FileManager.default
        let request = folder.appendingPathComponent("request")
        guard fm.fileExists(atPath: request.path) else { return }
        do {
            for url in [folder, request] {
                let a = try fm.attributesOfItem(atPath: url.path)
                guard a[.ownerAccountID] as? UInt32 == getuid(),
                    a[.type] as? FileAttributeType == (url == folder ? .typeDirectory : .typeRegular),
                    let mode = a[.posixPermissions] as? Int, mode & 0o077 == 0
                else { return }
            }
            let attrs = try fm.attributesOfItem(atPath: request.path)
            guard let size = attrs[.size] as? Int, size <= 1024 else { return }
            let parts = try JSONDecoder().decode([String].self, from: Data(contentsOf: request))
            try fm.removeItem(at: request)
            guard let ref = parts.first, UUID(uuidString: ref) != nil,
                let time = attrs[.modificationDate] as? Date,
                abs(time.timeIntervalSinceNow) < 8
            else { return }
            let result = await command(Array(parts.dropFirst()))
            let reply = folder.appendingPathComponent(ref)
            try Data(result.utf8).write(to: reply, options: .withoutOverwriting)
            try? await Task.sleep(for: .milliseconds(300))
            try? fm.removeItem(at: reply)
        } catch { return }
    }
}

struct ConsoleSettings: View {
    @ObservedObject var host: ConsoleHost
    @State private var name = ""
    @State private var port = ""
    @State private var reset = false
    var body: some View {
        Section("WebUI access · \(host.state)") {
            Text(
                "Forward a separate HTTPS hostname to this Mac’s loopback port. Keep the client address separate."
            )
            .font(.callout).foregroundStyle(.secondary)
            TextField("Management hostname", text: $name, prompt: Text("manage.example.net"))
            TextField("Loopback port", text: $port)
            Picker(
                "Browser controls",
                selection: Binding(
                    get: { host.choice },
                    set: { value in
                        run(["scope"] + value.components(separatedBy: ":"))
                    })
            ) {
                ForEach(host.choices, id: \.0) { item in Text(item.1).tag(item.0) }
            }
            HStack {
                Button(host.enabled ? "Apply" : "Enable WebUI") { run(["enable", name, port]) }
                if host.enabled { Button("Disable") { run(["disable"]) } }
                Spacer()
                Button("Reset Passkeys…", role: .destructive) { reset = true }
            }
        }
        .onAppear {
            name = host.hostname
            port = String(host.port)
        }
        .confirmationDialog("Revoke all browser access for \(name)?", isPresented: $reset) {
            Button("Reset and enrol again", role: .destructive) { run(["reset", name, port]) }
        }
        if host.enabled {
            if host.count > 0 {
                Section("Administrators") {
                    LabeledContent("Owner", value: "Account recovery on this Mac")
                    ForEach(host.admins, id: \.id) { admin in
                        LabeledContent(admin.name, value: "Admin · \(admin.online) sessions")
                    }
                    if let url = URL(string: "https://" + host.hostname) {
                        Link("Manage people in the WebUI ↗", destination: url)
                    }
                    Text(
                        "Open Remote Access as Owner to invite or remove people. Full management lets everyone change server settings, pair devices and restore backups."
                    ).font(.callout).foregroundStyle(.secondary)
                }
            }
            Section("Passkeys · \(host.count)") {
                if !host.digits.isEmpty {
                    Text("Approve only if the browser shows \(host.digits).")
                    Button("Approve \(host.digits)") { run(["approve", host.digits]) }
                    Button("Reject") { run(["cancel"]) }
                } else if !host.invitation.isEmpty {
                    Text("Enter this invitation at https://\(host.hostname) within five minutes.")
                    Text(host.invitation).monospaced().textSelection(.enabled)
                    Button("Cancel invitation") { run(["cancel"]) }
                } else if host.count == 0 {
                    Button("New invitation") { run(["invite"]) }
                } else {
                    Text("Manage passkeys and sessions at https://\(host.hostname).").textSelection(.enabled)
                }
            }
        }
    }
    private func run(_ args: [String]) { Task { await host.command(args) } }
}

#if CONSOLE_TESTS
    extension ConsoleHost {
        func permitFixtureService(_ id: String, full: Bool = false) {
            precondition(!live)
            serviceID = id
            scope = full ? .full : .service
        }
    }
#endif
