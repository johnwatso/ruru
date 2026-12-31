import Foundation
import RuruAlerting
import XCTest
@testable import WitnessKit

@MainActor
final class OverviewPresentationTests: XCTestCase {
    private func service(_ id: String, app: OperationalState?, backup: Bool = true, available: Bool = true, auto: Bool = true) -> ConsoleService {
        var owner = ConsoleService.Node(id: "primary", name: "Active", ready: false, reason: "Owner")
        owner.active = true
        owner.report = app?.rawValue.capitalized
        owner.reportFresh = app == nil ? nil : true
        owner.reportUnknown = app == .unknown
        owner.reportIssue = app.map { $0 != .ready } ?? false
        let standby = ConsoleService.Node(id: "secondary", name: "Replica", ready: backup, reason: "Waiting")
        return .init(id: id, name: id, rev: "1", icon: "", running: true, managed: true,
                     available: available, owner: owner, standby: standby, preferred: "Active", remaining: 120,
                     auto: auto, failback: false, activity: "")
    }

    func testCountsAreIndependentAndOrderIsStable() {
        let stale = service("Stale", app: .ready)
        var delayed = stale
        delayed.owner?.reportFresh = false
        delayed.owner?.reportIssue = true
        let services = [service("A", app: .ready), service("B", app: .ready, backup: false),
                        service("C", app: .degraded), delayed, service("D", app: nil),
                        service("E", app: .unknown, backup: false)]
        let model = OverviewSummary(services: services,
                                    checks: [.healthy, .degraded, .unknown, .stale, .paused, .pending], incidents: [])
        XCTAssertEqual(model.healthy, 2)
        XCTAssertEqual(model.covered, 4)
        XCTAssertEqual(model.passing, 1)
        XCTAssertEqual(model.serviceRows.map(\.id), ["C", "Stale", "D", "E", "B", "A"])
        XCTAssertEqual(services[3].appStatus.text, "Stale")
        XCTAssertEqual(services[4].appStatus.text, "Awaiting report")
        XCTAssertEqual(services[5].appStatus.text, "Unknown")
        let html = UI.comparison(model.serviceRows)
        XCTAssertFalse(html.contains("data-service='A'"))
        XCTAssertTrue(html.contains("View all services"))
        XCTAssertFalse(html.contains("Discord"))
    }

    func testQuarantineRevokesCurrentClaimsAndManualDoesNotCountAsProtected() {
        let quarantined = service("Archive", app: .ready, available: false)
        XCTAssertEqual(quarantined.appStatus.text, "Unknown")
        XCTAssertFalse(quarantined.protected)
        XCTAssertFalse(quarantined.granted)
        let manual = service("Archive", app: .ready, auto: false)
        XCTAssertEqual(manual.appStatus.text, "Healthy")
        XCTAssertFalse(manual.protected)
        XCTAssertEqual(manual.recoveryState, "Manual recovery only")
        XCTAssertTrue(UI.serviceVitals(manual).contains("Manual only"))
    }

    func testTimelineUses24HourTimeOn12HourHosts() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let midnight = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(UI.clockText(midnight, calendar: calendar), "00:00:00")
        XCTAssertEqual(UI.clockText(midnight + 43200, calendar: calendar), "12:00:00")
        XCTAssertEqual(UI.clockText(midnight + 46994, calendar: calendar), "13:03:14")
        XCTAssertEqual(UI.clockText(midnight + 86399, seconds: false, calendar: calendar), "23:59")
        XCTAssertTrue(UI.clockText(midnight, includeDay: true, calendar: calendar).hasSuffix(" · 00:00:00"))
    }

    func testRepeatGroupingRespectsSourceRecoveryRangeAndOvernight() throws {
        let now = Date(timeIntervalSince1970: 1_735_700_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let night = calendar.startOfDay(for: now).addingTimeInterval(25 * 3600)
        func line(_ age: Double, _ subject: String, _ kind: String = "Lost") -> ConsoleEvent {
            .init(time: night - age, category: "Nodes", id: Int64(age), node: "n1", title: kind,
                  detail: "Report", symbol: 11, tone: .warn, kind: kind, subject: subject)
        }
        let entries = [line(0,"A"), line(2,"B"), line(9,"A"), line(11,"A","Ready"), line(12,"A"),
                       line(3599,"A"), line(3601,"A"), line(8 * 3600, "A"), line(86401,"A")]
        let groups = ConsoleEvent.groups(entries, now: night, calendar: calendar)
        XCTAssertEqual(groups.count, 8)
        XCTAssertEqual(groups.first?.others.count, 1)
        XCTAssertEqual(groups.flatMap { [$0.first] + $0.others }.count, entries.count)
        XCTAssertEqual(groups.filter { $0.ranges.contains("hour") }.count, 5)
        XCTAssertEqual(groups.filter { $0.ranges.contains("night") }.count, 6)
        XCTAssertEqual(groups.filter { $0.ranges.contains("day") }.count, 7)
        XCTAssertEqual(groups.filter { $0.ranges.contains("recent") }.count, 6)
        XCTAssertFalse(groups[0].html.contains("SwiftBot"))
    }

    func testOnlyConsecutiveGrantsWithDifferentOwnersCountAsChanges() {
        let now = Date()
        func grant(_ id: Int64, _ owner: String, term: Int64? = nil, cluster: String = "a",
                   age: Double? = nil, action: String = "Acquired") -> WitnessEvent {
            .init(clusterID: cluster, id: id, time: now - (age ?? 100 - Double(id)),
                  action: action, nodeID: owner, term: term ?? id)
        }
        let grants = [grant(1, "x"), grant(2, "y"), grant(3, "x"), grant(4, "y"), grant(5, "y"),
                      grant(6, "z", action: "Released"), grant(7, "z"), grant(8, "x", cluster: "b"),
                      grant(9, "y", age: -4), grant(10, "z", term: .min)]
        let day = RecordedReliability(events: grants.reversed(), now: now)
        XCTAssertEqual(day.hourlyChanges, ["a": 3])
        XCTAssertEqual(day.changes, 3)
        XCTAssertTrue(day.disclosure.contains("may be incomplete"))
        let older = [grant(1, "x", age: 90000), grant(2, "y", age: 88000), grant(3, "x", age: 7200)]
        XCTAssertEqual(RecordedReliability(events: older, now: now).changes, 1)
        XCTAssertTrue(RecordedReliability(events: older, now: now).hourlyChanges.isEmpty)
        let reversedClock = [grant(1, "x", age: 40), grant(2, "y", age: 120)]
        XCTAssertEqual(RecordedReliability(events: reversedClock, now: now).disclosure, "")
    }

    func testRetainedMetricsCountDistinctIncidentsInsteadOfNotices() {
        let now = Date()
        func entry(_ id: String?, _ kind: AlertHistoryEntry.Kind, age: Double = 10) -> AlertHistoryEntry {
            .init(id: 1, time: now - age, ruleID: UUID(), ruleName: "Test", incidentID: id, trigger: .nodeDegraded,
                  subjectName: "Node", guardedServiceID: nil, kind: kind, title: "Issue", detail: "Test", severity: .warning)
        }
        let entries = [entry("a", .opened), entry("a", .opened), entry("a", .reminder), entry("a", .recovered),
                       entry("b", .recovered), entry("c", .suppressed), entry(nil, .opened),
                       entry("d", .opened, age: -1), entry("e", .recovered, age: 86401)]
        let day = RecordedReliability(history: entries, now: now)
        XCTAssertEqual(day.opened, 1)
        XCTAssertEqual(day.recovered, 2)
        XCTAssertFalse(day.disclosure.contains("Owner changes"))
        XCTAssertTrue(RecordedReliability(history: Array(repeating: entry("x", .event), count: 60) + entries, now: now).disclosure.isEmpty)
    }

    func testReconnectPhaseDoesNotPromoteUnknownReadinessOrStaleOwnership() {
        func evidence(_ code: String, age: Double) -> ApplicationEvidence {
            ApplicationEvidence(report: .init(clusterID: "a", nodeID: "primary", nodeName: "Active", state: .unknown,
                components: [.init(namespace: "swiftbot", id: "discord", state: .unknown, reasonCode: code)],
                ageSeconds: age, fresh: true))
        }
        var s = service("a", app: .unknown)
        s.owner?.diagnostics = evidence("reconnecting", age: 3)
        let live = UI.serviceAdvisory(s, incidents: [])
        XCTAssertTrue(live.contains("Discord · Reconnecting"))
        XCTAssertTrue(live.contains("Readiness unknown"))
        XCTAssertEqual(s.appStatus.text, "Unknown")
        s.owner?.diagnostics = evidence("not_connected", age: 3)
        XCTAssertFalse(UI.serviceAdvisory(s, incidents: []).contains("Reconnecting"))
        s.owner?.diagnostics = evidence("reconnecting", age: 50)
        let stale = UI.serviceAdvisory(s, incidents: [])
        XCTAssertTrue(stale.contains("last reported reconnecting"))
        XCTAssertFalse(stale.contains("still holds"))
    }

    func testOpaqueLinksResolveOnlyTheExactService() throws {
        let model = WitnessAppModel(preview: true)
        let user = ConsoleIdentity(keys: [], sessions: [], audit: [], origin: "https://fixture.invalid")
        let id = "service"
        let locator = UI.routeID("Services", id)
        XCTAssertEqual(locator.count, 32)
        XCTAssertNotEqual(locator, UI.routeID("Monitors", id))
        XCTAssertFalse(locator.contains(id))
        let page = model.renderConsole("Services", "@" + locator, user)
        XCTAssertTrue(page.contains("no longer listed"))
        XCTAssertFalse(page.contains("id=topology"))
        XCTAssertFalse(page.contains(locator))
    }
}
