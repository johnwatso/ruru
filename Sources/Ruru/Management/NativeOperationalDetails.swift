import RuruAlerting
import SwiftUI

struct NativeAssessment: View {
    let screen: ConsoleService
    var body: some View {
        let groups = screen.assessment
        VStack(alignment: .leading, spacing: 12) {
            ForEach(groups.indices, id: \.self) { index in
                let group = groups[index]
                Text(group.name).font(.headline)
                ForEach(group.checks, id: \.name) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.name).fontWeight(.medium)
                            Spacer(minLength: 12)
                            Text(item.result.rawValue).fontWeight(.semibold)
                                .foregroundStyle(item.result == .fail ? Color.red : Color.primary)
                        }
                        Text(item.detail).foregroundStyle(.secondary)
                    }
                }
            }
            Text(ConsoleService.readinessNote).foregroundStyle(.secondary)
        }.font(.callout).padding(.vertical, 8)
    }
}

struct NativeRecoveryHistory: View {
    let rows: [RecoveryRecord]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(RecoveryRecord.note).foregroundStyle(.secondary)
            if rows.isEmpty { Text("No recent ownership or recovery records.") }
            ForEach(rows.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 3) {
                    Text(rows[i].title).bold()
                    Text(rows[i].time.formatted(date: .abbreviated, time: .standard) + " · " + rows[i].detail)
                        .foregroundStyle(.secondary)
                }
            }
        }.font(.callout).padding(.vertical, 8)
    }
}

struct NativeMonitorPolicy: View {
    let window: MonitorWindow
    var body: some View {
        Label(window.summary(at: Date()), systemImage: "bell.slash")
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Deliberately scoped to one monitor. No service policy or lease state is writable here.
struct MonitorMaintenanceEditor: View {
    @EnvironmentObject private var model: WitnessAppModel
    let id: String
    @State private var scheduled = false
    @State private var start = Date().addingTimeInterval(3600)
    @State private var minutes = 60
    @State private var reason = MonitorWindow.reasons[0]
    @State private var submitting = false
    @State private var confirm = false
    @State private var error = ""

    var body: some View {
        let existing = model.alertSnapshot.maintenance[id]
        DisclosureGroup(existing == nil ? "Plan maintenance" : "Manage maintenance") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Only new monitor notifications are muted. Checks, incidents and failover continue.")
                    .foregroundStyle(.secondary)
                if existing == nil {
                    Toggle("Start later", isOn: $scheduled)
                    if scheduled {
                        DatePicker(
                            "Start · \(TimeZone.current.identifier)", selection: $start,
                            displayedComponents: [.date, .hourAndMinute])
                    }
                    Picker("Duration", selection: $minutes) {
                        ForEach([15, 30, 60, 240, 1440, 10080], id: \.self) { minutes in
                            Text(Threshold.durationText(minutes * 60)).tag(minutes)
                        }
                    }
                    Picker("Reason", selection: $reason) {
                        ForEach(MonitorWindow.reasons, id: \.self) { Text($0).tag($0) }
                    }
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
                Button(existing == nil ? "Schedule maintenance…" : "Cancel maintenance…") { confirm = true }
                    .confirmationDialog(
                        existing == nil
                            ? "Mute monitor notifications during this window?"
                            : "Resume normal notification policy?",
                        isPresented: $confirm
                    ) {
                        Button(existing == nil ? "Schedule" : "End maintenance") {
                            guard !submitting else { return }
                            let date = scheduled ? start : Date()
                            let next = MonitorWindow(
                                monitor: id, start: date, end: date + Double(minutes * 60), reason: reason)
                            if existing == nil && scheduled && date < Date() {
                                error = "Choose a future start time."
                                return
                            }
                            error = ""
                            submitting = true
                            Task {
                                defer { submitting = false }
                                do {
                                    try await model.setMonitorWindow(
                                        id, window: existing == nil ? next : nil, expected: existing)
                                } catch { self.error = error.localizedDescription }
                            }
                        }
                    }
            }.font(.callout).padding(.vertical, 8).disabled(submitting)
        }
    }
}
