
// Readiness fixture appended to RuruManagedTests.swift in a disposable copy only.
private actor AuditOwner {
    let client: RuruLeaseClient
    var grant: RuruLease?
    init(_ endpoint: URL, id: String) {
        client = RuruLeaseClient(configuration: .init(endpoint: endpoint, clusterID: "bot",
            nodeID: id, token: String(repeating: id, count: 20)))
    }
    func acquire(_ term: Int) async -> Int? {
        grant = try? await client.acquire(minimumTerm: Int64(term))
        return grant.map { Int($0.term) }
    }
    func renew() async -> MeshOwnershipRenewal {
        guard let grant, let updated = try? await client.renew(grant) else { return .lost }
        self.grant = updated
        return .renewed
    }
    func release() async {
        guard let grant else { return }
        try? await client.release(grant)
        self.grant = nil
    }
}

final class ReleaseBridgeTests: XCTestCase {
    func testTwoManagedCoordinators() async throws {
        let dir = try XCTUnwrap(ProcessInfo.processInfo.environment["RURU_BRIDGE"])
        let root = URL(fileURLWithPath: dir, isDirectory: true)
        let port = try String(contentsOf: root.appendingPathComponent("port"), encoding: .utf8)
        let endpoint = try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)"))
        func command(_ name: String) async throws {
            try Data().write(to: root.appendingPathComponent(name))
            for _ in 0..<100 {
                if FileManager.default.fileExists(atPath: root.appendingPathComponent(name+".ok").path) { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw CocoaError(.fileReadUnknown)
        }
        let a = ClusterCoordinator(), b = ClusterCoordinator()
        let primary = AuditOwner(endpoint, id: "akl"), backup = AuditOwner(endpoint, id: "ivc")
        for (cluster, owner, id) in [(a, primary, "akl"), (b, backup, "ivc")] {
            await cluster.setRuruManaged(true)
            await cluster.setCredentialAuthorization(provider: { _ in nil }, localNodeID: id, localToken: "fixture")
            await cluster.setPromotionReadinessHandler { nil }
            await cluster.setOwnershipHandlers(acquire: { await owner.acquire($0) },
                renew: { _ in await owner.renew() }, release: { _ in await owner.release() },
                witnessFingerprint: "bot@ruru")
            await cluster.applySettings(mode: .standby, nodeName: id, leaderAddress: "", listenPort: 0, sharedSecret: "")
        }
        let first = primary.client, second = backup.client
        func apply(_ cluster: ClusterCoordinator, _ client: RuruLeaseClient, _ id: String, ready: Bool = true) async throws {
            let response = try await client.reportCandidate(ready: ready)
            let decision = try XCTUnwrap(response)
            await cluster.applyServiceDecision(decision, node: id)
        }
        func expect(_ activeA: Bool, _ activeB: Bool) async throws {
            for _ in 0..<160 {
                let aa = await a.hasActiveOwnership(), bb = await b.hasActiveOwnership()
                XCTAssertFalse(aa && bb)
                if aa == activeA && bb == activeB { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTFail("Unexpected ownership. Expected \(activeA), \(activeB)")
        }
        try await apply(a,first,"akl")
        try await expect(true,false)
        let firstLease = await primary.grant
        let lease = try XCTUnwrap(firstLease)
        XCTAssertTrue(lease.isSessionBound)
        try await apply(b,second,"ivc",ready:false)
        let keys = try [UInt8(11),12].map { try RuruTransferIdentity(seed: Data(repeating:$0,count:32)) }
        let directory = try await first.relayDirectory(lease:lease)
        let data = Data(repeating: 77,count:65536)
        let sent = try await first.publish(data,to:"ivc",using:keys[0],directory:directory,lease:lease)
        let payload = try await second.receive(using:keys[1],directory:second.relayDirectory())
        let received = try XCTUnwrap(payload)
        XCTAssertEqual(received.payload,data)
        try await second.acknowledge(received)
        let receipt = try await first.relayDirectory(lease:lease)
        XCTAssertEqual(receipt.receipts["ivc"],sent)
        try await apply(b,second,"ivc")
        try await command("transfer")
        try await apply(a,first,"akl")
        try await expect(true,false)
        let moved = await a.finishRuruTransfer(term:Int(lease.term),to:"ivc")
        XCTAssertTrue(moved)
        try await apply(b,second,"ivc")
        try await expect(false,true)
        let next = await backup.grant
        let promoted = try XCTUnwrap(next)
        XCTAssertGreaterThan(promoted.term,lease.term)
        try await command("stop")
        try await apply(b,second,"ivc")
        try await apply(a,first,"akl")
        try await expect(false,false)
        let status = try await second.describe()
        XCTAssertNil(status.lease?.ownerNodeID)
        print("BRIDGE A=\(lease.term) B=\(promoted.term) bytes=\(data.count) stopped=both")
        await a.stopAll()
        await b.stopAll()
        try await command("done")
    }
}
