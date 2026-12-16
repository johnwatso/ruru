import Foundation
@testable import RuruAlerting
import XCTest
@testable import WitnessKit

final class FailoverProtectionTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private let subjects = RuruAlertSubjects(services: [
        GuardedService(name: "SwiftBot", clusterID: "bot", kind: .swiftBot)
    ])
    private var monitor = OperationalAlertMonitor()
    private var engine = AlertEngineCore()

    override func setUp() {
        super.setUp()
        _ = engine.setRules([AlertRule(name: "Protection", trigger: .protectionImpaired, cooldownSeconds: 0)], now: start)
    }

    private enum Change {
        case none, impaired, restored, restoredAfterRestart
    }

    private func poll(_ offset: Double, owner: String? = "primary", node: String = "backup",
                      role: ParticipantRole = .standby, roleFresh: Bool = true, state: OperationalState = .ready,
                      eligible: [String: Set<String>] = [:], expecting change: Change = .none,
                      file: StaticString = #filePath, line: UInt = #line) throws -> AlertSignal.Shape {
        let now = start + offset
        let participant = ParticipantObservation(clusterID: "bot", nodeID: node, nodeName: node,
                                                 role: role, ageSeconds: roleFresh ? 0 : 46, fresh: roleFresh)
        let report = OperationalStatusObservation(clusterID: "bot", nodeID: node, nodeName: node,
                                                  state: state, components: [], ageSeconds: 0, fresh: true)
        let result = monitor.observe([report], participants: [participant], owners: owner.map { ["bot": $0] } ?? [:],
                                     serviceNames: ["bot": "SwiftBot"], at: now, uptime: offset, eligibleStandbys: eligible)
        let signal = try XCTUnwrap(monitor.conditionSignals(subjects: subjects, at: now)
            .first { $0.trigger == .protectionImpaired }, file: file, line: line)
        let notices = engine.ingest(signal, now: now).compactMap { effect -> AlertHistoryEntry.Kind? in
            if case .history(_, let note) = effect { return note?.kind }
            return nil
        }
        let expected: [AlertHistoryEntry.Kind] = switch change {
        case .none: []
        case .impaired: [.opened]
        case .restored, .restoredAfterRestart: [.recovered]
        }
        XCTAssertEqual(notices, expected, file: file, line: line)
        // A fresh monitor has no prior edge to log. The rule engine can still
        // resolve an incident it remembers from before the monitor restarted.
        XCTAssertEqual(result.alerts.filter { $0.kind == .failoverProtectionImpaired }.count,
                       change == .impaired ? 1 : 0, file: file, line: line)
        XCTAssertEqual(result.alerts.filter { $0.kind == .failoverProtectionRestored }.count,
                       change == .restored ? 1 : 0, file: file, line: line)
        XCTAssertEqual(result.events.filter { $0.kind == .failoverProtectionRestored }.count,
                       change == .restored ? 1 : 0, file: file, line: line)
        return signal.shape
    }

    func testReadyButExcludedStandbyCannotRestoreProtection() throws {
        _ = try poll(0, eligible: ["bot": ["backup"]])
        _ = try poll(1, eligible: ["bot": []], expecting: .impaired)
        _ = try poll(2, eligible: ["bot": []])
        _ = try poll(3, eligible: ["bot": ["backup"]], expecting: .restored)
    }

    private func impair() throws {
        XCTAssertEqual(try poll(0), .condition(.clear))
        guard case .condition(.active) = try poll(15, state: .degraded, expecting: .impaired) else {
            return XCTFail("A previously ready standby degraded")
        }
    }

    func testReadyNodeBeforeFirstOwnerDoesNotEstablishProtection() throws {
        XCTAssertEqual(try poll(0, owner: nil), .condition(.inconclusive))
        XCTAssertEqual(try poll(15, owner: "backup", role: .active), .condition(.inconclusive))
        XCTAssertEqual(try poll(30, owner: "backup", node: "primary"), .condition(.clear))
    }

    func testPromotedServerDoesNotRestoreStandbyProtection() throws {
        try impair()
        _ = try poll(30, owner: "backup", role: .active)
        // The lease can change before a server updates its reported role.
        _ = try poll(45, owner: "backup", role: .standby)
        XCTAssertEqual(try poll(60, owner: "backup", node: "primary", expecting: .restored), .condition(.clear))
        XCTAssertEqual(try poll(75, owner: "backup", node: "primary"), .condition(.clear))
    }

    func testLosingOwnerAndRegainingItWithTheSameFaultDoesNotReopenAnIncident() throws {
        try impair()
        XCTAssertEqual(try poll(30, owner: nil, state: .degraded), .condition(.inconclusive))
        guard case .condition(.active) = try poll(45, state: .degraded) else {
            return XCTFail("The standby has not recovered")
        }
        XCTAssertEqual(try poll(60, expecting: .restored), .condition(.clear))
    }

    func testLosingOwnerDoesNotRestoreStandbyProtection() throws {
        try impair()
        XCTAssertEqual(try poll(30, owner: nil, state: .degraded), .condition(.inconclusive))
        XCTAssertEqual(try poll(45, owner: nil), .condition(.inconclusive))
        XCTAssertEqual(try poll(60, expecting: .restored), .condition(.clear))
    }

    func testStaleRoleAndMonitorRestartCannotClearAnOpenIncident() throws {
        try impair()
        XCTAssertEqual(try poll(30, roleFresh: false), .condition(.inconclusive))
        monitor = OperationalAlertMonitor()
        XCTAssertEqual(try poll(45, role: .active), .condition(.inconclusive))
        XCTAssertEqual(try poll(60, expecting: .restoredAfterRestart), .condition(.clear))
    }
}
