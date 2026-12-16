import Foundation
import XCTest
@testable import RuruAlerting
@testable import WitnessKit

private actor SiteFixture {
    private(set) var requests = [URLRequest]()

    func fetch(_ request: URLRequest) throws -> Data {
        requests.append(request)
        let url = try XCTUnwrap(request.url)
        if url.path == "/v1/sites" {
            if url.query?.contains("nextToken") == true {
                return Data(#"{"data":[{"siteId":"home","hostId":"other","statistics":{"counts":{"gatewayDevice":1,"offlineGatewayDevice":1}}}]}"#.utf8)
            }
            return Data(#"{"data":[{"siteId":"home","hostId":"one:1","meta":{"desc":"Auckland"},"statistics":{"counts":{"gatewayDevice":1,"offlineGatewayDevice":0},"ispInfo":{"name":"Mobile"},"percentages":{"wanUptime":99.8}}}],"nextToken":"next&part=1"}"#.utf8)
        }
        return Data(Self.metrics(isp: "Mobile").utf8)
    }

    static func metrics(isp: String, time: Date = Date(), up: Int = 100) -> String {
        let date = time.ISO8601Format()
        let old = time.addingTimeInterval(-300).ISO8601Format()
        return """
        {"data":[{"siteId":"home","hostId":"one:1","metricType":"5m","periods":[
          {"metricTime":"\(date)","data":{"wan":{"ispName":"\(isp)","avgLatency":31,"packetLoss":2,"uptime":\(up),"downtime":4}}},
          {"metricTime":"\(old)","data":{"wan":{"ispName":"Fibre","avgLatency":9,"packetLoss":0,"uptime":100}}}
        ]}]}
        """
    }
}

@MainActor
final class UniFiSiteTests: XCTestCase {
    private let site = UniFiSiteSelection(hostID: "one:1", siteID: "home", primaryISP: "Fibre", cellularISP: "mobile")

    private func reading(isp: String, reported: String? = nil, date: Date = Date(), up: Int = 100,
                         selection: UniFiSiteSelection? = nil) async -> MonitorResult {
        let reader = UniFiReader { request in
            if request.url?.path == "/v1/sites" {
                let json = """
                {"data":[{"siteId":"home","hostId":"one:1","statistics":{"counts":{"gatewayDevice":1,"offlineGatewayDevice":0},
                "ispInfo":{"name":"\(reported ?? isp)"}}}]}
                """
                return Data(json.utf8)
            }
            return Data(SiteFixture.metrics(isp: isp, time: date, up: up).utf8)
        }
        return await reader.check(selection ?? site, key: "test-key")
    }

    func testAccountSnapshotIsSharedPaginatedAndScopedToKeyAndHost() async throws {
        let fixture = SiteFixture()
        let reader = UniFiReader { try await fixture.fetch($0) }
        let other = UniFiSiteSelection(hostID: "other", siteID: "home")
        let firstSite = site
        async let a = reader.check(firstSite, key: "test-key")
        async let b = reader.check(other, key: "test-key")
        let (first, second) = await (a, b)
        XCTAssertTrue(first.ok)
        XCTAssertEqual(first.uplink, .likelyCellular)
        XCTAssertEqual(first.latencyMilliseconds, 31)
        XCTAssertTrue(first.detail.contains("2% loss"))
        XCTAssertTrue(second.isFailure)
        XCTAssertNil(second.uplink)
        let rows = try await reader.sites(key: "test-key")
        XCTAssertEqual(rows.first?.name, "Auckland")
        let requests = await fixture.requests
        XCTAssertEqual(requests.map { $0.url?.path }, ["/v1/sites", "/v1/sites", "/v1/isp-metrics/5m"])
        for request in requests {
            XCTAssertEqual(request.url?.host, "api.ui.com")
            XCTAssertEqual(request.url?.scheme, "https")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-API-Key"), "test-key")
            XCTAssertFalse(request.url!.absoluteString.contains("test-key"))
        }
        let query = URLComponents(url: requests[1].url!, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(query?.first { $0.name == "nextToken" }?.value, "next&part=1")
        _ = try await reader.sites(key: "another-key")
        let count = await fixture.requests.count
        XCTAssertEqual(count, 6)
    }

    func testIncompleteOrUnavailableDataIsNotAnOutageOrRecovery() async {
        let blocked = UniFiReader { _ in throw URLError(.userAuthenticationRequired) }
        let looping = UniFiReader { _ in Data(#"{"data":[],"nextToken":"same"}"#.utf8) }
        let missing = UniFiReader { _ in Data(#"{"data":[]}"#.utf8) }
        let missingMetrics = UniFiReader { request in
            guard request.url?.path == "/v1/sites" else { throw URLError(.timedOut) }
            return Data(#"{"data":[{"hostId":"one:1","siteId":"home","statistics":{"counts":{"gatewayDevice":1,"offlineGatewayDevice":0}}}]}"#.utf8)
        }
        for reader in [blocked, looping, missing, missingMetrics] {
            let result = await reader.check(site, key: "private-key")
            XCTAssertTrue(result.inconclusive)
            XCTAssertFalse(result.detail.contains("private-key"))
            XCTAssertNil(result.uplink)
        }
        for offset in [-1200.0, 120.0] {
            let result = await reading(isp: "Mobile", date: Date().addingTimeInterval(offset))
            XCTAssertTrue(result.inconclusive)
            XCTAssertNil(result.uplink)
        }
        let outage = await reading(isp: "Mobile", up: 0)
        XCTAssertTrue(outage.isFailure)
        XCTAssertNil(outage.uplink)
    }

    func testOutOfOrderSampleCannotClearANewerCellularObservation() async {
        let reader = UniFiReader { request in
            if request.url?.path == "/v1/sites" {
                return Data(#"{"data":[{"siteId":"home","hostId":"one:1","statistics":{"counts":{"gatewayDevice":1,"offlineGatewayDevice":0}}}]}"#.utf8)
            }
            let delayed = request.value(forHTTPHeaderField: "X-API-Key") == "delayed"
            return Data(SiteFixture.metrics(isp: delayed ? "Fibre" : "Mobile", time: Date() - (delayed ? 300 : 0)).utf8)
        }
        let mobile = await reader.check(site, key: "current")
        let delayed = await reader.check(site, key: "delayed")
        XCTAssertEqual(mobile.uplink, .likelyCellular)
        XCTAssertTrue(delayed.inconclusive)
        XCTAssertNil(delayed.uplink)
    }

    func testNoInferenceFromProviderSubstringUnmappedOrConflictingData() async {
        let plain = UniFiSiteSelection(hostID: "one:1", siteID: "home")
        for result in [await reading(isp: "Mobile", selection: plain), await reading(isp: "Mobile Fibre"),
                       await reading(isp: "Fibre", reported: "Mobile"), await reading(isp: "Mobile", reported: "Fibre")] {
            XCTAssertEqual(result.uplink, .unidentified)
            XCTAssertTrue(result.ok)
        }
    }

    func testMultipleLinksDoNotIdentifyAnActiveRouteOrTurnPrimaryLossIntoSiteLoss() async {
        func reading(_ links: String) async -> MonitorResult {
            let reader = UniFiReader { request in
                if request.url?.path == "/v1/sites" {
                    return Data(#"{"data":[{"siteId":"home","hostId":"one:1","statistics":{"counts":{"gatewayDevice":1,"offlineGatewayDevice":0,"wanConfiguration":2}}}]}"#.utf8)
                }
                let metrics = """
                {"data":[{"siteId":"home","hostId":"one:1","metricType":"5m","periods":[
                {"metricTime":"\(Date().ISO8601Format())","data":{\(links)}}]}]}
                """
                return Data(metrics.utf8)
            }
            return await reader.check(site, key: "fixture")
        }
        let primaryDown = #""wan":{"ispName":"Fibre","uptime":0,"downtime":300}"#
        let mobile = #""wan3":{"ispName":"Mobile","uptime":100}"#
        let incomplete = await reading(primaryDown)
        XCTAssertTrue(incomplete.inconclusive)
        let both = await reading(#""wan":{"ispName":"Fibre","uptime":100},"# + mobile)
        XCTAssertTrue(both.ok)
        XCTAssertEqual(both.uplink, .unidentified)
        let backup = await reading(primaryDown + "," + mobile)
        XCTAssertTrue(backup.ok)
        XCTAssertEqual(backup.uplink, .likelyCellular)
    }

    func testWebViewEscapesSiteDataAndDoesNotExposeConnectionSettings() async throws {
        let model = WitnessAppModel(preview: true)
        var target = MonitorTarget(name: "Auckland", kind: .tcp, purpose: .internet)
        target.uniFiSite = site
        try await model.saveMonitorTarget(target)
        var state = MonitorState()
        state.record(.init(ok: true, detail: "Mobile <network>", uplink: .likelyCellular), failureThreshold: 3)
        model.monitorStates[target.id] = state
        let html = model.monitorPage("Internet")
        XCTAssertTrue(html.contains("Likely cellular"))
        XCTAssertTrue(html.contains("Mobile &lt;network&gt;"))
        XCTAssertFalse(html.contains("one:1"))
        XCTAssertFalse(html.contains("Mobile <network>"))
        try await model.removeMonitorTarget(id: target.id)
        XCTAssertNil(model.monitorStates[target.id])
    }

    func testCellularWarningDeduplicatesAndRecoversOnlyOnPrimary() async throws {
        let now = Date()
        var file = AlertRulesFile()
        AlertTemplates.provision(into: &file, capabilities: .init(monitoring: true), legacy: .defaults)
        XCTAssertFalse(file.rules.contains { $0.trigger == .monitorCellular })
        AlertTemplates.provision(into: &file, capabilities: .init(monitoring: true, cellularMonitoring: true), legacy: .defaults)
        let rule = try XCTUnwrap(file.rules.first { $0.trigger == .monitorCellular })
        XCTAssertTrue(rule.enabled)
        XCTAssertNil(rule.validationProblem)
        var core = AlertEngineCore()
        _ = core.setRules(file.rules, now: now)
        var state = MonitorState()
        let mobile = await reading(isp: "Mobile"), fibre = await reading(isp: "Fibre")
        let unknown = await reading(isp: "Other")
        let stale = await reading(isp: "Fibre", date: now - 1800)
        var notices = [OutgoingNotification]()
        for (index, result) in [fibre, mobile, mobile, unknown, stale, fibre].enumerated() {
            let time = now + Double(index * 60)
            XCTAssertNil(state.record(result, failureThreshold: 3))
            XCTAssertEqual(state.status, .up)
            let observation = MonitorObservation(targetID: "home", name: "Home", address: "UniFi", kind: .tcp, result: result,
                                                 status: state.status, consecutiveFailures: 0, failureThreshold: 3,
                                                 intervalSeconds: 60, timeoutSeconds: 10, change: nil, isUniFiSite: true)
            if result.ok {
                let latency = RuruAlertSignals.monitorLatency(observation, at: time)
                XCTAssertTrue(latency.detail.contains("WAN latency"))
                XCTAssertEqual(latency.basis, .applicationReported)
                XCTAssertEqual(RuruAlertSignals.monitor(observation, at: time).shape, .condition(.clear))
            }
            if let signal = RuruAlertSignals.cellular(observation, at: time) {
                for effect in core.ingest(signal, now: time) {
                    if case .history(_, let note?) = effect { notices.append(note) }
                }
            }
            XCTAssertEqual(core.openIncidents.count, (1...4).contains(index) ? 1 : 0)
        }
        XCTAssertEqual(notices.map(\.kind), [.opened, .recovered])
        XCTAssertTrue(notices.first?.title.contains("likely on cellular") == true)
        XCTAssertTrue(notices.last?.title.contains("primary ISP") == true)
    }

    func testTargetValidationAndPersistenceAreSeparateFromDirectChecks() async throws {
        var target = MonitorTarget(name: "Home", kind: .tcp, purpose: .internet)
        target.uniFiSite = site
        XCTAssertTrue(target.isValid)
        XCTAssertFalse(target.isWebPermitted)
        XCTAssertFalse(WitnessAppModel.safeMonitor(target))
        let encoded = try JSONEncoder().encode(target)
        XCTAssertEqual(try JSONDecoder().decode(MonitorTarget.self, from: encoded), target)
        let fallback = await MonitorProbe.run(target)
        XCTAssertTrue(fallback.inconclusive)
        target.presence = UniFiPresence(console: "a", site: UUID(), client: UUID())
        XCTAssertFalse(target.isValid)
        XCTAssertFalse(UniFiSiteSelection(hostID: "bad/host", siteID: "s").isValid)
        XCTAssertFalse(UniFiSiteSelection(hostID: "host", siteID: "s", primaryISP: "ISP", cellularISP: "isp").isValid)
        XCTAssertFalse(UniFiSiteSelection(hostID: "host", siteID: "s", cellularISP: "LTE").isValid)
    }
}
