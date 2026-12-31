import Foundation
import WitnessKit

/// Plain display values for one node's report. Ownership, eligibility, notices
/// and service identity come from the existing console and authority models.
/// HTML renderers must escape text, including validated application labels.
struct ApplicationEvidence: Sendable {
    struct Component: Sendable {
        let name: String
        let state: OperationalState
        let reason: String?
        let dependency: Bool
    }

    struct Metric: Sendable {
        let name: String
        let value: Double
        let unit: String?

        var display: String {
            let number = value.formatted(.number.precision(.fractionLength(0...3)))
            guard let unit, unit != "count" else { return number }
            return number + (unit == "%" ? "" : " ") + unit
        }
    }

    let name: String?
    let summary: String
    let state: OperationalState
    let reportedAt: Date
    let fresh: Bool
    let retained: Bool
    let remainingSeconds: Double
    let components: [Component]
    let metrics: [Metric]

    init(report: OperationalStatusObservation, elapsed: Double = 0, now: Date = Date()) {
        let metadata = report.diagnostics
        let words = RuruApplicationDiagnostics.displayText(forCode:)
        name = metadata?.app.name
        state = report.state
        let interval = report.receivedInstant?.duration(to: .now).components
        let sinceReceipt = Double(interval?.seconds ?? 0) + Double(interval?.attoseconds ?? 0) / 1e18
        let age = max(sinceReceipt, report.ageSeconds + max(0, elapsed))
        reportedAt = report.receivedAt ?? now.addingTimeInterval(-age)
        retained = age < OperationalStatusRegistry.retentionSeconds
        fresh = report.fresh && age < OperationalStatusRegistry.freshSeconds
        remainingSeconds = fresh ? OperationalStatusRegistry.freshSeconds - age : 0

        components = report.components.enumerated().map { index, component in
            let label = metadata?.labels.first { $0.id == component.id }
            return Component(name: label?.name ?? words(component.id) ?? "Component \(index + 1)",
                             state: component.state, reason: component.reasonCode.flatMap(words),
                             dependency: label?.dependency == true)
        }
        metrics = metadata?.metrics.map { Metric(name: $0.name, value: $0.value, unit: $0.unit) } ?? []
        let matching = components.filter { $0.state == report.state }
        let reason = metadata?.reasonCode.flatMap(words) ?? (matching.count == 1 ? matching.first?.reason : nil)
        switch report.state {
        case .ready: summary = "Ready"
        case .unknown: summary = "Unknown"
        case .degraded: summary = reason ?? "Degraded"
        case .synchronizing: summary = reason ?? "Synchronising"
        case .outdated: summary = reason ?? "Outdated"
        }
    }
}
