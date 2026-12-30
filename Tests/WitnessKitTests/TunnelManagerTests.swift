import Foundation
import XCTest
@testable import WitnessKit

final class TunnelManagerTests: XCTestCase {
    private func helper(_ script: String) throws -> (URL, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("WitnessHelperTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("helper")
        try ("#!/usr/bin/python3\nimport os,sys,time,json\n" + script).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return (url, directory)
    }

    private var configuration: TunnelRuntimeConfiguration {
        TunnelRuntimeConfiguration(hostname: "witness.example.com", publicURL: "https://witness.example.com",
                                   originURL: "", tunnelToken: "test-connector-secret")
    }

    @MainActor
    func testFragmentedRegistrationAndEnvironmentOnlyToken() async throws {
        let (url, directory) = try helper("""
with open(os.path.join(os.path.dirname(__file__), 'invocation.json'), 'w') as f:
    json.dump({'argv':sys.argv[1:], 'has_token':bool(os.environ.get('TUNNEL_TOKEN'))}, f)
sys.stdout.write('Registered tunnel '); sys.stdout.flush()
time.sleep(0.05)
sys.stdout.write('connection\\n'); sys.stdout.flush()
time.sleep(10)
""")
        let manager = TunnelManager(binaryURL: url, monitorNetwork: false)
        let connected = expectation(description: "Registered fragmented log")
        await manager.configure(configuration, logger: { _ in }) { status in
            if status.state == .enabled { connected.fulfill() }
        }
        await fulfillment(of: [connected], timeout: 5)
        let diagnostics = await manager.diagnostics()
        XCTAssertEqual(diagnostics.state, .enabled)
        XCTAssertFalse(diagnostics.retryExhausted)
        await manager.stopForAppTermination()
        let invocation = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("invocation.json"))) as! [String: Any]
        XCTAssertEqual(invocation["argv"] as? [String], ["tunnel", "--no-autoupdate", "run"])
        XCTAssertEqual(invocation["has_token"] as? Bool, true)
        XCTAssertFalse(String(describing: invocation).contains("test-connector-secret"))
    }

    @MainActor
    func testSilentHelperTimesOutAndCannotRestartAfterExhaustionOrPathChange() async throws {
        let (url, _) = try helper("""
print(os.environ.get('TUNNEL_TOKEN'), flush=True)
time.sleep(30)
""")
        let manager = TunnelManager(binaryURL: url, retryDelay: 0.01, monitorNetwork: false,
                                    registrationTimeout: .milliseconds(200))
        let stopped = expectation(description: "Silent helper exhausted its budget")
        await manager.configure(configuration, logger: { _ in }) { status in
            if status.state == .error && status.detail.contains("five attempts") { stopped.fulfill() }
        }
        await fulfillment(of: [stopped], timeout: 12)
        await manager.pathChanged("offline", online: false)
        await manager.pathChanged("restored", online: true)
        let result = await manager.diagnostics()
        XCTAssertTrue(result.retryExhausted)
        XCTAssertEqual(result.retryAttempts, 5)
        XCTAssertEqual(result.transitions.filter { $0.detail.contains("Registration timed out") }.count, 5)
        XCTAssertEqual(result.transitions.last?.child, 5)
        let trace = await manager.recentOutput()
        XCTAssertFalse(trace.joined().contains(configuration.tunnelToken))
        XCTAssertLessThanOrEqual(trace.count, 32)
        await manager.stopForAppTermination()
    }

    @MainActor
    func testBriefRegistrationsDoNotRefreshTheRetryBudget() async throws {
        let (url, _) = try helper("""
print('Registered tunnel connection', flush=True)
time.sleep(0.15)
sys.exit(1)
""")
        let manager = TunnelManager(binaryURL: url, retryDelay: 0.01, monitorNetwork: false)
        let stopped = expectation(description: "Registrations without stable probes still exhaust retries")
        await manager.configure(configuration, logger: { _ in }) { status in
            if status.state == .error && status.detail.contains("five attempts") { stopped.fulfill() }
        }
        await fulfillment(of: [stopped], timeout: 12)
        let result = await manager.diagnostics()
        XCTAssertTrue(result.retryExhausted)
        XCTAssertEqual(result.retryAttempts, 5)
        XCTAssertTrue(result.transitions.contains { $0.detail.contains("Registration confirmed") })
        await manager.stopForAppTermination()
    }

    private func syntheticSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ConnectorProbeProtocol.self]
        let session = URLSession(configuration: config)
        addTeardownBlock { session.invalidateAndCancel() }
        return session
    }

    @MainActor
    func testValidUnavailableHealthProvesTransportAndSurvivesTransientPathChange() async throws {
        let (url, _) = try helper("""
print('Registered tunnel connection', flush=True)
time.sleep(30)
""")
        let manager = TunnelManager(binaryURL: url, monitorNetwork: false,
                                    healthInterval: .milliseconds(30), session: syntheticSession())
        let first = expectation(description: "First child registered")
        let second = expectation(description: "New path registered")
        var connected = 0
        await manager.configure(configuration, logger: { _ in }) { status in
            if status.state == .enabled {
                connected += 1
                if connected == 1 { first.fulfill() }
                if connected == 2 { second.fulfill() }
            }
        }
        await fulfillment(of: [first], timeout: 5)
        await manager.pathChanged("start", online: true)
        await manager.pathChanged("down", online: false)
        await manager.pathChanged("up", online: true)
        await fulfillment(of: [second], timeout: 5)
        for _ in 0..<100 {
            if await manager.diagnostics().transitions.filter({ $0.detail.contains("HTTP 503") }).count >= 4 { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        let result = await manager.diagnostics()
        await manager.stopForAppTermination()
        XCTAssertEqual(connected, 2)
        XCTAssertEqual(result.retryAttempts, 0)
        XCTAssertEqual(result.consecutivePublicHealthFailures, 0)
        XCTAssertNotNil(result.lastPublicHealthSuccess)
        XCTAssertTrue(result.transitions.contains { $0.detail.contains("Network unavailable") })
        XCTAssertTrue(result.transitions.contains { $0.detail.contains("Route reachable · HTTP 503") })
    }

    @MainActor
    func testPersistentPublicHTTPFailuresShareTheFiveAttemptBudget() async throws {
        let (url, _) = try helper("""
print('Registered tunnel connection', flush=True)
time.sleep(30)
""")
        let manager = TunnelManager(binaryURL: url, retryDelay: 0.01, monitorNetwork: false,
                                    healthInterval: .milliseconds(20), session: syntheticSession())
        let stopped = expectation(description: "Persistent 502 exhausted retries")
        let bad = TunnelRuntimeConfiguration(hostname: "bad.ruru.test", publicURL: "https://bad.ruru.test",
                                              originURL: "", tunnelToken: "fixture")
        await manager.configure(bad, logger: { _ in }) { status in
            if status.state == .error && status.detail.contains("five attempts") { stopped.fulfill() }
        }
        await fulfillment(of: [stopped], timeout: 12)
        let result = await manager.diagnostics()
        XCTAssertTrue(result.retryExhausted)
        XCTAssertEqual(result.retryAttempts, 5)
        XCTAssertEqual(result.transitions.count, 32)
        XCTAssertTrue(result.transitions.contains { $0.detail.contains("failed 3/3 · HTTP 502") })
        await manager.stopForAppTermination()
    }

    @MainActor
    func testUnresolvedRecordBlocksLaunchAndSurvivesShutdown() async throws {
        let (url, directory) = try helper("""
with open(os.path.join(os.path.dirname(__file__), 'unexpected'), 'w') as f: f.write('launched')
time.sleep(10)
""")
        let record = directory.appendingPathComponent("owner")
        try Data("corrupt".utf8).write(to: record)
        XCTAssertEqual(ConnectorRecord.reapOrphan(record: record), .unresolved)
        let manager = TunnelManager(binaryURL: url, monitorNetwork: false, recordURL: record)
        await manager.configure(configuration, logger: { _ in }) { _ in }
        let result = await manager.diagnostics()
        XCTAssertEqual(result.state, .error)
        XCTAssertEqual(result.transitions.last?.child, 0)
        await manager.stopForAppTermination()
        XCTAssertEqual(try Data(contentsOf: record), Data("corrupt".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("unexpected").path))
    }

    @MainActor
    func testStoppingDuringRegistrationCancelsDeadline() async throws {
        let (url, _) = try helper("time.sleep(30)")
        let manager = TunnelManager(binaryURL: url, retryDelay: 0.01, monitorNetwork: false,
                                    registrationTimeout: .milliseconds(200))
        await manager.configure(configuration, logger: { _ in }) { _ in }
        await manager.stopForAppTermination()
        try await Task.sleep(for: .milliseconds(300))
        let result = await manager.diagnostics()
        XCTAssertEqual(result.state, .disabled)
        XCTAssertEqual(result.retryAttempts, 0)
        XCTAssertEqual(result.transitions.last?.child, 1)
        XCTAssertFalse(result.transitions.contains { $0.detail.contains("timed out") })
    }

    @MainActor
    func testStopCancelsScheduledRestart() async throws {
        let (url, directory) = try helper("""
with open(os.path.join(os.path.dirname(__file__), 'attempts'), 'a') as f: f.write('start\\n')
sys.exit(1)
""")
        let manager = TunnelManager(binaryURL: url, retryDelay: 0.5, monitorNetwork: false)
        let retry = expectation(description: "Retry scheduled")
        await manager.configure(configuration, logger: { _ in }) { status in
            if status.detail.contains("Reconnecting") { retry.fulfill() }
        }
        await fulfillment(of: [retry], timeout: 5)
        await manager.stopForAppTermination()
        try await Task.sleep(for: .seconds(0.7))
        XCTAssertEqual(try String(contentsOf: directory.appendingPathComponent("attempts"), encoding: .utf8), "start\n")
    }

    @MainActor
    func testRepeatedFailureStopsAfterFiveAttempts() async throws {
        let (url, directory) = try helper("""
with open(os.path.join(os.path.dirname(__file__), 'attempts'), 'a') as f: f.write('start\\n')
sys.exit(1)
""")
        let manager = TunnelManager(binaryURL: url, retryDelay: 0.01, monitorNetwork: false)
        let stopped = expectation(description: "Retry budget exhausted")
        await manager.configure(configuration, logger: { _ in }) { status in
            if status.state == .error && status.detail.contains("five attempts") { stopped.fulfill() }
        }
        await fulfillment(of: [stopped], timeout: 5)
        let diagnostics = await manager.diagnostics()
        XCTAssertEqual(diagnostics.state, .error)
        XCTAssertTrue(diagnostics.retryExhausted)
        XCTAssertEqual(diagnostics.retryAttempts, 5)
        await manager.stopForAppTermination()
        let attempts = try String(contentsOf: directory.appendingPathComponent("attempts"), encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(attempts.count, 5)
    }
}

private final class ConnectorProbeProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let status = request.url?.host == "bad.ruru.test" ? 502 : 503
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"ready":false}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
