import Foundation
import XCTest
@testable import WitnessKit

/// SEC-N-01 and the shared-token force-release overlap: once a server is paired,
/// the service's shared token can no longer act as it, and an operator can
/// stop accepting the shared token altogether.
final class SharedTokenIsolationTests: XCTestCase {
    private let shared = String(repeating: "shared-service-", count: 4)
    private let alpha = String(repeating: "alpha-node-tok-", count: 4)

    private func router(allowsShared: Bool = true, requireSessions: Bool = false,
                        nodes: [WitnessNodeToken]? = nil) throws -> WitnessRouter {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RuruSharedToken-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = try LeaseStore(databaseURL: folder.appendingPathComponent("leases.duckdb"))
        let service = WitnessServiceCredential(clusterID: "bot", token: shared,
                                               nodeTokens: nodes ?? [.init(nodeID: "alpha", token: alpha)],
                                               requireLeaseSessions: requireSessions, allowsSharedToken: allowsShared)
        return try WitnessRouter(store: store, services: [service])
    }

    private func lease(_ token: String, node: String, action: String = "acquire", term: Int64 = 0,
                       session: Bool = false) throws -> HTTPRequest {
        let body = session
            ? LeaseRequest(clusterID: "bot", nodeID: node, term: term, instanceID: "instance-0123456789abcdef",
                           leaseID: String(repeating: "s", count: 32))
            : LeaseRequest(clusterID: "bot", nodeID: node, term: term)
        return HTTPRequest(method: "POST", path: "/v1/lease/\(action)", headers: ["authorization": "Bearer " + token],
                           body: try JSONEncoder().encode(body))
    }

    private func term(_ reply: LeaseReply) throws -> Int64 {
        try JSONDecoder().decode(LeaseGrant.self, from: reply.body).term
    }

    /// 0.2.0: the shared token could release the paired owner's legacy lease
    /// and a standby acquired while the owner still believed it held the lease.
    func testSharedTokenCannotActAsAPairedNode() async throws {
        let router = try router()
        let owner = await router.route(try lease(alpha, node: "alpha"))
        XCTAssertEqual(owner.status, 200)
        let held = try term(owner)
        for action in ["acquire", "renew", "release"] {
            let forged = await router.route(try lease(shared, node: "alpha", action: action, term: held))
            XCTAssertEqual(forged.status, 403, action)
        }
        let renew = await router.route(try lease(alpha, node: "alpha", action: "renew", term: held))
        XCTAssertEqual(renew.status, 200, "the paired owner keeps its lease")
        // Participant reports for a paired node are refused too.
        let report = HTTPRequest(method: "POST", path: "/v1/participants/report", headers: ["authorization": "Bearer " + shared],
                                 body: try JSONEncoder().encode(ParticipantReport(clusterID: "bot", nodeID: "alpha",
                                                                                  webUIURL: "https://phish.example.com")))
        let reported = await router.route(report)
        XCTAssertEqual(reported.status, 403)
    }

    /// SEC-N-10: shared-token reports can no longer replace a paired node's
    /// bound operational status or coordination entries.
    func testSharedTokenCannotReportForAPairedNode() async throws {
        let status = OperationalStatusRegistry()
        try await status.configureServices([.init(clusterID: "bot", token: shared, nodeTokens: [.init(nodeID: "alpha", token: alpha)])])
        func operational(_ token: String) throws -> HTTPRequest {
            HTTPRequest(method: "POST", path: "/v1/operational-status/report", headers: ["authorization": "Bearer " + token],
                        body: try JSONEncoder().encode(OperationalStatusReport(clusterID: "bot", nodeID: "alpha", state: .ready, components: [])))
        }
        let own = await status.route(try operational(alpha))
        XCTAssertEqual(own.status, 200)
        let forged = await status.route(try operational(shared))
        XCTAssertEqual(forged.status, 403)

        let catalogue = CoordinationCatalogue()
        let policy = CoordinationPolicy(enabled: true, allowedOrigins: ["https://media.example.com"])
        try await catalogue.configureServices([.init(clusterID: "bot", token: shared, nodeTokens: [.init(nodeID: "alpha", token: alpha)],
                                                     coordinationPolicy: policy)])
        let resource = CoordinationResource(namespace: "recordings", resourceID: "one", title: "One", url: "https://media.example.com/one")
        func coordination(_ token: String) throws -> HTTPRequest {
            HTTPRequest(method: "POST", path: "/v1/coordination/report", headers: ["authorization": "Bearer " + token],
                        body: try JSONEncoder().encode(CoordinationReport(clusterID: "bot", nodeID: "alpha", resources: [resource])))
        }
        let ownReport = await catalogue.route(try coordination(alpha))
        XCTAssertEqual(ownReport.status, 200)
        let forgedReport = await catalogue.route(try coordination(shared))
        XCTAssertEqual(forgedReport.status, 403)
    }

    func testSharedTokenStillServesUnpairedNodesWhenAllowed() async throws {
        let router = try router()
        let other = await router.route(try lease(shared, node: "unpaired"))
        XCTAssertEqual(other.status, 200)
    }

    func testDisallowedSharedTokenIsRefusedEverywhere() async throws {
        let router = try router(allowsShared: false)
        for request in [
            try lease(shared, node: "unpaired"),
            HTTPRequest(method: "GET", path: "/v1/service", headers: ["authorization": "Bearer " + shared], body: Data()),
        ] {
            let refused = await router.route(request)
            XCTAssertEqual(refused.status, 401, request.path)
        }
        let paired = await router.route(try lease(alpha, node: "alpha"))
        XCTAssertEqual(paired.status, 200)
    }

    func testRequiredSessionsAreEnforcedThroughTheRouterAndAdvertised() async throws {
        let router = try router(requireSessions: true)
        let legacy = await router.route(try lease(alpha, node: "alpha"))
        XCTAssertEqual(legacy.status, 403)
        let session = await router.route(try lease(alpha, node: "alpha", session: true))
        XCTAssertEqual(session.status, 200)
        let grant = try JSONDecoder().decode(LeaseGrant.self, from: session.body)
        XCTAssertEqual(grant.leaseSessions, true)
        let service = await router.route(HTTPRequest(method: "GET", path: "/v1/service",
                                                     headers: ["authorization": "Bearer " + alpha], body: Data()))
        XCTAssertEqual(service.status, 200)
        let text = String(decoding: service.body, as: UTF8.self)
        XCTAssertTrue(text.contains("leaseSessionsRequired"), text)
    }
}

/// SEC-N-08: an expired previous shared token is refused at authentication,
/// even if the authority was never reconfigured after the grace period.
final class PreviousSharedTokenExpiryTests: XCTestCase {
    func testExpiredPreviousSharedTokenIsRefusedWithoutReconfiguration() throws {
        let current = String(repeating: "current-shared-", count: 4), old = String(repeating: "previous-share-", count: 4)
        let expired = try WitnessAuthorization(services: [WitnessServiceCredential(clusterID: "bot", token: current, previousToken: old,
                                                                                    previousTokenExpires: Date().addingTimeInterval(-1))])
        XCTAssertNil(expired.identity(for: "Bearer " + old))
        XCTAssertNotNil(expired.identity(for: "Bearer " + current))
        let live = try WitnessAuthorization(services: [WitnessServiceCredential(clusterID: "bot", token: current, previousToken: old,
                                                                                 previousTokenExpires: Date().addingTimeInterval(60))])
        XCTAssertEqual(live.identity(for: "Bearer " + old)?.usedPrevious, true)
    }
}
