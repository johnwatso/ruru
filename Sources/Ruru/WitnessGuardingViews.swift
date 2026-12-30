import SwiftUI
import WitnessKit

struct WitnessGuardingPage: View {
    @EnvironmentObject private var model: WitnessAppModel
    @State private var selectedID: String?
    @State private var adding = false
    @State private var inviting = false

    private var selected: GuardedService? { model.configuration.guardedServices.first { $0.id == selectedID } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if !model.configuration.setup.completed || model.overviewAttention.items.contains(where: { $0.page != .guarding && $0.page != .coordination }) || model.state != .running || model.isRecovering {
                    Button("Review setup and issues in Overview", systemImage: "exclamationmark.circle") { model.selectedPage = .overview }
                        .buttonStyle(.link)
                }
                if let selected {
                    WitnessGuardedServiceDetails(service: selected) { selectedID = nil }.id(selected.id)
                } else {
                    ConsolePageHeader(title: "Services", subtitle: "Choose an app to review ownership and failover.")
                    if model.pairingCodes.contains(where: { $0.createsService }) || model.pairingRequests.contains(where: { $0.proposedService != nil }) {
                        NewServiceInvitation()
                    }
                    if model.legacyStorageNeedsReplacement { WitnessLegacyStorageNotice() }
                    WitnessGuardedServicesSummary { selectedID = $0.id }
                    Label("Each service has its own ownership group and connection details.", systemImage: "checkmark.shield")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 36).padding(.top, 32).padding(.bottom, 40)
                .frame(maxWidth: 1120, alignment: .leading).frame(maxWidth: .infinity)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Button("All Services") { selectedID = nil }
                        ForEach(model.configuration.guardedServices) { item in
                            Button(item.name) { selectedID = item.id }
                        }
                    } label: { Label("Services", systemImage: "square.stack") }.fixedSize()
                    Menu("Add Service", systemImage: "plus") {
                        Button("SwiftBot…") { inviting = true }
                        Button("Other App…") { adding = true }
                    }.fixedSize().disabled(model.busy || model.internetBusy || model.configuration.guardedServices.count >= 32)
            }
        }
        .sheet(isPresented: $inviting) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Add SwiftBot").font(.title.bold())
                ScrollView { NewServiceInvitation() }
                HStack { Spacer(); Button("Done") { inviting = false; selectedID = nil }.keyboardShortcut(.defaultAction) }
            }.padding(24).frame(width: 540, height: 390)
        }
        .sheet(isPresented: $adding) { WitnessAddServiceSheet().environmentObject(model) }
        .onAppear {
            guard let id = model.pendingGuardedServiceID else {
                if model.configuration.guardedServices.count == 1, !model.pairingRequests.contains(where: { $0.proposedService != nil }), !model.pairingCodes.contains(where: { $0.createsService }) { selectedID = model.configuration.guardedServices.first?.id }
                return
            }
            model.pendingGuardedServiceID = nil
            if model.configuration.guardedServices.contains(where: { $0.id == id }) { selectedID = id }
        }
    }
}

struct NewServiceInvitation: View {
    @EnvironmentObject private var model: WitnessAppModel
    @State private var problem: String?

    var body: some View {
        let requests = model.pairingRequests.filter { $0.proposedService != nil && model.service(for: $0.clusterID) == nil }
        let codes = model.pairingCodes.filter(\.createsService)
        VStack(alignment: .leading, spacing: 14) {
            if requests.isEmpty && codes.isEmpty {
                Text("Create an invitation for the first Mac. In SwiftBot, choose Create Service and paste the invitation. Compare the digits before approving.")
                Button("Invite SwiftBot") {
                    Task {
                        do { try await model.inviteNewService(); problem = nil }
                        catch { problem = error.localizedDescription }
                    }
                }.disabled(model.busy || model.state != .running).buttonStyle(.borderedProminent)
                if model.state != .running { Text("Start Ruru to invite SwiftBot.") }
            }
            ForEach(requests.isEmpty ? codes : [], id: \.code) { code in
                let invite = (model.configuration.publicEndpoint + " " + code.code).trimmingCharacters(in: .whitespaces)
                Text("In SwiftBot, choose Create Service. Paste this invitation within \(Int(ceil(code.expiresIn / 60))) min.")
                Text(invite).monospaced().textSelection(.enabled)
                HStack {
                    Button("Copy Invitation") { model.copy(invite) }
                    Button("Cancel Invitation") { Task { await model.cancelPairingCode(code.code) } }
                }
            }
            ForEach(requests) { request in
                Text("Create \(request.proposedService ?? "service") for \(request.nodeName ?? "this Mac")?").font(.headline)
                Text(request.nodeID).font(.callout.monospaced()).textSelection(.enabled)
                Text("Verify \(request.verification) in SwiftBot · \(Int(request.age))s ago").font(.headline)
                Text(request.transferKey == nil ? "Allows service access." : "Allows service access, encrypted configuration and bot credentials.")
                HStack {
                    Button("Reject") { Task { await model.rejectPairing(request) } }
                    Button("Create & Pair") {
                        Task {
                            do { try await model.approveNewService(request); problem = nil }
                            catch { problem = error.localizedDescription }
                        }
                    }.disabled(model.busy).buttonStyle(.borderedProminent)
                }
            }
            if let problem { Text(problem).foregroundStyle(.orange) }
        }.padding(16).consoleSurface()
    }
}

struct WitnessGuardedServicesSummary: View {
    @EnvironmentObject private var model: WitnessAppModel
    let onOpen: (GuardedService) -> Void
    var body: some View {
        ConsoleSection(title: "Your Services", accessory: {
            Text(model.guardingSummary)
        }, content: {
            VStack(spacing: 0) {
                if model.configuration.guardedServices.isEmpty {
                    ConsoleEmptyState(symbol: "checkmark.shield", title: "No guarded services",
                                      detail: "Use Add Service in Services to connect an app. Removed services cannot acquire or renew ownership.")
                }
                ForEach(model.configuration.guardedServices) { service in
                    let screen = model.serviceScreen(service, summaryRevision: "")
                    Button { onOpen(service) } label: {
                        HStack(spacing: 14) {
                            WitnessGuardedServiceIcon(service: service, active: model.guardHealth(for: service.clusterID) == .healthy)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(service.name).font(.headline)
                                Text(screen.summary)
                                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            WitnessStatusBadge(text: screen.status, health: screen.health)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }.padding(16).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityHint("Shows service ownership and known servers")
                    if service.id != model.configuration.guardedServices.last?.id { Divider().padding(.leading, 64) }
                }
            }.consoleRowGroup()
        })
    }
}

struct WitnessGuardedServiceIcon: View {
    @EnvironmentObject private var model: WitnessAppModel
    let service: GuardedService
    var active = true
    var size: CGFloat = 42

    var body: some View {
        if let custom = model.serviceIcons[service.id] {
            Image(nsImage: custom).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
                .saturation(active ? 1 : 0).opacity(active ? 1 : 0.55)
                .accessibilityHidden(true)
        } else if let asset = service.brandAsset {
            Image(asset).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size).accessibilityHidden(true)
        } else {
            ConsoleIconTile(symbol: service.symbol, active: active, size: size)
        }
    }
}

private struct WitnessGuardedServiceDetails: View {
    @EnvironmentObject private var model: WitnessAppModel
    let service: GuardedService
    let onBack: () -> Void
    @State private var connecting = false
    @State private var renaming = false
    @State private var selectedNode: String?
    @State private var confirmingRemoval = false
    @State private var removalRequested = false
    @State private var removalError: String?
    @State private var choosingPrimary = false
    @State private var preferenceError: String?
    private var preference: WitnessPrimaryPreference { model.configuration.primaryPreference(for: service.id) }
    private var lease: LeaseStatus? { model.lease(for: service.clusterID) }
    private var grouped: (current: [String], earlier: [String]) { model.groupedKnownNodes(for: service.clusterID) }
    private var nodes: [String] {
        let active = grouped.current
        return active + (model.pairedNodes[service.clusterID] ?? []).map(\.nodeID).filter { !active.contains($0) }
    }
    @State private var pairing = false
    @State private var revoking: WitnessNodeToken?
    @State private var showingEarlier = false
    private var events: [WitnessEvent] { model.events(for: service.clusterID) }

    private func presenceLabel(_ role: ParticipantRole) -> String {
        switch role {
        case .standby: "Standby · Recent contact"
        case .active: "Active · Recent contact"
        case .worker: "Worker · Recent contact"
        case .unknown: "Recent contact"
        }
    }

    private static func powerLabel(_ observation: ParticipantObservation) -> (text: String, symbol: String, color: Color)? {
        guard let source = observation.powerSource, source != .unknown else { return nil }
        let onBattery = observation.externalPower == false
        let percent = observation.batteryPercent
        if source == .ups && onBattery {
            let detail = percent.map { " · \($0)%" } ?? ""
            return ("UPS on battery\(detail)", "bolt.trianglebadge.exclamationmark", .orange)
        }
        if source == .ups {
            let detail = percent.map { " · \($0)%" } ?? ""
            return ("UPS\(detail)", "bolt.shield", .green)
        }
        if source == .battery && onBattery {
            let detail = percent.map { " · \($0)%" } ?? ""
            return ("On battery\(detail)", "battery.25percent", percent.map({ $0 <= 20 }) == true ? .red : .orange)
        }
        if source == .battery {
            let detail = percent.map { " · \($0)%" } ?? ""
            return ("Charging\(detail)", "battery.100percent.bolt", .green)
        }
        return ("AC power", "powerplug", .green)
    }

    private func serverAccessibilityLabel(_ node: String) -> String {
        var parts = [model.nodeDisplayName(for: node,
            reportedName: model.reportedName(for: node, clusterID: service.clusterID), clusterID: service.clusterID)]
        if lease?.ownerNodeID == node && (lease?.remainingSeconds ?? 0) > 0 { parts.append("Current owner") }
        if let observation = model.participant(for: node, clusterID: service.clusterID) {
            parts.append(observation.fresh ? presenceLabel(observation.role) : "Contact stale")
            if observation.fresh, observation.sessionEnding == true { parts.append("System logout or shutdown requested") }
            if observation.fresh, let power = Self.powerLabel(observation) { parts.append(power.text) }
            parts.append("Last seen \(Int(observation.ageSeconds)) seconds ago")
        } else { parts.append("Presence unknown") }
        if preference.preferredPrimaryNodeID == node { parts.append("Preferred Primary") }
        return parts.joined(separator: ", ")
    }

    /// A quiet, optional setting: most services never need one.
    private var preferredPrimaryRow: some View {
        HStack(spacing: 8) {
            Image(systemName: preference.preferredPrimaryNodeID == nil ? "star" : "star.fill")
                .foregroundStyle(.secondary).accessibilityHidden(true)
            Text("Preferred Primary").foregroundStyle(.secondary)
            Text(preference.preferredPrimaryNodeID.map {
                model.nodeDisplayName(for: $0, reportedName: model.reportedName(for: $0, clusterID: service.clusterID),
                                      clusterID: service.clusterID)
            } ?? "None")
            Spacer(minLength: 8)
            Menu("Change") {
                Button("Choose…") { choosingPrimary = true }
                if preference.preferredPrimaryNodeID != nil {
                    Button("Clear Preference") {
                        Task {
                            do { try await model.setPreferredPrimary(nil, for: service.id); preferenceError = nil }
                            catch { preferenceError = error.localizedDescription }
                        }
                    }
                }
            }
            .menuStyle(.borderlessButton).fixedSize()
            .disabled(model.busy || model.internetBusy)
        }
        .font(.callout)
        .padding(.horizontal, 4)
        .help("Compatible clients use this for a coordinated handover. It never transfers ownership, confirms a server is online, or blocks failover.")
    }

    var body: some View {
        let screen = model.serviceScreen(service, summaryRevision: "")
        HStack(spacing: 14) {
            WitnessGuardedServiceIcon(service: service, size: 48)
            ConsolePageHeader(title: service.name, subtitle: "") {
                HStack {
                    Button(service.kind == .swiftBot ? "Pair a Mac" : "Pair a Server", systemImage: "plus") { pairing = true }
                        .buttonStyle(.borderedProminent)
                    Menu("More", systemImage: "ellipsis.circle") {
                        Button("Edit Service…") { renaming = true }
                        Button("Connection Details…") { connecting = true }
                    }.fixedSize()
                }
            }
        }
        if let removalError { ConsoleIssue(title: "Couldn’t remove access", detail: removalError) }
        if model.coordinationEnrollments.contains(where: { $0.clusterID == service.clusterID }) {
            Button("Review website requests…") {
                model.pendingCoordinationServiceID = service.id
                model.selectedPage = .coordination
            }
        }
        ServiceProtection(service: service, screen: screen)
        if !model.pairingRequests(for: service.clusterID).isEmpty {
            ConsoleSection("Review pairing") { WitnessPairingRequestList(service: service) }
        }
        ServiceSelectionPanel(service: service).id(service.id)
        ConsoleSection(title: service.kind == .swiftBot ? "All Macs" : "Servers", accessory: { Text("\(nodes.count)") }, content: {
            if nodes.isEmpty {
                ConsoleEmptyState(symbol: "server.rack", title: "No servers observed yet", detail: "Compatible servers report their presence while active or in standby. Earlier clients appear after holding ownership.")
            } else {
                VStack(spacing: 0) {
                    ForEach(nodes, id: \.self) { node in
                        let paired = model.pairedNodes[service.clusterID]?.first { $0.nodeID == node }
                        HStack {
                        Button { selectedNode = node } label: {
                            HStack(spacing: 14) {
                                ConsoleIconTile(symbol: "desktopcomputer", size: 34)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(model.nodeDisplayName(for: node, reportedName: model.reportedName(for: node, clusterID: service.clusterID), clusterID: service.clusterID))
                                        .font(.callout.weight(.semibold))
                                    Text(paired == nil ? "No paired key" : "Paired").font(.caption).foregroundStyle(.secondary)
                                    if screen.managed && node != screen.owner?.id {
                                        Text(model.consoleNode(node, service).reason).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 5) {
                                    if preference.preferredPrimaryNodeID == node {
                                        Label("Preferred Primary", systemImage: "star.fill").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if lease?.ownerNodeID == node && (lease?.remainingSeconds ?? 0) > 0 {
                                        Text("Current owner").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if let observation = model.participant(for: node, clusterID: service.clusterID) {
                                        Label(observation.fresh ? presenceLabel(observation.role) : "Contact stale",
                                              systemImage: observation.fresh ? "checkmark.circle" : "clock")
                                            .font(.caption).foregroundStyle(observation.fresh ? Color.green : Color.secondary)
                                        if observation.fresh, observation.sessionEnding == true {
                                            Label("Logout or shutdown requested", systemImage: "power")
                                                .font(.caption).foregroundStyle(.orange)
                                        }
                                        if observation.fresh, let powerLabel = Self.powerLabel(observation) {
                                            Label(powerLabel.text, systemImage: powerLabel.symbol)
                                                .font(.caption).foregroundStyle(powerLabel.color)
                                        }
                                        Text("Last seen \(Int(observation.ageSeconds))s ago").font(.caption).foregroundStyle(.secondary)
                                    } else {
                                        Text("Presence unknown").font(.caption).foregroundStyle(.secondary)
                                    }
                                    if let status = model.operationalStatus(for: node, clusterID: service.clusterID) {
                                        Label(status.fresh ? Self.operationalLabel(status.state) : "Operational status stale",
                                              systemImage: status.fresh ? Self.operationalSymbol(status.state) : "clock")
                                            .font(.caption).foregroundStyle(status.fresh && status.state == .ready ? Color.green : Color.secondary)
                                    }
                                }
                                Image(systemName: "info.circle").foregroundStyle(.secondary)
                            }.padding(12).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel(serverAccessibilityLabel(node))
                            .accessibilityHint("Shows server details")
                        if let paired {
                            Button("Revoke…", role: .destructive) { revoking = paired }.padding(.trailing, 12)
                        }
                        }
                        if node != nodes.last { Divider().padding(.leading, 58) }
                    }
                }.consoleRowGroup()
            }
            if !grouped.earlier.isEmpty {
                DisclosureGroup(isExpanded: $showingEarlier) {
                    VStack(spacing: 0) {
                        ForEach(grouped.earlier, id: \.self) { node in
                            Button { selectedNode = node } label: {
                                HStack {
                                    Text(model.nodeDisplayName(for: node, reportedName: model.reportedName(for: node, clusterID: service.clusterID), clusterID: service.clusterID))
                                        .font(.callout)
                                    Text(node).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
                                    Spacer()
                                }.padding(.vertical, 6).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        HStack {
                            Button("Forget Earlier Identities") {
                                Task {
                                    do { try await model.forgetEarlierIdentities(for: service.clusterID); preferenceError = nil }
                                    catch { preferenceError = error.localizedDescription }
                                }
                            }.disabled(model.busy || model.internetBusy)
                            Spacer()
                        }.padding(.top, 6)
                        Text("These IDs appear only in ownership history. A server with the same name is reporting under a newer ID, usually after a reinstall or reset. Forgetting only hides them here; ownership history and terms are kept.")
                            .font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                    }.padding(.top, 6)
                } label: {
                    Text("Earlier identities (\(grouped.earlier.count))").font(.callout).foregroundStyle(.secondary)
                }
            }
            if model.serviceControls[service.clusterID] == nil { preferredPrimaryRow }
            if model.serviceControls[service.clusterID] == nil, let replacement = model.liveReplacementForPreferredPrimary(for: service.clusterID) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.orange).accessibilityHidden(true)
                    Text("The preferred primary is not reporting, but a server with the same name is under a newer ID.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button("Use Current") {
                        Task {
                            do { try await model.setPreferredPrimary(replacement, for: service.id); preferenceError = nil }
                            catch { preferenceError = error.localizedDescription }
                        }
                    }.disabled(model.busy || model.internetBusy)
                }.padding(.horizontal, 4)
            }
            if let preferenceError { ConsoleIssue(title: "Preference could not be saved", detail: preferenceError) }
            Text("Recent contact comes from authenticated server reports. Standby and active roles are reported by each server; current ownership comes from Ruru’s lease. Contact becomes stale after 45 seconds and does not prove failover readiness.")
                .font(.caption).foregroundStyle(.secondary)
        })
        DisclosureGroup("Advanced") {
            ConsoleSettingRow(title: "Resource sharing", subtitle: "Manage this service’s resources and websites.") {
                Button("Manage Sharing…") {
                    model.pendingCoordinationServiceID = service.id
                    model.selectedPage = .coordination
                }
            }.consoleRowGroup()
        }
        ConsoleSection(title: "Recent Activity", accessory: {
            Button("View All") { model.activityCluster = service.clusterID; model.selectedPage = .activity }.buttonStyle(.link)
        }, content: {
            let items = model.activityFeed(clusterID: service.clusterID, limit: 3)
            if items.isEmpty {
                ConsoleEmptyState(symbol: "clock", title: "No activity yet", detail: "Ownership changes and server reports for this service appear here.")
            } else {
                ActivityFeedList(items: items, showsService: false)
            }
        })
        .alert("Revoke this server?", isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
                                           presenting: revoking) { node in
            Button("Revoke", role: .destructive) {
                Task {
                    do { try await model.revokeNode(clusterID: service.clusterID, nodeID: node.nodeID); removalError = nil }
                    catch { self.removalError = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { node in
            Text("\(node.name ?? node.nodeID) loses its paired key. Current permission lasts until expiry. Data already copied stays on that device."
                 + (service.allowsSharedToken ? " While the shared service token is accepted, its holder can still act as this server; turn it off in Edit Service." : ""))
        }
        .sheet(isPresented: $pairing) {
            VStack {
                ScrollView { WitnessPairingPanel(service: service) }
                HStack { Spacer(); Button("Done") { pairing = false }.keyboardShortcut(.defaultAction) }
            }.padding(22).frame(width: 560, height: 480)
        }
        .sheet(isPresented: $connecting) { ConnectionDetailsSheet(clusterID: service.clusterID).environmentObject(model) }
        .sheet(isPresented: $choosingPrimary) { WitnessPreferredPrimarySheet(service: service).environmentObject(model) }
        .sheet(isPresented: $renaming, onDismiss: {
            if removalRequested { removalRequested = false; confirmingRemoval = true }
        }) {
            WitnessEditServiceSheet(service: service) {
                removalRequested = true
                renaming = false
            }.environmentObject(model)
        }
        .confirmationDialog("Remove \(service.name)?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("Remove Service", role: .destructive) {
                Task {
                    do { try await model.removeGuardedService(id: service.id); onBack() }
                    catch { removalError = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Its servers will no longer be able to acquire or renew ownership. Existing permission lasts only until each client's current lease deadline. Ownership terms and history are retained, and other services keep running.")
        }
        .sheet(isPresented: Binding(get: { selectedNode != nil }, set: { if !$0 { selectedNode = nil } })) {
            if let node = selectedNode {
                WitnessOwnerDetails(nodeID: node, reportedName: model.reportedName(for: node, clusterID: service.clusterID),
                                    savedName: service.nodeDisplayNames[node], clusterID: service.clusterID) {
                    selectedNode = nil
                }.environmentObject(model).id(node)
            }
        }
    }

    private static func operationalLabel(_ state: OperationalState) -> String {
        switch state {
        case .ready: "Operationally ready"
        case .synchronizing: "Synchronising"
        case .outdated: "Needs sync"
        case .degraded: "Operationally degraded"
        case .unknown: "Operational status unknown"
        }
    }

    private static func operationalSymbol(_ state: OperationalState) -> String {
        switch state {
        case .ready: "checkmark.seal"
        case .synchronizing: "arrow.triangle.2.circlepath"
        case .outdated: "arrow.clockwise"
        case .degraded: "exclamationmark.triangle"
        case .unknown: "questionmark.circle"
        }
    }
}

struct WitnessAddServiceSheet: View {
    @EnvironmentObject private var model: WitnessAppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var clusterID = ""
    let subtitle: String
    let symbol: String

    init(subtitle: String = "Give an app its own ownership group.", symbol: String = "checkmark.shield") {
        self.subtitle = subtitle
        self.symbol = symbol
    }

    private let kind = GuardedService.Kind.custom
    @State private var leaseSeconds = GuardedService.defaultLeaseSeconds
    @State private var saving = false
    @State private var error: String?
    @State private var iconPNG: Data?
    @State private var iconError: String?
    private var valid: Bool {
        let service = GuardedService(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                    clusterID: clusterID.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind,
                                    leaseSeconds: leaseSeconds)
        return service.isValid && !model.configuration.guardedServices.contains { $0.clusterID == service.clusterID }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            WitnessSheetHeader(title: "Add Service", subtitle: subtitle, symbol: symbol)
            VStack(alignment: .leading, spacing: 16) {
                WitnessServiceIconPicker(image: iconPNG.flatMap { NSImage(data: $0) }, templateSymbol: GuardedService(name: "", clusterID: "", kind: kind).symbol,
                                         onPick: pickIcon, onClear: { iconPNG = nil }, onError: { iconError = $0 })
                if let iconError { ConsoleIssue(title: "Icon could not be used", detail: iconError) }
                TextField("Service name", text: $name, prompt: Text("e.g. Production Bot or Media Server"))
                TextField("Cluster ID", text: $clusterID, prompt: Text("A unique ID used by this service’s servers"))
                WitnessLeaseLengthPicker(seconds: $leaseSeconds)
                Text("Use the same cluster ID on every participant in this service. Connection details will include a separate bearer token.")
                    .font(.callout).foregroundStyle(.secondary)
                if let error { ConsoleIssue(title: "Service could not be added", detail: error) }
            }.textFieldStyle(.roundedBorder)
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(saving)
                Spacer()
                Button(saving ? "Adding…" : "Add Service") {
                    saving = true
                    Task {
                        do { try await model.addGuardedService(name: name, clusterID: clusterID, kind: kind, leaseSeconds: leaseSeconds, iconPNG: iconPNG); dismiss() }
                        catch { self.error = error.localizedDescription; saving = false }
                    }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!valid || saving || model.busy)
            }
        }
        .padding(24).frame(width: 560).interactiveDismissDisabled(saving)
        .serviceIconDrop(onPick: pickIcon, onError: { iconError = $0 })
    }

    private func pickIcon(_ pick: RuruServiceIcons.Pick) {
        iconPNG = pick.png
        iconError = nil
        // Dropping an app fills in its name unless one has been typed already.
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let suggested = pick.suggestedName { name = suggested }
    }
}

/// Lease lengths offered in the UI; all lie within GuardedService.leaseSecondsRange.
struct WitnessLeaseLengthPicker: View {
    @Binding var seconds: Int
    private static let choices = [10, 15, 30, 60, 120, 300]
    var body: some View {
        Picker("Lease length", selection: $seconds) {
            ForEach(Self.choices.contains(seconds) ? Self.choices : (Self.choices + [seconds]).sorted(), id: \.self) { value in
                Text(value < 60 ? "\(value) seconds" : value == 60 ? "1 minute" : "\(value / 60) minutes").tag(value)
            }
        }
    }
}

private struct WitnessEditServiceSheet: View {
    @EnvironmentObject private var model: WitnessAppModel
    @Environment(\.dismiss) private var dismiss
    let service: GuardedService
    @State private var name: String
    @State private var leaseSeconds: Int
    @State private var minimumReadyStandbys: Int
    @State private var maximumCheckpointAgeSeconds: Int
    @State private var requireLeaseSessions: Bool
    @State private var allowsSharedToken: Bool
    @State private var protocols: [String: Bool] = [:]
    @State private var saving = false
    @State private var error: String?
    /// nil until the icon is edited; then `.some(nil)` means "use the default".
    @State private var editedIcon: Data??
    @State private var iconError: String?
    let remove: () -> Void
    init(service: GuardedService, remove: @escaping () -> Void) {
        self.remove = remove
        self.service = service
        _name = State(initialValue: service.name)
        _leaseSeconds = State(initialValue: service.leaseSeconds)
        _maximumCheckpointAgeSeconds = State(initialValue: service.maximumCheckpointAgeSeconds)
        _minimumReadyStandbys = State(initialValue: service.minimumReadyStandbys)
        _requireLeaseSessions = State(initialValue: service.requireLeaseSessions)
        _allowsSharedToken = State(initialValue: service.allowsSharedToken)
    }

    /// Servers seen in this run that still use the 0.2.0 lease protocol.
    private var legacyServers: [String] {
        protocols.filter { !$0.value }.keys.sorted().map {
            model.nodeDisplayName(for: $0, reportedName: nil, clusterID: service.clusterID)
        }
    }
    private var pairedCount: Int { (model.pairedNodes[service.clusterID] ?? []).count }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Edit Service").font(.title2.weight(.semibold))
            WitnessServiceIconPicker(image: displayedIcon, templateSymbol: service.symbol,
                                     onPick: { editedIcon = .some($0.png); iconError = nil },
                                     onClear: { editedIcon = .some(nil) }, onError: { iconError = $0 })
            if let iconError { ConsoleIssue(title: "Icon could not be used", detail: iconError) }
            TextField("Service name", text: $name).textFieldStyle(.roundedBorder)
            WitnessLeaseLengthPicker(seconds: $leaseSeconds)
            Text("Shorter leases fail over faster; longer leases need fewer renewals. A new length applies from the owner’s next renewal, and after a restart Ruru waits for the longest lease it granted.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            if model.serviceControls[service.clusterID] != nil {
                VStack(alignment: .leading, spacing: 2) {
                    Stepper("Minimum ready standbys · \(minimumReadyStandbys)", value: $minimumReadyStandbys,
                            in: GuardedService.standbyRange)
                    TextField("Maximum checkpoint age in seconds", value: $maximumCheckpointAgeSeconds, format: .number)
                    Text("Zero skips the age check. Age starts at upload and requires a confirmed receipt.").font(.caption)
                    Text("Warn after 105 seconds below target. Zero disables this warning. Election stays unchanged.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $requireLeaseSessions) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Require lease sessions")
                    Text("Refuse servers using the older lease protocol, which cannot tell two copies of the same server apart.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if requireLeaseSessions, !legacyServers.isEmpty {
                ConsoleIssue(title: "Some servers still use the older protocol",
                             detail: legacyServers.joined(separator: ", ") + " will lose ownership and cannot take it until upgraded.")
            }
            Toggle(isOn: $allowsSharedToken) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Accept the shared service token")
                    Text("Paired servers use their own tokens and never the shared one. Turn this off once every server is paired.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !allowsSharedToken, pairedCount == 0 {
                ConsoleIssue(title: "No servers are paired", detail: "Every server of this service will be refused until it is paired.")
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Button("Remove…", role: .destructive) { remove() }.disabled(saving || model.busy)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(saving)
                Button("Save") {
                    saving = true
                    Task {
                        do {
                            try await model.updateService(id: service.id, name: name, leaseSeconds: leaseSeconds,
                                                          requireLeaseSessions: requireLeaseSessions,
                                                          allowsSharedToken: allowsSharedToken,
                                                          minimumReadyStandbys: minimumReadyStandbys,
                                                          maximumCheckpointAgeSeconds: maximumCheckpointAgeSeconds)
                            if let editedIcon { model.setServiceIcon(editedIcon, for: service.id) }
                            dismiss()
                        }
                        catch { self.error = error.localizedDescription; saving = false }
                    }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(WitnessNodeName.normalized(name) == nil || name.utf8.count > 128 || saving || model.busy)
            }
        }.padding(24).frame(width: 460).interactiveDismissDisabled(saving)
            .serviceIconDrop(onPick: { editedIcon = .some($0.png); iconError = nil }, onError: { iconError = $0 })
            .task { protocols = await model.leaseProtocols(clusterID: service.clusterID) }
    }

    private var displayedIcon: NSImage? {
        guard let editedIcon else { return model.serviceIcons[service.id] }
        return editedIcon.flatMap { NSImage(data: $0) }
    }
}

@MainActor
extension WitnessAppModel {
    func guardStatus(for clusterID: String) -> String {
        if state != .running { return state.rawValue }
        if serviceControls[clusterID]?.running == false {
            return recovering(clusterID) || (lease(for: clusterID)?.remainingSeconds ?? 0) > 0 ? "Stopping" : "Stopped"
        }
        if recovering(clusterID) { return "Recovering" }
        return (lease(for: clusterID)?.remainingSeconds ?? 0) > 0 ? "Guarding" : "Waiting for owner"
    }
    /// Concise Overview status. Lease ownership, participant contact and
    /// application-reported readiness are kept distinct: a held lease alone is
    /// reported as "Owned", never as healthy.
    func overviewStatus(for clusterID: String) -> (text: String, health: WitnessHealth) {
        if state != .running { return (state == .stopped ? "Authority stopped" : state.rawValue, serviceHealth) }
        if serviceControls[clusterID]?.running == false { return (guardStatus(for: clusterID), .inactive) }
        if recovering(clusterID) { return ("Recovering", .warning) }
        guard (lease(for: clusterID)?.remainingSeconds ?? 0) > 0, let owner = lease(for: clusterID)?.ownerNodeID else {
            return ("Unowned", .inactive)
        }
        if let report = operationalStatus(for: owner, clusterID: clusterID), report.fresh {
            switch report.state {
            case .ready: return ("Ready", .healthy)
            case .synchronizing: return ("Synchronising", .warning)
            case .outdated: return ("Outdated", .warning)
            case .degraded: return ("Degraded", .warning)
            case .unknown: break
            }
        }
        if let contact = participant(for: owner, clusterID: clusterID), !contact.fresh {
            return ("Contact stale", .warning)
        }
        return ("Owned", .inactive)
    }
    func guardHealth(for clusterID: String) -> WitnessHealth {
        if state != .running { return serviceHealth }
        if serviceControls[clusterID]?.running == false { return .inactive }
        if recovering(clusterID) { return .warning }
        return (lease(for: clusterID)?.remainingSeconds ?? 0) > 0 ? .healthy : .inactive
    }
}

/// The lease shown like a one-time code: the ownership term in grouped digits
/// with a countdown ring for the current grant. Text updates once a second;
/// SwiftUI animates only the ring's stroke between ticks. After app inactivity,
/// a status symbol replaces the countdown without a view-owned timer.
struct WitnessLeaseCode: View {
    let lease: LeaseStatus?
    let leaseSeconds: Double
    var recovering = false
    @State private var anchor = (remaining: 0.0, at: Date.distantPast)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.ruruLeaseAnimationsEnabled) private var animationsEnabled

    private var owned: Bool { (lease?.remainingSeconds ?? 0) > 0 }
    private var idleState: WitnessLeasePresentation {
        .init(lease: lease, leaseSeconds: leaseSeconds, recovering: recovering)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ownership term").font(.callout).foregroundStyle(.secondary)
                Text(Self.grouped(lease?.term ?? 0))
                    .font(.system(size: 30, weight: .semibold, design: .monospaced))
                    .foregroundStyle(owned ? .primary : .secondary)
                    .contentTransition(.numericText(value: Double(lease?.term ?? 0)))
                    .animation(reduceMotion || !animationsEnabled ? nil : .snappy, value: lease?.term)
                    .textSelection(.enabled)
                    .accessibilityLabel("Ownership term \(lease?.term ?? 0)")
            }
            Spacer(minLength: 12)
            if !animationsEnabled {
                idleStatus
                    .transition(.opacity)
            } else if owned, !recovering {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    countdown(max(0, anchor.remaining - context.date.timeIntervalSince(anchor.at)))
                }
            } else {
                countdown(0)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .consoleRowGroup()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: animationsEnabled)
        // Keep the animated/selectable code a single stable accessibility node.
        // macOS can otherwise recurse while resolving its child labels.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ownership term \(lease?.term ?? 0), \(animationsEnabled && owned && !recovering ? "\(Int(ceil(lease?.remainingSeconds ?? 0))) seconds left in this grant" : idleState.idleCaption)")
        .onAppear(perform: resetAnchor)
        .onChange(of: lease?.remainingSeconds) { resetAnchor() }
        .onChange(of: animationsEnabled) { resetAnchor() }
    }

    private func resetAnchor() { anchor = (lease?.remainingSeconds ?? 0, Date()) }

    private var idleStatus: some View {
        HStack(spacing: 10) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(idleState.idleCaption).font(.callout.weight(.medium)).foregroundStyle(idleTint)
                Text("\(Int(leaseSeconds)) s lease").font(.caption).foregroundStyle(.secondary)
            }
            ZStack {
                Image(systemName: idleSymbolName)
                    .font(.system(size: 36))
                    .foregroundStyle(idleTint)
                    .id(idleState)
                    .transition(.opacity)
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
        }
        // Fade only on a status edge, never on each poll or renewal.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: idleState)
        .help(idleState == .renewing ? "Lease renewals are current." : idleState.idleCaption)
    }

    private var idleTint: Color {
        switch idleState {
        case .renewing: .green
        case .late, .recovering: .orange
        case .critical: .red
        case .unowned: .secondary
        }
    }

    private var idleSymbolName: String {
        // Keep a native fallback on older system symbol catalogues.
        idleState == .renewing ? Self.idleRenewalSymbolName : idleState.symbolName
    }

    private static let idleRenewalSymbolName: String = {
        let requested = WitnessLeasePresentation.renewing.symbolName
        return NSImage(systemSymbolName: requested, accessibilityDescription: nil) != nil
            ? requested : "arrow.triangle.2.circlepath.circle.fill"
    }()

    private func countdown(_ remaining: Double) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(caption(remaining)).font(.callout.weight(.medium)).foregroundStyle(tint(remaining))
                Text("\(Int(leaseSeconds)) s lease").font(.caption).foregroundStyle(.secondary)
            }
            WitnessLeaseRing(fraction: owned && !recovering ? remaining / leaseSeconds : 0,
                             seconds: owned && !recovering ? remaining : nil, tint: tint(remaining),
                             animatesCountdown: owned && !recovering && !reduceMotion)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(owned && !recovering ? "\(Int(ceil(remaining))) seconds left in this grant" : caption(remaining))
    }

    private func caption(_ remaining: Double) -> String {
        if recovering { return "Recovering" }
        guard owned else { return "No owner" }
        if remaining < leaseSeconds / 3 { return "Renewal late" }
        return "Renewing"
    }

    /// Green while renewals keep up; orange once a third is left (clients renew
    /// by then); red in the last few seconds before ownership lapses.
    private func tint(_ remaining: Double) -> Color {
        guard owned, !recovering else { return .secondary }
        if remaining <= min(5, leaseSeconds / 6) { return .red }
        if remaining < leaseSeconds / 3 { return .orange }
        return .green
    }

    /// OTP-style digit groups of three: 1000042 → "1 000 042".
    static func grouped(_ term: Int64) -> String {
        let digits = Array(String(term))
        var groups: [String] = []
        var end = digits.count
        while end > 0 {
            let start = max(0, end - 3)
            groups.insert(String(digits[start..<end]), at: 0)
            end = start
        }
        return groups.joined(separator: " ")
    }
}

/// A Passwords-style countdown ring with the seconds remaining inside.
struct WitnessLeaseRing: View {
    let fraction: Double
    let seconds: Double?
    let tint: Color
    var size: CGFloat = 40
    var animatesCountdown = false

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.1), lineWidth: 3.5)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(animatesCountdown ? .linear(duration: 1) : nil, value: fraction)
            if let seconds {
                Text("\(Int(ceil(seconds)))")
                    .font(.system(size: size * 0.32, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Creates a single-use pairing code and shows it like a one-time code, with a
/// ring counting down to its expiry. Requests from servers appear below it.
struct WitnessPairingPanel: View {
    @EnvironmentObject private var model: WitnessAppModel
    let service: GuardedService
    @State private var creating = false
    @State private var error: String?

    private var code: PairingDesk.Code? { model.pairingCodes.first { $0.clusterID == service.clusterID } }

    /// `ruru.example.com 7KQ4-M2XP`, the line RuruClient's `RuruPairingInvite`
    /// parses. Nil until Ruru has a public address.
    private func inviteText(for code: PairingDesk.Code) -> String? {
        let address = model.configuration.publicEndpoint.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: address), url.host != nil else { return nil }
        let shown = url.scheme == "https" ? String(address.dropFirst("https://".count)) : address
        return shown + " " + code.code
    }

    var body: some View {
        ConsoleSection(title: service.kind == .swiftBot ? "Pair a Mac" : "Pair a Server", accessory: { Text("Single use") }, content: {
            VStack(alignment: .leading, spacing: 14) {
                if !model.pairingRequests(for: service.clusterID).isEmpty {
                    Text("Compare these digits directly on the requesting device.").font(.callout)
                } else if let code {
                    WitnessPairingCodeView(code: code) { Task { await model.cancelPairingCode(code.code) } }
                    if let invite = inviteText(for: code) {
                        HStack(spacing: 10) {
                            Text(invite).font(.body.monospaced()).textSelection(.enabled)
                            Spacer(minLength: 8)
                            Button("Copy", systemImage: "doc.on.doc") { model.copy(invite) }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .consoleRowGroup()
                        Text("Paste this line into the server’s Ruru setup. It includes this Ruru’s address and the code, but no credentials; you’ll approve the request here.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("On the server, enter this Ruru’s address and the code. You’ll approve the request here before it receives any credentials.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    HStack(alignment: .center, spacing: 12) {
                        Text("Pair without copying the token: create a code, enter it on the server, then approve the request here.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(creating ? "Creating…" : "Create Code", systemImage: "number") {
                            creating = true
                            Task {
                                do { _ = try await model.createPairingCode(for: service.clusterID); error = nil }
                                catch { self.error = error.localizedDescription }
                                creating = false
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(creating || model.state != .running)
                    }
                    if model.state != .running {
                        Text("Start Ruru’s service to pair servers.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let error { ConsoleIssue(title: "Pairing code unavailable", detail: error) }
                WitnessPairingRequestList(service: service)
                Text("If your app doesn’t support pairing codes, use More → Connection Details.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        })
    }
}

struct WitnessPairingCodeView: View {
    let code: PairingDesk.Code
    let cancel: () -> Void
    @State private var anchor = (remaining: 0.0, at: Date())

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Pairing code").font(.callout).foregroundStyle(.secondary)
                Text(code.code.replacingOccurrences(of: "-", with: " "))
                    .font(.system(size: 30, weight: .semibold, design: .monospaced))
                    .textSelection(.enabled)
                    .accessibilityLabel("Pairing code " + code.code.map(String.init).joined(separator: " "))
            }
            Spacer(minLength: 12)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, anchor.remaining - context.date.timeIntervalSince(anchor.at))
                HStack(spacing: 10) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Expires in \(Int(ceil(remaining / 60))) min").font(.callout.weight(.medium))
                        Button("Cancel Code", action: cancel).buttonStyle(.link).font(.caption)
                    }
                    WitnessLeaseRing(fraction: remaining / PairingDesk.codeLifetime, seconds: nil,
                                     tint: remaining < 60 ? .orange : .accentColor)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .consoleRowGroup()
        .onAppear { anchor = (code.expiresIn, Date()) }
        .onChange(of: code.code) { anchor = (code.expiresIn, Date()) }
    }
}

/// Servers paired with their own credential. Revoking one cuts off only that
/// server; it must pair again to return.
/// Servers waiting for approval. Approving releases this service's endpoint
/// details and bearer token to that server once.
struct WitnessPairingRequestList: View {
    @EnvironmentObject private var model: WitnessAppModel
    let service: GuardedService
    @State private var error: String?
    @State private var replacing: PairingDesk.Request?

    private func approve(_ request: PairingDesk.Request, replacing: Bool) {
        Task {
            do { try await model.approvePairing(request, replacing: replacing); error = nil }
            catch { self.error = error.localizedDescription }
        }
    }

    var body: some View {
        let requests = model.pairingRequests(for: service.clusterID)
        if !requests.isEmpty {
            VStack(spacing: 0) {
                ForEach(requests) { request in
                    HStack(spacing: 12) {
                        ConsoleIconTile(symbol: "desktopcomputer", size: 34)
                        let existing = model.pairedNode(replacedBy: request)
                        VStack(alignment: .leading, spacing: 3) {
                            // The node ID is what the token is bound to; the name is only what the server reported.
                            if request.transferKey != nil {
                                Text("Includes access to encrypted configuration and bot credentials").foregroundStyle(.orange).font(.caption)
                            }
                            Text("Verify " + request.verification).font(.headline.monospaced())
                            Text(request.nodeID).font(.system(.callout, design: .monospaced).weight(.semibold)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            Text("Reports itself as “" + (request.nodeName ?? "unnamed") + "” · " + (request.age < 60 ? "just now" : "\(Int(request.age / 60)) min ago"))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            if let existing {
                                Label("Replaces paired server " + (existing.name ?? existing.nodeID), systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption).foregroundStyle(.orange)
                            }
                        }
                        Spacer(minLength: 8)
                        Button("Reject") { Task { await model.rejectPairing(request) } }.buttonStyle(.bordered)
                        if existing != nil {
                            Button("Replace…", role: .destructive) { replacing = request }.buttonStyle(.bordered)
                        } else {
                            Button(request.transferKey == nil ? "Approve" : "Approve Sync") { approve(request, replacing: false) }.buttonStyle(.borderedProminent)
                        }
                    }.padding(12)
                    if request.id != requests.last?.id { Divider().padding(.leading, 58) }
                }
            }.consoleRowGroup()
            Text("Only approve servers you just paired. Approving sends this service’s connection details and token to that server.")
                .font(.caption).foregroundStyle(.secondary)
        }
        if let error { ConsoleIssue(title: "Request could not be approved", detail: error) }
        Color.clear.frame(height: 0).alert("Replace the paired server?", isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }),
                                           presenting: replacing) { request in
            Button("Replace", role: .destructive) { approve(request, replacing: true) }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text("The server already paired as \(request.nodeID) loses its token immediately. Only continue if you are re-pairing that same server.")
        }
    }
}

private struct ServiceSelectionPanel: View {
    @EnvironmentObject private var model: WitnessAppModel
    let service: GuardedService
    @State private var draft: ServiceControl?
    @State private var confirming = false
    @State private var target: String?
    @State private var expectedRevision = ""
    private var screen: ConsoleService { model.serviceScreen(service, summaryRevision: "") }
    @State private var message: String?
    private var cluster: String { service.clusterID }
    private var saved: ServiceControl? { model.serviceControls[cluster] }
    private var nodes: [String] { (model.pairedNodes[cluster] ?? []).map(\.nodeID) }
    private var owner: String? {
        guard let lease = model.lease(for: cluster), lease.remainingSeconds > 0 else { return nil }
        return lease.ownerNodeID
    }

    private func name(_ node: String) -> String {
        model.nodeDisplayName(for: node, reportedName: model.reportedName(for: node, clusterID: cluster), clusterID: cluster)
    }

    private func edit() {
        expectedRevision = screen.rev
        draft = (saved ?? ServiceControl(automaticFailover: false)).reconciled(with: nodes)
    }

    var body: some View {
        ConsoleSection(title: "Failover", accessory: {
            if let saved {
                Button(saved.running ? "Stop Service…" : "Start Service…") { expectedRevision = screen.rev; confirming = true }
                    .disabled(model.busy || draft != nil)
            }
        }, content: {
            VStack(alignment: .leading, spacing: 12) {
                if let saved {
                    if let notice = saved.reconciliationNotice(paired: nodes) {
                        Text(notice).font(.caption).foregroundStyle(.orange)
                    }
                    Text("Priority · " + saved.priority.map(name).joined(separator: " → ")).font(.headline)
                    Text("Automatic failover \(saved.automaticFailover ? "on" : "off") · Automatic return \(saved.automaticFailback ? "on" : "off")")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("Compatible clients currently compete for ownership. Pair every instance, require lease sessions and turn off the shared token in Edit before enabling Ruru selection.")
                }
                HStack {
                    Button(saved == nil ? "Set Up Failover…" : "Edit Priority & Policy…") { message = nil; edit() }
                        .disabled(nodes.isEmpty || !service.requireLeaseSessions || service.allowsSharedToken)
                    if let saved, saved.running, screen.available, screen.owner != nil {
                        let candidates = saved.priority.filter { $0 != owner && model.consoleNode($0, service).ready }
                        if let first = candidates.first {
                            if candidates.count == 1 {
                                Button("Switch to \(name(first))…") { expectedRevision = screen.rev; target = first }
                            } else {
                                Menu("Switch to…") {
                                    ForEach(candidates, id: \.self) { id in
                                        Button(name(id)) { expectedRevision = screen.rev; target = id }
                                    }
                                }.fixedSize()
                            }
                        }
                    }
                }
                if let message { Text(message).font(.callout).textSelection(.enabled) }
            }
        })
        .sheet(isPresented: Binding(get: { draft != nil }, set: { if !$0 { draft = nil } })) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Failover · " + service.name).font(.title2.bold())
                    if let notice = saved?.reconciliationNotice(paired: nodes) {
                        Text(notice).font(.callout).foregroundStyle(.orange)
                    }
                    if let value = draft {
                    ForEach(value.priority, id: \.self) { node in
                        let ready = model.candidateStatus[cluster]?[node]
                        HStack {
                            VStack(alignment: .leading) {
                                Text(name(node)).font(.headline).lineLimit(1).help(node)
                                Text(!nodes.contains(node) ? "Revoked" : value.maintenance.contains(node) ? "Maintenance" :
                                    ready == nil ? "No recent report" : ready == true ? "Reports ready" : "Connected · Waiting")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let i = value.priority.firstIndex(of: node) {
                                Button("Move up", systemImage: "arrow.up") { draft?.priority.swapAt(i, i - 1) }
                                    .labelStyle(.iconOnly).disabled(i == 0)
                                Button("Move down", systemImage: "arrow.down") { draft?.priority.swapAt(i, i + 1) }
                                    .labelStyle(.iconOnly).disabled(i + 1 == value.priority.count)
                                Toggle("Maintenance", isOn: Binding(get: { value.maintenance.contains(node) }, set: {
                                    if $0 { draft?.maintenance.insert(node) } else { draft?.maintenance.remove(node) }
                                }))
                            } else if value.running && ready == true && nodes.contains(node) && !value.maintenance.contains(node) {
                                Button("Switch here…") { target = node }
                            }
                        }
                    }
                }
                if let value = draft {
                    Toggle("Automatically take over if the owner expires", isOn: Binding(get: { value.automaticFailover }, set: { draft?.automaticFailover = $0 }))
                    Toggle("Return to the first instance when stable", isOn: Binding(get: { value.automaticFailback }, set: { draft?.automaticFailback = $0 }))
                    Text("Changing the order leaves the current owner in place. Maintenance blocks renewals, including for the active device. Enabling selection ends legacy acquisition.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("Cancel") { draft = nil }
                        Button(saved == nil ? "Enable Ruru Selection" : "Save Priority & Policy") { save(value) }
                            .disabled(model.busy || nodes.isEmpty)
                    }

                }
                    if let message { Text(message).foregroundStyle(.orange) }
                }.padding(24)
            }.frame(width: 520, height: 440)
        }
        .confirmationDialog(saved?.running == true ? "Stop this service on all Macs?" : "Start this service?", isPresented: $confirming) {
            if var value = saved {
                Button(value.running ? "Stop All Instances" : "Start Service", role: value.running ? .destructive : nil) {
                    guard expectedRevision == screen.rev && (value.running || (screen.available && screen.remaining == 0)) else { message = "Service changed. Review it and try again."; return }
                    value.running.toggle()
                    save(value)
                }
            }
        }
        .confirmationDialog("Switch from \(screen.owner?.name ?? "current device") to \(target.map(name) ?? "standby")?", isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } }), presenting: target) { node in
            Button("Switch to \(name(node))") {
                guard let saved, screen.available, expectedRevision == screen.rev, model.consoleNode(node, service).ready else {
                    message = "Ownership or readiness changed. Review the current devices."
                    return
                }
                Task {
                    do {
                        try await model.transfer(cluster, to: node, revision: saved.revision)
                        message = nil
                    } catch { message = error.localizedDescription }
                }
            }
        }
    }

    private func save(_ value: ServiceControl) {
        let operation = UUID()
        Task {
            do {
                if draft != nil, expectedRevision != screen.rev || Set(value.priority) != Set(nodes) {
                    message = "The service or roster changed. Cancel and reopen to review current installations."
                    return
                }
                if let saved, saved.revision != value.revision {
                    message = "The policy changed. Current order is " + saved.priority.map(name).joined(separator: " → ") + ". Cancel and reopen to edit the new order."
                    return
                }
                try await model.changeControl(value, service: service, operation: operation)
                draft = nil
                message = nil
            } catch { message = error.localizedDescription }
        }
    }
}
