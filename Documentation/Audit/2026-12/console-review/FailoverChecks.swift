import Foundation
import XCTest
@testable import WitnessKit

final class FailoverChecks: XCTestCase {
    func testPromotedServerDoesNotRestoreStandbyProtection() {
        checkRecovery(role: .active, status: .ready, owners: ["bot"])
    }

    func testLosingOwnerDoesNotRestoreStandbyProtection() {
        checkRecovery(role: .standby, status: .degraded, owners: [])
    }

    private func checkRecovery(role: ParticipantRole, status: OperationalState, owners: Set<String>) {
        var monitor = OperationalAlertMonitor()
        let start = Date()
        func observe(_ role: ParticipantRole, _ state: OperationalState, _ owners: Set<String>, _ offset: Double) -> [RuruAlert.Kind] {
            let participant = ParticipantObservation(clusterID: "bot", nodeID: "backup", nodeName: "Backup",
                                                      role: role, ageSeconds: 0, fresh: true)
            let report = OperationalStatusObservation(clusterID: "bot", nodeID: "backup", nodeName: "Backup",
                                                       state: state, components: [], ageSeconds: 0, fresh: true)
            return monitor.observe([report], participants: [participant], owners: owners,
                                   serviceNames: ["bot": "SwiftBot"], at: start + offset).alerts.map(\.kind)
        }
        _ = observe(.standby, .ready, ["bot"], 0)
        XCTAssertTrue(observe(.standby, .degraded, ["bot"], 15).contains(.failoverProtectionImpaired))
        let next = observe(role, status, owners, 30)
        XCTAssertFalse(next.contains(.failoverProtectionRestored), "No fresh ready standby exists. Got \(next)")
    }
}
