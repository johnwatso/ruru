import SwiftUI
import WitnessKit

struct ConsoleSettings: View {
    @ObservedObject var host: ConsoleHost
    @State private var setup = false
    @State private var reset = false

    var body: some View {
        Section("WebUI access") {
            LabeledContent("Local listener", value: host.state)
            if let error = host.commandError { Text(error).foregroundStyle(.orange) }
            if host.state == "Listening", let url = URL(string: "https://" + host.hostname) {
                LabeledContent("HTTPS address") {
                    Link(url.absoluteString, destination: url)
                }
            }
            if host.enabled {
                Picker("Browser controls", selection: Binding(
                    get: { host.choice },
                    set: { run(["scope"] + $0.components(separatedBy: ":")) }
                )) {
                    ForEach(host.choices, id: \.0) { item in Text(item.1).tag(item.0) }
                }
            }
            HStack {
                Button(host.setupTitle) { setup = true }
                    .buttonStyle(.borderedProminent)
                if host.enabled { Button("Disable") { run(["disable"]) } }
            }.buttonStyle(.bordered)
        }
        .sheet(isPresented: $setup) { ConsoleSetup(host: host) }
        if host.enabled, host.count > 0 {
            Section("Administrators") {
                ConsoleNameEditor(host: host, member: "owner", role: "Owner", name: host.ownerName)
                ForEach(host.admins, id: \.id) { admin in
                    ConsoleNameEditor(host: host, member: admin.id, role: "Admin · \(admin.online) sessions", name: admin.name)
                }
                Text("Names appear in the WebUI and audit log. Invite or remove admins on the Users page in the browser.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        if !host.hostname.isEmpty {
            Section("Passkeys · \(host.count)") {
                Text("Manage passkeys and sessions in the WebUI. Resetting revokes all browser access for \(host.hostname).")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Reset Passkeys…", role: .destructive) { reset = true }
                    .confirmationDialog("Revoke all browser access for \(host.hostname)?", isPresented: $reset) {
                        Button("Reset and enrol again", role: .destructive) {
                            Task {
                                await host.command(["reset", host.hostname, String(host.port)])
                                if host.enabled && host.commandError == nil { setup = true }
                            }
                        }
                    } message: {
                        Text("This removes every administrator and passkey for this address and starts a new owner invitation.")
                    }
            }
        }
    }

    private func run(_ args: [String]) { Task { await host.command(args) } }
}

extension ConsoleHost {
    var setupTitle: String {
        if !enabled { return "Set Up WebUI…" }
        return count == 0 ? "Continue Setup…" : "Edit Address…"
    }
}

/// Use the most specific Cloudflare zone. Never reuse the client subdomain for management.
struct ConsoleAddressDraft {
    var manual = false
    var name = ""
    var domain = ""
    var subdomain = "manage"

    var hostname: String? {
        if manual { return WitnessInternetSetup.normalizedHostname(name) }
        guard !domain.isEmpty else { return nil }
        return WitnessInternetSetup.normalizedHostname(subdomain + "." + domain)
    }

    mutating func select(_ list: [CloudflareDomain], saved: String, client: String) {
        let current = saved.isEmpty ? client : saved
        let match = list.filter { current.hasSuffix("." + $0.name) }.max { $0.name.count < $1.name.count }
        domain = match?.name ?? list.first?.name ?? ""
        if let match, !saved.isEmpty {
            subdomain = String(saved.dropLast(match.name.count + 1))
            manual = false
        }
    }
}

/// A Sequoia adaptation of SwiftBot's onboarding panel. Only the active step scrolls.
struct ConsoleSetup: View {
    private enum Step: Int, CaseIterable {
        case address, route, passkey

        var title: String {
            switch self {
            case .address: "Web address"
            case .route: "Connection"
            case .passkey: "Owner passkey"
            }
        }
    }

    @EnvironmentObject private var model: WitnessAppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var host: ConsoleHost
    @State private var step = Step.address
    @State private var draft = ConsoleAddressDraft()
    @State private var port = ""
    @State private var domains: [CloudflareDomain] = []
    @State private var token = ""
    @State private var finding = false
    @State private var working = false
    @State private var problem: String?
    @State private var copied = false

    private var ready: Bool { host.count > 0 && host.state == "Listening" }
    private var valid: Bool {
        guard let address = draft.hostname, let number = Int(port) else { return false }
        return host.validAddress(address, port: number)
    }
    private var unchanged: Bool {
        host.state == "Listening" && draft.hostname == host.hostname && Int(port) == host.port
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch step {
                        case .address: addressPage
                        case .route: routePage
                        case .passkey: passkeyPage
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(32)
                    .disabled(working)
                }.id(step)
                VStack(alignment: .leading, spacing: 14) {
                    if let error = problem ?? host.commandError {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    }
                    Divider()
                    HStack(spacing: 10) { actions }
                        .buttonStyle(.bordered).controlSize(.large)
                }
                .padding(.horizontal, 32).padding(.bottom, 24)
            }
        }
        .frame(width: 810, height: 520)
        .background(WitnessGlassBackground())
        .tint(.ruruPurple)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: step)
        .interactiveDismissDisabled(working)
        .onAppear {
            draft.name = host.hostname
            draft.manual = !host.hostname.isEmpty
            port = String(host.port)
            if host.enabled && host.count == 0 && (host.state == "Listening" || host.state == "Starting") {
                step = .passkey
            }
            if !model.discoveredCloudflareDomains.isEmpty {
                selectDomains(model.discoveredCloudflareDomains)
            } else if step == .address && model.hasSavedCloudflareToken {
                findDomains()
            }
        }
        .onDisappear { token = "" }
        .onChange(of: host.invitation) { copied = false }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().scaledToFit().frame(width: 48, height: 48).accessibilityHidden(true)
                Text("WebUI").font(.title.bold())
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Step.allCases, id: \.self) { item in
                    let selected = step == item
                    let done = item.rawValue < step.rawValue || (item == .passkey && selected && ready)
                    let detail = switch item {
                    case .address: draft.hostname ?? "Choose a domain"
                    case .route: host.state == "Listening" && unchanged ? "Listening" : "Route HTTPS"
                    case .passkey: ready ? "Registered" : "Pair a browser"
                    }
                    if item != .address {
                        Rectangle().fill(.separator).frame(width: 1, height: 20)
                            .padding(.leading, 12).padding(.vertical, 5).accessibilityHidden(true)
                    }
                    HStack(spacing: 12) {
                        Image(systemName: done ? "checkmark.circle.fill" : "\(item.rawValue + 1).circle\(selected ? ".fill" : "")")
                            .font(.title2.weight(.medium)).frame(width: 24)
                            .foregroundStyle(done ? .green : selected ? Color.ruruPurple : .secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title).font(.headline)
                            Text(detail).font(.callout).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Step \(item.rawValue + 1) of 3, \(item.title), \(detail)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Spacer()
            Label("The WebUI uses its own address, separate from your apps.", systemImage: "lock.shield")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(26).frame(width: 232, alignment: .leading).background(.thinMaterial)
    }

    @ViewBuilder private var addressPage: some View {
        Text("Choose your WebUI address").font(.largeTitle.bold())
        Picker("Address provider", selection: $draft.manual) {
            Text("Cloudflare").tag(false)
            Text("Manual").tag(true)
        }.pickerStyle(.segmented).labelsHidden().disabled(finding)
        .onChange(of: draft.manual) { problem = nil }
        if draft.manual {
            Text("Enter the hostname of your dedicated HTTPS proxy.").foregroundStyle(.secondary)
            TextField("Management hostname", text: $draft.name, prompt: Text("manage.example.net"))
                .textFieldStyle(.roundedBorder)
        } else if domains.isEmpty {
            Text("Use a Cloudflare API token with Zone Read access to find your domains. Ruru uses it once and leaves DNS and tunnels unchanged.")
                .foregroundStyle(.secondary)
            SecureField("Cloudflare API token", text: $token)
                .textFieldStyle(.roundedBorder).disabled(finding)
            Link("Open Cloudflare API Tokens", destination: URL(string: "https://dash.cloudflare.com/profile/api-tokens")!)
        } else {
            Picker("Domain", selection: $draft.domain) {
                ForEach(domains) { Text($0.name).tag($0.name) }
            }
            LabeledContent("Subdomain") {
                TextField("Subdomain", text: $draft.subdomain)
                    .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 220)
            }
            Button("Use a different token") {
                domains = []
                draft.domain = ""
            }.buttonStyle(.link)
        }
        if draft.manual || !domains.isEmpty {
            if let address = draft.hostname, host.validHostname(address) {
                Label("https://\(address)", systemImage: "globe").font(.headline)
            } else {
                Text("Choose a valid hostname separate from the client address.").foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder private var routePage: some View {
        Text("Connect this Mac").font(.largeTitle.bold())
        Text("Use a dedicated HTTPS proxy or tunnel on this Mac. Configure it to forward the browser address to the local listener and preserve the Host header.")
            .foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 14) {
            Label("https://" + (draft.hostname ?? ""), systemImage: "globe")
            Divider()
            Label("http://127.0.0.1:" + port, systemImage: "desktopcomputer")
        }.font(.body.monospaced()).padding(16).consoleRowGroup()
        LabeledContent("Local port") {
            TextField("Local port", text: $port).labelsHidden().frame(width: 95).textFieldStyle(.roundedBorder)
        }
        if model.preview {
            Text("Preview only. The local listener stays off.").foregroundStyle(.secondary)
        } else if !valid {
            Text("Use an available port from 1024 to 65535, different from the client port.")
                .foregroundStyle(.orange)
        } else if host.enabled && !unchanged {
            Text("Changing the address ends open browser sessions. A new hostname requires its own passkeys.")
                .foregroundStyle(.orange)
        } else {
            Text("Ruru remembers the listener when it restarts. The proxy runs separately.")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var passkeyPage: some View {
        if host.state == "Starting" {
            ProgressView("Starting the WebUI…")
        } else if host.state != "Listening" {
            Label(host.state, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            Text("Go back to check the address and local port.")
        } else if ready {
            Label("Owner passkey registered", systemImage: "checkmark.circle.fill").font(.title.bold())
            Text("Sign in with your passkey. You can add a backup passkey in the browser under Settings → Passkeys.")
            openLink
            Text("Give this account a name so you can recognise it in the WebUI and audit log.")
                .foregroundStyle(.secondary)
            ConsoleNameEditor(host: host, member: "owner", role: "Owner", name: host.ownerName)
        } else if host.registering {
            Text("Finish in your browser").font(.largeTitle.bold())
            Text("Create the passkey on your device, then sign in with it. You don’t need to approve a code here.")
            HStack {
                ProgressView().controlSize(.small)
                Text("Waiting for the browser…").foregroundStyle(.secondary)
            }
            Button("Cancel pairing") { perform(["cancel"]) }
        } else {
            Text("Create your owner passkey").font(.largeTitle.bold())
            openLink
            if host.invitation.isEmpty {
                Text("Create a new single-use invitation on this Mac to start pairing.").foregroundStyle(.secondary)
                Button("New invitation") { perform(["invite"]) }.buttonStyle(.borderedProminent)
            } else {
                Text("Copy the invitation. Open the address above and choose **Set up with an invitation**. Paste the code and finish creating your passkey within 10 minutes.")
                HStack {
                    Button(copied ? "Copied" : "Copy invitation") {
                        model.copy(host.invitation)
                        copied = true
                    }.buttonStyle(.borderedProminent)
                    Button("Cancel invitation") { perform(["cancel"]) }
                }.controlSize(.large)
                Text("Keep this invitation private. The first person to use it can register as owner.").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var openLink: some View {
        if let url = URL(string: "https://" + host.hostname) {
            Link(destination: url) {
                Label(url.absoluteString, systemImage: "arrow.up.right.square")
            }.font(.headline)
        }
    }

    @ViewBuilder private var actions: some View {
        if step == .passkey && ready {
            Spacer()
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
        } else {
            Button(host.enabled ? "Finish Later" : "Cancel", role: .cancel) { dismiss() }
                .disabled(working)
            Spacer()
            if finding || working {
                ProgressView().controlSize(.small)
                Text(finding ? "Finding domains…" : "Working…").foregroundStyle(.secondary)
            } else {
                if step != .address {
                    Button("Back") {
                        problem = nil
                        step = step == .passkey ? .route : .address
                    }
                }
                if step == .address {
                    if !draft.manual && domains.isEmpty {
                        Button("Find My Domains", action: findDomains)
                            .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                            .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.hasSavedCloudflareToken)
                    } else {
                        Button("Continue") {
                            token = ""
                            problem = nil
                            step = .route
                        }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                        .disabled(draft.hostname.map { !host.validHostname($0) } ?? true)
                    }
                } else if step == .route {
                    Button(unchanged ? "Continue" : host.enabled ? "Apply Address" : "Enable WebUI") {
                        if unchanged { step = .passkey }
                        else if let address = draft.hostname { perform(["enable", address, port]) }
                    }.disabled(!valid || model.preview).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    private func perform(_ args: [String]) {
        working = true
        problem = nil
        Task {
            defer { working = false }
            let result = await host.command(args)
            if result == "Unavailable" {
                problem = "Ruru is busy. Try again in a moment."
            } else if args.first == "enable" && host.commandError == nil {
                if host.enabled { step = .passkey }
                else { problem = host.state }
            }
        }
    }

    private func findDomains() {
        finding = true
        problem = nil
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        token = ""
        Task {
            defer { finding = false }
            do { selectDomains(try await model.cloudflareDomains(tokenDraft: value)) }
            catch { problem = error.localizedDescription }
        }
    }

    private func selectDomains(_ list: [CloudflareDomain]) {
        domains = list
        draft.select(list, saved: host.hostname, client: model.configuration.tunnel.hostname)
    }
}

private struct ConsoleNameEditor: View {
    let host: ConsoleHost
    let member: String
    let role: String
    let name: String
    @State private var draft = ""
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        HStack {
            TextField(role, text: $draft)
            Button("Save") {
                saving = true
                Task {
                    defer { saving = false }
                    do {
                        try await host.renameMember(member, to: draft)
                        error = nil
                    } catch let failure {
                        error = (failure as? ConsoleError)?.message ?? "Could not save this name."
                    }
                }
            }.disabled(draft == name || saving)
        }
        .onChange(of: name, initial: true) {
            draft = name
            error = nil
        }
        if let error { Text(error).foregroundStyle(.orange) }
    }
}
