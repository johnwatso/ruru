import AppKit
import RuruAlerting
import SwiftUI
import WitnessKit

// MARK: Model helpers

extension AlertRule {
    var symbol: String { descriptor?.symbol ?? "bell" }
}

extension AlertSeverity {
    var tint: Color {
        switch self {
        case .info: .secondary
        case .warning: .orange
        case .critical: .red
        }
    }
}

@MainActor
extension WitnessAppModel {
    /// What a rule can be limited to. nil means the trigger is about Ruru itself.
    func alertTargetOptions(for descriptor: TriggerDescriptor) -> [(id: String, name: String)]? {
        switch descriptor.subjectNoun {
        case "monitor": configuration.monitorTargets.map { ($0.id, $0.name) }
        case "service", "server": configuration.services.map { ($0.id, $0.name) }
        default: nil
        }
    }

    func alertTargetText(_ rule: AlertRule) -> String {
        guard let descriptor = rule.descriptor else { return "Unavailable trigger" }
        guard let options = alertTargetOptions(for: descriptor) else { return "Ruru" }
        let noun = descriptor.subjectNoun == "server" ? "servers" : descriptor.subjectNoun + "s"
        if rule.scope.isAll { return "All \(noun)" }
        let names = options.filter { rule.scope.ids.contains($0.id) }.map(\.name)
        switch names.count {
        case 0: return "No matching \(noun)"
        case 1: return names[0]
        default: return "\(names.count) \(noun)"
        }
    }

    func alertRuleSummary(_ rule: AlertRule) -> String {
        guard let descriptor = rule.descriptor else { return "Unavailable in this version" }
        var parts = [alertTargetText(rule)]
        if let spec = descriptor.limit, let limit = rule.limit { parts.append("over \(limit) \(spec.unit)") }
        if descriptor.supportsThreshold, rule.threshold != descriptor.defaultThreshold || rule.threshold.kind != .immediately {
            parts.append(rule.threshold.label.replacingOccurrences(of: "failed", with: descriptor.checkAdjective).lowercasedFirst)
        }
        return parts.joined(separator: " · ")
    }

    func openIncidents(for rule: AlertRule) -> [AlertIncident] {
        alertSnapshot.openIncidents.filter { $0.ruleID == rule.id }
    }

    func reviewIncident(_ incident: AlertIncident) {
        switch RuruIncidentGuidance(incident).destination {
        case .monitor(let id):
            pendingMonitorTargetID = id
            selectedPage = .monitoring
        case .service(let id):
            pendingGuardedServiceID = id
            selectedPage = .guarding
        case .internet: selectedPage = .internet
        case .overview: selectedPage = .overview
        }
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

struct WitnessAlertsPage: View {
    var body: some View { WitnessAlertHistoryView() }
}

private struct WitnessIncidentAdvice: View {
    @EnvironmentObject private var model: WitnessAppModel
    let incident: AlertIncident

    var body: some View {
        let guidance = RuruIncidentGuidance(incident)
        VStack(alignment: .leading, spacing: 5) {
            Text(guidance.detail).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(guidance.action) { model.reviewIncident(incident) }.buttonStyle(.link).font(.caption)
        }.padding(.top, 4)
    }
}

extension AlertHistoryEntry {
    var kindSymbol: String {
        switch kind {
        case .opened: "exclamationmark.circle.fill"
        case .recovered, .stable: "checkmark.circle.fill"
        case .event: "bolt.circle.fill"
        case .reminder: "bell.badge.fill"
        case .flapping: "arrow.triangle.2.circlepath"
        case .archived: "archivebox.fill"
        case .suppressed: "bell.slash.fill"
        }
    }
    var tint: Color {
        switch kind {
        case .recovered, .stable: .green
        case .archived, .suppressed: .secondary
        case .flapping: .orange
        default: severity.tint
        }
    }
    /// A plain-language account of what happened to the notification.
    var deliverySummary: String {
        if let suppressedReason { return "Held back: \(suppressedReason)" }
        if deliveries.isEmpty { return kind == .archived ? "Closed without recovery" : "Recorded only" }
        return deliveries.map { outcome in
            let shared = outcome.sharedWithEntryID == nil ? "" : " · shared with another rule"
            let reason = outcome.message.map { " · \($0)" } ?? ""
            return "\(outcome.destination.title) · \(outcome.status.rawValue.capitalized)\(shared)\(reason)"
        }.joined(separator: "\n")
    }
}

// MARK: History

struct WitnessAlertHistoryView: View {
    @EnvironmentObject private var model: WitnessAppModel

    private var snapshot: AlertSnapshot { model.alertSnapshot }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ConsolePageHeader(title: "Incidents", subtitle: "Acknowledge an issue to silence reminders. Fresh checks confirm recovery.") { EmptyView() }
                if let notice = snapshot.notice { Text(notice).foregroundStyle(.orange) }
                ConsoleSection(title: "Open incidents", accessory: { Text(snapshot.openIncidents.isEmpty ? "None" : "\(snapshot.openIncidents.count)") }, content: {
                    if snapshot.openIncidents.isEmpty {
                        ConsoleEmptyState(symbol: "checkmark.seal", title: "Nothing is open",
                                          detail: "Incidents appear here while a condition lasts, and stay until fresh observations show it has recovered.")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(snapshot.openIncidents) { incident in
                                incidentRow(incident)
                                if incident.id != snapshot.openIncidents.last?.id { Divider().padding(.leading, 48) }
                            }
                        }.consoleRowGroup()
                    }
                })
                ConsoleSection(title: "History", accessory: { Text("\(snapshot.history.count) recent") }, content: {
                    if snapshot.history.isEmpty {
                        ConsoleEmptyState(symbol: "clock.arrow.circlepath", title: "No alerts yet",
                                          detail: "Notifications, recoveries and delivery results appear here.")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(snapshot.history) { entry in
                                historyRow(entry)
                                if entry.id != snapshot.history.last?.id { Divider().padding(.leading, 48) }
                            }
                        }.consoleRowGroup()
                    }
                })
                if !snapshot.storage.isUsable {
                    Label("Alert history isn't being saved, so this list is lost when Ruru quits.", systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 36).padding(.top, 32).padding(.bottom, 40)
        }
    }

    private func incidentRow(_ incident: AlertIncident) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: incident.verification == .unverified ? "questionmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.title3).foregroundStyle(incident.verification == .unverified ? Color.orange : incident.severity.tint)
                .frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(incident.title).font(.callout.weight(.semibold))
                Text(incident.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("\(incident.ruleName) · \(incident.basis.label) · since \(incident.openedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.tertiary)
                if incident.verification == .unverified {
                    Text("Unverified: Ruru restarted and hasn't observed this since. It is not shown as healthy.")
                        .font(.caption).foregroundStyle(.orange)
                }
                if incident.flapping { Text("Intermittent failures. Individual notifications are paused.").font(.caption).foregroundStyle(.orange) }
                WitnessIncidentAdvice(incident: incident)
                if let date = incident.acknowledgedAt {
                    Text("Acknowledged \(date.formatted())").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Acknowledging stops reminders. Recovery still needs a successful check.").font(.caption).foregroundStyle(.secondary)
                    Button("Acknowledge") { Task { await model.acknowledgeIncident(incident.id) } }
                        .controlSize(.small)
                }
            }
            Spacer(minLength: 8)
            WitnessStatusBadge(text: incident.verification == .unverified ? "Unverified" : "Open",
                               health: incident.verification == .unverified ? .warning : .error)
        }.padding(14).accessibilityElement(children: .contain)
    }

    private func historyRow(_ entry: AlertHistoryEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: entry.kindSymbol).font(.title3).foregroundStyle(entry.tint).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title).font(.callout.weight(.semibold))
                Text("\(entry.kind.title) · \(entry.ruleName) · \(entry.subjectName)").font(.caption).foregroundStyle(.secondary)
                if !entry.deliveries.isEmpty {
                    DisclosureGroup(entry.deliveries.contains(where: \.isFailure) ? "Delivery failed" : "Delivery details") {
                        Text(entry.deliverySummary).font(.caption).textSelection(.enabled)
                    }.foregroundStyle(entry.deliveries.contains(where: \.isFailure) ? Color.orange : Color.secondary)
                }
            }
            Spacer(minLength: 8)
            Text(entry.time, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                .help(entry.time.formatted(date: .abbreviated, time: .standard))
        }.padding(14).accessibilityElement(children: .contain)
    }
}
