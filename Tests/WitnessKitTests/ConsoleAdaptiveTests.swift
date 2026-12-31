import Darwin
import Foundation
import RuruAlerting
import XCTest

@testable import WitnessKit

/// Test-only display data. Nothing here starts a listener, checks a host or writes to the authority.
@MainActor
final class ConsoleAdaptiveTests: XCTestCase {
    private enum Scenario: String, CaseIterable {
        case fresh, healthy, swiftBot, generic, fleet, degraded, unprotected, protectedFault
        case ownerless, stale, monitoring, primaryDown, cellular, correlated, recovered
        case maintenance, unavailable, readOnly, maximum, longNames

        var serviceCount: Int {
            switch self {
            case .fresh, .monitoring, .primaryDown, .cellular, .maintenance: 0
            case .fleet, .degraded, .correlated, .readOnly: 3
            case .maximum: 32
            case .longNames: 2
            default: 1
            }
        }

        var monitorCount: Int {
            switch self {
            case .monitoring: 4
            case .maximum: MonitorTarget.maxTargets
            case .fleet, .degraded, .readOnly: 3
            case .primaryDown, .cellular, .correlated, .maintenance, .swiftBot: 1
            default: 0
            }
        }
    }

    private struct Entry: Encodable {
        let scenario: String
        let services: [String]
        let names: [String]
        let monitors: [String]
        let incidents: [String]
        let overviewMS: [Double]
        let overviewCPUms: [Double]
    }

    func testAdaptiveViews() throws {
        let folder = ProcessInfo.processInfo.environment["RURU_VIEWS"].map { URL(fileURLWithPath: $0) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var manifest = [Entry]()
        for scenario in Scenario.allCases {
            var sample = WitnessAppPreview(arguments: ["--preview-setup"], screenshots: false)
            sample.configuration.setup.completed = scenario != .fresh
            sample.showingSetup = scenario == .fresh
            sample.alertSnapshot.started = true
            sample.alertRulesActive = true
            let now = Date()
            addMonitors(scenario, to: &sample, now: now)
            let reports = try addServices(scenario, to: &sample, now: now)
            if scenario == .degraded {
                // Put the warning first in the source, so fixture order cannot mask a ranking error.
                sample.alertSnapshot.openIncidents.reverse()
            }
            if scenario == .unavailable {
                sample.state = .failed
                sample.listenerPort = nil
            }
            XCTAssertTrue(sample.configuration.isValid, scenario.rawValue)
            let services = sample.configuration.services
            let model = WitnessAppModel(preview: true)
            sample.consoleSample = .now
            model.supplyConsolePreview(sample, reports: reports)
            var user = ConsoleIdentity(keys: [], sessions: [], audit: [], origin: "https://fixture.invalid")
            if scenario == .readOnly {
                user.isOwner = false
                user.name = "Sam"
            } else {
                model.console.permitFixtureService(services.first?.id ?? "", full: true)
            }
            var views = [String: String]()
            for page in ["Overview", "Services", "Monitors", "Incidents", "Activity"] {
                views[page] = model.renderConsole(page, "", user)
            }
            for service in services {
                views["Services/" + service.id] = model.renderConsole("Services", service.id, user)
                views["Activity/" + service.id] = model.renderConsole("Activity", service.id, user)
            }
            XCTAssertTrue(views.values.allSatisfy { $0.contains("<main") }, scenario.rawValue)
            let overview = try XCTUnwrap(views["Overview"])
            let screens = services.map { model.serviceScreen($0) }
            XCTAssertEqual(!model.possibleSharedIssues().isEmpty, scenario == .correlated, scenario.rawValue)
            switch scenario {
            case .fresh, .monitoring:
                XCTAssertTrue(screens.isEmpty)
                XCTAssertFalse(overview.contains("SwiftBot"))
            case .healthy, .fleet, .generic:
                XCTAssertTrue(screens.allSatisfy { $0.healthy && $0.appStatus.tone == .good })
                if scenario == .generic {
                    let html = try XCTUnwrap(views["Services/" + services[0].id])
                    XCTAssertFalse(html.contains("Discord"))
                    XCTAssertFalse(html.contains("SwiftBot"))
                }
            case .degraded:
                XCTAssertEqual(screens.filter { $0.appStatus.tone == .warn }.count, 2)
                let summary = OverviewSummary(services: screens, checks: [], incidents: sample.alertSnapshot.openIncidents)
                XCTAssertEqual(summary.healthy, 1)
                XCTAssertEqual(summary.covered, 3)
                XCTAssertEqual(model.overviewIssues(summary).first?.priority, 0)
                let grants = (1...4).map { term in
                    WitnessEvent(clusterID: services[0].clusterID, id: Int64(term), time: now - Double(10 - term),
                                 action: "Acquired", nodeID: term.isMultiple(of: 2) ? "a" : "b", term: Int64(term))
                }
                let records = RecordedReliability(events: grants, now: now)
                let items = model.overviewIssues(summary, records: records)
                XCTAssertEqual(items.filter { $0.key == "changes/" + services[0].id }.count, 1)
                XCTAssertEqual(items.first?.priority, 0)
            case .unprotected:
                XCTAssertEqual(screens[0].appStatus.tone, .good)
                XCTAssertFalse(screens[0].protected)
            case .protectedFault:
                XCTAssertEqual(screens[0].appStatus.tone, .warn)
                XCTAssertTrue(screens[0].protected)
            case .ownerless:
                XCTAssertNil(screens[0].owner)
                XCTAssertFalse(screens[0].granted)
            case .stale:
                XCTAssertEqual(screens[0].owner?.diagnostics?.fresh, false)
                XCTAssertEqual(screens[0].appStatus.tone, .quiet)
                XCTAssertFalse(screens[0].protected)
            case .correlated:
                XCTAssertTrue(overview.contains("Possible shared connectivity issue"))
            case .unavailable:
                XCTAssertFalse(screens[0].available)
                XCTAssertFalse(screens[0].granted)
            case .readOnly:
                XCTAssertTrue(views.values.allSatisfy { !$0.contains("data-action='monitorLink'") })
            case .maximum:
                XCTAssertEqual(screens.count, 32)
                XCTAssertEqual(sample.configuration.monitorTargets.count, 32)
            case .recovered:
                XCTAssertTrue(sample.alertSnapshot.openIncidents.isEmpty)
                XCTAssertTrue(views["Incidents"]?.contains("Recovered") == true)
            default: break
            }
            if let folder {
                let name = "adaptive-" + scenario.rawValue
                try encoder.encode(views).write(to: folder.appendingPathComponent(name + ".json"))
                // Warm, in-process Swift rendering. Excludes transport, encoding and browser layout.
                var cpu = [Double]()
                let times = (0..<10).map { _ in
                    let startCPU = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                    let start = ContinuousClock.now
                    _ = model.renderConsole("Overview", "", user)
                    let elapsed = start.duration(to: .now)
                    cpu.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startCPU) / 1_000_000)
                    return elapsed / .milliseconds(1)
                }
                manifest.append(Entry(
                    scenario: scenario.rawValue, services: services.map(\.id), names: services.map(\.name),
                    monitors: sample.configuration.monitorTargets.map(\.id),
                    incidents: sample.alertSnapshot.openIncidents.map(\.id), overviewMS: times, overviewCPUms: cpu))
            }
        }
        if let folder {
            try encoder.encode(manifest).write(to: folder.appendingPathComponent("adaptive.json"))
        }
    }

    private func addServices(_ scenario: Scenario, to sample: inout WitnessAppPreview,
                             now: Date) throws -> [OperationalStatusObservation] {
        var reports = [OperationalStatusObservation]()
        var leases = [LeaseStatus]()
        var events = [WitnessEvent]()
        for i in 0..<scenario.serviceCount {
            let bot = i == 0 && scenario != .generic && scenario != .longNames
            let lab = !bot && (i == 1 || scenario == .generic)
            let app = bot ? "SwiftBot" : lab ? "LabKit Worker" : "Archive Sync"
            let namespace = bot ? "swiftbot" : lab ? "labkit" : "archive"
            let name: String
            if scenario == .longNames {
                name = (i == 0 ? "Archives " : "Laboratory ") + String(repeating: "Southland", count: 13)
            } else {
                name = i < 3 ? app : "\(app) \(i + 1)"
            }
            let cluster = "\(namespace)-\(i)"
            var service = GuardedService(id: fixtureID(i), name: name, clusterID: cluster,
                                         kind: bot ? .swiftBot : .custom, leaseSeconds: 300)
            service.allowsSharedToken = false
            service.requireLeaseSessions = true
            service.minimumReadyStandbys = 1
            sample.configuration.services.append(service)
            if scenario == .correlated || scenario == .swiftBot {
                sample.configuration.serviceMonitorLinks[service.id] = [sample.configuration.monitorTargets[0].id: now - 600]
            }

            let primary = "home-\(i)", secondary = "backup-\(i)"
            let owner = "Home Mac", backup = "Backup Mac"
            let stale = scenario == .stale || (scenario == .correlated && i == 2)
            let degraded = scenario == .swiftBot || scenario == .protectedFault || scenario == .stale
                || (scenario == .degraded && i < 2) || (scenario == .readOnly && i == 0)
            let eligible = scenario != .unprotected && scenario != .swiftBot
            sample.pairedNodes[cluster] = [.init(nodeID: primary, token: "fixture", name: owner),
                                           .init(nodeID: secondary, token: "fixture", name: backup)]
            sample.serviceControls[cluster] = .init(priority: [primary, secondary], automaticFailover: true)
            sample.candidateStatus[cluster] = [secondary: eligible && scenario != .stale]
            if scenario != .ownerless {
                leases.append(.init(clusterID: cluster, ownerNodeID: primary, term: 42,
                                    remainingSeconds: 276, ownerNodeName: owner))
                events.append(.init(clusterID: cluster, id: Int64(i + 1), time: now - 1800,
                                    action: "Acquired", nodeID: primary, term: 42, nodeName: owner))
            }
            for (node, display) in [(primary, owner), (secondary, backup)] {
                let active = node == primary && scenario != .ownerless
                let old = active ? stale : scenario == .stale
                let age = old ? 150.0 : 3.0
                sample.participantObservations.append(.init(
                    clusterID: cluster, nodeID: node, nodeName: display, role: active ? .active : .standby,
                    ageSeconds: age, fresh: !old))
                if scenario == .longNames && i == 1 { continue }
                let fault = degraded && active
                let state: OperationalState = fault ? .degraded : .ready
                let reason = fault ? (bot ? "reconnecting" : "queue_delayed") : nil
                let component = bot ? "gateway" : lab ? "queue" : "storage"
                let diagnostic = RuruApplicationDiagnostics(
                    app: .init(id: namespace, name: app), reasonCode: reason,
                    labels: [
                        .init(id: component, name: bot ? "Discord gateway" : lab ? "Job queue" : "Object storage", dependency: true),
                        .init(id: "local", name: bot ? "Command handler" : lab ? "Scheduler" : "File scanner")
                    ],
                    metrics: [
                        .init(id: "latency", name: "Latency", value: fault ? 620 : 33, unit: "ms"),
                        .init(id: "pending", name: lab ? "Queued jobs" : bot ? "Pending events" : "Pending files",
                              value: fault ? 45 : 4, unit: "count")
                    ])
                let components: [OperationalComponent] = [
                    .init(namespace: namespace, id: component, state: state, reasonCode: reason),
                    .init(namespace: namespace, id: "local", state: .ready)
                ]
                XCTAssertTrue(diagnostic.isValid(for: components.map { ($0.namespace, $0.id, $0.reasonCode) }))
                reports.append(.init(clusterID: cluster, nodeID: node, nodeName: display, state: state,
                                     components: scenario == .longNames ? [] : components, ageSeconds: age, fresh: !old,
                                     diagnostics: scenario == .longNames ? nil : diagnostic, receivedAt: now - age))
            }
            func record(_ age: Double, _ kind: String, _ detail: String) -> ParticipantActivityRecord {
                .init(id: Int64(sample.participantActivity.count + 1), clusterID: cluster, nodeID: primary,
                      nodeName: owner, time: now - age, kind: kind, detail: detail)
            }
            if scenario != .ownerless {
                sample.participantActivity.append(record(1795, "applicationReady", "Lease term 42"))
                sample.participantActivity.append(record(400, "operationalReady", "Application reported ready"))
            }
            if scenario == .correlated {
                sample.participantActivity.append(record(90 - 6 * Double(i), "operationalUnavailable", "Reports unavailable"))
                if i < 2 {
                    sample.participantActivity.append(record(35, "operationalReady", "Application reported ready"))
                }
            } else if degraded || scenario == .recovered {
                sample.participantActivity.append(record(260, "operationalDegraded", "Application reported degraded"))
                if scenario == .recovered {
                    sample.participantActivity.append(record(40, "operationalReady", "Application reported ready"))
                }
                if !stale {
                    let subjects = RuruAlertSubjects(services: [service])
                    let subject = try XCTUnwrap(subjects.node(clusterID: cluster, nodeID: primary, name: owner))
                    let issue = AlertIncident(
                        id: fixtureID(200 + i), ruleID: UUID(), ruleName: name + " readiness",
                        trigger: .nodeDegraded, subject: subject,
                        severity: i == 0 ? .critical : .warning, basis: .applicationReported,
                        title: "\(name) reported degraded", detail: bot ? "Discord gateway reconnecting" : "Job queue delayed",
                        openedAt: now - 260)
                    addIncident(issue, to: &sample, recovered: scenario == .recovered ? now - 40 : nil)
                }
            }
        }
        sample.participantActivity.sort { $0.time > $1.time }
        sample.snapshot = .init(recoverySeconds: 0, leases: leases, events: events,
                                participantActivity: sample.participantActivity)
        return reports
    }

    private func addMonitors(_ scenario: Scenario, to sample: inout WitnessAppPreview, now: Date) {
        for i in 0..<scenario.monitorCount {
            let site = [.primaryDown, .cellular, .correlated].contains(scenario)
            let down = scenario == .primaryDown || scenario == .maintenance
            let id = fixtureID(100 + i)
            var target: MonitorTarget
            if site {
                target = .init(id: id, name: "UniFi gateway", kind: .tcp, failureThreshold: 1,
                               needsAttention: true, location: "Invercargill", purpose: .internet)
                target.uniFiSite = .init(hostID: "one:1", siteID: "home", primaryISP: "Fibre", cellularISP: "Mobile")
            } else if scenario == .swiftBot {
                target = .init(id: id, name: "Invercargill", kind: .tcp, host: "192.0.2.10", port: 443,
                               failureThreshold: 3, location: "Invercargill", purpose: .internet)
            } else if i == 1 {
                target = .init(id: id, name: "Status website", kind: .http,
                               url: "https://www.example.com/health", location: "Auckland", purpose: .website)
            } else if i == 2 {
                target = .init(id: id, name: "Backup heartbeat", kind: .tcp, location: "Auckland", purpose: .heartbeat)
            } else {
                target = .init(id: id, name: i == 0 ? "Office router" : "Appliance \(i + 1)",
                               kind: .tcp, host: "192.0.2.\(i + 1)", port: 443, failureThreshold: 1,
                               location: "Invercargill", purpose: .device)
            }
            sample.configuration.monitorTargets.append(target)
            var state = MonitorState()
            for step in (0..<(scenario == .swiftBot ? 30 : 24)).reversed() {
                let time = now - 30 - Double(step * 60)
                let fault = step < 2
                let ok = !fault || !down
                var reading: UniFiSiteReading?
                if site {
                    let period = now - 90 - Double((step + 3) / 5 * 300)
                    reading = .init(receivedAt: time, period: period, links: [
                        .init(id: "wan", state: fault ? .down : .active,
                              latencyMilliseconds: fault ? nil : 14, lossPercent: fault ? 100 : 0),
                        .init(id: "wan2", state: fault && ok ? .active : .down,
                              latencyMilliseconds: fault && ok ? 71 : nil, lossPercent: fault && ok ? 1 : nil)
                    ], expectedLinks: 2)
                }
                let uplink: UniFiUplink = fault ? (ok ? .likelyCellular : .unidentified) : .primary
                let missing = scenario == .swiftBot && step < 14
                let result = MonitorResult(
                    time: time, ok: ok, latencyMilliseconds: ok && !missing ? (site && fault ? 71 : 12 + step % 7) : nil,
                    detail: ok ? "Available" : "Connection failed", inconclusive: missing, uplink: site && ok ? uplink : nil, siteReading: reading)
                state.record(result, failureThreshold: target.failureThreshold)
            }
            sample.monitorStates[id] = state
            if scenario == .maintenance {
                sample.alertSnapshot.maintenance[id] = .init(
                    monitor: id, start: now - 120, end: now + 1800, reason: "Router replacement")
            } else if site {
                let issue = AlertIncident(
                    id: fixtureID(300), ruleID: UUID(), ruleName: "Internet access",
                    trigger: down ? .monitorUnavailable : .monitorCellular,
                    subject: RuruAlertSubjects().monitor(target),
                    severity: down ? .critical : .warning, basis: .applicationReported,
                    title: down ? "Primary WAN unavailable" : "Likely using cellular backup",
                    detail: down ? "Gateway check failed." : "The latest WAN period shows activity on the mapped mobile ISP.",
                    openedAt: now - 90)
                addIncident(issue, to: &sample)
            }
        }
    }

    private func addIncident(_ issue: AlertIncident, to sample: inout WitnessAppPreview, recovered: Date? = nil) {
        func history(_ time: Date, _ kind: AlertHistoryEntry.Kind) -> AlertHistoryEntry {
            .init(id: Int64(sample.alertSnapshot.history.count + 1), time: time, ruleID: issue.ruleID,
                  ruleName: issue.ruleName, incidentID: issue.id, trigger: issue.trigger, subjectName: issue.subject.name,
                  guardedServiceID: issue.subject.groupID, kind: kind,
                  title: kind == .opened ? issue.title : "\(issue.subject.groupName ?? issue.subject.name) recovered",
                  detail: kind == .opened ? issue.detail : "Application reported ready.", severity: issue.severity)
        }
        sample.alertSnapshot.history.insert(history(issue.openedAt, .opened), at: 0)
        if let recovered {
            sample.alertSnapshot.history.insert(history(recovered, .recovered), at: 0)
        } else {
            sample.alertSnapshot.openIncidents.append(issue)
        }
    }

    private func fixtureID(_ index: Int) -> String {
        String(format: "00000000-0000-4000-8000-%012d", index + 1)
    }
}
