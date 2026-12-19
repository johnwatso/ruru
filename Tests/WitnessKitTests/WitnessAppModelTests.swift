import XCTest
@testable import WitnessKit

@MainActor
final class WitnessAppModelTests: XCTestCase {
    func testMenuBarOwlPreservesAttentionAndErrorPriority() {
        typealias Icon = WitnessAppModel.MenuBarIcon
        XCTAssertEqual(Icon(health: []), .normal)
        XCTAssertEqual(Icon(health: [.inactive]), .attention)
        XCTAssertEqual(Icon(health: [.warning]), .attention)
        XCTAssertEqual(Icon(health: [.warning, .error, .inactive]), .error)
    }

    func testLegacyMenuBarOnlySettingsPreserveStartupAndServiceSummary() async throws {
        let model = WitnessAppModel(preview: true)
        let summary = model.menuServiceSummary
        XCTAssertTrue(summary.hasPrefix("SwiftBot · "))
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(model.configuration)) as? [String: Any])
        legacy["showInDock"] = false
        legacy["startAutomatically"] = false
        let draft = try JSONDecoder().decode(WitnessConfiguration.self, from: JSONSerialization.data(withJSONObject: legacy))
        try await model.saveConfiguration(draft)
        XCTAssertFalse(model.configuration.startAutomatically)
        XCTAssertEqual(model.menuServiceSummary, summary)
        XCTAssertEqual(model.menuBarIcon, .attention)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(model.configuration)) as? [String: Any])
        XCTAssertNil(saved["showInDock"])
    }

    func testPreviewModesKeepSetupAndRecoverySeparateFromRenewingFixtures() {
        let setup = WitnessAppPreview(arguments: ["--preview-setup"], screenshots: true)
        XCTAssertTrue(setup.showingSetup)
        XCTAssertTrue(setup.configuration.services.isEmpty)
        XCTAssertFalse(setup.simulateRenewals)

        let recovery = WitnessAppPreview(arguments: ["--preview-quarantine"], screenshots: false)
        XCTAssertEqual(recovery.snapshot?.recoverySeconds, 245)
        XCTAssertTrue(recovery.snapshot?.leases.isEmpty == true)
        XCTAssertFalse(recovery.simulateRenewals)

        let screenshot = WitnessAppPreview(arguments: [], screenshots: true)
        XCTAssertTrue(screenshot.simulateRenewals)
        XCTAssertEqual(screenshot.snapshot?.leases.first?.ownerNodeID, "home-mac")
        XCTAssertEqual(screenshot.pairedNodes["swiftbot"]?.count, 2)
        XCTAssertEqual(screenshot.coordinationEnrollments.count, 1)
    }

    func testPreviewServiceEditsLeaveExistingServiceAndMonitorIntact() async throws {
        let model = WitnessAppModel(preview: true)
        let original = model.configuration.services
        let monitor = MonitorTarget(name: "Example", kind: .http, url: "https://example.com")
        try await model.saveMonitorTarget(monitor)
        try await model.addGuardedService(name: "Example", clusterID: "example", kind: .custom, pairedOnly: true)
        let service = try XCTUnwrap(model.service(for: "example"))
        XCTAssertTrue(service.requireLeaseSessions)
        XCTAssertFalse(service.allowsSharedToken)
        try await model.setPreferredPrimary("one", for: service.id)
        let policy = CoordinationPolicy(enabled: true, allowedOrigins: ["https://example.com"])
        try await model.setCoordinationPolicy(policy, for: service.id)
        try await model.updateService(id: service.id, name: "Renamed", leaseSeconds: 60)
        XCTAssertEqual(model.serviceName(for: "example"), "Renamed")
        XCTAssertEqual(model.configuration.primaryPreference(for: service.id).preferredPrimaryNodeID, "one")
        XCTAssertEqual(model.configuration.coordinationPolicy(for: service.id), policy)
        XCTAssertFalse(model.hasCredential(for: "example"))

        try await model.removeGuardedService(id: service.id)
        XCTAssertEqual(model.configuration.services, original)
        XCTAssertNil(model.configuration.servicePrimaryPreferences[service.id])
        XCTAssertNil(model.configuration.serviceCoordinationPolicies[service.id])
        XCTAssertEqual(model.configuration.monitorTargets, [monitor])
        XCTAssertFalse(model.hasAuthority)
        XCTAssertFalse(model.hasListener)
        XCTAssertFalse(model.busy)
    }

    func testFailedServiceRemovalPreservesPairingAndLeaseUntilRetry() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try LeaseStore(databaseURL: directory.appendingPathComponent("test.duckdb"), clock: { 0 })
        let cluster = UUID().uuidString
        var service = GuardedService(name: "Example", clusterID: cluster)
        service.requireLeaseSessions = true
        service.allowsSharedToken = false
        let grant = await store.apply(.acquire, request: .init(clusterID: cluster, nodeID: "one", term: 0))
        XCTAssertEqual(grant.status, 200)
        let control = try await store.setControl(.init(priority: ["one"]), for: cluster, operationID: UUID())
        let snapshot = try await store.snapshot()
        let lease = try XCTUnwrap(snapshot.leases.first)
        let model = WitnessAppModel(preview: true)
        await model.supplyConsoleSample(store: store, service: service, snapshot: snapshot,
                                        nodes: [.init(nodeID: "one", token: "fixture")], reports: [])

        // Fail only the durable stop for this test's cluster, before revoking any pairing.
        LeaseHighWaterFile.testWriteHook = { $0.controls?[cluster]?.running != false }
        defer { LeaseHighWaterFile.testWriteHook = nil }
        do {
            try await model.removeGuardedService(id: service.id)
            XCTFail("Removal succeeded without a durable stop")
        } catch LeaseHighWaterError.writeFailed {}
        LeaseHighWaterFile.testWriteHook = nil

        XCTAssertFalse(model.busy)
        XCTAssertEqual(model.service(for: cluster), service)
        XCTAssertEqual(model.pairedNodes[cluster]?.map(\.nodeID), ["one"])
        XCTAssertEqual(model.serviceControls[cluster], control)
        let unchanged = await store.serviceControls()
        XCTAssertEqual(unchanged[cluster], control)
        let afterFailure = try await store.snapshot()
        XCTAssertEqual(afterFailure.leases, snapshot.leases)

        try await model.removeGuardedService(id: service.id)
        XCTAssertNil(model.service(for: cluster))
        XCTAssertNil(model.pairedNodes[cluster])
        XCTAssertFalse(model.busy)
        let controls = await store.serviceControls()
        let stopped = try XCTUnwrap(controls[cluster])
        XCTAssertFalse(stopped.running)
        XCTAssertEqual(stopped.revision, control.revision + 1)
        XCTAssertEqual(stopped.stoppedThroughTerm, lease.term)
        let afterRetry = try await store.snapshot()
        XCTAssertEqual(afterRetry.leases, snapshot.leases)
    }

    func testServiceChangeClearsBusyAfterFailureAndRejectsNestedEdits() async throws {
        enum Failure: Error { case interrupted }
        let model = WitnessAppModel(preview: true)
        let service = try XCTUnwrap(model.configuration.services.first)
        do {
            try await model.withServiceChange {
                XCTAssertTrue(model.busy)
                do {
                    try await model.removeGuardedService(id: service.id)
                    XCTFail("A second edit should be rejected while busy")
                } catch WitnessStorage.ConfigurationError.invalid {}
                throw Failure.interrupted
            }
            XCTFail("The original error should reach the caller")
        } catch Failure.interrupted {}
        XCTAssertFalse(model.busy)
        XCTAssertEqual(model.service(for: service.clusterID), service)
    }
}
