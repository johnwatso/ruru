import Foundation

/// An explanation of the Mac's sampled protection predicate. Never requests a transfer or a probe.
extension ConsoleService {
    static let readinessNote =
        "These checks use the latest reports. They do not test a switch or guarantee application recovery."

    enum Finding: String {
        case pass = "Passed"
        case fail = "Failed"
        case warning = "Warning"
        case unknown = "Unknown"
        case stale = "Stale"
        case skipped = "Not applicable"

        var tone: ConsolePage.Tone {
            switch self {
            case .pass: .good
            case .fail: .bad
            case .warning: .warn
            default: .quiet
            }
        }
    }

    struct Check {
        let name: String
        let result: Finding
        let detail: String

        init(_ name: String, _ result: Finding, _ detail: String) {
            self.name = name
            self.result = result
            self.detail = detail
        }
    }

    struct Assessment {
        let name: String
        let checks: [Check]
    }

    var recoveryState: String {
        if !available || !managed { return "Unverified" }
        if !running || !granted { return "Not ready" }
        if standbyShortfall { return "Standby target unmet" }
        if protected { return "Automatic recovery ready" }
        if !auto && !eligible.isEmpty { return "Manual recovery only" }
        return otherNodes.isEmpty ? "No standby configured" : "Not ready"
    }

    var assessment: [Assessment] {
        let serviceChecks = [
            Check(
                "Authority evidence", available ? .pass : .unknown, authority + " · Local lease coordinator"
            ),
            Check(
                "Managed selection", !available ? .unknown : managed ? .pass : .skipped,
                managed
                    ? (running ? "Running policy" : "Service stopped by policy")
                    : "Legacy selection cannot verify automatic recovery."),
            Check(
                "Current grant", !available ? .unknown : !running ? .skipped : granted ? .pass : .warning,
                granted
                    ? "\(owner?.name ?? "") · Term \(term) · \(remaining)s at update"
                    : "No verified running grant."),
            Check(
                "Active application", !granted ? .unknown : readinessWarning == nil ? .pass : .warning,
                readinessWarning
                    ?? (observedRunning ? "Active role and readiness reported." : "Active role unconfirmed.")),
            Check("Application confirmation", !granted || applicationConfirmation == nil ? .unknown : .pass,
                  applicationConfirmation.map { "Application confirmed term \(term) at \($0.formatted()). Historical only." }
                    ?? "No retained application confirmation for the current owner and term."),
            Check("Standby target", minimumReadyStandbys == 0 ? .skipped :
                    !managed || !granted ? .unknown : standbyShortfall ? .warning : .pass, standbySummary),
            Check(
                "Automatic failover",
                !available ? .unknown : !managed || !running ? .skipped : auto ? .pass : .warning,
                !managed
                    ? "No managed policy."
                    : auto ? "Enabled by policy." : "Disabled. Review failover settings on the service."),
            Check(
                "Eligible standby",
                !available ? .unknown : !managed || !running ? .skipped : eligible.isEmpty ? .fail : .pass,
                eligible.isEmpty
                    ? "Pair a standby or review its reports below."
                    : eligible.map(\.name).joined(separator: ", ")),
        ]
        var groups = [Assessment(name: "Coordination", checks: serviceChecks)]
        for node in otherNodes {
            let monitored = available && running && managed && node.paired
            let heartbeat: Finding = node.contactFresh ? .pass : node.heartbeatSeen ? .stale : .unknown
            let app: Finding =
                node.reportFresh == nil || node.reportUnknown
                ? .unknown : node.reportFresh == false ? .stale : node.reportIssue ? .fail : .pass
            let checks = [
                Check(
                    "Pairing", node.paired ? .pass : .fail,
                    node.paired ? "Paired with this service." : "Pair this installation on the service page."),
                Check(
                    "Priority", !monitored ? .skipped : node.priority == nil || node.excluded ? .fail : .pass,
                    node.excluded ? "Excluded by failover policy." : node.rank),
                Check("Heartbeat", available ? heartbeat : .unknown, node.contact),
                Check(
                    "Standby role",
                    !monitored ? .skipped : !node.contactFresh ? heartbeat : node.standbyRole ? .pass : .fail,
                    node.role),
                Check(
                    "Application readiness", available ? app : .unknown,
                    (node.report ?? "No readiness report") + node.reportAge),
                Check(
                    "Takeover candidate",
                    !monitored
                        ? .skipped : node.candidate == nil ? .unknown : node.candidate == true ? .pass : .fail,
                    node.candidateContact + (node.candidate.map {
                        $0 ? "Fresh candidate report." : "Readiness withdrawn. Check the application."
                    } ?? "Waiting for a fresh candidate report.")),
                Check(
                    "Standby eligibility",
                    !available ? .unknown : !managed || !running ? .skipped : node.ready ? .pass : .fail,
                    posture(node, holder: false).reason),
            ]
            groups.append(Assessment(name: node.name, checks: checks))
        }
        return groups
    }
}

extension ConsolePage {
    static func readinessLink(_ s: ConsoleService) -> String {
        let tone: Tone = s.protected && !s.standbyShortfall ? .good : s.running && s.available && s.managed ? .warn : .quiet
        return """
            <button class=inspect data-ref='\(routeID("Services", s.id))' data-inspect='\(s.id.escaped)' aria-label='\(s.protection) · Inspect recovery readiness for \(s.name.escaped)'>
            \(badge(s.protection, tone))</button>
            """
    }

    static func readinessPanel(_ s: ConsoleService) -> String {
        let groups = s.assessment.map { group in
            panel(
                group.name,
                group.checks.map { item in
                    "<div class='line row'><span><b>\(item.name)</b><small>\(item.detail.escaped)</small></span>"
                        + badge(item.result.rawValue, item.result.tone) + "</div>"
                }.joined())
        }.joined()
        return """
            <div class="nodePanel assessment" id=readiness hidden>
            <button class=link data-return>\(icon(22))Back</button>
            <div class=title><h1>Recovery readiness</h1>\(link("Services",s.name.escaped + icon(21),s.id))</div>
            <section><div class="row observed"><h2>\(s.recoveryState)</h2><span>\((s.protected ? s.eligible.map(\.name).joined(separator: ", ") : s.explanation).escaped)</span></div>
            <strong class=outdated>Evidence expired. Waiting for a fresh assessment.</strong>
            <p>\(ConsoleService.readinessNote)</p></section>
            <div class="grid observed">\(groups)</div></div>
            """
    }
}
