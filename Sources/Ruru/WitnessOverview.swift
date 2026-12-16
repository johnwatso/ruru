import AppKit
import SwiftUI
import WitnessKit

struct WitnessOverview: View {
    @EnvironmentObject private var model: WitnessAppModel
    @Environment(\.openSettings) private var openSettings
    let onNavigate: (WitnessPage) -> Void
    @State private var showingStorageSetup = false
    private let host = RuruHostInfo.current

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ConsolePageHeader(title: "Overview", subtitle: "") {
                    if model.configuration.setup.completed {
                        Button("Run Setup Assistant…") { model.showingSetup = true }
                    }
                }
                let blockers = model.attentionItems.filter { $0.tier == .authority }
                let issues = model.overviewAttention.items
                if !blockers.isEmpty || !issues.isEmpty {
                    ConsoleSection("Needs attention") {
                        ForEach(blockers) { item in
                            ConsoleSettingRow(title: item.title, subtitle: item.detail) {
                                Button(item.actionTitle) { perform(item.action) }.disabled(model.busy)
                            }
                        }
                        ForEach(issues) { item in
                            ConsoleSettingRow(title: item.title, subtitle: item.detail) {
                                Button(item.page == .coordination ? "Sharing" : item.page.rawValue) {
                                    if let request = model.pairingRequests.first(where: { item.id == "pairing:" + $0.id }) {
                                        model.pendingGuardedServiceID = model.service(for: request.clusterID)?.id
                                    }
                                    if let request = model.coordinationEnrollments.first(where: { item.id == "sharing:" + $0.id.uuidString }) {
                                        model.pendingCoordinationServiceID = model.service(for: request.clusterID)?.id
                                    }
                                    onNavigate(item.page)
                                }
                            }
                        }
                    }
                }
                ConsoleSection("Services") {
                    if model.configuration.guardedServices.isEmpty {
                        ConsoleSettingRow(title: "Add your first service", subtitle: "Choose which app Ruru should guard.") {
                            Button("Services") { onNavigate(.guarding) }.buttonStyle(.borderedProminent)
                        }
                    }
                    ForEach(model.configuration.guardedServices) { service in
                        let view = model.serviceScreen(service, summaryRevision: "")
                        Button {
                            model.pendingGuardedServiceID = service.id
                            onNavigate(.guarding)
                        } label: {
                            HStack(spacing: 14) {
                                WitnessGuardedServiceIcon(service: service)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(service.name).font(.headline)
                                    Text(view.summary).font(.callout).foregroundStyle(.secondary)
                                }
                                Spacer()
                                WitnessStatusBadge(text: view.status, health: view.health)
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }.padding(.vertical, 8).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
                if !model.configuration.monitorTargets.isEmpty {
                    ConsoleSettingRow(title: "Monitors", subtitle: model.monitoringSummary) {
                        Button("View Checks") { onNavigate(.monitoring) }
                    }.consoleRowGroup()
                }
                recentActivity
                ConsoleSettingRow(title: host.computerName, subtitle: "Ruru · " + model.statusText) {
                    Button("Settings…") { showSettings() }
                }
            }
            .padding(.horizontal, 36).padding(.top, 32).padding(.bottom, 40)
            .frame(maxWidth: 1120, alignment: .leading).frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showingStorageSetup) { WitnessLegacyStorageSetupSheet().environmentObject(model) }
    }

    private func perform(_ action: WitnessAppModel.Attention.Action) {
        switch action {
        case .continueSetup: model.showingSetup = true
        case .start: Task { await model.start() }
        case .setupStorage: showingStorageSetup = true
        case .page(let page): onNavigate(page)
        }
    }

    private func showSettings() {
        NSApplication.shared.activate()
        openSettings()
    }

    private var recentActivity: some View {
        ConsoleSection(title: "Recent Activity", padding: 18, accessory: {
            Button("View All") { model.activityCluster = nil; onNavigate(.activity) }.buttonStyle(.borderless).foregroundStyle(Color.accentColor)
        }, content: {
            let items = model.activityFeed(limit: 3)
            if items.isEmpty {
                ConsoleEmptyState(symbol: "clock", title: "Nothing yet", detail: "Ownership changes and server reports appear here as your servers connect.")
            } else {
                ActivityFeedList(items: items)
            }
        })
    }
}

extension ConsoleService {
    var health: WitnessHealth {
        if protected { return .healthy }
        if !available || !running { return .inactive }
        return managed ? .warning : .inactive
    }

    var summary: String {
        guard available else { return "Waiting for a fresh update from Ruru." }
        guard running else { return remaining > 0 ? "The last permission is expiring." : "All renewals are paused." }
        let active = owner.map { "\($0.name) is active." } ?? "No active owner."
        guard managed else { return active }
        guard let standby else { return active + " No standby in the priority list." }
        return active + " " + (standby.ready ? "\(standby.name) is ready to take over." : "\(standby.name) · \(standby.reason)")
    }
}

/// Read-only facts about this Mac and build, shown in Settings → General.
struct RuruHostInfo {
    let computerName: String
    let architecture: String
    let memory: String
    let operatingSystem: String
    let version: String
    let build: String

    static let current: Self = {
        #if arch(arm64)
        let architecture = "Apple silicon (arm64)"
        #else
        let architecture = "Intel (x86_64)"
        #endif
        let info = Bundle.main.infoDictionary ?? [:]
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return Self(computerName: Host.current().localizedName ?? ProcessInfo.processInfo.hostName,
                    architecture: architecture,
                    memory: ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory),
                    operatingSystem: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
                    version: info["CFBundleShortVersionString"] as? String ?? "—",
                    build: info["CFBundleVersion"] as? String ?? "—")
    }()
}
