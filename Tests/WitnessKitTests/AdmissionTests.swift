import Darwin
import Foundation
import XCTest
@testable import WitnessKit

/// SEC-N-03 and SEC-N-04: idle or slow sockets cannot block authenticated lease
/// traffic, abandoned requests never change ownership, and /health answers
/// without the lease actor.
final class AdmissionTests: XCTestCase {
    private let shared = String(repeating: "shared-service-", count: 4)
    private let alpha = String(repeating: "alpha-node-tok-", count: 4)
    private let beta = String(repeating: "beta-node-token-", count: 4)
    private var sockets: [Int32] = []

    override func tearDown() {
        LeaseHighWaterFile.testWriteHook = nil
        for socket in sockets { Darwin.close(socket) }
        sockets = []
    }

    private func start() async throws -> (WitnessHTTPServer, LeaseStore, UInt16) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RuruAdmission-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = try LeaseStore(databaseURL: folder.appendingPathComponent("leases.duckdb"))
        let services = ["bot", "media"].map {
            WitnessServiceCredential(clusterID: $0, token: $0 == "bot" ? shared : String(repeating: "media-service-t", count: 4),
                                     nodeTokens: $0 == "bot" ? [.init(nodeID: "alpha", token: alpha), .init(nodeID: "beta", token: beta)] : [])
        }
        let server = try WitnessHTTPServer(store: store, services: services)
        let port = try await server.start(port: 0)
        return (server, store, port)
    }

    private func connect(_ port: UInt16) throws -> Int32 {
        let descriptor = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw POSIXError(.EIO) }
        sockets.append(descriptor)
        var one: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connected == 0 else { throw POSIXError(.ECONNREFUSED) }
        return descriptor
    }

    private static func request(_ port: UInt16, _ path: String, token: String? = nil, body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!)
        request.timeoutInterval = 10
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body { request.httpMethod = "POST"; request.httpBody = body }
        return request
    }

    private static func lease(_ port: UInt16, _ action: String, token: String, node: String, cluster: String = "bot",
                              term: Int64 = 0) -> URLRequest {
        request(port, "/v1/lease/" + action, token: token,
                body: try! JSONEncoder().encode(LeaseRequest(clusterID: cluster, nodeID: node, term: term)))
    }

    private static func status(_ request: URLRequest, _ session: URLSession) async -> Int {
        guard let (_, response) = try? await session.data(for: request) else { return -1 }
        return (response as? HTTPURLResponse)?.statusCode ?? -1
    }

    // Capture only the request and session, never the XCTestCase instance.
    private static func statusTask(_ request: URLRequest, _ session: URLSession) -> Task<Int, Never> {
        Task { @Sendable in await AdmissionTests.status(request, session) }
    }

    func testReusedLeaseConnectionDoesNotCarryAuthority() async throws {
        let (server, _, port) = try await start()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel(); Task { await server.stop() } }
        let grant = try await session.data(for: Self.lease(port, "acquire", token: alpha, node: "alpha"))
        let term = try JSONDecoder().decode(LeaseGrant.self, from: grant.0).term
        XCTAssertEqual((grant.1 as? HTTPURLResponse)?.value(forHTTPHeaderField: "Connection"), "keep-alive")
        let renewed = await Self.status(Self.lease(port, "renew", token: alpha, node: "alpha", term: term), session)
        XCTAssertEqual(renewed, 200)
        let rejected = await Self.status(Self.lease(port, "renew", token: "invalid", node: "alpha", term: term), session)
        XCTAssertEqual(rejected, 401)
        let accepted = await server.acceptedConnectionCount
        XCTAssertEqual(accepted, 1)
    }

    func testIdleAndSlowSocketsCannotBlockLeaseRenewal() async throws {
        let (server, _, port) = try await start()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        do {
            let grant = try await session.data(for: Self.lease(port, "acquire", token: alpha, node: "alpha"))
            let term = try JSONDecoder().decode(LeaseGrant.self, from: grant.0).term
            // 0.2.0 refused every new connection once 32 sockets were open.
            for index in 0..<60 {
                let socket = try connect(port)
                if index.isMultiple(of: 2) {
                    let partial = Data("POST /v1/lease/renew HTTP/1.1\r\nContent-Length: 400\r\n\r\n{".utf8)
                    _ = partial.withUnsafeBytes { Darwin.write(socket, $0.baseAddress, $0.count) }
                }
            }
            for _ in 0..<5 {
                let started = ContinuousClock.now
                let renewed = await Self.status(Self.lease(port, "renew", token: alpha, node: "alpha", term: term), session)
                XCTAssertEqual(renewed, 200)
                XCTAssertLessThan(started.duration(to: .now), .seconds(1))
            }
            await server.stop()
        } catch { await server.stop(); throw error }
    }

    /// Chaos 24a and 24e-64: about 1,100 unauthenticated connections a second
    /// evicted renewals that had arrived but were still waiting for the server
    /// actor. Classification on the network queue protects them.
    func testAdmissionGateClassifiesFromTheFirstBytes() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RuruGate-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = try LeaseStore(databaseURL: folder.appendingPathComponent("leases.duckdb"))
        let router = try WitnessRouter(store: store, services: [.init(clusterID: "bot", token: shared,
                                                                       nodeTokens: [.init(nodeID: "alpha", token: alpha)])])
        let gate = AdmissionGate(router: router)
        func head(_ token: String?) -> Data {
            Data(("POST /v1/lease/renew HTTP/1.1\r\nHost: x\r\n" + (token.map { "Authorization: Bearer \($0)\r\n" } ?? "")
                  + "Content-Length: 2\r\n\r\n{}").utf8)
        }
        let ids = (0..<6).map { _ in UUID() }
        ids.forEach(gate.register)
        XCTAssertEqual(gate.states()[ids[0]], .unknown)
        gate.observe(head(alpha), id: ids[0])
        gate.observe(head(shared), id: ids[1])
        gate.observe(head(nil), id: ids[2])
        gate.observe(head("not-a-token-not-a-token-not-a-token"), id: ids[3])
        // Headers split across packets: unauthenticated until they complete.
        let split = head(alpha)
        gate.observe(split.prefix(40), id: ids[4])
        XCTAssertEqual(gate.states()[ids[4]], .unauthenticated)
        gate.observe(split.dropFirst(40), id: ids[4])
        gate.observe(Data("GET /health HTTP/1.1\r\nHost: x\r\n\r\n".utf8), id: ids[5])
        let states = gate.states()
        XCTAssertEqual(ids.map { states[$0] }, [.authenticated, .authenticated, .unauthenticated, .unauthenticated,
                                                .authenticated, .unauthenticated])
        gate.remove(ids[0])
        XCTAssertNil(gate.states()[ids[0]])
    }

    func testUnauthenticatedConnectionFloodCannotEvictRenewals() async throws {
        let (server, _, port) = try await start()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let running = StopFlag()
        do {
            let grant = try await session.data(for: Self.lease(port, "acquire", token: alpha, node: "alpha"))
            let term = try JSONDecoder().decode(LeaseGrant.self, from: grant.0).term
            let health = Data("GET /health HTTP/1.1\r\nHost: x\r\n\r\n".utf8)
            let partial = Data("POST /v1/lease/renew HTTP/1.1\r\nHost: x\r\n".utf8)
            for index in 0..<24 {
                Thread.detachNewThread {
                    while !running.isSet {
                        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
                        // A reset socket must not kill the test process with SIGPIPE.
                        var one: Int32 = 1
                        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
                        var address = sockaddr_in()
                        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                        address.sin_family = sa_family_t(AF_INET)
                        address.sin_port = port.bigEndian
                        address.sin_addr.s_addr = inet_addr("127.0.0.1")
                        let connected = withUnsafePointer(to: &address) { pointer in
                            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                                Darwin.connect(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                            }
                        }
                        if connected == 0 {
                            let bytes = index.isMultiple(of: 2) ? health : partial
                            _ = bytes.withUnsafeBytes { Darwin.write(socket, $0.baseAddress, $0.count) }
                        }
                        Darwin.close(socket)
                        // About 600 connections a second in all: below what the
                        // listener can accept, so this tests eviction, not the
                        // kernel backlog (a volumetric flood is the edge's job).
                        usleep(40_000)
                    }
                }
            }
            try await Task.sleep(for: .milliseconds(300))
            var failures = 0
            for _ in 0..<20 {
                let renewed = await Self.status(Self.lease(port, "renew", token: alpha, node: "alpha", term: term), session)
                if renewed != 200 { failures += 1 }
            }
            running.set()
            XCTAssertEqual(failures, 0, "renewals refused or evicted under an unauthenticated connection flood")
            await server.stop()
        } catch { running.set(); await server.stop(); throw error }
    }

    func testUntrustedConnectionsAreClosedAfterTheirDeadline() async throws {
        let (server, _, port) = try await start()
        do {
            let socket = try connect(port)
            var timeout = timeval(tv_sec: 4, tv_usec: 0)
            setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            let started = ContinuousClock.now
            var byte: UInt8 = 0
            let read = Darwin.read(socket, &byte, 1)
            let waited = started.duration(to: .now)
            XCTAssertEqual(read, 0, "the server should close an idle connection")
            XCTAssertLessThan(waited, .milliseconds(3_000))
            XCTAssertGreaterThanOrEqual(waited, .milliseconds(1_500))
            await server.stop()
        } catch { await server.stop(); throw error }
    }

    /// Blocks the lease actor inside a durable write, as a stalled disk would.
    private func blockLeaseActor(for seconds: Double) -> XCTestExpectation {
        let entered = expectation(description: "lease actor blocked")
        let once = Once()
        LeaseHighWaterFile.testWriteHook = { _ in
            if once.first() { entered.fulfill(); Thread.sleep(forTimeInterval: seconds) }
            return true
        }
        return entered
    }

    func testHealthAndPerIdentityLimitsWhileTheLeaseActorIsBusy() async throws {
        let (server, _, port) = try await start()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        do {
            let entered = blockLeaseActor(for: 2)
            let blocker = Self.statusTask(Self.lease(port, "acquire", token: alpha, node: "alpha"), session)
            await fulfillment(of: [entered], timeout: 5)
            // /health is served from lock-protected state, not the busy actor.
            let started = ContinuousClock.now
            let health = await Self.status(Self.request(port, "/health"), session)
            XCTAssertEqual(health, 200)
            XCTAssertLessThan(started.duration(to: .now), .milliseconds(500))
            // alpha already has one request in the trusted pool; three more fit.
            let queued = (0..<5).map { _ in
                Self.statusTask(Self.lease(port, "renew", token: alpha, node: "alpha", term: 1), session)
            }
            // Another identity still has room.
            let otherStarted = ContinuousClock.now
            let other = Self.statusTask(Self.lease(port, "acquire", token: beta, node: "beta", cluster: "bot"), session)
            var results: [Int] = []
            for task in queued { results.append(await task.value) }
            XCTAssertEqual(results.filter { $0 == 503 }.count, 2, "\(results)")
            let value1 = await blocker.value
            XCTAssertEqual(value1, 200)
            let value2 = await other.value
            let otherWaited = otherStarted.duration(to: .now)
            // Admission refuses at once with 503 or 429. Beta must instead be
            // admitted: answered 409 (alpha owns the lease), or, when a slow
            // F_FULLFSYNC under suite load keeps the actor busy past the
            // processing deadline, held for that whole deadline and then closed.
            XCTAssertTrue(value2 == 409 || (value2 == -1 && otherWaited >= WitnessHTTPServer.processingDeadline - .milliseconds(500)),
                          "beta was refused by admission: \(value2) after \(otherWaited)")
            await server.stop()
        }
    }

    func testAbandonedRequestNeverChangesOwnership() async throws {
        let (server, store, port) = try await start()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        do {
            let entered = blockLeaseActor(for: 6.5)
            let blocker = Self.statusTask(Self.lease(port, "acquire", token: alpha, node: "alpha"), session)
            await fulfillment(of: [entered], timeout: 5)
            // Queued behind the stalled write; its connection is closed at the
            // processing deadline, before the actor reaches it.
            let abandoned = await Self.status(Self.lease(port, "acquire", token: String(repeating: "media-service-t", count: 4),
                                                   node: "late", cluster: "media"), session)
            XCTAssertNotEqual(abandoned, 200)
            _ = await blocker.value
            let media = try await store.status(for: "media")
            XCTAssertNil(media.lease, "a request whose connection closed must not acquire")
            await server.stop()
        } catch { await server.stop(); throw error }
    }
}

final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func first() -> Bool { lock.withLock { defer { done = true }; return !done } }
}

final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

/// SEC-A-03: only the exact recorded connector process is ever stopped.
final class ConnectorRecordTests: XCTestCase {
    private func record() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("RuruConnector-\(UUID()).record")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// A stand-in connector: a copy of /bin/sleep named cloudflared.
    private func connector() throws -> Process {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RuruConnector-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let binary = folder.appendingPathComponent("cloudflared")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/sleep"), to: binary)
        let process = Process()
        process.executableURL = binary
        process.arguments = ["30"]
        try process.run()
        addTeardownBlock { if process.isRunning { process.terminate() } }
        return process
    }

    func testRecordedConnectorIsStoppedAndTheRecordRemoved() throws {
        let url = record(), process = try connector()
        ConnectorRecord.write(pid: process.processIdentifier, to: url)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertTrue(process.isRunning, "the stand-in connector must be live before it is reaped")
        XCTAssertEqual(ConnectorRecord.reapOrphan(record: url, requireOrphan: false), .stopped(pid: process.processIdentifier))
        process.waitUntilExit()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testLiveChildOfAnotherProcessIsNotAnOrphan() throws {
        let url = record(), process = try connector()
        ConnectorRecord.write(pid: process.processIdentifier, to: url)
        XCTAssertEqual(ConnectorRecord.reapOrphan(record: url), .unresolved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertNil(ConnectorRecord.write(pid: process.processIdentifier, to: url))
        XCTAssertTrue(process.isRunning)
    }

    func testReusedPIDOrDifferentProgramIsNeverSignalled() throws {
        let url = record(), process = try connector()
        guard let live = ConnectorRecord.entry(for: process.processIdentifier) else { return XCTFail("no process info") }
        for forged in [
            ConnectorRecord.Entry(pid: live.pid, startSeconds: live.startSeconds - 5, startMicroseconds: live.startMicroseconds, path: live.path),
            ConnectorRecord.Entry(pid: live.pid, startSeconds: live.startSeconds, startMicroseconds: live.startMicroseconds, path: "/usr/bin/cloudflared"),
        ] {
            try JSONEncoder().encode(forged).write(to: url)
            XCTAssertEqual(ConnectorRecord.reapOrphan(record: url, requireOrphan: false), .stale)
            XCTAssertTrue(process.isRunning)
        }
        XCTAssertEqual(ConnectorRecord.reapOrphan(record: url), .none)
    }
}
