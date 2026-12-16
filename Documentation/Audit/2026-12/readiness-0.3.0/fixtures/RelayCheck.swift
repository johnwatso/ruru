import Foundation
import WitnessKit
import RuruClient

// Disposable fixture for the two-coordinator XCTest. Only the port and test actions cross files.
@main struct RelayCheck {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let store = try LeaseStore(databaseURL: root.appendingPathComponent("test.duckdb"))
        let nodes = try ["akl", "ivc"].enumerated().map { i, id in
            let key = try RuruTransferIdentity(seed: Data(repeating: UInt8(11+i), count: 32))
            return WitnessNodeToken(nodeID: id, token: String(repeating: id, count: 20), transferKey: key.publicKey)
        }
        let server = try WitnessHTTPServer(store: store, services: [
            .init(clusterID: "bot", token: String(repeating: "s", count: 40), nodeTokens: nodes,
                  leaseSeconds: 60, requireLeaseSessions: true, allowsSharedToken: false)
        ])
        let control = try await store.setControl(.init(priority: ["akl", "ivc"]), for: "bot", operationID: UUID())
        let port = try await server.start(bindAddress: "127.0.0.1", port: 0)
        let endpoint = URL(string: "http://127.0.0.1:\(port)")!
        let delay = URLSessionConfiguration.ephemeral
        delay.protocolClasses = [SlowFixture.self]
        let clients = nodes.enumerated().map { i, n in
            RuruLeaseClient(configuration: .init(endpoint: endpoint, clusterID: "bot", nodeID:n.nodeID, token:n.token),
                            session: i == 0 ? .init(configuration:.ephemeral) : .init(configuration:delay))
        }
        let first = clients[0], second = clients[1]
        let keys = try [UInt8(11),12].map { try RuruTransferIdentity(seed: Data(repeating:$0, count:32)) }
        _ = try await first.reportCandidate(ready:true)
        let lease = try await first.acquire()
        _ = try await second.reportCandidate(ready:true)
        try await store.requestTransfer(cluster:"bot",to:"ivc",revision:control.revision)
        let dir = try await first.relayDirectory(lease:lease)
        let data = Data(repeating:77,count:1048576)
        let start = ContinuousClock.now
        let sent = try await first.publish(data,to:"ivc",using:keys[0],directory:dir,lease:lease)
        let end = ContinuousClock.now
        print("sent",data.count,"in",start.duration(to:end))
        let recipient = Task {
            guard let item = try await second.receive(using:keys[1],directory:dir), item.payload == data else { return false }
            try await second.acknowledge(item)
            return true
        }
        var received = false
        for _ in 0..<20 {
            try await Task.sleep(for:.seconds(1))
            if try await first.relayDirectory(lease:lease).receipts["ivc"] == sent { received = true; break }
        }
        print("receipt within SwiftBot window",received,"elapsed",end.duration(to:.now))
        let verified = try await recipient.value
        let result = try await first.relayDirectory(lease:lease)
        print("verified",verified,"receipt", result.receipts["ivc"] == sent, "elapsed",end.duration(to:.now))
        try await first.release(lease)
        await server.stop()
    }
}

// Delay only the disposable recipient's loopback requests. No public route.
final class SlowFixture: URLProtocol, @unchecked Sendable {
    private var downstream: URLSessionDataTask?
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "127.0.0.1" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Thread.sleep(forTimeInterval:0.05)
        downstream = URLSession.shared.dataTask(with:request) { data,response,error in
            if let error { self.client?.urlProtocol(self,didFailWithError:error);return }
            self.client?.urlProtocol(self,didReceive:response!,cacheStoragePolicy:.notAllowed)
            self.client?.urlProtocol(self,didLoad:data!)
            self.client?.urlProtocolDidFinishLoading(self)
        }
        downstream?.resume()
    }
    override func stopLoading() { downstream?.cancel() }
}
