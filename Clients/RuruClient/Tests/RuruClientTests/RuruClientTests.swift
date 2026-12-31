import Foundation
import XCTest
@testable import RuruClient

/// Replies with canned responses, recording each request.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var replies: [(status: Int, body: String)] = []
    nonisolated(unsafe) static var requests: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var recorded = request
        if let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var data = Data(); var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; data.append(buffer, count: n) }
            recorded.httpBody = data
        }
        Self.requests.append(recorded)
        let reply = Self.replies.isEmpty ? (500, "{}") : Self.replies.removeFirst()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: reply.0, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class RuruClientTests: XCTestCase {
    func testLocalCommitRequiresLiveOriginalAndCurrentSession() async throws {
        func lease(_ seconds: Int = 5, term: Int64 = 7, owner: String = "A", id: String? = "fixture") -> RuruLease {
            .init(term: term, ownerNodeID: owner, deadline: .now + .seconds(seconds), duration: .seconds(10),
                  leaseID: id, isSessionBound: id != nil)
        }
        var commits = 0
        let held = lease()
        XCTAssertTrue(held.commitIfCurrent(lease(10)) { commits += 1 })
        for invalid in [nil, lease(0), lease(-1), lease(term: 8), lease(owner: "B"), lease(id: nil),
                        lease(id: ""), lease(id: "new")] as [RuruLease?] {
            XCTAssertFalse(held.commitIfCurrent(invalid) { commits += 1 })
        }
        let expired = lease(-1)
        XCTAssertFalse(expired.commitIfCurrent(held) { commits += 1 })
        XCTAssertFalse(lease(id: nil).commitIfCurrent(lease(id: nil)) { commits += 1 })
        XCTAssertEqual(commits, 1)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return held.commitIfCurrent(held) { XCTFail("Cancelled work committed") }
        }
        let allowed = await task.value
        XCTAssertFalse(allowed)
    }

    private func client(node: String = "home") -> RuruLeaseClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        StubProtocol.requests = []
        return RuruLeaseClient(configuration: .init(endpoint: URL(string: "https://ruru.example.com")!, clusterID: "bot",
                                                    nodeID: node, nodeName: "Home Mac", token: "secret-token"),
                               session: URLSession(configuration: configuration))
    }

    func testAcquireSendsTheProtocolRequestAndReturnsAFencedLease() async throws {
        StubProtocol.replies = [(200, #"{"ownerNodeID":"home","term":7,"expiresInSeconds":30}"#)]
        let lease = try await client().acquire()
        XCTAssertEqual(lease.term, 7)
        XCTAssertTrue(lease.isValid)
        XCTAssertLessThanOrEqual(lease.deadline, ContinuousClock.now + .seconds(30))
        let request = try XCTUnwrap(StubProtocol.requests.first)
        XCTAssertEqual(request.url?.path, "/v1/lease/acquire")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
        XCTAssertEqual(body["clusterID"] as? String, "bot")
        XCTAssertEqual(body["nodeID"] as? String, "home")
        XCTAssertEqual(body["nodeName"] as? String, "Home Mac")
    }

    func testErrorsMapToActionableCases() async {
        let cases: [(Int, String, RuruError)] = [
            (409, #"{"error":"ownership_held"}"#, .ownershipHeld),
            (409, #"{"error":"ownership_expired_or_changed"}"#, .ownershipLost),
            (503, #"{"error":"authority_recovering"}"#, .recovering),
            (401, #"{"error":"unauthorized"}"#, .unauthorized),
            (403, #"{"error":"forbidden_cluster"}"#, .forbidden("forbidden_cluster")),
            (503, #"{"error":"authority_unavailable"}"#, .server(status: 503, code: "authority_unavailable"))
        ]
        for (status, body, expected) in cases {
            StubProtocol.replies = [(status, body)]
            do { _ = try await client().acquire(); XCTFail("Expected \(expected)") }
            catch { XCTAssertEqual(error as? RuruError, expected) }
        }
    }

    func testAGrantNamingAnotherOwnerIsNeverOwnership() async {
        StubProtocol.replies = [(200, #"{"ownerNodeID":"backup","term":9,"expiresInSeconds":30}"#)]
        do { _ = try await client().acquire(); XCTFail() }
        catch { XCTAssertEqual(error as? RuruError, .ownershipHeld) }
    }

    func testMinimumTermReleasesAnInsufficientGrant() async throws {
        StubProtocol.replies = [
            (200, #"{"ownerNodeID":"home","term":7,"expiresInSeconds":30}"#),
            (200, #"{"released":true}"#)
        ]

        do { _ = try await client().acquire(minimumTerm: 8); XCTFail("Accepted an insufficient term") }
        catch { XCTAssertEqual(error as? RuruError, .ownershipLost) }

        XCTAssertEqual(StubProtocol.requests.map(\.url?.path), ["/v1/lease/acquire", "/v1/lease/release"])
        let release = try XCTUnwrap(StubProtocol.requests.last)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: release.httpBody ?? Data()) as? [String: Any])
        XCTAssertEqual(body["term"] as? Int, 7)
    }

    func testMinimumTermAcceptsAMatchingGrant() async throws {
        StubProtocol.replies = [(200, #"{"ownerNodeID":"home","term":8,"expiresInSeconds":30}"#)]

        let lease = try await client().acquire(minimumTerm: 8)

        XCTAssertEqual(lease.term, 8)
        XCTAssertEqual(StubProtocol.requests.map(\.url?.path), ["/v1/lease/acquire"])
    }

    func testOwnerLocationValidatesAndMapsErrors() async throws {
        let valid = #"{"version":1,"clusterID":"bot","state":"located","ownerNodeID":"home","term":4,"origin":"https://home.example.com","ageSeconds":1,"validForSeconds":20,"nodeBoundReport":true}"#
        StubProtocol.replies = [(200, valid)]
        let location = try await client().ownerLocation()
        XCTAssertEqual(location.state, .located)
        XCTAssertTrue(location.isUsable)
        XCTAssertLessThanOrEqual(try XCTUnwrap(location.deadline), ContinuousClock.now + .seconds(20))
        for invalid in [valid.replacingOccurrences(of: "https://", with: "http://"),
                        valid.replacingOccurrences(of: "\"validForSeconds\":20", with: "\"validForSeconds\":0"),
                        valid.replacingOccurrences(of: "\"term\":4,", with: "")] {
            StubProtocol.replies = [(200, invalid)]
            do { _ = try await client().ownerLocation(); XCTFail("accepted invalid location") }
            catch { XCTAssertEqual(error as? RuruError, .server(status: 200, code: "invalid_response")) }
        }
        StubProtocol.replies = [(409, #"{"error":"owner_changed"}"#)]
        do { _ = try await client().ownerLocation(); XCTFail("expected owner change") }
        catch { XCTAssertEqual(error as? RuruOwnerLocationError, .ownerChanged) }
    }

    func testDescribeReportsCapabilities() async throws {
        StubProtocol.replies = [(200, #"{"version":1,"authority":"Ruru","authorityVersion":"0.2.0","authorityBuild":"2026100615","clusterID":"bot","leaseSeconds":60,"recoverySeconds":0,"capabilities":{"lease":{"version":1,"enabled":true},"coordination":{"version":1,"enabled":false}},"lease":null}"#)]
        let description = try await client().describe()
        XCTAssertEqual(description.authority, "Ruru")
        XCTAssertEqual(description.authorityVersion, "0.2.0")
        XCTAssertEqual(description.authorityBuild, "2026100615")
        XCTAssertEqual(description.leaseSeconds, 60)
        XCTAssertTrue(description.supports("lease"))
        XCTAssertFalse(description.supports("coordination"))
        XCTAssertFalse(description.supports("applicationDiagnostics"))
        XCTAssertFalse(description.supports("lease", version: 2))
        XCTAssertEqual(StubProtocol.requests.first?.httpMethod, "GET")
    }

    func testOperationalStatusUsesSeparateBoundedReportRoute() async throws {
        StubProtocol.replies = [(200, #"{"version":1,"accepted":true,"freshSeconds":45,"reportAfterSeconds":15}"#)]
        try await client().reportOperationalStatus(state: .degraded, components: [
            .init(namespace: "example", id: "sync", state: .degraded, reasonCode: "peer_unreachable")
        ])
        let request = try XCTUnwrap(StubProtocol.requests.first)
        XCTAssertEqual(request.url?.path, "/v1/operational-status/report")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
        XCTAssertEqual(body["state"] as? String, "degraded")
        XCTAssertNil(body["diagnostics"])
    }

    func testTypedOperationalDiagnosticsSendOnlyThePrivatePushProfile() async throws {
        StubProtocol.replies = [(200, #"{"version":1,"accepted":true}"#)]
        let document = RuruStatusDocument(
            app: .init(id: "app.jobs", name: "Job Worker", version: "omitted-version", build: "omitted-build"),
            state: .degraded, reasonCode: "retrying", uptimeSeconds: 130,
            components: [.init(id: "storage", name: "Archive storage", state: .degraded, reasonCode: "unavailable")],
            metrics: [.init(id: "queued", name: "Queued jobs", value: 14, unit: "count")],
            links: [.init(rel: .dashboard, title: "Admin", url: URL(string: "https://private.example.org/")!)])
        try await client().reportOperationalStatus(document: document, dependencies: ["storage"])
        XCTAssertEqual(StubProtocol.requests.count, 1)
        let request = try XCTUnwrap(StubProtocol.requests.first)
        XCTAssertEqual(request.url?.path, "/v1/operational-status/report")
        let data = try XCTUnwrap(request.httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let metadata = try XCTUnwrap(body["diagnostics"] as? [String: Any])
        let checks = try XCTUnwrap(body["components"] as? [[String: Any]])
        XCTAssertEqual(body["state"] as? String, "degraded")
        XCTAssertEqual(checks.first?["namespace"] as? String, "app.jobs")
        XCTAssertEqual(checks.first?["reasonCode"] as? String, "unavailable")
        XCTAssertEqual(metadata["version"] as? Int, 1)
        XCTAssertNil(metadata["state"])
        XCTAssertEqual(metadata["reasonCode"] as? String, "retrying")
        XCTAssertEqual((metadata["labels"] as? [[String: Any]])?.first?["dependency"] as? Bool, true)
        XCTAssertEqual((metadata["metrics"] as? [[String: Any]])?.first?["value"] as? Int, 14)
        for forbidden in ["omitted-version", "omitted-build", "private.example.org", "uptimeSeconds", "links"] {
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(forbidden))
        }
    }

    func testUnsafeOrOversizeDiagnosticReportsAreRejectedLocally() async {
        let app = RuruStatusDocument.App(id: "worker", name: "Job Worker")
        let component = RuruStatusDocument.Component(id: "queue", name: "Queue", state: .ready)
        let oversized = (0..<16).map {
            RuruStatusDocument.Component(id: "component" + String(repeating: "x", count: 35) + String($0),
                name: "Background worker queue processing service", state: .degraded,
                reasonCode: String(repeating: "a", count: 48))
        }
        let invalid: [RuruStatusDocument] = [
            .init(app: .init(id: "app", name: "Bearer private"), state: .ready),
            .init(app: .init(id: "app", name: "a<style>"), state: .ready),
            .init(app: app, state: .ready, components: [component, component]),
            .init(app: app, state: .ready, metrics: [.init(id: "n", name: "Count", value: .nan)]),
            .init(app: app, state: .ready, metrics: [.init(id: "n", name: "Count", value: 1, unit: "unknown")]),
            .init(app: .init(id: String(repeating: "a", count: 48), name: "Worker"), state: .ready,
                  components: oversized)
        ]
        for document in invalid {
            do { try await client().reportOperationalStatus(document: document); XCTFail("Sent invalid diagnostics") }
            catch { XCTAssertEqual(error as? RuruError, .invalidRequest) }
        }
        do {
            try await client().reportOperationalStatus(document: .init(app: app, state: .ready), dependencies: ["other"])
            XCTFail("Allowed a dependency outside this report")
        } catch { XCTAssertEqual(error as? RuruError, .invalidRequest) }
        XCTAssertTrue(StubProtocol.requests.isEmpty)
    }
}

final class RuruStatusDocumentTests: XCTestCase {
    func testEncodesVersionAndOmitsEmptyLists() throws {
        let data = try RuruStatusDocument(app: .init(id: "app.example", name: "Example"), state: .ready).encoded()
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["ruru"] as? Int, 1)
        XCTAssertEqual(object["state"] as? String, "ready")
        XCTAssertNil(object["components"])
        XCTAssertNil(object["metrics"])
        XCTAssertEqual(RuruStatusDocument.path, "/.well-known/ruru")
    }

    func testValidationCatchesBoundsBeforeServing() {
        func rejects(_ document: RuruStatusDocument, _ expected: RuruStatusDocument.ValidationError, line: UInt = #line) {
            XCTAssertThrowsError(try document.encoded(), line: line) { XCTAssertEqual($0 as? RuruStatusDocument.ValidationError, expected, line: line) }
        }
        let app = RuruStatusDocument.App(id: "app.example", name: "Example")
        rejects(.init(app: .init(id: "Bad ID", name: "X"), state: .ready), .invalidCode("app.id"))
        rejects(.init(app: .init(id: "a", name: " padded "), state: .ready), .invalidText("app.name"))
        rejects(.init(app: app, state: .ready, metrics: [.init(id: "m", name: "M", value: .nan)]), .nonFiniteMetric("m"))
        rejects(.init(app: app, state: .ready, metrics: [.init(id: "m", name: "M", value: 1), .init(id: "m", name: "M", value: 2)]),
                .duplicateID("m"))
        rejects(.init(app: app, state: .ready, components: (0...16).map { .init(id: "c\($0)", name: "C", state: .ready) }),
                .tooMany("components"))
        rejects(.init(app: app, state: .ready, uptimeSeconds: -1), .invalidUptime)
    }
}

final class RuruStatusExposureTests: XCTestCase {
    func testLocalNetworkRefusesProxiedAndPublicRequests() {
        let local = RuruStatusExposure.localNetwork
        XCTAssertTrue(local.allows(headers: ["Host": "10.0.0.5:8080"], remoteAddress: "10.0.0.9"))
        XCTAssertTrue(local.allows(headers: [:], remoteAddress: "::1"))
        XCTAssertTrue(local.allows(headers: [:], remoteAddress: "100.101.1.2"), "Tailscale")
        XCTAssertFalse(local.allows(headers: ["CF-Connecting-IP": "203.0.113.4"], remoteAddress: "127.0.0.1"),
                       "A tunnel connects from loopback but is public")
        XCTAssertFalse(local.allows(headers: ["x-forwarded-for": "198.51.100.1"]))
        XCTAssertFalse(local.allows(headers: [:], remoteAddress: "203.0.113.4"))
        XCTAssertFalse(RuruStatusExposure.off.allows(headers: [:], remoteAddress: "127.0.0.1"))
        XCTAssertTrue(RuruStatusExposure.everywhere.allows(headers: ["cf-ray": "x"], remoteAddress: "203.0.113.4"))
    }

    func testLocalAddressClassification() {
        for address in ["127.0.0.1", "192.168.1.20", "172.16.0.1", "172.31.255.255", "10.1.2.3", "fd00::1", "fe80::1%en0", "::ffff:192.168.1.1", "[::1]"] {
            XCTAssertTrue(RuruStatusExposure.isLocalAddress(address), address)
        }
        for address in ["8.8.8.8", "172.32.0.1", "192.169.0.1", "2001:db8::1", "example.com", "", "1.2.3"] {
            XCTAssertFalse(RuruStatusExposure.isLocalAddress(address), address)
        }
    }

    func testResponseHelper() throws {
        let document = RuruStatusDocument(app: .init(id: "app.example", name: "Example"), state: .ready)
        let refused = document.response(exposure: .off, requestHeaders: [:])
        XCTAssertEqual(refused.status, 404)
        XCTAssertTrue(refused.body.isEmpty)
        let served = document.response(exposure: .localNetwork, requestHeaders: [:], remoteAddress: "192.168.1.5")
        XCTAssertEqual(served.status, 200)
        XCTAssertEqual(served.headers["Cache-Control"], "no-store")
        XCTAssertEqual(served.body, try document.encoded())
        let broken = RuruStatusDocument(app: .init(id: "Bad", name: "X"), state: .ready)
        XCTAssertEqual(broken.response(exposure: .everywhere, requestHeaders: [:]).status, 500)
    }

    func testPairingInviteCarriesAddressAndCodeOnOneLine() throws {
        let invite = try XCTUnwrap(RuruPairingInvite(endpoint: URL(string: "https://ruru.example.com")!, code: "7kq4m2xp"))
        XCTAssertEqual(invite.text, "ruru.example.com 7KQ4-M2XP")
        XCTAssertEqual(RuruPairingInvite(invite.text), invite)
        XCTAssertEqual(RuruPairingInvite("https://ruru.example.com/  7kq4 m2xp\n")?.code, "7KQ4-M2XP")
        XCTAssertEqual(RuruPairingInvite("ruru.example.com:8443 7KQ4-M2XP")?.endpoint.absoluteString, "https://ruru.example.com:8443")
        XCTAssertEqual(RuruPairingInvite("http://localhost:38990 7KQ4-M2XP")?.text, "http://localhost:38990 7KQ4-M2XP")
        XCTAssertNil(RuruPairingInvite("7KQ4-M2XP"), "A bare code has no address")
        XCTAssertNil(RuruPairingInvite("http://ruru.example.com 7KQ4-M2XP"), "Remote Ruru must be HTTPS")
        XCTAssertNil(RuruPairingInvite("ruru.example.com 7KQ4-M2X0"), "0 is not in Ruru's alphabet")
    }
}

/// SEC-N-09 and client-side lease sessions (FO-01, FO-03).
final class RuruClientTransportAndSessionTests: XCTestCase {
    private func client(endpoint: String = "https://ruru.example.com") -> RuruLeaseClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        StubProtocol.requests = []
        return RuruLeaseClient(configuration: .init(endpoint: URL(string: endpoint)!, clusterID: "bot", nodeID: "home",
                                                    token: "secret-token-value"),
                               session: URLSession(configuration: configuration))
    }

    private func body(_ index: Int) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: StubProtocol.requests[index].httpBody ?? Data()) as? [String: Any])
    }

    func testCleartextEndpointsOffThisMacAreRefusedBeforeSending() async {
        for endpoint in ["http://ruru.example.com", "http://10.11.1.5:38990", "ftp://ruru.example.com"] {
            do { _ = try await client(endpoint: endpoint).acquire(); XCTFail(endpoint) }
            catch { XCTAssertEqual(error as? RuruError, .transport("insecure_endpoint"), endpoint) }
            XCTAssertTrue(StubProtocol.requests.isEmpty, "\(endpoint): the token must not be sent")
        }
        for endpoint in ["https://ruru.example.com", "http://127.0.0.1:38990", "http://localhost:38990", "http://[::1]:38990"] {
            XCTAssertTrue(RuruConfiguration(endpoint: URL(string: endpoint)!, clusterID: "bot", nodeID: "a", token: "t").hasSecureTransport, endpoint)
        }
    }

    func testPairingRefusesCleartextEndpoints() async {
        do {
            _ = try await RuruPairing.pair(endpoint: URL(string: "http://ruru.example.com")!, code: "ABCD-EFGH", nodeID: "home",
                                           timeout: .seconds(1))
            XCTFail("paired over cleartext")
        } catch {}
    }

    func testRedirectsAreRefused() async {
        StubProtocol.replies = [(302, "{}")]
        do { _ = try await client().acquire(); XCTFail("followed a redirect") }
        catch { XCTAssertEqual(error as? RuruError, .transport("redirect_refused")) }
        XCTAssertEqual(StubProtocol.requests.count, 1)
    }

    func testDefaultSessionKeepsNoCookiesCacheOrCredentials() {
        let configuration = RuruLeaseClient.defaultSession.configuration
        XCTAssertNil(configuration.urlCache)
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertNil(configuration.urlCredentialStorage)
    }

    func testTokenNeverAppearsInDescriptions() {
        let configuration = RuruConfiguration(endpoint: URL(string: "https://ruru.example.com")!, clusterID: "bot",
                                              nodeID: "home", token: "secret-token-value")
        for text in ["\(configuration)", String(reflecting: configuration), String(describing: Mirror(reflecting: configuration).children.map { $0 })] {
            XCTAssertFalse(text.contains("secret-token-value"), text)
        }
    }

    func testSessionFieldsAreSentAndReused() async throws {
        let client = client()
        StubProtocol.replies = [(503, #"{"error":"authority_unavailable"}"#),
                                (200, #"{"ownerNodeID":"home","term":3,"expiresInSeconds":30,"leaseSessions":true}"#),
                                (200, #"{"ownerNodeID":"home","term":3,"expiresInSeconds":30,"leaseSessions":true}"#),
                                (200, #"{"released":true}"#),
                                (200, #"{"ownerNodeID":"home","term":4,"expiresInSeconds":30,"leaseSessions":true}"#)]
        do { _ = try await client.acquire(); XCTFail("expected 503") } catch {}
        let lease = try await client.acquire()
        XCTAssertTrue(lease.isSessionBound)
        let lost = try body(0), retried = try body(1)
        let instance = try XCTUnwrap(lost["instanceID"] as? String), secret = try XCTUnwrap(lost["leaseID"] as? String)
        XCTAssertGreaterThanOrEqual(secret.count, 32)
        XCTAssertEqual(retried["leaseID"] as? String, secret, "a retry after a lost response reuses the session")
        XCTAssertEqual(retried["instanceID"] as? String, instance)
        _ = try await client.renew(lease)
        XCTAssertEqual(try body(2)["leaseID"] as? String, secret)
        try await client.release(lease)
        XCTAssertEqual(try body(3)["leaseID"] as? String, secret)
        _ = try await client.acquire()
        let next = try body(4)
        XCTAssertNotEqual(next["leaseID"] as? String, secret, "a released session's secret is never reused")
        XCTAssertEqual(next["instanceID"] as? String, instance)
    }

    func testConfirmationUsesCurrentSessionAndRequiresAnAcceptedV1Reply() async throws {
        let client = client()
        StubProtocol.replies = [
            (200, #"{"ownerNodeID":"home","term":7,"expiresInSeconds":30,"leaseSessions":true}"#),
            (200, #"{"version":1,"accepted":false}"#),
            (200, #"{"version":2,"accepted":true}"#),
            (200, #"{"version":1,"accepted":true}"#),
            (200, #"{"released":true}"#)
        ]
        let lease = try await client.acquire()
        for _ in 0..<2 {
            do { try await client.confirmApplicationReady(for: lease); XCTFail("Invalid acknowledgement") }
            catch { XCTAssertEqual(error as? RuruError, .server(status: 200, code: "invalid_response")) }
        }
        try await client.confirmApplicationReady(for: lease)
        let request = try XCTUnwrap(StubProtocol.requests.last)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/v1/operational-status/application-ready")
        let grant = try body(0), report = try body(3)
        XCTAssertEqual(report["term"] as? Int, 7)
        for field in ["clusterID", "nodeID", "instanceID", "leaseID"] {
            XCTAssertEqual(report[field] as? String, try XCTUnwrap(grant[field] as? String))
        }
        try await client.release(lease)
        do { try await client.confirmApplicationReady(for: lease); XCTFail("Confirmed a released grant") }
        catch { XCTAssertEqual(error as? RuruError, .invalidRequest) }
        XCTAssertEqual(StubProtocol.requests.count, 5)
    }

    func testUnboundGrantCannotReportApplicationConfirmation() async throws {
        let client = client()
        StubProtocol.replies = [(200, #"{"ownerNodeID":"home","term":3,"expiresInSeconds":30}"#)]
        let lease = try await client.acquire()
        do { try await client.confirmApplicationReady(for: lease); XCTFail("Confirmed an unbound grant") }
        catch { XCTAssertEqual(error as? RuruError, .invalidRequest) }
        XCTAssertEqual(StubProtocol.requests.count, 1)
    }

    func testADefiniteRefusalRetiresThePendingSecret() async throws {
        let client = client()
        StubProtocol.replies = [(409, #"{"error":"ownership_held"}"#),
                                (409, #"{"error":"lease_session_ended"}"#),
                                (200, #"{"ownerNodeID":"home","term":3,"expiresInSeconds":30,"leaseSessions":true}"#)]
        for expected in [RuruError.ownershipHeld, .ownershipLost] {
            do { _ = try await client.acquire(); XCTFail("expected \(expected)") }
            catch { XCTAssertEqual(error as? RuruError, expected) }
        }
        _ = try await client.acquire()
        let secrets = try (0..<3).map { try body($0)["leaseID"] as? String }
        XCTAssertEqual(Set(secrets.compactMap { $0 }).count, 3, "each definite refusal starts a new session")
    }

    func testAnAuthorityWithoutSessionsYieldsAnUnboundLease() async throws {
        StubProtocol.replies = [(200, #"{"ownerNodeID":"home","term":3,"expiresInSeconds":30}"#)]
        let lease = try await client().acquire()
        XCTAssertFalse(lease.isSessionBound)
    }

    func testEachProcessHasADistinctInstance() {
        XCTAssertGreaterThanOrEqual(RuruInstance.current.count, 16)
        XCTAssertEqual(RuruInstance.current, RuruInstance.current)
    }
}
