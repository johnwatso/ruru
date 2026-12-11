import Foundation
import XCTest
@testable import WitnessKit

final class SecurityAuditRegressionTests: XCTestCase {

    // MARK: - AUD-06: Fencing Term Exhaustion Prevention

    func testLeaseAcquireRejectsExcessiveClientTermJump() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = try LeaseStore(databaseURL: tempDir.appendingPathComponent("leases.duckdb"), clock: { 1_000 })
        let evil = LeaseRequest(clusterID: "swiftbot-prod", nodeID: "node-a", term: (1 << 62) - 2)
        let reply = await store.apply(.acquire, request: evil)
        XCTAssertEqual(reply.status, 400, "Client-supplied huge term jump must be rejected before exhausting term space")

        // Legitimate acquire must still succeed at term 1.
        let legit = LeaseRequest(clusterID: "swiftbot-prod", nodeID: "node-a", term: 0)
        let ok = await store.apply(.acquire, request: legit)
        XCTAssertEqual(ok.status, 200)
        let grant = try JSONDecoder().decode(LeaseGrant.self, from: ok.body)
        XCTAssertEqual(grant.term, 1)
    }

    // MARK: - AUD-17: Pairing Code Preserved When Pending Queue Full

    func testPairingDeskDoesNotBurnCodeWhenQueueIsFull() async throws {
        let desk = PairingDesk(clock: { 1_000 })
        for i in 0..<PairingDesk.maxRequests {
            let code = try await desk.createCode(for: "cluster-1")
            let result = await desk.claim(code: code.code, nodeID: "node-\(i)", nodeName: nil)
            if case .accepted = result { continue }
            XCTFail("Expected accepted for request \(i), got \(result)")
        }
        let extraCode = try await desk.createCode(for: "cluster-1")
        let fullResult = await desk.claim(code: extraCode.code, nodeID: "node-overflow", nodeName: nil)
        XCTAssertEqual(fullResult, PairingDesk.ClaimResult.full)

        let activeCodes = await desk.activeCodes()
        XCTAssertTrue(activeCodes.contains(where: { $0.code == extraCode.code }), "Valid pairing code must not be consumed when queue is full")
    }

    // MARK: - AUD-21: Byte-Level IPv6 SSRF Restriction

    func testMonitoringRestrictsExpandedAndNonCanonicalIPv6() {
        XCTAssertTrue(MonitorTarget.isRestrictedHost("0:0:0:0:0:0:0:0"))
        XCTAssertTrue(MonitorTarget.isRestrictedHost("0:0:0:0:0:0:0:1"))
        XCTAssertTrue(MonitorTarget.isRestrictedHost("fe81::1"))
        XCTAssertTrue(MonitorTarget.isRestrictedHost("febf::1"))
        XCTAssertTrue(MonitorTarget.isRestrictedHost("00ff::1"))
        XCTAssertTrue(MonitorTarget.isRestrictedHost("::ffff:127.0.0.1"))
    }

    // MARK: - AUD-22l: Grace-Period Token Expiry Enforced at Auth Time

    func testExpiredPreviousNodeTokenRejectedImmediately() throws {
        let currentToken = String(repeating: "a", count: 40)
        let expiredPreviousToken = String(repeating: "b", count: 40)
        let serviceToken = String(repeating: "c", count: 40)
        let node = WitnessNodeToken(
            nodeID: "node-1",
            token: currentToken,
            previousToken: expiredPreviousToken,
            previousExpires: Date().addingTimeInterval(-60)
        )
        let cred = WitnessServiceCredential(clusterID: "cluster-1", token: serviceToken, nodeTokens: [node])
        let auth = try WitnessAuthorization(services: [cred])

        XCTAssertNil(auth.identity(for: "Bearer \(expiredPreviousToken)"), "Expired grace-period token must be rejected at auth time")
        XCTAssertEqual(auth.identity(for: "Bearer \(currentToken)")?.nodeID, "node-1")
    }
}
