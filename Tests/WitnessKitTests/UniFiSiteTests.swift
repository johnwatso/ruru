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
                {"data":[{"siteId":"home","hostId":"one:1","statistics":{"counts":{"gatewayDevice":1,"offlineGatewayDevice":0,"wanConfiguration":1},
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

    func testRepeatedProviderPeriodsCannotConfirmFailureOrMultiplyRollupSamples() async throws {
        let now = Date().addingTimeInterval(-1)
        let first = await reading(isp: "Fibre", date: now - 600, up: 0)
        let second = await reading(isp: "Fibre", date: now - 300, up: 0)
        let third = await reading(isp: "Fibre", date: now, up: 0)
        var state = MonitorState()
        for _ in 0..<5 { XCTAssertNil(state.record(first, failureThreshold: 3)) }
        XCTAssertEqual(state.consecutiveFailures, 1)
        XCTAssertEqual(state.history.count, 1)
        XCTAssertNil(state.record(second, failureThreshold: 3))
        XCTAssertNil(state.record(first, failureThreshold: 3))
        XCTAssertEqual(state.record(third, failureThreshold: 3)?.status, .down)
        XCTAssertEqual(state.history.count, 3)
        let slow = await reading(isp: "Fibre", date: now - 600)
        let engine = MonitorEngine(prober: { _ in slow })
        var target = MonitorTarget(name: "Site", kind: .tcp, enabled: false, purpose: .internet)
        target.uniFiSite = site
        await engine.configure([target])
        for _ in 0..<5 { await engine.checkNow(target.id) }
        let observations = await engine.drainObservations()
        XCTAssertEqual(observations.count, 1)
        let observation = try XCTUnwrap(observations.first)
        let signal = RuruAlertSignals.monitorLatency(observation, at: Date())
        XCTAssertEqual(signal.observedAt, slow.siteReading?.period)
        var core = AlertEngineCore()
        let rule = AlertRule(name: "Slow", trigger: .monitorSlow, threshold: .failedChecks(3), limit: 10)
        _ = core.setRules([rule], now: now)
        let initial = core.ingest(signal, now: now - 600)
        let evidence = initial.compactMap { effect -> EvidenceRecord? in
            if case .evidence(let record) = effect { return record }
            return nil
        }
        XCTAssertEqual(evidence.count, 1)
        core = AlertEngineCore()
        _ = core.setRules([rule], now: now - 570)
        _ = core.restore(incidents: [], evidence: evidence, now: now - 570)
        for offset in [510.0, 450.0, 390.0] { _ = core.ingest(signal, now: now - offset) }
        XCTAssertTrue(core.openIncidents.isEmpty)
        for offset in [300.0, 0.0] {
            let next = await reading(isp: "Fibre", date: now - offset)
            let distinct = MonitorObservation(targetID: target.id, name: target.name, address: target.address, kind: .tcp,
                                              result: next, status: .up, consecutiveFailures: 0, failureThreshold: 3,
                                              intervalSeconds: 60, timeoutSeconds: 10, change: nil, isUniFiSite: true)
            _ = core.ingest(RuruAlertSignals.monitorLatency(distinct, at: now - offset), now: now - offset)
            XCTAssertEqual(core.openIncidents.count, offset == 0 ? 1 : 0)
        }
    }

    func testCachedGatewayFailureAndUncertainWANCount() async {
        let fixture = SiteFixture()
        let reader = UniFiReader { try await fixture.fetch($0) }
        let other = UniFiSiteSelection(hostID: "other", siteID: "home")
        var state = MonitorState()
        for _ in 0..<4 {
            let result = await reader.check(other, key: "fixture")
            state.record(result, failureThreshold: 3)
        }
        XCTAssertEqual(state.consecutiveFailures, 1)
        let uncertain = UniFiReader { request in
            if request.url?.path == "/v1/sites" {
                return Data(#"{"data":[{"siteId":"home","hostId":"one:1","statistics":{"counts":{"gatewayDevice":1,"offlineGatewayDevice":0}}}]}"#.utf8)
            }
            let metrics = SiteFixture.metrics(isp: "Fibre", up: 0)
                .replacingOccurrences(of: #"{"data":["#, with: #"{"data":[{"siteId":"bad","periods":false},"#)
            return Data(metrics.utf8)
        }
        let reading = await uncertain.check(site, key: "fixture")
        XCTAssertTrue(reading.inconclusive)
        XCTAssertEqual(reading.siteReading?.links.first?.state, .down, "One malformed site cannot hide its neighbor")
        XCTAssertNil(reading.siteReading?.expectedLinks)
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
        XCTAssertNil(both.latencyMilliseconds)
        XCTAssertEqual(both.siteReading?.links.map(\.id), ["wan", "wan3"])
        XCTAssertEqual(both.siteReading?.links.map(\.state), [.active, .active])
        XCTAssertTrue(both.detail.contains("Route uncertain"))
        let backup = await reading(primaryDown + "," + mobile)
        XCTAssertTrue(backup.ok)
        XCTAssertEqual(backup.uplink, .likelyCellular)
    }

    func testWebViewEscapesSiteDataAndDoesNotExposeConnectionSettings() async throws {
        let model = WitnessAppModel(preview: true)
        // Configured labels must be escaped. Probe diagnostics are untrusted,
        // even when they look like usable display text.
        var target = MonitorTarget(name: "Mobile <network>", kind: .tcp, purpose: .internet)
        target.needsAttention = true
        target.uniFiSite = site
        try await model.saveMonitorTarget(target)
        var state = MonitorState()
        state.record(.init(ok: true, detail: "Private <diagnostic> https://example.invalid/?key=fixture", uplink: .likelyCellular), failureThreshold: 3)
        model.monitorStates[target.id] = state
        let html = model.monitorPage("Internet")
        XCTAssertEqual(model.checkDisplay(target), .degraded)
        XCTAssertFalse(html.contains("Review configuration on the Ruru Mac."))
        XCTAssertTrue(html.contains("Likely cellular"))
        XCTAssertTrue(html.contains("Mobile &lt;network&gt;"))
        XCTAssertFalse(html.contains("Private"))
        XCTAssertFalse(html.contains("diagnostic&gt;"))
        XCTAssertFalse(html.contains("key=fixture"))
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
