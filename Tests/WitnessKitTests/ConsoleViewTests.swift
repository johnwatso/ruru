import RuruAlerting
import SwiftUI
import XCTest

@testable import WitnessKit

@MainActor
final class ConsoleViewTests: XCTestCase {
    // Opt-in export for the browser harness. No listener, real identity or credentials.
    func testViews() throws {
        let folder = ProcessInfo.processInfo.environment["RURU_VIEWS"].map { URL(fileURLWithPath: $0) }
        let pages =
            ConsolePage.names + [
                "More", "Manage", "Choose", "Storage", "Passkeys", "Notifications", "Audit Log",
            ]
        for (name, path) in [
            "index.html": "/", "console.js": "/console.js", "console.css": "/console.css",
        ] {
            if let folder {
                try ConsolePage.asset(path).body.write(to: folder.appendingPathComponent(name))
            }
        }
        for scenario in [
            "sample", "healthy", "empty", "single", "offline", "stale", "manual", "expiring",
            "switching", "authority", "readonly", "restricted", "delayed", "multiple", "unconfirmed",
            "paused",
            "oldSnapshot", "standbyIssue", "ownerIssue", "manyReady", "unpaired", "noReport",
            "partial", "pending", "large", "timeout", "expired", "staleReport", "scheduled", "slow",
        ] {
            var sample = WitnessAppPreview(arguments: ["--preview-alerts"])
            sample.simulateRenewals = false
            sample.monitorIcon = nil
            sample.configuration.services[2].id = "00000000-0000-4000-8000-000000000004"
            sample.alertSnapshot.history[0].incidentID = sample.alertSnapshot.openIncidents[0].id
            sample.alertSnapshot.history[1].incidentID = "recovered"
            sample.alertSnapshot.history[2].incidentID = "recovered"
            for i in sample.configuration.monitorTargets.indices {
                sample.configuration.monitorTargets[i].location = i < 3 ? "Auckland" : "Invercargill"
                if i == 2 { sample.configuration.monitorTargets[i].purpose = .internet }
            }
            if !["sample", "readonly", "restricted", "multiple", "delayed", "large", "slow", "scheduled"]
                .contains(scenario)
            {
                sample.configuration.services = Array(sample.configuration.services.prefix(1))
                sample.configuration.monitorTargets = []
                sample.alertSnapshot.openIncidents = []
                sample.alertSnapshot.history = []
            }
            switch scenario {
            case "healthy":
                let lease = try XCTUnwrap(sample.snapshot?.leases.first { $0.clusterID == "swiftbot" })
                sample.configuration.services[0].minimumReadyStandbys = 1
                sample.participantActivity = [.init(id: 1, clusterID: lease.clusterID, nodeID: lease.ownerNodeID,
                    nodeName: "Home Mac", time: Date(), kind: "applicationReady", detail: "Lease term \(lease.term)")]
            case "scheduled":
                let monitor = sample.configuration.monitorTargets[0].id
                sample.alertSnapshot.maintenance[monitor] = MonitorWindow(
                    monitor: monitor, start: Date() - 120, end: Date() + 1800, reason: "Network work")
            case "slow":
                let monitor = sample.configuration.monitorTargets[0]
                var state = MonitorState()
                state.record(
                    .init(ok: true, latencyMilliseconds: 810, detail: "HTTP 200"), failureThreshold: 3)
                sample.monitorStates[monitor.id] = state
                var incident = sample.alertSnapshot.openIncidents[0]
                incident.subject = .init(
                    source: .monitoring, kind: "monitor", id: monitor.id, name: monitor.name)
                incident.trigger = .monitorSlow
                incident.verification = .verified
                sample.alertSnapshot.openIncidents = [incident]
            case "large":
                for index in 1...40 {
                    sample.configuration.services.append(
                        .init(name: "Service \(index)", clusterID: "group-\(index)"))
                    sample.configuration.monitorTargets.append(
                        .init(name: "Endpoint \(index)", kind: .tcp, port: 443, purpose: .device))
                }
            case "partial", "pending":
                let check = MonitorTarget(name: "Test node", kind: .tcp, port: 443, purpose: .device)
                sample.configuration.monitorTargets = [check]
                if scenario == "partial" {
                    var state = MonitorState()
                    state.record(
                        .init(
                            time: Date().addingTimeInterval(-60), ok: true, latencyMilliseconds: 10, detail: "OK"),
                        failureThreshold: 2)
                    state.record(
                        .init(ok: false, latencyMilliseconds: nil, detail: "Unknown", inconclusive: true),
                        failureThreshold: 2)
                    sample.monitorStates[check.id] = state
                }
            case "manyReady":
                sample.pairedNodes["swiftbot"]?.append(
                    .init(nodeID: "third", token: "fixture", name: "Third Mac"))
                sample.serviceControls["swiftbot"]?.priority.append("third")
                sample.candidateStatus["swiftbot"]?["third"] = true
                sample.participantObservations.append(
                    .init(
                        clusterID: "swiftbot", nodeID: "third", nodeName: "Third Mac", role: .standby,
                        ageSeconds: 1,
                        fresh: true))
            case "unpaired": sample.pairedNodes["swiftbot"]?.removeLast()
            case "expired":
                sample.snapshot = .init(
                    recoverySeconds: 0,
                    leases: [
                        .init(clusterID: "swiftbot", ownerNodeID: "home-mac", term: 42, remainingSeconds: 0)
                    ],
                    events: [])
            case "empty":
                sample.configuration.services = []
                sample.snapshot = .init(recoverySeconds: 0, leases: [], events: [])
                sample.participantObservations = []
            case "manual": sample.serviceControls["swiftbot"]?.automaticFailover = false
            case "single":
                sample.serviceControls["swiftbot"]?.priority = ["home-mac"]
                sample.pairedNodes["swiftbot"]?.removeLast()
                sample.participantObservations.removeLast(2)
            case "stale":
                sample.participantObservations.removeLast(2)
                sample.participantObservations.append(
                    .init(
                        clusterID: "swiftbot", nodeID: "backup-mac",
                        nodeName: "Backup Mac", role: .standby, ageSeconds: 98, fresh: false))
            case "authority": sample.state = .failed
            case "unconfirmed": sample.participantObservations.removeFirst()
            case "paused": sample.serviceControls["swiftbot"]?.running = false
            case "oldSnapshot": sample.consoleSample = .now.advanced(by: .seconds(-10))
            case "offline":
                sample.snapshot = .init(recoverySeconds: 0, leases: [], events: sample.snapshot!.events)
                sample.participantObservations.removeFirst()
            case "expiring":
                sample.snapshot = .init(
                    recoverySeconds: 0,
                    leases: [
                        .init(clusterID: "swiftbot", ownerNodeID: "home-mac", term: 42, remainingSeconds: 2)
                    ], events: [])
            case "delayed":
                var state = MonitorState()
                state.record(
                    .init(
                        time: Date().addingTimeInterval(-3600), ok: true, latencyMilliseconds: 35, detail: "OK"),
                    failureThreshold: 3)
                sample.monitorStates[sample.configuration.monitorTargets[2].id] = state
            case "multiple":
                sample.configuration.services[0].name = String(repeating: "Service", count: 10)
                sample.pairedNodes["swiftbot"]?.append(
                    .init(nodeID: "third", token: "fixture", name: String(repeating: "West", count: 10)))
            default: break
            }
            let model = WitnessAppModel(preview: true)
            model.supplyConsolePreview(
                sample,
                reports: (scenario == "noReport" ? ["home-mac"] : ["backup-mac", "home-mac", "third"]).map {
                    .init(
                        clusterID: "swiftbot", nodeID: $0, nodeName: nil,
                        state: (scenario == "standbyIssue" && $0 == "backup-mac")
                            || (scenario == "ownerIssue" && $0 == "home-mac") ? .degraded : .ready,
                        components: [], ageSeconds: 6, fresh: scenario != "staleReport" || $0 != "backup-mac")
                })
            let id = sample.configuration.services.first?.id ?? ""
            if scenario == "timeout" {
                model.console.moves["swiftbot"] = ("backup-mac", .now.advanced(by: .seconds(-65)))
            }
            if scenario == "switching" { model.console.moves["swiftbot"] = ("backup-mac", .now) }
            if scenario != "readonly" {
                model.console.permitFixtureService(id, full: scenario != "restricted")
            }
            var user = ConsoleIdentity(
                keys: [.init(ref: "test", name: "Laptop", last: Date(), current: true)],
                sessions: [.init(ref: "test", name: "Laptop", since: Date(), current: true)],
                audit: ["18 Dec 08:00  WebUI · Owner · sign in"], origin: "https://manage.example.net")
            user.people = [.init(id: "sam", name: "Sam", online: 1)]
            if scenario == "restricted" {
                user.isOwner = false
                user.name = "Sam"
            }
            var views = [String: String]()
            for page in pages {
                let html = model.renderConsole(page, id, user)
                XCTAssertTrue(html.contains("<main>"))
                XCTAssertEqual(
                    html.contains("class='access'"), scenario == "readonly" || scenario == "restricted")
                views[page] = html
            }
            let overview = try XCTUnwrap(views["Overview"])
            let service = try XCTUnwrap(views["Services"])
            switch scenario {
            case "sample":
                let catalogue = model.renderConsole("Services", "", user)
                XCTAssertTrue(catalogue.contains("Search services"))
                XCTAssertTrue(catalogue.contains("Media Library"))
                XCTAssertTrue(overview.contains("<h2>Critical</h2>"))
                XCTAssertTrue(views["Incidents"]!.contains("Recovered"))
                XCTAssertTrue(views["Incidents"]!.contains("Incident timeline"))
                XCTAssertTrue(views["Monitors"]!.contains("class=spark"))
                XCTAssertFalse(views["Monitors"]!.contains("example.com/health"))
            case "scheduled":
                XCTAssertTrue(views["Monitors"]!.contains("notifications muted"))
                XCTAssertTrue(views["Monitors"]!.contains("data-action='cancelWindow'"))
                XCTAssertTrue(service.contains(">Protected</span>"))
            case "slow":
                XCTAssertTrue(views["Monitors"]!.contains("Open latency warning"))
                XCTAssertTrue(views["Incidents"]!.contains("Degraded Open latency warning"))
                XCTAssertTrue(views["Monitors"]!.contains("810 ms"))
            case "healthy":
                let current = sample.configuration.services[0]
                let screen = model.serviceScreen(current, summaryRevision: "")
                XCTAssertEqual(screen.recoveryState, "Automatic recovery ready")
                XCTAssertTrue(screen.healthy)
                XCTAssertTrue(screen.assessment.flatMap(\.checks).allSatisfy { $0.result == .pass })
                XCTAssertTrue(service.contains("id=readiness"))
                XCTAssertTrue(service.contains("Recovery history"))
                XCTAssertTrue(overview.contains("data-inspect="))
                if let folder {
                    for mode in [ColorScheme.light, .dark] {
                        let window = MonitorWindow(
                            monitor: "test", start: Date() - 120, end: Date() + 1800, reason: "Network work")
                        let view = VStack(alignment: .leading, spacing: 14) {
                            Text("Recovery readiness · " + current.name).font(.title2.bold())
                            NativeAssessment(screen: screen)
                            Divider()
                            Text("Recovery history").font(.headline)
                            NativeRecoveryHistory(rows: Array(model.recoveryHistory(current).prefix(3)))
                            Divider()
                            NativeMonitorPolicy(window: window)
                        }.padding(28).frame(width: 610, alignment: .leading)
                            .background(mode == .light ? Color.white : Color(white: 0.13)).environment(
                                \.colorScheme, mode)
                        let image = try XCTUnwrap(ImageRenderer(content: view).cgImage)
                        let data = try XCTUnwrap(
                            NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                        try data.write(
                            to: folder.appendingPathComponent(
                                mode == .light ? "Native-light.png" : "Native-dark.png"))
                    }
                }
                XCTAssertTrue(overview.contains("<h2>Operational</h2>"))
                XCTAssertTrue(service.contains(">Protected</span>"))
                XCTAssertTrue(service.contains("data-action='switch'"))
                XCTAssertTrue(service.contains("Lease holder · Home Mac"))
                XCTAssertTrue(service.contains("Target · Backup Mac"))
                XCTAssertTrue(service.contains("data-panel='backup-mac'"))
                XCTAssertFalse(service.contains("class=incidentCount"))
                XCTAssertTrue(overview.contains("Home Mac acquired lease"))
                XCTAssertFalse(overview.contains("Failover completed"))
                XCTAssertTrue(views["Monitors"]!.contains("No checks configured"))
            case "single", "manual", "stale":
                XCTAssertTrue(overview.contains("Limited redundancy"))
                XCTAssertTrue(service.contains(">Running</span>"))
                XCTAssertTrue(service.contains(">Unprotected</span>"))
                if scenario != "manual" { XCTAssertFalse(service.contains("data-action='switch'")) }
            case "unconfirmed":
                XCTAssertTrue(service.contains(">Lease held</span>"))
                XCTAssertFalse(service.contains(">Running</span>"))
                XCTAssertTrue(overview.contains("<h2>Unknown</h2>"))
            case "paused":
                XCTAssertTrue(service.contains(">Stopping</span>"))
                XCTAssertFalse(service.contains("data-action='start'"))
                XCTAssertFalse(service.contains("data-action='switch'"))
            case "offline", "authority", "oldSnapshot":
                XCTAssertFalse(service.contains(">Protected</span>"))
                XCTAssertFalse(service.contains("data-action='switch'"))
                XCTAssertFalse(overview.contains("<h2>Operational</h2>"))
            case "switching":
                XCTAssertTrue(service.contains("Waiting for the prior grant to end"))
                XCTAssertFalse(service.contains("data-action='switch'"))
                XCTAssertFalse(views["Manage"]!.contains("data-action='switch'"))
            case "multiple": XCTAssertTrue(service.contains("Unranked"))
            case "readonly": XCTAssertTrue(service.contains("fieldset disabled"))
            case "restricted": XCTAssertFalse(views["Users"]!.contains("adminInvite"))
            case "delayed":
                XCTAssertTrue(views["Internet"]!.contains(">Stale</span>"))
                XCTAssertTrue(overview.contains("<h2>Critical</h2>"))
            case "empty": XCTAssertTrue(overview.contains("<h2>Not configured</h2>"))
            case "expiring":
                let window = try XCTUnwrap(
                    service.components(separatedBy: "data-lease='").dropFirst().first?.split(separator: "'")
                        .first
                        .flatMap { Double($0) })
                XCTAssertTrue((0...2).contains(window))
            case "standbyIssue", "staleReport", "noReport", "unpaired", "expired":
                XCTAssertFalse(service.contains(">Protected</span>"))
                XCTAssertFalse(service.contains("data-action='switch'"))
                XCTAssertFalse(overview.contains("<h2>Operational</h2>"))
                if scenario == "unpaired" { XCTAssertTrue(service.contains(">Unpaired</span>")) }
            case "ownerIssue":
                XCTAssertFalse(model.serviceScreen(sample.configuration.services[0]).healthy)
                XCTAssertTrue(overview.contains("<h2>Degraded</h2>"))
                XCTAssertTrue(service.contains("Application Degraded"))
                XCTAssertTrue(service.contains(">Protected</span>"))
            case "manyReady":
                XCTAssertTrue(service.contains("2 eligible standbys"))
                XCTAssertTrue(service.contains("data-node='third'"))
            case "partial":
                XCTAssertTrue(overview.contains("1 passed · 0 failed · 1 unknown"))
                XCTAssertTrue(overview.contains("<h2>Unknown</h2>"))
            case "pending":
                XCTAssertTrue(overview.contains("Waiting for observations"))
                XCTAssertFalse(overview.contains("All checks healthy"))
            case "large":
                XCTAssertEqual(overview.components(separatedBy: "class=serviceCard").count - 1, 5)
                XCTAssertTrue(overview.contains("Showing 6 of 48"))
                XCTAssertTrue(views["Monitors"]!.contains("Endpoint 40"))
            case "timeout":
                XCTAssertTrue(service.contains("Handover not confirmed"))
                XCTAssertFalse(service.contains("Target grant observed"))
            default: XCTFail("Unknown fixture")
            }
            if let folder {
                try JSONEncoder().encode(views).write(to: folder.appendingPathComponent(scenario + ".json"))
            }
        }
    }
}

extension ConsoleViewTests {
    func testReadinessTransitionsUseSameStandbyAndLeaveGrantIntact() {
        let fixture = WitnessAppPreview(arguments: ["--preview-alerts"])
        var detector = OperationalAlertMonitor()
        let now = Date()
        let lease = fixture.snapshot!.leases.first
        func assess(_ seconds: Double, auto: Bool = true, contact: Bool = true, ready: Bool = true)
            -> [RuruAlert.Kind]
        {
            var sample = fixture
            sample.monitorIcon = nil
            sample.simulateRenewals = false
            sample.serviceControls["swiftbot"]?.automaticFailover = auto
            if !contact { sample.participantObservations.removeAll { $0.nodeID == "backup-mac" } }
            let model = WitnessAppModel(preview: true)
            let report = OperationalStatusObservation(
                clusterID: "swiftbot", nodeID: "backup-mac", nodeName: "Backup Mac",
                state: ready ? .ready : .degraded, components: [], ageSeconds: 1, fresh: true)
            model.supplyConsolePreview(sample, reports: [report])
            let screen = model.serviceScreen(sample.configuration.services[0], summaryRevision: "")
            XCTAssertEqual(screen.protected, auto && contact && ready)
            if !auto && contact && ready { XCTAssertEqual(screen.recoveryState, "Manual recovery only") }
            let result = detector.observe(
                [report], participants: sample.participantObservations,
                owners: ["swiftbot": "home-mac"], serviceNames: ["swiftbot": "SwiftBot"], at: now + seconds,
                uptime: seconds,
                eligibleStandbys: ["swiftbot": Set(screen.eligible.map(\.id))],
                assessments: ["swiftbot": screen])
            XCTAssertEqual(model.snapshot?.leases.first, lease)
            XCTAssertTrue(model.console.moves.isEmpty)
            return result.alerts.map(\.kind)
        }
        XCTAssertTrue(assess(0).isEmpty)
        XCTAssertTrue(assess(10, contact: false).isEmpty)
        XCTAssertTrue(assess(69, contact: false).isEmpty)
        XCTAssertEqual(assess(70, contact: false), [.failoverProtectionImpaired])
        XCTAssertTrue(assess(71, contact: false).isEmpty)
        XCTAssertEqual(assess(80), [.failoverProtectionRestored])
        XCTAssertEqual(assess(81, auto: false), [.failoverProtectionImpaired])
        XCTAssertTrue(assess(82, auto: false).isEmpty)
        XCTAssertEqual(assess(83), [.failoverProtectionRestored])
        XCTAssertEqual(assess(90, ready: false), [.operationalDegraded, .failoverProtectionImpaired])
    }

    func testColdStandbyWarningUsesContinuousManagedEvidenceAndFreshRecovery() throws {
        var fixture = WitnessAppPreview(arguments: ["--preview-alerts"])
        fixture.monitorIcon = nil
        fixture.simulateRenewals = false
        fixture.configuration.services[0].minimumReadyStandbys = 1
        let service = fixture.configuration.services[0]
        let now = Date()
        var detector = OperationalAlertMonitor()
        var engine = AlertEngineCore()
        _ = engine.setRules([AlertRule(name: "Target", trigger: .protectionTargetMissed, cooldownSeconds: 0)], now: now)
        func poll(_ seconds: Double, contact: Bool = false, granted: Bool = true,
                  auto: Bool = true, exclude: Bool = false, target: Int = 1)
            -> (AlertSignal?, [AlertHistoryEntry.Kind]) {
            var sample = fixture
            sample.serviceControls["swiftbot"]?.automaticFailover = auto
            if exclude { sample.serviceControls["swiftbot"]?.maintenance.insert("backup-mac") }
            if !contact { sample.participantObservations.removeAll { $0.nodeID == "backup-mac" } }
            let model = WitnessAppModel(preview: true)
            let report = OperationalStatusObservation(clusterID: "swiftbot", nodeID: "backup-mac",
                nodeName: "Backup", state: .ready, components: [], ageSeconds: 1, fresh: true)
            model.supplyConsolePreview(sample, reports: contact ? [report] : [])
            var screen = model.serviceScreen(service, summaryRevision: "")
            screen.minimumReadyStandbys = target
            let time = now + seconds
            _ = detector.observe(contact ? [report] : [], participants: sample.participantObservations,
                owners: granted ? ["swiftbot": "home-mac"] : [:], serviceNames: ["swiftbot": "SwiftBot"],
                at: time, uptime: seconds, assessments: ["swiftbot": screen])
            XCTAssertEqual(model.snapshot?.leases, fixture.snapshot?.leases)
            var configured = service
            configured.minimumReadyStandbys = target
            let subjects = RuruAlertSubjects(services: [configured])
            let signal = detector.conditionSignals(subjects: subjects, at: time)
                .first { $0.trigger == .protectionTargetMissed }
            let notices = signal.map { signal in
                engine.ingest(signal, now: time).compactMap { effect -> AlertHistoryEntry.Kind? in
                    if case .history(_, let note) = effect { return note?.kind }
                    return nil
                }
            } ?? []
            return (signal, notices)
        }
        XCTAssertNil(poll(0, target: 0).0)
        XCTAssertEqual(poll(1).0?.shape, .condition(.inconclusive))
        // A single sample after a long blind spot must restart grace.
        for t in [200.0, 220, 240, 260, 280, 300, 304] { XCTAssertTrue(poll(t).1.isEmpty) }
        let missed = poll(305)
        XCTAssertEqual(missed.1, [.opened])
        XCTAssertTrue(missed.0?.detail.contains("0 of 1") == true)
        XCTAssertTrue(poll(306).1.isEmpty)
        XCTAssertEqual(poll(307, contact: true, granted: false).0?.shape, .condition(.inconclusive))
        XCTAssertTrue(poll(308, contact: true, exclude: true).1.isEmpty)
        XCTAssertTrue(poll(309, contact: true, auto: false).1.isEmpty)
        XCTAssertTrue(poll(310, contact: true, target: 2).1.isEmpty)
        XCTAssertEqual(poll(311, contact: true).1, [.recovered])
        XCTAssertTrue(poll(312, contact: true).1.isEmpty)
    }

    func testHistoricalConfirmationRequiresCurrentTermServiceAndOwner() throws {
        var sample = WitnessAppPreview(arguments: ["--preview-alerts"])
        sample.simulateRenewals = false
        sample.monitorIcon = nil
        let lease = try XCTUnwrap(sample.snapshot?.leases.first { $0.clusterID == "swiftbot" })
        let stamp = Date()
        for (cluster, node, term, matches) in [
            ("other", lease.ownerNodeID, lease.term, false), ("swiftbot", "other", lease.term, false),
            ("swiftbot", lease.ownerNodeID, lease.term - 1, false), ("swiftbot", lease.ownerNodeID, lease.term, true)
        ] {
            sample.participantActivity = [.init(id: 1, clusterID: cluster, nodeID: node, nodeName: "Mac", time: stamp,
                                               kind: "applicationReady", detail: "Lease term \(term)")]
            let model = WitnessAppModel(preview: true)
            model.supplyConsolePreview(sample, reports: [])
            let screen = model.serviceScreen(sample.configuration.services[0], summaryRevision: "")
            XCTAssertEqual(screen.applicationConfirmation, matches ? stamp : nil)
            XCTAssertNotNil(screen.readinessWarning, "Historical confirmation cannot substitute for a current report")
        }
    }

    func testRevokedPolicyDraftRequiresExplicitSaveAndRejectsStaleSubmission() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LeaseStore(databaseURL: folder.appendingPathComponent("test.duckdb"))
        var service = GuardedService(name: "App", clusterID: "app")
        service.requireLeaseSessions = true
        service.allowsSharedToken = false
        let old = try await store.setControl(.init(priority: ["gone", "A", "B", "also-gone"],
            maintenance: ["gone", "A"]), for: "app", operationID: UUID())
        let model = WitnessAppModel(preview: true)
        let nodes = ["A", "B", "C"].map { WitnessNodeToken(nodeID: $0, token: "fixture", name: $0) }
        let snapshot = try await store.snapshot()
        await model.supplyConsoleSample(store: store, service: service, snapshot: snapshot, nodes: nodes, reports: [])
        let preview = model.manageService(service)
        XCTAssertTrue(preview.contains("remove revoked installations"))
        XCTAssertFalse(preview.contains("value='gone'"))
        let before = await store.serviceControls()
        XCTAssertEqual(before["app"], old)
        let draft = old.reconciled(with: ["A", "B", "C"])
        XCTAssertEqual(draft.priority, ["A", "B", "C"])
        XCTAssertEqual(draft.maintenance, ["A"])
        XCTAssertEqual(old.reconciled(with: ["A", "B", "gone"]).maintenance, ["gone", "A"])
        XCTAssertTrue(old.reconciled(with: []).priority.isEmpty)
        let command = ConsoleCommand(id: UUID(), action: "priority", target: service.id,
            revision: model.serviceScreen(service).rev, fields: ["rank0": "C", "rank1": "B", "rank2": "A"])
        _ = try await model.executeService(command)
        let after = await store.serviceControls()
        XCTAssertEqual(after["app"]?.priority, ["C", "B", "A"])
        XCTAssertEqual(after["app"]?.maintenance, ["A"])
        do { _ = try await model.executeService(command); XCTFail("Accepted stale policy revision") }
        catch { XCTAssertTrue(error is ConsoleError) }
        await model.supplyConsoleSample(store: store, service: service, snapshot: snapshot, nodes: [], reports: [])
        let empty = model.manageService(service)
        XCTAssertTrue(empty.contains("No paired installations remain"))
        XCTAssertFalse(empty.contains("data-action='priority'"))
    }

    func testGrantAndRecoveryAreSeparate() {
        let start = ContinuousClock.now
        let attempt = HandoverAttempt(
            cluster: "svc", serviceID: "app", destination: "new", name: "A",
            origin: "B", priorTerm: 12, preferred: true, requested: Date(), started: start)
        var grant = attempt
        grant.observe(
            .init(clusterID: "svc", ownerNodeID: "new", term: 13, remainingSeconds: 28),
            now: start + .seconds(4))
        XCTAssertTrue(grant.outcome?.contains("grant observed") == true)
        XCTAssertFalse(grant.outcome?.contains("recovered") == true)
        var failure = attempt
        failure.observe(nil, now: start + .seconds(3), failed: true)
        XCTAssertTrue(failure.outcome?.contains("unsuccessful") == true)
        var missed = attempt
        missed.observe(nil, now: start + .seconds(60))
        XCTAssertTrue(missed.outcome?.contains("Unconfirmed") == true)
        let date = Date()
        let release = WitnessEvent(
            clusterID: "svc", id: 1, time: date, action: "Released", nodeID: "old", term: 12)
        let acquire = WitnessEvent(
            clusterID: "svc", id: 2, time: date + 5, action: "Acquired", nodeID: "new", term: 13)
        let same = WitnessEvent(
            clusterID: "svc", id: 2, time: date + 0.341, action: "Acquired", nodeID: "old", term: 13)
        let incident = RecoveryRecord.ownership(same, previous: release, name: "A").detail
        XCTAssertTrue(incident.contains("341 ms"))
        XCTAssertTrue(incident.contains("Same node"))
        XCTAssertTrue(incident.contains("Workload impact unknown"))
        XCTAssertTrue(
            RecoveryRecord.ownership(acquire, previous: release, name: "A").detail.contains("5s"))
        XCTAssertFalse(
            RecoveryRecord.ownership(acquire, previous: nil, name: "A").detail.contains("5s"))
    }

    func testApplicationConfirmationNeedsMatchingGrantForTiming() throws {
        let now = Date()
        let event = ParticipantActivityRecord(
            id: 7, clusterID: "app", nodeID: "b", nodeName: "B",
            time: now, kind: "applicationReady", detail: "Lease term 2")
        let grant = WitnessEvent(
            clusterID: "app", id: 3, time: now - 4, action: "Acquired", nodeID: "b", term: 2)
        let other = WitnessEvent(
            clusterID: "other", id: 1, time: now - 5, action: "Acquired", nodeID: "b", term: 2)
        let old = WitnessEvent(
            clusterID: "app", id: 1, time: now - 15, action: "Acquired", nodeID: "a", term: 1)
        let unmatched = try XCTUnwrap(RecoveryRecord.confirmation(event, grants: [other, old]))
        XCTAssertFalse(unmatched.detail.contains("Grant to"))
        let start = try XCTUnwrap(RecoveryRecord.confirmation(event, grants: [grant]))
        XCTAssertFalse(start.title.contains("transfer"))
        let transfer = try XCTUnwrap(RecoveryRecord.confirmation(event, grants: [grant, old]))
        XCTAssertTrue(transfer.title.contains("transfer"))
        XCTAssertTrue(transfer.detail.contains("4s"))
    }

    func testMaintenanceRequiresFullPolicyAndStepUp() async {
        let model = WitnessAppModel(preview: true)
        for action in ["planWindow", "cancelWindow"] {
            let command = ConsoleCommand(
                id: UUID(), action: action, target: "monitor", revision: "", fields: [:])
            XCTAssertTrue(command.sensitive)
            for scope in [ConsoleScope.read, .service, .monitoring] {
                XCTAssertFalse(scope.permits(command, serviceID: "monitor"))
            }
            XCTAssertTrue(ConsoleScope.full.permits(command, serviceID: nil))
            do {
                _ = try await model.executeConsole(command)
                XCTFail("Read-only session")
            } catch { XCTAssertTrue(error is ConsoleError) }
        }
    }
}
