import RuruAlerting
import SwiftUI
import WitnessKit

extension MonitorTarget {
    var symbol: String {
        if uniFiSite != nil { return "network" }
        return switch kind {
        case .tcp: "point.3.connected.trianglepath.dotted"
        case .http: "globe"
        case .dns: "network"
        }
    }
}

extension MonitorStatusDocument.State {
    var title: String {
        switch self {
        case .ready: "Ready"
        case .synchronizing: "Synchronising"
        case .outdated: "Outdated"
        case .degraded: "Degraded"
        case .unknown: "Unknown"
        }
    }
    var health: WitnessHealth {
        switch self {
        case .ready: .healthy
        case .synchronizing, .unknown: .inactive
        case .outdated, .degraded: .warning
        }
    }
}

extension WitnessAppModel {
    /// An enhanced target's current reported state, when its latest check read one.
    func monitorReportedState(_ target: MonitorTarget) -> MonitorStatusDocument.State? {
        guard enhancedMonitoringEnabled, target.enhancedStatus,
              let state = monitorStates[target.id], state.statusDocumentIsCurrent else { return nil }
        return state.statusDocument?.state
    }

    func monitorHealth(_ target: MonitorTarget) -> WitnessHealth {
        guard target.enabled, monitorStates[target.id]?.last?.inconclusive != true else { return .inactive }
        if monitorStates[target.id]?.last?.uplink == .likelyCellular { return .warning }
        switch monitorStates[target.id]?.status ?? .unknown {
        // A reported problem is a warning only; the app still answers, so it is not down.
        case .up: return monitorReportedState(target).map { $0 == .outdated || $0 == .degraded ? .warning : .healthy } ?? .healthy
        case .down: return .error
        case .unknown: return .inactive
        }
    }
    func monitorStatusText(_ target: MonitorTarget) -> String {
        guard target.enabled else { return "Paused" }
        if monitorStates[target.id]?.last?.inconclusive == true { return "Unknown" }
        switch monitorStates[target.id]?.status ?? .unknown {
        case .up:
            if monitorStates[target.id]?.last?.uplink == .likelyCellular { return "Likely cellular" }
            if let reported = monitorReportedState(target), reported == .outdated || reported == .degraded { return reported.title }
            return "Up"
        case .down: return "Down"
        case .unknown: return "Checking…"
        }
    }
    var monitoringSummary: String {
        let count = configuration.monitorTargets.count
        guard count > 0 else { return "No targets" }
        let down = monitorDownCount
        return "\(count) \(count == 1 ? "target" : "targets")" + (down > 0 ? " · \(down) down" : "")
    }
}

/// A target's custom icon, or the template tile for its check type.
private struct WitnessMonitorTargetIcon: View {
    @EnvironmentObject private var model: WitnessAppModel
    let target: MonitorTarget
    var size: CGFloat = 42

    var body: some View {
        let active = model.monitorHealth(target) == .healthy
        if let custom = model.serviceIcons[target.id] {
            Image(nsImage: custom).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
                .saturation(active ? 1 : 0).opacity(model.monitorHealth(target) == .inactive ? 0.55 : 1)
                .accessibilityHidden(true)
        } else {
            ConsoleIconTile(symbol: target.symbol, active: active, size: size)
        }
    }
}

struct WitnessMonitoringPage: View {
    var page: WitnessPage = .monitoring
    @SceneStorage("ruru.monitor.view") private var lastMonitor = WitnessPage.monitoring.rawValue

    private var targets: [MonitorTarget] {
        model.configuration.monitorTargets.filter { page != .connectivity || $0.purpose == .internet }
            .sorted { left, right in
                @MainActor func rank(_ item: MonitorTarget) -> Int {
                    guard item.enabled else { return 3 }
                    switch model.monitorStates[item.id]?.status {
                    case .down: return 0
                    case .up: return 2
                    default: return 1
                    }
                }
                return (rank(left), left.name) < (rank(right), right.name)
            }
    }

    private var groups: [String] {
        page == .locations ? Set(targets.map { $0.location.isEmpty ? "Unassigned" : $0.location }).sorted() : ["Checks"]
    }

    private var internetSummary: String {
        let recent = targets.filter { item in
            guard item.uniFiSite == nil, item.enabled, let result = model.monitorStates[item.id]?.last else { return false }
            return !result.inconclusive && Date().timeIntervalSince(result.time) < Double(item.intervalSeconds * 2 + item.timeoutSeconds)
        }
        guard Set(recent.compactMap { URL(string: $0.url)?.host?.lowercased() }).count >= 2 else {
            if targets.contains(where: { $0.uniFiSite != nil }) {
                return "UniFi reports remote site health. Direct checks run from this Mac."
            }
            return "Add two Internet checks on separate hosts to compare reachability from this Mac."
        }
        let responding = recent.filter { model.monitorStates[$0.id]?.last?.ok == true }.count
        return responding == 0 ? "No recent check succeeded. Check this Mac’s connection first." :
            "\(responding) of \(recent.count) recent checks succeeded from this Mac."
    }
    @EnvironmentObject private var model: WitnessAppModel
    @State private var adding = false
    @State private var discovering = false
    @State private var addingSite = false
    @State private var selectedID: String?

    private var selected: MonitorTarget? { model.configuration.monitorTargets.first { $0.id == selectedID } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ConsolePageHeader(title: "Monitors", subtitle: page == .connectivity ? internetSummary :
                    "Direct checks run from this Mac. UniFi reports remote site and client status.") {
                    HStack(spacing: 10) {
                        if page == .connectivity {
                            Button("UniFi Site…", systemImage: "network") { addingSite = true }
                        } else {
                            Menu("Discover", systemImage: "network") {
                                Button("UniFi Site…") { addingSite = true }
                                Button("Find Devices…") { discovering = true }
                            }.fixedSize()
                        }
                        Button("Add Monitor", systemImage: "plus") { adding = true }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    }
                    .disabled(model.configuration.monitorTargets.count >= MonitorTarget.maxTargets)
                }
                Picker("Show checks", selection: Binding(get: { page }, set: { value in
                    lastMonitor = value.rawValue
                    model.selectedPage = value
                })) {
                    ForEach(WitnessPage.monitorViews) { item in
                        Text(item == .monitoring ? "All" : item.rawValue).tag(item)
                    }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360)
                if targets.isEmpty {
                    ConsoleEmptyState(symbol: "waveform.path.ecg", title: "No checks yet",
                                      detail: "Choose a public address or a local service to monitor.")
                }
                ForEach(groups, id: \.self) { group in
                    let checks = targets.filter { page != .locations || ($0.location.isEmpty ? "Unassigned" : $0.location) == group }
                    if !checks.isEmpty {
                        ConsoleSection(title: group, accessory: { Text("\(checks.count) checks") }, content: {
                            VStack(spacing: 0) {
                                ForEach(checks) { target in
                                    Button { selectedID = target.id } label: { WitnessMonitorRow(target: target) }
                                        .buttonStyle(.plain).accessibilityHint("Shows check history and settings")
                                    if target.id != checks.last?.id { Divider().padding(.leading, 64) }
                                }
                            }.consoleRowGroup()
                        })
                    }
                }
                Label("Monitoring only observes. It never changes ownership, and a down target does not affect failover.",
                      systemImage: "eye").font(.callout).foregroundStyle(.secondary)
            }.padding(.horizontal, 36).padding(.top, 32).padding(.bottom, 40)
                .frame(maxWidth: 1120, alignment: .leading).frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $addingSite) { UniFiSiteSheet().environmentObject(model) }
        .sheet(isPresented: $discovering) { DeviceDiscoveryView().environmentObject(model) }
        .sheet(isPresented: $adding) { WitnessMonitorTargetSheet(target: nil, purpose: page == .connectivity ? .internet : .website).environmentObject(model) }
        .onAppear {
            if let id = model.pendingMonitorTargetID {
                model.pendingMonitorTargetID = nil
                if model.configuration.monitorTargets.contains(where: { $0.id == id }) { selectedID = id }
            }
        }
        .sheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selectedID = nil } })) {
            if let selected { WitnessMonitorDetailSheet(target: selected).environmentObject(model).id(selected.id) }
        }
    }
}

private struct WitnessMonitorRow: View {
    @EnvironmentObject private var model: WitnessAppModel
    let target: MonitorTarget

    var body: some View {
        let state = model.monitorStates[target.id]
        VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 14) {
            WitnessMonitorTargetIcon(target: target)
            VStack(alignment: .leading, spacing: 5) {
                Text(target.name).font(.headline)
                Text(subtitle(state)).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            WitnessMonitorHistoryBar(results: state?.history ?? [], count: 30).frame(width: 120, height: 22)
                .accessibilityHidden(true)
            WitnessStatusBadge(text: model.monitorStatusText(target), health: model.monitorHealth(target))
                .fixedSize().frame(width: target.uniFiSite == nil ? 104 : 128, alignment: .trailing)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        if target.enabled, let last = state?.last, target.uniFiSite != nil || !last.ok || last.inconclusive {
            Text(last.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        }.padding(16).contentShape(Rectangle())
    }

    private func subtitle(_ state: MonitorState?) -> String {
        let address = model.monitorAddress(target)
        if target.uniFiSite != nil { return address + (state?.last?.latencyMilliseconds.map { " · \($0) ms average" } ?? "") }
        var parts = [target.location, target.purpose == .advanced ? target.kind.rawValue : target.purpose.rawValue, address].filter { !$0.isEmpty }
        if model.enhancedMonitoringEnabled, target.enhancedStatus, let app = state?.statusDocument?.app {
            parts = [[app.name, app.version].compactMap { $0 }.joined(separator: " "), address]
        }
        if let last = state?.last, last.ok, !last.inconclusive {
            parts.append(last.latencyMilliseconds.map { "\($0) ms" } ?? last.detail)
        }
        return parts.joined(separator: " · ")
    }
}

/// Newest results on the right. Orange indicates a likely cellular connection.
struct WitnessMonitorHistoryBar: View {
    let results: [MonitorResult]
    let count: Int

    private func color(_ result: MonitorResult) -> Color {
        if result.inconclusive { return .gray.opacity(0.55) }
        if result.uplink == .likelyCellular { return .orange }
        return result.ok ? .green : .red
    }

    var body: some View {
        let recent = Array(results.suffix(count))
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { slot in
                let index = slot - (count - recent.count)
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(index < 0 ? Color.primary.opacity(0.08) : color(recent[index]))
                    .help(index < 0 ? "" : "\(recent[index].time.formatted(date: .omitted, time: .standard)) · \(recent[index].detail)")
            }
        }
    }
}

private struct WitnessMonitorDetailSheet: View {
    @EnvironmentObject private var model: WitnessAppModel
    @Environment(\.dismiss) private var dismiss
    let target: MonitorTarget
    @State private var editing = false
    @State private var confirmingRemoval = false
    @State private var checking = false
    @State private var confirmToken = false
    @State private var tokenCopied = false
    @State private var error: String?
    @State private var availability: [(label: String, summary: UptimeSummary)] = []
    @State private var incidents: [AlertIncident] = []

    var body: some View {
        let state = model.monitorStates[target.id]
        VStack(alignment: .leading, spacing: 20) {
          ScrollView {
           VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 14) {
                WitnessMonitorTargetIcon(target: target, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(target.name).font(.title2.weight(.semibold))
                    Text(model.monitorAddress(target)).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Spacer()
                WitnessStatusBadge(text: model.monitorStatusText(target), health: model.monitorHealth(target))
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 10) {
                fact("Last check", state?.last.map { $0.time.formatted(date: .omitted, time: .standard) + " · " + $0.detail } ?? "Not checked yet")
                fact(target.uniFiSite == nil ? "Response time" : "WAN latency", state?.last?.latencyMilliseconds.map { "\($0) ms" } ?? "—")
                fact(target.uniFiSite == nil ? "Uptime" : "Successful checks", state?.uptime.map { "\(Int(($0 * 100).rounded()))% of last \(state?.history.count ?? 0) checks" } ?? "—")
                fact("Checks", "Every \(Self.duration(target.intervalSeconds)), \(target.timeoutSeconds) s timeout")
                fact("Reported down after", "\(target.failureThreshold) failed \(target.failureThreshold == 1 ? "check" : "checks") in a row")
            }
            if target.purpose == .heartbeat {
                Text("Send POST to \(model.configuration.publicEndpoint)/v1/monitor/check-in with Authorization: Bearer followed by the key. Send one check-in per interval.")
                    .font(.callout).textSelection(.enabled)
                Button(tokenCopied ? "Key copied · Replace…" : "Issue Check-in Key…") { confirmToken = true }
                    .confirmationDialog("Replace the current key and copy a new one?", isPresented: $confirmToken) {
                        Button("Replace & Copy Key") {
                            Task {
                                do { try await model.issueHeartbeatToken(target.id); tokenCopied = true }
                                catch { self.error = error.localizedDescription }
                            }
                        }
                    }
            }
            if model.enhancedMonitoringEnabled, target.enhancedStatus {
                WitnessMonitorAppStatusSection(target: target, state: state)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Recent checks").font(.headline)
                if target.uniFiSite?.cellularISP.isEmpty == false {
                    Text("Orange marks a likely cellular connection. Confirm the active WAN in UniFi.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                WitnessMonitorHistoryBar(results: state?.history ?? [], count: 60).frame(height: 28)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Status changes").font(.headline)
                if let changes = state?.changes, !changes.isEmpty {
                    ForEach(Array(changes.suffix(5).reversed()), id: \.time) { change in
                        HStack {
                            Image(systemName: change.status == .down ? "xmark.octagon.fill" : "checkmark.circle.fill")
                                .foregroundStyle(change.status == .down ? Color.red : Color.green).accessibilityHidden(true)
                            Text(change.status == .down ? "Went down" : change == changes.first && changes.count < MonitorState.changeLimit ? "First seen up" : "Came back up")
                                .font(.callout.weight(.medium))
                            Text(change.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Text(change.time, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                                .font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                } else {
                    Text("No changes since Ruru started watching.").font(.callout).foregroundStyle(.secondary)
                }
            }
            availabilitySection
            incidentsSection
            if let error { ConsoleIssue(title: "Could not complete that", detail: error) }
           }
          }
          .frame(maxHeight: 520)
            HStack {
                Button(target.enabled ? "Pause" : "Resume") {
                    var changed = target
                    changed.enabled.toggle()
                    Task {
                        do { try await model.saveMonitorTarget(changed); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                }
                Button("Remove…", role: .destructive) { confirmingRemoval = true }
                Spacer()
                Button(checking ? "Checking…" : "Check Now") {
                    checking = true
                    Task { await model.checkMonitorNow(target.id); checking = false }
                }.disabled(checking || !target.enabled)
                if target.presence == nil { Button("Edit…") { editing = true } }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .padding(24).frame(width: 560)
        .task(id: target.id) {
            // Durable history from the alert store; refreshed while the sheet is open.
            while !Task.isCancelled {
                availability = await model.monitorUptime(target.id)
                incidents = await model.alertIncidents(subjectKey: "monitoring|monitor|\(target.id)")
                try? await Task.sleep(for: .seconds(15))
            }
        }
        .sheet(isPresented: $editing) {
            if target.uniFiSite != nil {
                UniFiSiteSheet(original: target).environmentObject(model)
            } else {
                WitnessMonitorTargetSheet(target: target).environmentObject(model)
            }
        }
        .confirmationDialog("Remove \(target.name)?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("Remove Target", role: .destructive) {
                Task {
                    do { try await model.removeMonitorTarget(id: target.id); dismiss() }
                    catch { self.error = error.localizedDescription }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Ruru stops checking it, discards its availability history, and archives any open incident. Nothing else is affected.")
        }
    }

    @ViewBuilder private var availabilitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Availability").font(.headline)
            if availability.allSatisfy({ $0.summary.checks == 0 }) {
                Text(model.alertSnapshot.storage.isUsable
                     ? "Ruru is collecting history. Availability over 24 hours, 7 and 30 days appears here."
                     : "Availability history isn't available right now.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 6) {
                    ForEach(availability, id: \.label) { window in
                        GridRow {
                            Text("Last \(window.label)").font(.callout).foregroundStyle(.secondary).gridColumnAlignment(.leading)
                            Text(window.summary.ratio.map { Self.percent($0) } ?? "—").font(.callout.weight(.medium)).monospacedDigit()
                            Text(window.summary.checks == 0 ? "" : "\(window.summary.checks) checks"
                                 + (window.summary.averageLatencyMilliseconds.map { " · avg \($0) ms" } ?? "")
                                 + (window.summary.inconclusive > 0 ? " · \(window.summary.inconclusive) inconclusive" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Checks that couldn't run, such as when this Mac was offline or asleep, aren't counted against availability.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var incidentsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Incidents").font(.headline)
            if incidents.isEmpty {
                Text("No incidents recorded. They appear here when an alert rule opens one.").font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(incidents.prefix(6)) { incident in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: incident.isOpen ? (incident.verification == .unverified ? "questionmark.circle.fill" : "exclamationmark.circle.fill")
                              : (incident.resolution?.isRecovery == true ? "checkmark.circle.fill" : "archivebox.fill"))
                            .foregroundStyle(incident.isOpen ? (incident.verification == .unverified ? Color.orange : Color.red)
                                             : (incident.resolution?.isRecovery == true ? Color.green : Color.secondary))
                            .frame(width: 18).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(incident.isOpen ? (incident.verification == .unverified ? "Open — unverified since restart" : "Open")
                                 : (incident.resolution?.title ?? "Closed")).font(.callout.weight(.medium))
                            Text("\(incident.openedAt.formatted(date: .abbreviated, time: .shortened))" + (incident.resolvedAt.map {
                                " · lasted " + Threshold.durationText(max(1, Int($0.timeIntervalSince(incident.openedAt)))) } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                            if incident.flapCount > 0 { Text("Changed state \(incident.flapCount + 1) times").font(.caption).foregroundStyle(.orange) }
                        }
                    }
                }
            }
        }
    }

    private static func percent(_ ratio: Double) -> String {
        let value = ratio * 100
        return value >= 99.995 ? "100%" : String(format: value >= 99 ? "%.2f%%" : "%.1f%%", value)
    }

    private func fact(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).font(.callout).foregroundStyle(.secondary).gridColumnAlignment(.leading)
            Text(value).font(.callout).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static func duration(_ seconds: Int) -> String {
        seconds < 60 ? "\(seconds) s" : seconds == 60 ? "minute" : seconds % 60 == 0 ? "\(seconds / 60) minutes" : "\(seconds) s"
    }
}

/// Add or edit one target.
struct WitnessMonitorTargetSheet: View {
    @EnvironmentObject private var model: WitnessAppModel
    @Environment(\.dismiss) private var dismiss
    private let existing: MonitorTarget?
    private let targetID: String
    /// nil until the icon is edited; then `.some(nil)` means "use the default".
    @State private var editedIcon: Data??
    @State private var iconError: String?
    @State private var location: String
    @State private var purpose: MonitorTarget.Purpose
    @State private var testResult: String?
    @State private var testing = false
    @State private var name: String
    @State private var kind: MonitorTarget.Kind
    @State private var host: String
    @State private var port: Int
    @State private var url: String
    @State private var dnsQueryName: String
    @State private var interval: Int
    @State private var timeout: Int
    @State private var threshold: Int
    @State private var enabled: Bool
    @State private var needsAttention: Bool
    @State private var enhancedStatus: Bool
    @State private var statusCheck: StatusCheck = .idle
    @State private var saving = false
    @State private var error: String?

    private static let intervals = [30, 60, 120, 300, 600, 1800, 3600]
    private static let timeouts = [5, 10, 15, 20]

    init(target: MonitorTarget?, purpose: MonitorTarget.Purpose = .website) {
        _purpose = State(initialValue: target?.purpose ?? purpose)
        _location = State(initialValue: target?.location ?? "")
        existing = target
        targetID = target?.id ?? UUID().uuidString.lowercased()
        _name = State(initialValue: target?.name ?? "")
        _kind = State(initialValue: target?.kind ?? .http)
        _host = State(initialValue: target?.host ?? "")
        _port = State(initialValue: target?.port ?? 22)
        _url = State(initialValue: target?.url ?? "https://")
        _dnsQueryName = State(initialValue: target?.dnsQueryName ?? "example.com")
        _interval = State(initialValue: target?.intervalSeconds ?? MonitorTarget.defaultInterval)
        _timeout = State(initialValue: target?.timeoutSeconds ?? MonitorTarget.defaultTimeout)
        _threshold = State(initialValue: target?.failureThreshold ?? MonitorTarget.defaultThreshold)
        _enabled = State(initialValue: target?.enabled ?? true)
        _needsAttention = State(initialValue: target?.needsAttention ?? false)
        _enhancedStatus = State(initialValue: target?.enhancedStatus ?? false)
    }

    private enum StatusCheck: Equatable {
        case idle, checking, found(String), notFound(String)
    }

    private var draft: MonitorTarget {
        MonitorTarget(id: targetID,
                      name: name.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind,
                      host: host.trimmingCharacters(in: .whitespacesAndNewlines), port: port,
                      url: url.trimmingCharacters(in: .whitespacesAndNewlines),
                      dnsQueryName: dnsQueryName.trimmingCharacters(in: .whitespacesAndNewlines),
                      intervalSeconds: interval, timeoutSeconds: timeout, failureThreshold: threshold, enabled: enabled,
                      needsAttention: needsAttention, requiresNumericHost: existing?.requiresNumericHost ?? false,
                      enhancedStatus: kind == .http && purpose != .certificate && enhancedStatus,
                      location: location.trimmingCharacters(in: .whitespacesAndNewlines), purpose: purpose)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            WitnessSheetHeader(title: existing == nil ? "Add Monitor" : "Edit Monitor",
                               subtitle: "Ruru checks this on a schedule and tells you when it stops answering.",
                               symbol: "waveform.path.ecg")
            ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LabeledContent("Name") { TextField("Name", text: $name, prompt: Text("e.g. Home NAS or Company website")).labelsHidden() }
                TextField("Location (optional)", text: $location, prompt: Text("AKL, IVC or External"))
                Picker("Monitor", selection: $purpose) {
                    ForEach(MonitorTarget.Purpose.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.onChange(of: purpose) { _, new in
                    if new != .advanced { kind = new == .device ? .tcp : .http }
                    if new != .application { enhancedStatus = false }
                }
                if purpose == .advanced {
                Picker("Check type", selection: $kind) {
                    Text("TCP port").tag(MonitorTarget.Kind.tcp)
                    Text("HTTP(S) address").tag(MonitorTarget.Kind.http)
                    Text("DNS server").tag(MonitorTarget.Kind.dns)
                }
                }
                if purpose == .heartbeat {
                    Text("After saving, open this monitor to issue a check-in key. Two missed intervals make a check overdue.")
                } else {
                switch kind {
                case .tcp:
                    LabeledContent("Host") { TextField("Host", text: $host, prompt: Text("IP address or name, e.g. 192.168.1.20")).labelsHidden() }
                    LabeledContent("Port") { TextField("Port", value: $port, format: .number.grouping(.never)).labelsHidden().frame(width: 100) }
                    Text("Counts as up when a connection to this port opens.").font(.callout).foregroundStyle(.secondary)
                case .http:
                    LabeledContent("Address") { TextField("Address", text: $url, prompt: Text("https://example.com/health")).labelsHidden() }
                    Text(purpose == .certificate ? "Checks HTTPS trust and warns below 14 days remaining." : "Checks for HTTP status 200–399. Redirects are not followed.")
                        .font(.callout).foregroundStyle(.secondary)
#if DEBUG
                    if model.enhancedMonitoringDeveloperEnabled && purpose != .certificate {
                        Toggle("Read app status", isOn: $enhancedStatus)
                        HStack(spacing: 10) {
                            Text(existing == nil
                                 ? "Apps that support Ruru serve a status document at /.well-known/ruru. Ruru looks for one when you add this target and turns this on if it finds it."
                                 : "Apps that support Ruru serve a status document at /.well-known/ruru on this address. Ruru checks that instead and shows the app's version, components and metrics.")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button(statusCheck == .checking ? "Checking…" : "Check Address") { checkStatusDocument() }
                                .disabled(statusCheck == .checking || MonitorTarget.validURL(draft.url) == nil)
                        }
                        switch statusCheck {
                        case .found(let app):
                            Label("Found \(app)", systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(.green)
                        case .notFound(let reason):
                            Label(reason, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
                        case .idle, .checking:
                            EmptyView()
                        }
                    }
#endif
                case .dns:
                    LabeledContent("DNS server") { TextField("DNS server", text: $host, prompt: Text("IP address or name, e.g. 1.1.1.1")).labelsHidden() }
                    LabeledContent("Port") { TextField("Port", value: $port, format: .number.grouping(.never)).labelsHidden().frame(width: 100) }
                    LabeledContent("Query name") { TextField("Query name", text: $dnsQueryName, prompt: Text("example.com")).labelsHidden() }
                    Text("Sends one UDP A-record lookup directly to this server. It is up only when it returns a valid answer.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                }
                DisclosureGroup("Options · every \(interval)s · \(threshold) failed checks") {
                VStack(alignment: .leading, spacing: 14) {
                WitnessServiceIconPicker(image: displayedIcon, templateSymbol: draft.symbol,
                                         onPick: pickIcon, onClear: { editedIcon = .some(nil) }, onError: { iconError = $0 })
                if let iconError { ConsoleIssue(title: "Icon could not be used", detail: iconError) }
                Picker("Check every", selection: $interval) {
                    ForEach(Self.intervals.contains(interval) ? Self.intervals : (Self.intervals + [interval]).sorted(), id: \.self) {
                        Text($0 < 60 ? "\($0) seconds" : $0 == 60 ? "1 minute" : "\($0 / 60) minutes").tag($0)
                    }
                }
                Picker("Give up after", selection: $timeout) {
                    ForEach(Self.timeouts.contains(timeout) ? Self.timeouts : (Self.timeouts + [timeout]).sorted(), id: \.self) { Text("\($0) seconds").tag($0) }
                }
                Picker("Report down after", selection: $threshold) {
                    ForEach(1...5, id: \.self) { Text($0 == 1 ? "1 failed check" : "\($0) failed checks").tag($0) }
                }
                }.padding(.top, 12)
                }
                Toggle("Check this target", isOn: $enabled)
                Toggle("Show on Overview when unreachable", isOn: $needsAttention)
                Text("Adds this target to the issues needing attention. Checks and alerts are unaffected.")
                    .font(.callout).foregroundStyle(.secondary)
                if let error { ConsoleIssue(title: "Target could not be saved", detail: error) }
            }.textFieldStyle(.roundedBorder).padding(4)
            }.frame(maxHeight: 420)
            if let testResult { Text(testResult).font(.callout).lineLimit(2) }
            HStack {
                Button(testing ? "Testing…" : "Test Address") {
                    let probe = draft
                    testing = true
                    Task {
                        let result = await MonitorProbe.run(probe)
                        if probe == draft { testResult = (result.ok ? "Passed · " : "Check · ") + result.detail }
                        testing = false
                    }
                }.disabled(!draft.isValid || testing || saving || purpose == .heartbeat)
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(saving)
                Spacer()
                Button(saving ? "Saving…" : "Save") {
                    saving = true
                    Task {
                        do {
                            if let existing, model.configuration.monitorTargets.first(where: { $0.id == existing.id }) != existing {
                                throw RuruBackup.Failure("This monitor changed. Review its current settings before saving.")
                            }
                            try await model.saveMonitorTarget(draft)
                            if let editedIcon {
                                model.setServiceIcon(editedIcon, for: targetID)
                            } else if existing == nil, kind == .http, let website = MonitorTarget.validURL(draft.url) {
                                Task {
                                    if let icon = try? await RuruServiceIcons.fetchWebsiteIcon(for: website) {
                                        model.setServiceIcon(icon, for: targetID)
                                    }
                                }
                            }
                            dismiss()
                        }
                        catch { self.error = error.localizedDescription; saving = false }
                    }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!draft.isValid || saving)
            }
        }.padding(24).frame(width: 560).interactiveDismissDisabled(saving)
            .serviceIconDrop(onPick: pickIcon, onError: { iconError = $0 })
            .onChange(of: draft) { testResult = nil }
            .onChange(of: kind) { _, newKind in
                if newKind == .dns, port == 0 || port == 22 { port = 53 }
            }
    }

    /// One same-origin request for the status document, as a check with the
    /// target's own restrictions would make. Nothing is saved.
    private func checkStatusDocument() {
        var probe = draft
        probe.kind = .http
        probe.enhancedStatus = true
        statusCheck = .checking
        Task {
            let result = await MonitorProbe.run(probe)
            switch result.status {
            case .document(let document):
                statusCheck = .found([document.app.name, document.app.version].compactMap { $0 }.joined(separator: " "))
                enhancedStatus = true
            case .issue(let issue):
                statusCheck = .notFound(issue.title)
            case nil where result.detail.hasPrefix("HTTP "):
                // The server answered, but with an error instead of a status document
                // (for example 401 when the app has not opened /.well-known/ruru).
                statusCheck = .notFound("The address answered \(result.detail) for /.well-known/ruru, not a status document.")
            case nil:
                statusCheck = .notFound("Could not reach the address (\(result.detail)).")
            }
        }
    }

    private var displayedIcon: NSImage? {
        guard let editedIcon else { return model.serviceIcons[targetID] }
        return editedIcon.flatMap { NSImage(data: $0) }
    }

    private func pickIcon(_ pick: RuruServiceIcons.Pick) {
        editedIcon = .some(pick.png)
        iconError = nil
        // Dropping an app fills in its name unless one has been typed already.
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let suggested = pick.suggestedName { name = suggested }
    }
}

/// The app's own report on an enhanced HTTP(S) monitor. All text is plain and
/// was cleaned when the document was parsed.
private struct WitnessMonitorAppStatusSection: View {
    let target: MonitorTarget
    let state: MonitorState?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("App status").font(.headline)
                Spacer()
                if let document = state?.statusDocument {
                    WitnessStatusBadge(text: state?.statusDocumentIsCurrent == true ? document.state.title : "Stale",
                                       health: state?.statusDocumentIsCurrent == true ? document.state.health : .inactive)
                }
            }
            if let issue = state?.statusIssue {
                Label(issue.title, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
            }
            if let document = state?.statusDocument {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 6) {
                    row("App", [document.app.name, document.app.version, document.app.build.map { "(\($0))" }].compactMap { $0 }.joined(separator: " "))
                    if let reason = document.reasonCode { row("Reason", reason) }
                    if let uptime = document.uptimeSeconds { row("App uptime", Threshold.durationText(max(1, uptime))) }
                    if let time = state?.statusDocumentTime {
                        row("Reported", time.formatted(date: .omitted, time: .standard) + (state?.statusDocumentIsCurrent == true ? "" : " · last check failed"))
                    }
                }
                if !document.components.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(document.components) { component in
                            HStack(spacing: 10) {
                                Image(systemName: component.state.health.symbol).foregroundStyle(component.state.health.tint)
                                    .frame(width: 18).accessibilityHidden(true)
                                Text(component.name).font(.callout.weight(.medium))
                                if let reason = component.reasonCode { Text(reason).font(.caption).foregroundStyle(.secondary) }
                                Spacer()
                                Text(component.state.title).font(.callout).foregroundStyle(.secondary)
                            }.padding(.vertical, 6).padding(.horizontal, 12)
                            if component.id != document.components.last?.id { Divider().padding(.leading, 40) }
                        }
                    }.consoleRowGroup()
                }
                if !document.metrics.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(document.metrics) { metric in
                            WitnessMonitorMetricTile(metric: metric, samples: state?.metricHistory[metric.id] ?? [])
                        }
                    }
                }
                if !document.links.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(document.links, id: \.url) { link in
                            Link(destination: link.url) { Label(link.title, systemImage: "arrow.up.right.square") }
                                .help(link.url.host ?? link.url.absoluteString)
                        }
                    }.font(.callout)
                }
            } else if state?.statusIssue == nil {
                Text("Waiting for the first report from /.well-known/ruru.").font(.callout).foregroundStyle(.secondary)
            }
            Text("Reported by the app itself. Shown for information only; it never affects ownership or failover, and a degraded report does not count as down.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).font(.callout).foregroundStyle(.secondary).gridColumnAlignment(.leading)
            Text(value).font(.callout).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct WitnessMonitorMetricTile: View {
    let metric: MonitorStatusDocument.Metric
    let samples: [MonitorMetricSample]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(metric.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(metric.value, format: .number.precision(.fractionLength(0...2))).font(.title3.weight(.semibold)).monospacedDigit()
                if let unit = metric.unit, unit != "count" { Text(unit).font(.caption).foregroundStyle(.secondary) }
            }
            WitnessSparkline(values: samples.map(\.value)).frame(height: 18).accessibilityHidden(true)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Values oldest → newest, scaled to the visible range.
struct WitnessSparkline: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geometry in
            if values.count > 1, let low = values.min(), let high = values.max() {
                let span = high - low
                Path { path in
                    for (index, value) in values.enumerated() {
                        let x = geometry.size.width * CGFloat(index) / CGFloat(values.count - 1)
                        let y = span == 0 ? geometry.size.height / 2 : geometry.size.height * (1 - CGFloat((value - low) / span))
                        index == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
                    }
                }.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
