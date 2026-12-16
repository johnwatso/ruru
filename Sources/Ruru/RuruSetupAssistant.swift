import SwiftUI
import WitnessKit

/// Resume from the first missing requirement, using the current service evidence.
struct RuruSetupAssistant: View {
    enum Step: Int, CaseIterable {
        case address, service, ready
        var title: String {
            switch self {
            case .address: "Connect your Macs"
            case .service: "Add a service"
            case .ready: "Check protection"
            }
        }
    }

    @EnvironmentObject private var model: WitnessAppModel
    @State private var step: Step = .address
    @State private var started = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                Group {
                    switch step {
                    case .address:
                        VStack(alignment: .leading, spacing: 18) {
                            RuruSetupAddress(onSkip: { advance() })
                            DisclosureGroup("Startup and notifications") { RuruSetupFinish() }
                        }
                    case .service: RuruSetupService()
                    case .ready: RuruSetupReady()
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            if let problem { Text(problem).foregroundStyle(.red) }
            footer
        }
        .frame(width: 640, height: 600)
        .background(WitnessGlassBackground())
        .interactiveDismissDisabled()
        .onAppear {
            guard !started else { return }
            started = true
            step = resumeStep
        }
    }

    /// The first step that still needs doing.
    private var resumeStep: Step {
        let configuration = model.configuration
        guard !configuration.publicEndpoint.isEmpty || configuration.setup.localOnly else { return .address }
        return configuration.guardedServices.isEmpty ? .service : .ready
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Set Up Ruru").font(.title2.weight(.semibold))
                Text("Step \(step.rawValue + 1) of \(Step.allCases.count) · \(step.title)")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? Color.accentColor : Color.primary.opacity(0.15))
                        .frame(width: item == step ? 22 : 8, height: 8)
                }
            }
            .animation(.snappy, value: step)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
    }

    private var footer: some View {
        HStack {
            if step != .ready {
                Button("Finish Later") { model.showingSetup = false }
                    .help("Close the assistant. Overview shows what’s left.")
            }
            Spacer()
            if step != .address {
                Button("Back") { move(-1) }
            }
            if step == .ready {
                Button("Done") { finish(then: nil) }
                Button(model.configuration.services.isEmpty ? "Add Your First App" : "Open Services") { finish(then: .guarding) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            } else {
                Button(continueTitle) { advance() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(!canContinue)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
    }

    private var canContinue: Bool {
        step != .address || !model.configuration.publicEndpoint.isEmpty || model.configuration.setup.localOnly
    }

    private var continueTitle: String {
        step == .service && model.configuration.guardedServices.isEmpty ? "Skip for Now" : "Continue"
    }

    private func finish(then page: WitnessPage?) {
        Task {
            do { try await model.updateSetup { $0.completed = true } }
            catch { problem = error.localizedDescription; return }
            model.showingSetup = false
            if let page { model.selectedPage = page }
        }
    }

    private func advance() { move(1) }
    private func move(_ offset: Int) {
        guard let next = Step(rawValue: step.rawValue + offset) else { return }
        step = next
    }
}

// MARK: Steps

private struct RuruSetupAddress: View {
    @EnvironmentObject private var model: WitnessAppModel
    let onSkip: () -> Void
    @State private var manual = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let problem { Text(problem).foregroundStyle(.red) }
            Text("Keep this Mac available").font(.title3.weight(.semibold))
            Text("Ruru decides which Mac can run your service. Keep this Mac awake and reachable. Your apps need a service address, separate from browser access.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.state != .running {
                Button("Start Ruru") { Task { await model.start() } }.disabled(model.busy)
            }
            if !model.configuration.publicEndpoint.isEmpty {
                Text(model.configuration.publicEndpoint).textSelection(.enabled)
                Button("Test Connection") { Task { await model.inspectInternetAccess() } }
                    .disabled(model.transportDiagnosticsBusy)
                if let checks = model.transportDiagnostics {
                    Text("HTTPS check · " + checks.publicHealth.health.rawValue)
                }
            }
            if !model.configuration.tunnel.isConfigured {
                Button("Use an Existing HTTPS Address…") { manual = true }
                    .sheet(isPresented: $manual) { WitnessConnectionSettingsSheet(configuration: model.configuration) }
            }
            DisclosureGroup("Set Up Cloudflare") { RuruCloudflareConnect() }
            if model.configuration.publicEndpoint.isEmpty {
                Divider()
                HStack {
                    Text(model.configuration.setup.localOnly
                         ? "Testing on this Mac only. Other Macs can’t reach Ruru until you add an address."
                         : "Only testing on this Mac?")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    if !model.configuration.setup.localOnly {
                        Button("Skip — Local Testing Only") {
                            Task { do { try await model.updateSetup { $0.localOnly = true }; onSkip() } catch { problem = error.localizedDescription } }
                        }.buttonStyle(.link)
                    }
                }
            }
        }
    }
}

private struct RuruSetupFinish: View {
    @EnvironmentObject private var model: WitnessAppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Keep Ruru running").font(.title3.weight(.semibold))
            Text("Ruru only protects your servers while it’s running. These make sure it comes back after a restart, and tells you when something goes wrong.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Form {
                Toggle(isOn: Binding(get: { model.launchAtLogin }, set: { value in Task { await model.setLaunchAtLogin(value) } })) {
                    Text("Open Ruru at login")
                    Text("macOS may ask you to approve it in System Settings → General → Login Items.")
                }
                Toggle(isOn: preference(\.startAutomatically)) {
                    Text("Start the service when Ruru opens")
                }
                Toggle(isOn: alertPreference(\.notifications)) {
                    Text("Notify me about problems")
                    Text("A service going down, a failover, or Ruru itself having trouble.")
                }
            }
            .formStyle(.grouped).scrollDisabled(true).fixedSize(horizontal: false, vertical: true)
            Text("Also set this Mac to not sleep automatically while plugged in (System Settings → Energy). Everything here can be changed later in Settings.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { model.refreshLoginStatus() }
    }

    private func preference(_ keyPath: WritableKeyPath<WitnessConfiguration, Bool>) -> Binding<Bool> {
        Binding(get: { model.configuration[keyPath: keyPath] }, set: { value in
            var draft = model.configuration
            draft[keyPath: keyPath] = value
            Task { try? await model.saveConfiguration(draft) }
        })
    }

    private func alertPreference(_ keyPath: WritableKeyPath<RuruAlertPreferences, Bool>) -> Binding<Bool> {
        Binding(get: { model.configuration.alerts[keyPath: keyPath] }, set: { value in
            var draft = model.configuration
            draft.alerts[keyPath: keyPath] = value
            Task { try? await model.saveConfiguration(draft) }
        })
    }
}

private struct RuruSetupService: View {
    @EnvironmentObject private var model: WitnessAppModel
    @State private var adding = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Start on the Mac with your SwiftBot configuration").font(.title3.bold())
            Text("A single SwiftBot can run on its own. To add a backup Mac, pair your first Mac here and wait for it to receive permission.")
            if let service = model.configuration.guardedServices.first(where: { $0.kind == .swiftBot }) {
                Text(service.name).font(.headline)
                WitnessPairingPanel(service: service)
            } else {
                NewServiceInvitation()
            }
            Button("Add Another App…") { adding = true }
        }.sheet(isPresented: $adding) { WitnessAddServiceSheet() }
    }
}

private struct RuruSetupReady: View {
    @EnvironmentObject private var model: WitnessAppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if model.configuration.guardedServices.isEmpty {
                Text("No service added yet").font(.title3.bold())
                Text("Add a service when you’re ready to pair your first device.")
            }
            ForEach(model.configuration.guardedServices) { service in
                let screen = model.serviceScreen(service, summaryRevision: "")
                Text(service.name + " · " + screen.status).font(.title3.bold())
                Text(screen.summary)
                if screen.owner != nil && screen.available && !screen.protected && service.kind == .swiftBot {
                    Text("On the backup Mac, choose Join Service. Joining can replace its shared settings with those from your first Mac.")
                    WitnessPairingPanel(service: service)
                }
            }
            check(model.state == .running, "Ruru is running")
            check(model.launchAtLogin, "Opens at login")
            check(model.configuration.alerts.notifications || model.configuration.alerts.ntfy || model.discordConfigured, "Alerts are on")
        }
        .onAppear { model.refreshLoginStatus() }
    }

    private func check(_ done: Bool, _ text: String) -> some View {
        Label {
            Text(text).foregroundStyle(done ? .primary : .secondary)
        } icon: {
            Image(systemName: done ? "checkmark.circle.fill" : "minus.circle").foregroundStyle(done ? .green : .secondary)
        }
    }
}
