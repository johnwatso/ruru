import Foundation
import XCTest
@testable import WitnessKit

final class OperationalStatusTests: XCTestCase {
    private let token = String(repeating: "status-only-", count: 4)

    private func request(cluster: String = "app", token: String? = nil, node: String = "backup",
                         state: OperationalState = .ready, components: [OperationalComponent] = []) throws -> HTTPRequest {
        let report = OperationalStatusReport(clusterID: cluster, nodeID: node, nodeName: "Backup Mac", state: state,
                                             components: components)
        return .init(method: "POST", path: "/v1/operational-status/report",
                     headers: ["authorization": "Bearer " + (token ?? self.token)],
                     body: try JSONEncoder().encode(report))
    }

    func testReportsAreBoundedAuthenticatedAndExpireWithoutAuthorityState() async throws {
        let clock = TestClock(0)
        let status = OperationalStatusRegistry(clock: clock.now)
        try await status.configureServices([.init(clusterID: "app", token: token)])
        let components = [OperationalComponent(namespace: "swiftbot", id: "sync", state: .degraded,
                                               reasonCode: "peer_unreachable")]
        let accepted = await status.route(try request(state: .degraded, components: components))
        XCTAssertEqual(accepted.status, 200)
        let snapshot = await status.snapshot()
        XCTAssertEqual(snapshot.first?.state, .degraded)
        XCTAssertEqual(snapshot.first?.components, components)
        XCTAssertTrue(snapshot.first?.fresh ?? false)
        let invalid = await status.route(try request(components: [.init(namespace: "bad value", id: "sync", state: .ready)]))
        let unauthorized = await status.route(try request(token: "wrong"))
        let wrongCluster = await status.route(try request(cluster: "other"))
        XCTAssertEqual(invalid.status, 400)
        XCTAssertEqual(unauthorized.status, 401)
        XCTAssertEqual(wrongCluster.status, 400)
        clock.advance(45)
        let stale = await status.snapshot()
        XCTAssertFalse(stale.first?.fresh ?? true)
        clock.advance(600)
        let expired = await status.snapshot()
        XCTAssertTrue(expired.isEmpty)
    }

    func testReportLimitAndCredentialRotationClearObservations() async throws {
        let status = OperationalStatusRegistry()
        try await status.configureServices([.init(clusterID: "app", token: token)])
        for index in 0..<OperationalStatusRegistry.maxNodesPerService {
            let reply = await status.route(try request(node: "node-\(index)"))
            XCTAssertEqual(reply.status, 200)
        }
        let overflow = await status.route(try request(node: "overflow"))
        XCTAssertEqual(overflow.status, 429)
        try await status.configureServices([.init(clusterID: "app", token: String(repeating: "new-token-", count: 4))])
        let cleared = await status.snapshot()
        XCTAssertTrue(cleared.isEmpty)
    }
}

extension OperationalStatusTests {
    private var metadata: [String: Any] {
        [
            "version": 1,
            "app": ["id": "app.worker", "name": "Queue Worker"],
            "labels": [["id": "gateway", "name": "Queue gateway", "dependency": true]],
            "metrics": [["id": "latency", "name": "Latency", "value": 42, "unit": "ms"]]
        ]
    }

    private func enriched(_ metadata: Any, token: String, node: String = "backup", state: OperationalState = .degraded,
                          reason: String = "reconnecting") throws -> HTTPRequest {
        let base = try request(token: token, node: node, state: state, components: [
            .init(namespace: "app.worker", id: "gateway", state: state, reasonCode: reason)
        ])
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: base.body) as? [String: Any])
        payload["diagnostics"] = metadata
        return .init(method: base.method, path: base.path, headers: base.headers,
                     body: try JSONSerialization.data(withJSONObject: payload))
    }

    func testDiagnosticsAreBoundToTheCurrentInstallationAndNeverCarryOver() async throws {
        let status = OperationalStatusRegistry()
        let old = UUID().uuidString, current = UUID().uuidString
        func configure(_ node: WitnessNodeToken?) async throws {
            try await status.configureServices([.init(clusterID: "app", token: token, nodeTokens: [node].compactMap { $0 })])
        }
        try await configure(.init(nodeID: "backup", token: old))
        let accepted = await status.route(try enriched(metadata, token: old))
        XCTAssertEqual(accepted.status, 200)
        let before = await status.snapshot()
        XCTAssertEqual(before.first?.diagnostics?.app.name, "Queue Worker")
        let readiness = await status.readinessSnapshot(for: "app")
        XCTAssertEqual(readiness.first?.state, .degraded)
        XCTAssertEqual(readiness.first?.fresh, true)
        XCTAssertNil(readiness.first?.diagnostics)
        XCTAssertNil(readiness.first?.nodeName)
        XCTAssertEqual(readiness.first?.components, [])
        let unrelated = await status.readinessSnapshot(for: "other")
        XCTAssertTrue(unrelated.isEmpty)
        let other = await status.route(try enriched(metadata, token: old, node: "different"))
        XCTAssertEqual(other.status, 403)
        let impersonation = await status.route(try enriched(metadata, token: token))
        XCTAssertEqual(impersonation.status, 403)
        try await configure(.init(nodeID: "backup", token: current, previousToken: old, previousExpires: Date() + 60))
        let rotated = await status.snapshot()
        XCTAssertEqual(rotated.first?.state, .degraded)
        XCTAssertNil(rotated.first?.diagnostics)
        let previous = await status.route(try enriched(metadata, token: old))
        XCTAssertEqual(previous.status, 200)
        let fromPrevious = await status.snapshot()
        XCTAssertNil(fromPrevious.first?.diagnostics)
        _ = await status.route(try enriched(metadata, token: current))
        let updated = await status.snapshot()
        XCTAssertNotNil(updated.first?.diagnostics)
        _ = await status.route(try request(token: current))
        let legacy = await status.snapshot()
        XCTAssertNil(legacy.first?.diagnostics)
        _ = await status.route(try enriched(metadata, token: current))
        try await configure(nil)
        let revoked = await status.snapshot()
        XCTAssertNil(revoked.first?.diagnostics)
        let shared = await status.route(try enriched(metadata, token: token))
        XCTAssertEqual(shared.status, 200)
        let fromShared = await status.snapshot()
        XCTAssertNil(fromShared.first?.diagnostics)
    }

    func testMalformedOrUnknownExtensionsCannotOverrideTheBaseObservation() async throws {
        let status = OperationalStatusRegistry()
        let key = UUID().uuidString
        try await status.configureServices([.init(clusterID: "app", token: token,
                                                   nodeTokens: [.init(nodeID: "backup", token: key)])])
        XCTAssertEqual(RuruApplicationDiagnostics.maxReportBytes, HTTPParser.maxBodyBytes)
        func replacing(_ field: String, _ value: Any) -> [String: Any] {
            var copy = metadata
            copy[field] = value
            return copy
        }
        let metric: [String: Any] = ["id": "delay", "name": "Queue time", "value": 42, "unit": "ms"]
        var invalid: [Any] = [
            "arbitrary text", replacing("version", 2), replacing("version", "1"),
            replacing("app", ["id": "other", "name": "Other"]),
            replacing("labels", [["id": "missing", "name": "Missing", "dependency": true]]),
            replacing("labels", [["id": "gateway", "name": "<style>html", "dependency": false]]),
            replacing("metrics", [metric, metric]),
            replacing("metrics", [["id": "a", "name": "Size", "value": "nan"]]),
            replacing("metrics", [["id": "a", "name": "Size", "value": 1e13]]),
            replacing("metrics", [["id": "a", "name": "Size", "value": 1, "unit": "<script>"]]),
            replacing("metrics", (0...8).map { ["id": "count\($0)", "name": "Count", "value": 5] })
        ]
        for name in ["<script>alert(1)</script>", "Server\nLog", "Mis\u{202e}leading", "https://invalid.org",
                     "Bearer private", "admin@example.net", String(repeating: "x", count: 50),
                     key, "Worker " + key, "API key"] {
            invalid.append(replacing("app", ["id": "app.worker", "name": name]))
        }
        _ = await status.route(try enriched(metadata, token: key))
        for value in invalid {
            let response = await status.route(try enriched(value, token: key))
            XCTAssertEqual(response.status, 200)
            let reports = await status.snapshot()
            XCTAssertEqual(reports.first?.state, .degraded)
            XCTAssertNil(reports.first?.diagnostics)
        }
        let huge = try enriched(replacing("ignored", String(repeating: "a", count: 4096)), token: key)
        let refused = await status.route(huge)
        XCTAssertEqual(refused.status, 400)
    }

    func testEvidenceExpiresByReceiptAndFreshUnknownIsNotHistoricalFailure() async throws {
        let clock = TestClock()
        let status = OperationalStatusRegistry(clock: clock.now)
        let key = UUID().uuidString
        try await status.configureServices([.init(clusterID: "app", token: token,
                                                   nodeTokens: [.init(nodeID: "backup", token: key)])])
        _ = await status.route(try enriched(metadata, token: key))
        let original = await status.snapshot()
        let report = try XCTUnwrap(original.first)
        let current = ApplicationEvidence(report: report)
        XCTAssertTrue(current.fresh)
        XCTAssertEqual(current.name, "Queue Worker")
        XCTAssertEqual(current.summary, "Reconnecting")
        XCTAssertEqual(current.components.first?.name, "Queue gateway")
        XCTAssertEqual(current.components.first?.dependency, true)
        XCTAssertEqual(current.metrics.first?.display, "42 ms")
        XCTAssertFalse(ApplicationEvidence(report: report, elapsed: 45).fresh)
        XCTAssertTrue(ApplicationEvidence(report: report, elapsed: 599).retained)
        XCTAssertFalse(ApplicationEvidence(report: report, elapsed: 600).retained)
        clock.advance(45)
        let retained = await status.snapshot()
        let stale = ApplicationEvidence(report: try XCTUnwrap(retained.first))
        XCTAssertFalse(stale.fresh)
        XCTAssertEqual(stale.remainingSeconds, 0)
        XCTAssertEqual(stale.reportedAt, current.reportedAt)
        clock.advance(555)
        let empty = await status.snapshot()
        XCTAssertTrue(empty.isEmpty)
        _ = await status.route(try enriched(metadata, token: key, state: .unknown))
        let updated = await status.snapshot()
        let unknown = ApplicationEvidence(report: try XCTUnwrap(updated.first))
        XCTAssertTrue(unknown.fresh)
        XCTAssertEqual(unknown.summary, "Unknown")
        XCTAssertEqual(unknown.state, .unknown)
    }

    func testLegacyCodeProjectionDoesNotEchoOpaqueOrSensitiveIdentifiers() {
        let report = OperationalStatusObservation(clusterID: "app", nodeID: "owner", nodeName: nil,
            state: .degraded, components: [.init(namespace: "custom", id: "intranet.private.example",
                state: .degraded, reasonCode: "bearer_private")], ageSeconds: 1, fresh: true)
        let view = ApplicationEvidence(report: report)
        XCTAssertNil(view.name)
        XCTAssertEqual(view.summary, "Degraded")
        XCTAssertEqual(view.components.first?.name, "Component 1")
        XCTAssertNil(view.components.first?.reason)
        XCTAssertFalse(view.components.first?.dependency ?? true)
    }

    @MainActor
    func testSelectedServiceProjectsOnlyTheCorrectNodesApplicationEvidence() throws {
        var sample = WitnessAppPreview(arguments: ["--preview-alerts"])
        sample.monitorIcon = nil
        sample.simulateRenewals = false
        let model = WitnessAppModel(preview: true)
        let service = sample.configuration.services[0]
        func report(_ cluster: String, _ node: String, _ name: String) -> OperationalStatusObservation {
            .init(clusterID: cluster, nodeID: node, nodeName: nil, state: .ready, components: [],
                  ageSeconds: 1, fresh: true, diagnostics: .init(app: .init(id: "app", name: name), labels: []))
        }
        model.supplyConsolePreview(sample, reports: [
            report("other", "home-mac", "Other Service"),
            report(service.clusterID, "backup-mac", "Standby Application"),
            report(service.clusterID, "home-mac", "Owner Application")
        ])
        let selected = model.serviceScreen(service)
        XCTAssertEqual(selected.owner?.diagnostics?.name, "Owner Application")
        XCTAssertEqual(selected.standby?.diagnostics?.name, "Standby Application")
        let global = model.serviceScreen(service, summaryRevision: "")
        XCTAssertNil(global.owner?.diagnostics)
        XCTAssertNil(global.standby?.diagnostics)
        XCTAssertEqual(selected.protected, global.protected)
        XCTAssertEqual(selected.readinessWarning, global.readinessWarning)
    }
}
