import SwiftUI
import WitnessKit

/// Use the same permission and standby evidence as the WebUI.
struct ServiceProtection: View {
    @EnvironmentObject private var model: WitnessAppModel
    let service: GuardedService
    let screen: ConsoleService

    private var lease: LeaseStatus? { model.lease(for: service.clusterID) }
    private var renewal: WitnessLeasePresentation {
        .init(
            lease: lease, leaseSeconds: Double(service.leaseSeconds),
            recovering: model.recovering(service.clusterID))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                WitnessStatusBadge(text: screen.status, health: screen.health)
                Text(screen.summary).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 14) {
                device(active: true, node: screen.owner)
                if screen.managed { device(active: false, node: screen.standby) }
            }
            if let move = model.console.moves[service.clusterID],
                move.start.duration(to: .now) < .seconds(180)
            {
                let destination = model.consoleNode(move.node, service)
                let confirmed = screen.granted && screen.owner?.id == move.node
                Label(
                    confirmed
                        ? "Permission granted to \(destination.name)."
                        : (move.start.duration(to: .now) < .seconds(60) && screen.running && screen.available
                            ? "Waiting for \(destination.name) to take over…"
                            : "Switch to \(destination.name) unconfirmed. Review the active device."),
                    systemImage: confirmed ? "checkmark.circle" : "clock")
            }
            DisclosureGroup("Recovery readiness · \(screen.recoveryState)") {
                NativeAssessment(screen: screen)
            }
            DisclosureGroup("Recovery history") {
                let rows = model.recoveryHistory(service)
                NativeRecoveryHistory(rows: rows)
            }
            DisclosureGroup("Lease Details") {
                if screen.available || renewal == .recovering {
                    WitnessLeaseCode(
                        lease: lease, leaseSeconds: Double(service.leaseSeconds),
                        recovering: renewal == .recovering)
                    Text(
                        "Each grant lasts up to \(service.leaseSeconds) seconds. The device can stop earlier. The term increases with each new grant."
                    )
                    .foregroundStyle(.secondary).font(.callout)
                } else {
                    Text("Waiting for current lease information.")
                }
            }.font(.callout)
        }
    }

    private func device(active: Bool, node: ConsoleService.Node?) -> some View {
        let live = screen.available && screen.running
        let ready = live && node?.ready == true
        let title = active ? (screen.granted ? "Lease holder" : "Last grant") : "Standby"
        return VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: active ? "desktopcomputer" : "rectangle.connected.to.line.below")
                .font(.headline).foregroundStyle(active ? Color.ruruPurple : Color.secondary)
            Text(node?.name ?? "None").font(.title2.bold()).textSelection(.enabled)
            if !screen.available {
                Label("Status unavailable", systemImage: "clock")
            } else if active {
                Label(
                    screen.remaining > 0
                        ? "\(screen.running ? renewal.idleCaption : "Expiring") · \(screen.remaining)s left"
                        : "No current permission",
                    systemImage: renewal.symbolName
                )
                .foregroundStyle(renewal == .late || renewal == .critical ? Color.orange : Color.secondary)
            } else if !live {
                Text("Service stopped")
            } else {
                Label(
                    ready ? "Ready to take over" : node?.reason ?? "No standby selected",
                    systemImage: ready ? "checkmark.circle.fill" : "exclamationmark.circle"
                )
                .foregroundStyle(ready ? Color.green : Color.secondary)
            }
        }
        .font(.callout)
        .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .consoleSurface().accessibilityElement(children: .combine)
    }
}
