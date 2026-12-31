import Foundation
import RuruAlerting
import XCTest

@testable import WitnessKit

@MainActor
final class MonitorEvidenceTests: XCTestCase {
    private let internet = MonitorTarget(name: "Site A", kind: .tcp, host: "example.com", port: 443,
                                         failureThreshold: 2, purpose: .internet)

    private func activity(_ id: Int64, _ cluster: String, _ time: Date, _ kind: ParticipantActivityKind,
                          node: String = "node") -> ParticipantActivityRecord {
        .init(id: id, clusterID: cluster, nodeID: node, nodeName: "<node>", time: time,
              kind: kind.rawValue, detail: "do not display untrusted activity text")
    }

    private func observations(_ now: Date) -> MonitorState {
        var state = MonitorState()
        for (elapsed, ok) in [(250.0, true), (150, false), (90, false), (30, true)] {
            state.record(.init(time: now - elapsed, ok: ok, detail: "hidden provider data"), failureThreshold: 2)
        }
        return state
    }

    private func fixture(_ now: Date) -> WitnessAppPreview {
        var sample = WitnessAppPreview(arguments: [], screenshots: false)
        sample.configuration.services = [
            .init(name: "Alpha", clusterID: "a"), .init(name: "Beta", clusterID: "b"), .init(name: "Site A", clusterID: "other")
        ]
        sample.configuration.monitorTargets = [internet]
        for service in sample.configuration.services.prefix(2) {
            sample.configuration.serviceMonitorLinks[service.id] = [internet.id: now - 500]
            sample.pairedNodes[service.clusterID] = [.init(nodeID: "node", token: "fixture", name: "Node")]
            sample.serviceControls[service.clusterID] = ServiceControl(priority: ["node"], automaticFailover: true)
        }
        sample.consoleSample = .now
        sample.state = .running
        sample.snapshot = WitnessSnapshot(recoverySeconds: 0, leases: [], events: [])
        sample.monitorStates = [internet.id: observations(now)]
        sample.participantActivity = [
            activity(5, "a", now - 20, .operationalReady),
            activity(4, "b", now - 63, .operationalUnavailable),
            activity(3, "a", now - 75, .operationalUnavailable),
            activity(2, "b", now - 200, .operationalReady),
            activity(1, "a", now - 210, .operationalReady)
        ]
        return sample
    }

    func testLinksRequireExplicitFullManagementAndCurrentIDs() async throws {
        var sample = fixture(Date())
        sample.configuration.serviceMonitorLinks = [:]
        let service = sample.configuration.services[0]
        let model = WitnessAppModel(preview: true)
        model.supplyConsolePreview(sample, reports: [])
        func command(_ operation: String, _ monitor: String) -> ConsoleCommand {
            ConsoleCommand(id: UUID(), action: "monitorLink", target: service.id, revision: model.consoleRevision,
                           fields: ["monitor": monitor, "operation": operation])
        }
        XCTAssertTrue(model.associatedMonitors(service).isEmpty)
        XCTAssertTrue(model.monitorLinkEditor(service).isEmpty)
        let add = command("link", internet.id)
        XCTAssertTrue(add.sensitive)
        for scope in [ConsoleScope.read, .service, .monitoring] {
            XCTAssertFalse(scope.permits(add, serviceID: service.id))
        }
        do {
            _ = try await model.executeConsole(add)
            XCTFail("Read-only session linked a monitor")
        } catch { XCTAssertTrue(error is ConsoleError) }

        model.console.permitFixtureService(service.id, full: true)
        XCTAssertTrue(model.monitorLinkEditor(service).contains("Link monitor"))
        let before = Date()
        _ = try await model.executeConsole(add)
        let start = try XCTUnwrap(model.configuration.serviceMonitorLinks[service.id]?[internet.id])
        XCTAssertGreaterThanOrEqual(start, before)
        XCTAssertEqual(model.associatedMonitors(service), [internet])
        XCTAssertTrue(model.monitorLinkEditor(service).contains("Unlink monitor"))
        XCTAssertNotEqual(model.consoleRevision, add.revision)
        var stale = command("unlink", internet.id)
        stale.revision = add.revision
        for invalid in [stale, command("link", internet.id), command("unlink", "removed"), command("unknown", internet.id)] {
            do {
                _ = try await model.executeConsole(invalid)
                XCTFail("Invalid link edit succeeded")
            } catch { XCTAssertTrue(error is ConsoleError) }
        }
        XCTAssertEqual(model.configuration.serviceMonitorLinks[service.id]?[internet.id], start)
        _ = try await model.executeConsole(command("unlink", internet.id))
        XCTAssertTrue(model.configuration.serviceMonitorLinks.isEmpty)
        XCTAssertEqual(model.configuration.monitorTargets, [internet])
        XCTAssertEqual(model.monitorStates, sample.monitorStates)
        XCTAssertEqual(model.serviceControls, sample.serviceControls)
    }

    func testSharedIssueUsesConfiguredServicesAndEscapedTypedActivity() {
        let now = Date()
        let sample = fixture(now)
        let model = WitnessAppModel(preview: true)
        model.supplyConsolePreview(sample, reports: [])
        let html = model.possibleSharedIssues()
        XCTAssertTrue(html.contains("Possible shared connectivity issue"))
        XCTAssertTrue(html.contains("within 12s"))
        XCTAssertTrue(html.contains("1 of 2 reported ready again"))
        XCTAssertTrue(html.contains("Check passed again"))
        XCTAssertTrue(html.contains("&lt;node&gt;"))
        XCTAssertFalse(html.contains("hidden provider"))
        XCTAssertFalse(html.contains("untrusted activity"))
        XCTAssertTrue(html.contains("Event #3"))
        XCTAssertTrue(html.contains("Event #4"))
        XCTAssertTrue(html.contains("Event #5"))
        XCTAssertEqual(model.possibleSharedIssues(service: sample.configuration.services[0]), html)
        XCTAssertTrue(model.possibleSharedIssues(service: sample.configuration.services[2]).isEmpty)
        XCTAssertTrue(model.associatedMonitors(sample.configuration.services[2]).isEmpty)
        XCTAssertEqual(model.participantActivity, sample.participantActivity)
        XCTAssertTrue(model.alertSnapshot.openIncidents.isEmpty)
    }

    func testRejectsCoincidenceUnlinkedOrUnavailableEvidenceAndExcludedNodes() {
        let now = Date()
        let baseline = fixture(now)
        let model = WitnessAppModel(preview: true)
        let id = baseline.configuration.services[1].id
        for scenario in ["missing", "retroactive", "out of window", "single service", "app fault", "missing baseline",
                         "paused", "maintenance", "stopped", "excluded", "stale", "unpaired", "listener stopped"] {
            var sample = baseline
            switch scenario {
            case "missing": sample.configuration.serviceMonitorLinks[id] = nil
            case "retroactive": sample.configuration.serviceMonitorLinks[id]?[internet.id] = now - 60
            case "out of window": sample.participantActivity[1] = activity(4, "b", now - 14, .operationalUnavailable)
            case "single service":
                sample.participantActivity[1] = activity(4, "a", now - 63, .operationalUnavailable, node: "second")
                sample.participantActivity[3] = activity(2, "a", now - 200, .operationalReady, node: "second")
            case "app fault": sample.participantActivity[1] = activity(4, "b", now - 63, .operationalDegraded)
            case "missing baseline": sample.participantActivity.removeLast()
            case "paused": sample.configuration.monitorTargets[0].enabled = false
            case "maintenance":
                sample.alertSnapshot.maintenance[internet.id] = .init(monitor: internet.id, start: now - 100,
                                                                       end: now + 100, reason: "Network work")
            case "stopped": sample.serviceControls["a"]?.running = false
            case "excluded": sample.serviceControls["b"]?.maintenance.insert("node")
            case "stale": sample.consoleSample = .now.advanced(by: .seconds(-60))
            case "unpaired": sample.pairedNodes["a"] = []
            default: sample.state = .stopped
            }
            model.supplyConsolePreview(sample, reports: [])
            XCTAssertTrue(model.possibleSharedIssues().isEmpty, scenario)
        }
    }

    func testThresholdTransitionsAreDistinctAndBounded() {
        let now = Date()
        var state = MonitorState()
        func episodes() -> [MonitorEvidence.Episode] {
            MonitorEvidence.episodes(internet, state: state, now: now) { _ in false }
        }
        state.record(.init(time: now - 95, ok: true, detail: ""), failureThreshold: 2)
        state.record(.init(time: now - 90, ok: false, detail: ""), failureThreshold: 2)
        XCTAssertTrue(episodes().isEmpty)
        state.record(.init(time: now - 80, ok: false, detail: ""), failureThreshold: 2)
        state.record(.init(time: now - 70, ok: false, detail: ""), failureThreshold: 2)
        XCTAssertEqual(episodes().count, 1)
        state.record(.init(time: now - 65, ok: true, detail: ""), failureThreshold: 2)
        state.record(.init(time: now - 40, ok: false, detail: ""), failureThreshold: 2)
        state.record(.init(time: now - 35, ok: false, detail: ""), failureThreshold: 2)
        XCTAssertEqual(episodes().count, 2)
        XCTAssertEqual(episodes().first?.restored, now - 65)
        XCTAssertNil(episodes().last?.restored)
        let losses = MonitorEvidence.interruptions(fixture(now).participantActivity, now: now)
        let groups = MonitorEvidence.groups(episodes(), losses: losses, linkedSince: ["a": now - 500, "b": now - 500])
        XCTAssertEqual(groups.count, 1, "The same service losses cannot appear in both groups")
        XCTAssertEqual(groups.first?.episode.sample.time, now - 80)
        XCTAssertTrue(MonitorEvidence.episodes(internet, state: state, now: now + 300) { _ in false }.isEmpty)
        state.record(.init(time: now - 20, ok: false, detail: "", inconclusive: true), failureThreshold: 2)
        XCTAssertTrue(episodes().isEmpty)
    }

    func testTimingBoundariesAndDifferentNodeRecovery() throws {
        let now = Date()
        let anchor = MonitorEvidence.Episode(kind: .down, sample: .init(time: now - 160, ok: false, detail: ""))
        func matching(first: Double, second: Double) -> [MonitorEvidence.Group] {
            let events = [
                activity(1, "a", now - 400, .operationalReady),
                activity(2, "b", now - 400, .operationalReady),
                activity(3, "a", now - first, .operationalUnavailable),
                activity(4, "b", now - second, .operationalUnavailable),
                activity(5, "b", now - 10, .operationalReady, node: "other")
            ]
            let losses = MonitorEvidence.interruptions(events, now: now)
            return MonitorEvidence.groups([anchor], losses: losses, linkedSince: ["a": now - 500, "b": now - 500])
        }
        let group = matching(first: 280, second: 220)
        XCTAssertEqual(group.count, 1)
        XCTAssertTrue(try XCTUnwrap(group.first).losses.allSatisfy { $0.restored == nil })
        XCTAssertTrue(matching(first: 281, second: 221).isEmpty)
        XCTAssertTrue(matching(first: 280, second: 219).isEmpty)
    }

    func testMonitorTabsRouteAndReadOnlyHistory() {
        let sample = fixture(Date())
        let model = WitnessAppModel(preview: true)
        model.supplyConsolePreview(sample, reports: [])
        let html = UI.$permission.withValue(model.consolePermission) { model.monitorPage("Internet") }
        XCTAssertTrue(html.contains("data-page='Internet' class=selected aria-current=page"))
        XCTAssertTrue(html.contains("data-page='Locations'"))
        XCTAssertTrue(html.contains("data-page='Monitors'"))
        XCTAssertTrue(html.contains("data-anchor='\(UI.routeID("Monitors", internet.id))'"))
        XCTAssertTrue(html.contains("Linked services · 2"))
        XCTAssertTrue(html.contains("data-action='history'"))
        XCTAssertFalse(html.contains("data-action='monitorLink'"))
        XCTAssertTrue(model.consolePermission.permits("history", target: internet.id))
    }

    func testUniFiRequiresAPreviousPrimaryAndDistinctUplinkTransition() {
        let now = Date()
        var target = MonitorTarget(name: "Home", kind: .tcp, purpose: .internet)
        target.uniFiSite = .init(hostID: "host", siteID: "site", primaryISP: "Provider", cellularISP: "Backup")
        var state = MonitorState()
        func record(_ time: Date, _ uplink: UniFiUplink) {
            state.record(.init(time: time, ok: true, detail: "PROVIDER_PRIVATE", uplink: uplink), failureThreshold: 2)
        }
        func episodes() -> [MonitorEvidence.Episode] {
            MonitorEvidence.episodes(target, state: state, now: now) { _ in false }
        }
        record(now - 120, .likelyCellular)
        XCTAssertTrue(episodes().isEmpty)
        record(now - 115, .primary)
        record(now - 110, .unidentified)
        record(now - 100, .likelyCellular)
        XCTAssertTrue(episodes().isEmpty)
        record(now - 90, .primary)
        record(now - 70, .likelyCellular)
        record(now - 65, .likelyCellular)
        record(now - 10, .primary)
        XCTAssertEqual(episodes().count, 1)
        XCTAssertEqual(episodes().first?.kind, .cellular)
        XCTAssertEqual(episodes().first?.restored, now - 10)
        let model = WitnessAppModel(preview: true)
        model.monitorStates[target.id] = state
        XCTAssertTrue(model.wanEvidence(target).contains("Primary ISP reported again"))
        XCTAssertFalse(model.wanEvidence(target).contains("PROVIDER_PRIVATE"))
        target.uniFiSite = nil
        XCTAssertTrue(episodes().isEmpty)
        XCTAssertTrue(model.wanEvidence(target).isEmpty)
    }

    func testMaintenanceAndUnknownRemainSeparateFromFailures() {
        let model = WitnessAppModel(preview: true)
        let now = Date()
        var state = MonitorState()
        state.record(.init(time: now - 500, ok: true, detail: ""), failureThreshold: 2)
        state.record(.init(time: now - 140, ok: false, detail: ""), failureThreshold: 2)
        state.record(.init(time: now - 80, ok: false, detail: ""), failureThreshold: 2)
        state.record(.init(time: now - 70, ok: false, detail: "", inconclusive: true), failureThreshold: 2)
        state.record(.init(time: now - 50, ok: true, detail: "", uplink: .likelyCellular), failureThreshold: 2)
        model.alertSnapshot.maintenance[internet.id] = .init(monitor: internet.id, start: now - 140,
                                                              end: now - 80, reason: "Network work")
        model.monitorStates[internet.id] = state
        model.alertSnapshot.maintenance = [:]
        let strip = model.historyStrip(state.history, target: internet)
        XCTAssertTrue(strip.contains("1 passed · 1 failed · 1 unknown · 1 likely cellular · 1 maintenance"))
        XCTAssertTrue(strip.contains("Failed · Maintenance"))
        XCTAssertTrue(strip.contains("Gaps in observations"))
        XCTAssertTrue(strip.contains("role=slider"))
        XCTAssertTrue(strip.contains("aria-valuemax=5"))
        XCTAssertFalse(strip.contains("%"))
        model.monitorStates = [:]
        XCTAssertTrue(model.monitoredDuringMaintenance.isEmpty)
        XCTAssertTrue(model.historyStrip([], target: internet).contains("Waiting for observations"))
    }
}
