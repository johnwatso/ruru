import CryptoKit
import Darwin
import RuruClient
import Synchronization
import XCTest

@testable import WitnessKit

private let testActions = ConsoleActions(
    render: { _, _, _ in "signed-in" },
    execute: { command in
        guard command.action == "history" else { return .init() }
        return .init(periods: [.init(label: "24 hours", checks: 4, ok: 3, unknown: 2, latency: nil)])
    })

final class ManagementTests: XCTestCase {
    let host = "manage.example.net"
    func request(_ path: String, _ dict: [String: Any] = [:], cookie: String = "", csrf: String = "")
        throws
        -> ConsoleRequest
    {
        .init(
            method: "POST", path: path,
            headers: [
                "host": host, "origin": "https://" + host, "x-ruru": "1",
                "content-type": "application/json", "cookie": cookie, "x-ruru-csrf": csrf,
            ],
            body: try JSONSerialization.data(withJSONObject: dict))
    }
    func testLegacyOwnerAndBoundedJournal() throws {
        var record = ConsoleAccount(host: host)
        record.keys = [.init(name: "Original", raw: .entropy(), publicKey: .entropy(), counter: 0)]
        let data = try JSONEncoder().encode(record)
        let prior = try ConsoleAccount.load(data, host: host)
        XCTAssertEqual(prior.handle, record.handle)
        XCTAssertEqual(prior.keys[0].member, "owner")
        record.version = 2
        XCTAssertThrowsError(try ConsoleAccount.load(JSONEncoder().encode(record), host: host))
        record.keys[0].principal = "owner"
        record.admins = [.init(name: "Alex")]
        XCTAssertThrowsError(try ConsoleAccount.load(JSONEncoder().encode(record), host: host))
        let log = ConsoleAudit(history: ["Owner · previous"])
        for i in 0...500 { log.record("Action \(i)") }
        XCTAssertEqual(log.entries.count, 500)
        XCTAssertTrue(log.entries.first?.hasSuffix("Action 500") == true)
    }

    func testNtfyRequestAndLegacyPreferences() throws {
        for invalid in ["", "a/b", "bad space", "a,b", String(repeating: "x", count: 65)] {
            XCTAssertNil(RuruNtfy(topic: invalid))
        }
        for unsafe in [
            "http://example.org", "https://name@example.org", "https://example.org/path",
            "https://example.org?test",
        ] {
            XCTAssertNil(RuruNtfy(server: unsafe, topic: "topic"))
        }
        XCTAssertNil(RuruNtfy(topic: "topic", token: "bad\r\nvalue"))
        let alert = RuruAlert(kind: .test, key: "test", title: "Test", detail: "Review")
        let item = try XCTUnwrap(RuruNtfy(topic: "private_topic", token: "fake-token"))
        let post = try item.request(for: alert)
        XCTAssertEqual(post.url?.absoluteString, "https://ntfy.sh")
        XCTAssertEqual(post.value(forHTTPHeaderField: "Authorization"), "Bearer fake-token")
        let body = try XCTUnwrap(post.httpBody)
        XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("fake-token"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["topic"] as? String, "private_topic")
        XCTAssertNil(json["click"])
        XCTAssertTrue(item.confirms(Data(#"{"topic":"private_topic","event":"message"}"#.utf8)))
        XCTAssertFalse(item.confirms(Data(#"{"topic":"another","event":"message"}"#.utf8)))
        XCTAssertFalse(item.confirms(Data(#"{"topic":"private_topic","event":"open"}"#.utf8)))
        XCTAssertFalse(item.confirms(Data(repeating: 65, count: 32769)))
        let prefs = try JSONDecoder().decode(
            RuruAlertPreferences.self, from: Data(#"{"notify":true,"notifyID":"old"}"#.utf8))
        XCTAssertFalse(prefs.ntfy)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(prefs), as: UTF8.self).contains("old"))
    }

    func testTransportAndPublicSurface() async throws {
        let site = ConsoleAuthority(account: .init(host: host), actions: testActions, save: { _ in })
        let head = "POST /login HTTP/1.1\r\nHost: manage.example.net\r\n"
        for header in [
            "Content-Length: -1", "Transfer-Encoding: chunked", "Content-Length: 2\r\nContent-Length: 2",
            "Host: other", "Content-Length: 66000",
        ] {
            XCTAssertThrowsError(try ConsoleRequest.parse(Data((head + header + "\r\n\r\n{}").utf8)))
        }
        let req = try request("/view")
        for (key, value) in [
            ("host", "localhost"), ("origin", "https://other.example.net"), ("origin", ""),
            ("sec-fetch-site", "cross-site"), ("content-type", "text/plain"), ("x-ruru", ""),
        ] {
            var bad = req
            bad.headers[key] = value
            let reply = await site.handle(bad)
            XCTAssertEqual(reply.status, 403)
        }
        var forged = req
        forged.headers["cf-access-authenticated-user-email"] = "owner@example.net"
        forged.headers["authorization"] = "Bearer fake"
        let denied = await site.handle(forged)
        XCTAssertEqual(denied.status, 401)
        let doc = ConsolePage.asset("/")
        let text = String(decoding: doc.wire, as: UTF8.self)
        XCTAssertFalse(text.contains("SwiftBot"))
        XCTAssertTrue(text.contains(ConsolePage.wordmark))
        XCTAssertTrue(ConsolePage.brand.contains(ConsolePage.wordmark))
        XCTAssertTrue(text.contains(ConsolePage.passkeyIcon + " Sign in with passkey"))
        XCTAssertTrue(text.contains("frame-ancestors 'none'"))
        XCTAssertEqual(ConsolePage.asset("/view").status, 404)
        XCTAssertEqual(ConsolePage.asset("/v1/health").status, 404)
        XCTAssertTrue("<script>'".escaped == "&lt;script&gt;&#39;")
    }

    func testNotificationLinkIsOptionalAndOnlyOpensPublicShell() async throws {
        let alert = RuruAlert(kind: .test, key: "test", title: "Test", detail: "Review")
        let link = try XCTUnwrap(RuruAlertLink(host: host))
        XCTAssertNil(RuruAlertLink(host: "example.net/path"))
        XCTAssertEqual(link.address, "https://manage.example.net/#Incidents")
        for data in [
            try RuruNtfy(topic: "test")!.payload(for: alert),
            try RuruDiscordWebhook.payload(for: alert, at: Date()),
        ] {
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(host))
        }
        for data in [
            try RuruNtfy(topic: "test")!.payload(for: alert, management: link),
            try RuruDiscordWebhook.payload(for: alert, at: Date(), management: link),
        ] {
            XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(host))
        }
        let site = ConsoleAuthority(account: .init(host: host), actions: testActions, save: { _ in })
        var nav = ConsoleRequest(
            method: "GET", path: "/",
            headers: [
                "host": host, "sec-fetch-site": "cross-site", "sec-fetch-mode": "navigate",
                "sec-fetch-dest": "document",
            ], body: Data())
        let shell = await site.handle(nav)
        XCTAssertEqual(shell.status, 200)
        nav.path = "/view"
        let blocked = await site.handle(nav)
        XCTAssertEqual(blocked.status, 403)
    }

    func testSelectionAndProtectedEvidence() {
        let one = ConsoleService.Node(id: "one", name: "<b>AKL</b>", ready: true, reason: "owner")
        let next = ConsoleService.Node(id: "two", name: "IVC", ready: true, reason: "ready")
        func sample(
            _ other: ConsoleService.Node?, available: Bool = true, auto: Bool = true, running: Bool = true
        )
            -> ConsoleService
        {
            .init(
                id: "test", name: "Test", rev: "1", icon: "/bot.png", running: running, managed: true,
                available: available,
                owner: one, standby: other, preferred: "AKL", remaining: 234, auto: auto, failback: false,
                activity: "")
        }
        XCTAssertTrue(sample(next).protected)
        XCTAssertFalse(sample(nil).protected)
        XCTAssertFalse(sample(one).protected)
        XCTAssertFalse(sample(next, available: false).protected)
        XCTAssertTrue(
            ConsolePage.service(sample(next, available: false)).contains("data-action='stop'"))
        XCTAssertFalse(sample(next, auto: false).protected)
        XCTAssertEqual(sample(next, running: false).status, "Stopping")
        XCTAssertFalse(ConsolePage.service(sample(next)).contains("<b>AKL</b>"))
        XCTAssertFalse(
            ConsolePage.service(sample(next, available: false)).contains("data-action='switch'"))
    }

    func testHostRolloutCannotCrossServiceOrEnableMaintenance() {
        var c = ConsoleCommand(id: UUID(), action: "stop", target: "bot", revision: "1", fields: [:])
        XCTAssertFalse(ConsoleScope.read.permits(c, serviceID: "bot"))
        XCTAssertFalse(ConsoleScope.service.permits(c, serviceID: "other"))
        XCTAssertTrue(ConsoleScope.service.permits(c, serviceID: "bot"))
        c.action = "removeService"
        XCTAssertFalse(ConsoleScope.service.permits(c, serviceID: "bot"))
        c.action = "approve"
        XCTAssertFalse(ConsoleScope.service.permits(c, serviceID: nil))
        c.action = "monitor"
        XCTAssertTrue(ConsoleScope.monitoring.permits(c, serviceID: nil))
        c.action = "pauseListener"
        XCTAssertFalse(ConsoleScope.monitoring.permits(c, serviceID: nil))
        XCTAssertTrue(ConsoleScope.full.permits(c, serviceID: nil))
    }

    func testRemoteMonitorLimits() {
        func tcp(_ host: String, port: Int = 443) -> MonitorTarget {
            .init(
                name: "Test", kind: .tcp, host: host, port: port, requiresNumericHost: true,
                purpose: .device)
        }
        for address in [
            "localhost", "::1", "127.0.0.1", "169.254.169.254", "100.100.100.200", "0.0.0.0", "10.0.0.1",
            "::ffff:7f00:1", "2130706433", "192.168.1.2", "0177.0.0.1",
        ] {
            XCTAssertFalse(ConsoleMonitorPolicy.accepts(tcp(address)))
        }
        XCTAssertFalse(ConsoleMonitorPolicy.accepts(tcp("169.254.169.254"), discovery: true))
        XCTAssertFalse(ConsoleMonitorPolicy.accepts(tcp("192.168.1.8", port: 38991), discovery: true))
        XCTAssertTrue(ConsoleMonitorPolicy.accepts(tcp("198.51.100.7")))
        XCTAssertFalse(ConsoleMonitorPolicy.accepts(tcp("198.51.100.7", port: 38990)))
        XCTAssertFalse(
            ConsoleMonitorPolicy.accepts(
                .init(
                    name: "test", kind: .http, url: "https://198.51.100.7/?key=redacted",
                    requiresNumericHost: true)))
    }

    private func checkInvitation(_ expected: Bool, on site: ConsoleAuthority) async {
        let request = ConsoleRequest(method: "GET", path: "/", headers: ["host": host])
        var navigation = request
        navigation.headers["sec-fetch-mode"] = "navigate"
        navigation.headers["sec-fetch-dest"] = "document"
        navigation.headers["sec-fetch-site"] = "cross-site"
        for page in [request, navigation] {
            let response = await site.handle(page)
            let html = String(decoding: response.body, as: UTF8.self)
            XCTAssertEqual(html.contains("Set up with an invitation"), expected)
            XCTAssertTrue(html.contains("Sign in with passkey"))
        }
        var update = request
        update.path = "/invitation"
        let status = await site.handle(update)
        XCTAssertEqual(String(decoding: status.body, as: UTF8.self).contains("id=register"), expected)
    }

    func testInvitationVisibility() async throws {
        let clock = Mutex<Int>(0)
        let site = ConsoleAuthority(
            account: .init(host: host), actions: testActions, save: { _ in },
            now: { .seconds(clock.withLock { $0 }) })
        await checkInvitation(false, on: site)
        _ = try await site.invite()
        await checkInvitation(true, on: site)
        await site.cancel()
        await checkInvitation(false, on: site)
        _ = try await site.invite()
        clock.withLock { $0 += 599 }
        await checkInvitation(true, on: site)
        clock.withLock { $0 += 1 }
        await checkInvitation(false, on: site)
        let token = try await site.invite()
        _ = await site.handle(try request("/enrol", ["invitation": token]))
        await checkInvitation(false, on: site)
        let registering = await site.status()
        XCTAssertTrue(registering.registering)
        clock.withLock { $0 += 120 }
        let expired = await site.status()
        XCTAssertFalse(expired.registering)
    }

    func testSingleInvitationAndLimits() async throws {
        let site = ConsoleAuthority(account: .init(host: host), actions: testActions, save: { _ in })
        let invitation = try await site.invite()
        let old = try request("/enrol", ["invitation": invitation])
        await site.cancel()
        let cancelled = await site.handle(old)
        XCTAssertEqual(cancelled.status, 401)
        let value = try await site.invite()
        let req = try request("/enrol", ["invitation": value])
        let substituted = await site.handle(old)
        XCTAssertEqual(substituted.status, 401)
        for _ in 0..<24 { _ = await site.handle(try request("/login")) }
        let throttled = await site.handle(try request("/login"))
        XCTAssertEqual(throttled.status, 429)
        async let first = site.handle(req)
        async let second = site.handle(req)
        let codes = await [first.status, second.status].sorted()
        XCTAssertEqual(codes, [200, 401])
        do {
            try await site.approveRoute("123456")
            XCTFail()
        } catch {}
        await site.close()
        let closed = await site.handle(req)
        XCTAssertEqual(closed.status, 403)
        XCTAssertThrowsError(try ConsoleAccount.load(Data("{}".utf8), host: host))
        XCTAssertThrowsError(
            try ConsoleAccount.load(JSONEncoder().encode(ConsoleAccount(host: host)), host: host))
    }

    func testPasskeyAndExpiry() async throws {
        let clock = Mutex<Int>(0)
        let account = ConsoleAccount(host: host)
        let site = ConsoleAuthority(
            account: account, actions: testActions, save: { _ in },
            now: { .seconds(clock.withLock { $0 }) })
        let firstKey = P256.Signing.PrivateKey()
        let backupKey = P256.Signing.PrivateKey()
        let backupID = Data.entropy()
        let firstID = Data.entropy()
        let hash = Array(SHA256.hash(data: Data(host.utf8)))
        func answer(
            _ reply: ConsoleReply, create: Bool = false, flags: UInt8 = 5, handle: Data? = nil,
            origin: String? = nil, cross: Bool = false, session: String = "", csrf: String = "",
            backup: Bool = false
        ) throws -> ConsoleRequest {
            let key = backup ? backupKey : firstKey
            let raw = backup ? backupID : firstID
            let point = Array(key.publicKey.x963Representation)
            let cose =
                [UInt8]([0xa5, 1, 2, 3, 0x26, 0x20, 1, 0x21, 0x58, 32]) + Array(point[1...32]) + [
                    0x22, 0x58, 32,
                ]
                + Array(point[33...64])
            let opts = try XCTUnwrap(
                (JSONSerialization.jsonObject(with: reply.body) as? [String: Any])?["options"]
                    as? [String: Any])
            let challenge = try XCTUnwrap(opts["challenge"] as? String)
            let client = try JSONSerialization.data(withJSONObject: [
                "origin": origin ?? "https://" + host, "type": create ? "webauthn.create" : "webauthn.get",
                "challenge": challenge, "crossOrigin": cross,
            ])
            var response = ["clientDataJSON": client.web64]
            var auth = hash + [flags, 0, 0, 0, 0]
            if create {
                auth += Array(repeating: 0, count: 16) + [0, 32] + Array(raw) + cose
                var envelope: [UInt8] = [0xa3, 0x63]
                envelope += Array("fmt".utf8) + [0x64] + Array("none".utf8)
                envelope += [0x67] + Array("attStmt".utf8) + [0xa0, 0x68]
                envelope += Array("authData".utf8) + [0x58, UInt8(auth.count)] + auth
                response["attestationObject"] = Data(envelope).web64
            } else {
                response["authenticatorData"] = Data(auth).web64
                response["userHandle"] = (handle ?? account.handle).web64
                response["signature"] = try key.signature(for: Data(auth) + Data(SHA256.hash(data: client)))
                    .derRepresentation.web64
            }
            let cookie = String(reply.cookies[0].split(separator: ";")[0])
            return try request(
                "/finish",
                ["id": raw.web64, "rawId": raw.web64, "type": "public-key", "response": response],
                cookie: cookie + "; " + session, csrf: csrf)
        }
        func startOwner(_ authority: ConsoleAuthority) async throws -> ConsoleRequest {
            let token = try await authority.invite()
            let options = await authority.handle(try request("/enrol", ["invitation": token]))
            return try answer(options, create: true, flags: 0x45)
        }

        // Only a migration to a new hostname still needs the old owner's approval.
        let trial = ConsoleAuthority(account: account, actions: testActions, save: { _ in }, addressTrial: true)
        let moved = await trial.handle(try await startOwner(trial))
        let routeDigits = try XCTUnwrap(JSONDecoder().decode([String: String].self, from: moved.body)["digits"])
        let trialStatus = await trial.status()
        XCTAssertEqual(trialStatus.count, 0)
        try await trial.approveRoute(routeDigits)
        let approvedRoute = await trial.status()
        XCTAssertEqual(approvedRoute.count, 1)

        let failedStore = ConsoleAuthority(account: account, actions: testActions, save: { _ in throw ConsoleError.denied })
        let failedWrite = await failedStore.handle(try await startOwner(failedStore))
        XCTAssertEqual(failedWrite.status, 401)
        let failedStatus = await failedStore.status()
        XCTAssertFalse(failedStatus.accepting)
        XCTAssertEqual(failedStatus.count, 0)

        let interrupted = try await startOwner(site)
        await site.cancel()
        let rejected = await site.handle(interrupted)
        XCTAssertEqual(rejected.status, 401)
        let late = try await site.invite()
        clock.withLock { $0 += 599 }
        let delayed = await site.handle(try request("/enrol", ["invitation": late]))
        XCTAssertEqual(delayed.status, 200)
        clock.withLock { $0 += 1 }
        let tooLate = await site.handle(try answer(delayed, create: true, flags: 0x45))
        XCTAssertEqual(tooLate.status, 401)

        let register = try await startOwner(site)
        let registered = await site.handle(register)
        XCTAssertEqual(registered.status, 200)
        XCTAssertEqual(registered.body, Data("{}".utf8))
        let ownerStatus = await site.status()
        XCTAssertEqual(ownerStatus.count, 1)
        XCTAssertNil(ownerStatus.routeDigits)
        let duplicateFinish = await site.handle(register)
        XCTAssertEqual(duplicateFinish.status, 401)
        let early = await site.handle(try request("/view"))
        XCTAssertEqual(early.status, 401)
        let login = try request("/login")
        for attempt in 0..<5 {
            let begin = await site.handle(login)
            let bad = try answer(
                begin, flags: attempt == 0 ? 1 : 5, handle: attempt == 1 ? .entropy() : nil,
                origin: attempt == 2 ? "https://other.example.net" : nil, cross: attempt == 3)
            if attempt == 4 { clock.withLock { $0 += 121 } }
            let refused = await site.handle(bad)
            XCTAssertEqual(refused.status, 401)
        }
        let begin = await site.handle(login)
        let good = try answer(begin)
        let finish = await site.handle(good)
        let replay = await site.handle(good)
        XCTAssertEqual(replay.status, 401)
        let header = try XCTUnwrap(finish.cookies.last)
        XCTAssertTrue(header.hasPrefix("__Host-ruru="))
        XCTAssertTrue(header.contains("Secure; Path=/; HttpOnly; SameSite=Strict"))
        let session = String(header.split(separator: ";")[0])
        let view = try request("/view", cookie: session)
        let dashboard = await site.handle(view)
        let csrf = try XCTUnwrap(
            (JSONSerialization.jsonObject(with: dashboard.body) as? [String: String])?["csrf"])
        var command = try request("/command", cookie: session)
        command.body = try JSONEncoder().encode(
            ConsoleCommand(id: UUID(), action: "stop", target: "foo", revision: "2", fields: [:]))
        let missing = await site.handle(command)
        XCTAssertEqual(missing.status, 401)
        command.headers["x-ruru-csrf"] = csrf
        let challenge = await site.handle(command)
        XCTAssertEqual(challenge.status, 428)
        let grant = await site.handle(try answer(challenge, session: session, csrf: csrf))
        XCTAssertEqual(grant.status, 200)
        var changed = command
        changed.body = try JSONEncoder().encode(
            ConsoleCommand(id: UUID(), action: "stop", target: "bar", revision: "2", fields: [:]))
        let mismatch = await site.handle(changed)
        XCTAssertEqual(mismatch.status, 428)
        let retry = await site.handle(command)
        _ = await site.handle(try answer(retry, session: session, csrf: csrf))
        let success = await site.handle(command)
        let duplicate = await site.handle(command)
        XCTAssertEqual(success.status, 200)
        XCTAssertEqual(duplicate.status, 409)
        let bytes = Data("sample".utf8)
        let digest = Data(SHA256.hash(data: bytes)).web64
        let append = try request(
            "/upload", ["offset": 0, "bytes": bytes.base64EncodedString()], cookie: session, csrf: csrf)
        let startUpload = await site.handle(append)
        XCTAssertEqual(startUpload.status, 200)
        let badOffset = await site.handle(
            try request(
                "/upload", ["offset": 1, "bytes": bytes.base64EncodedString()], cookie: session, csrf: csrf)
        )
        XCTAssertEqual(badOffset.status, 409)
        func perform(
            _ action: String, _ fields: [String: String], target: String = "", revision: String = "1"
        ) async throws -> ConsoleReply {
            var op = try request("/command", cookie: session, csrf: csrf)
            op.body = try JSONEncoder().encode(
                ConsoleCommand(
                    id: UUID(), action: action, target: target, revision: revision, fields: fields))
            let pending = await site.handle(op)
            guard pending.status == 428 else { return pending }
            _ = await site.handle(try answer(pending, session: session, csrf: csrf))
            return await site.handle(op)
        }
        var history = try request("/command", cookie: session)
        history.body = try JSONEncoder().encode(
            ConsoleCommand(id: UUID(), action: "history", target: "check", revision: "1", fields: [:]))
        let deniedHistory = await site.handle(history)
        XCTAssertEqual(deniedHistory.status, 401)
        for action in ["planWindow", "cancelWindow", "monitorLink"] {
            let body = try JSONEncoder().encode(
                ConsoleCommand(id: UUID(), action: action, target: "check", revision: "1", fields: [:]))
            var withoutCSRF = try request("/command", cookie: session)
            withoutCSRF.body = body
            let denied = await site.handle(withoutCSRF)
            XCTAssertEqual(denied.status, 401)
            var withCSRF = try request("/command", cookie: session, csrf: csrf)
            withCSRF.body = body
            let challenge = await site.handle(withCSRF)
            XCTAssertEqual(challenge.status, 428)
        }
        let report = try await perform("history", [:], target: "check")
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: report.body) as? [String: Any])
        let period = try XCTUnwrap((payload["periods"] as? [[String: Any]])?.first)
        XCTAssertEqual(period["checks"] as? Int, 4)
        XCTAssertEqual(period["ok"] as? Int, 3)
        XCTAssertEqual(period["unknown"] as? Int, 2)
        XCTAssertNil(period["latency"])
        let unvalidated = try await perform("restore", ["digest": digest])
        XCTAssertEqual(unvalidated.status, 400)
        let validated = try await perform("validate", ["digest": digest])
        XCTAssertEqual(validated.status, 200)
        let mismatchFile = try await perform("restore", ["digest": "other"])
        XCTAssertEqual(mismatchFile.status, 400)
        let restored = try await perform("restore", ["digest": digest])
        XCTAssertEqual(restored.status, 200)
        let replayFile = try await perform("restore", ["digest": digest])
        XCTAssertEqual(replayFile.status, 400)
        let lastKey = await site.account.keys[0].ref
        var revoke = try request("/command", cookie: session, csrf: csrf)
        revoke.body = try JSONEncoder().encode(
            ConsoleCommand(id: UUID(), action: "keyRemove", target: lastKey, revision: "", fields: [:]))
        let verify = await site.handle(revoke)
        _ = await site.handle(try answer(verify, session: session, csrf: csrf))
        let lastBlocked = await site.handle(revoke)
        XCTAssertEqual(lastBlocked.status, 400)
        // Two distinct discoverable credentials with overlapping sessions.
        let restricted = try await perform("adminInvite", [:])
        XCTAssertNotEqual(restricted.status, 200)
        await site.setFullManagement(true)
        let old = try await perform("adminInvite", [:])
        await checkInvitation(true, on: site)
        let oldToken = try XCTUnwrap(
            JSONDecoder().decode([String: String].self, from: old.body)["secret"])
        let cancelledOptions = await site.handle(try request("/enrol", ["invitation": oldToken]))
        await site.setFullManagement(false)
        await site.setFullManagement(true)
        let cancelled = await site.handle(
            try answer(cancelledOptions, create: true, flags: 0x45, backup: true))
        XCTAssertEqual(cancelled.status, 401)
        let unused = try await perform("adminInvite", [:])
        let expiredToken = try XCTUnwrap(
            JSONDecoder().decode([String: String].self, from: unused.body)["secret"])
        clock.withLock { $0 += 599 }
        await checkInvitation(true, on: site)
        clock.withLock { $0 += 1 }
        await checkInvitation(false, on: site)
        let timedOut = await site.handle(try request("/enrol", ["invitation": expiredToken]))
        XCTAssertEqual(timedOut.status, 401)
        let expiring = try await perform("adminInvite", [:])
        let expiringToken = try XCTUnwrap(JSONDecoder().decode([String: String].self, from: expiring.body)["secret"])
        clock.withLock { $0 += 599 }
        let beforeDeadline = await site.handle(try request("/enrol", ["invitation": expiringToken]))
        XCTAssertEqual(beforeDeadline.status, 200)
        clock.withLock { $0 += 1 }
        let afterDeadline = await site.handle(try answer(beforeDeadline, create: true, flags: 0x45, backup: true))
        XCTAssertEqual(afterDeadline.status, 401)

        let revocable = try await perform("adminInvite", [:])
        let revocableToken = try XCTUnwrap(JSONDecoder().decode([String: String].self, from: revocable.body)["secret"])
        let claimed = await site.handle(try request("/enrol", ["invitation": revocableToken]))
        let pendingInvite = await site.inviteAdmin
        let revokedInvite = try await perform("adminCancel", [:], target: try XCTUnwrap(pendingInvite?.admin.id))
        XCTAssertEqual(revokedInvite.status, 200)
        let cancelledFinish = await site.handle(try answer(claimed, create: true, flags: 0x45, backup: true))
        XCTAssertEqual(cancelledFinish.status, 401)
        let browserName = try await perform("adminInvite", ["name": "Sam"])
        XCTAssertEqual(browserName.status, 400)
        let offered = try await perform("adminInvite", [:])
        let invitation = try XCTUnwrap(
            JSONDecoder().decode([String: String].self, from: offered.body)["secret"])
        let registration = try request("/enrol", ["invitation": invitation])
        let options = await site.handle(registration)
        await checkInvitation(false, on: site)
        let reused = await site.handle(registration)
        XCTAssertEqual(reused.status, 401)
        let proposed = await site.inviteAdmin
        let sam = try XCTUnwrap(proposed?.admin)
        XCTAssertNotEqual(sam.handle, account.handle)
        let adminFinish = try answer(options, create: true, flags: 0x45, backup: true)
        let added = await site.handle(adminFinish)
        XCTAssertEqual(added.status, 200)
        XCTAssertEqual(added.body, Data("{}".utf8))
        let pendingAfterFinish = await site.inviteAdmin
        XCTAssertNil(pendingAfterFinish)
        let repeated = await site.handle(adminFinish)
        XCTAssertEqual(repeated.status, 401)
        // The browser owner reuses native validation, with explicit scope, fresh
        // step-up approval, replay protection and a revision for each distinct person.
        let beforeRename = await site.account
        let renamedOwner = try await perform("adminRename", ["name": "  John "], target: "owner", revision: "Owner")
        XCTAssertEqual(renamedOwner.status, 200)
        let staleRename = try await perform("adminRename", ["name": "Alex"], target: "owner", revision: "Owner")
        XCTAssertEqual(staleRename.status, 409)
        let duplicateName = try await perform("adminRename", ["name": "JOHN"], target: sam.id, revision: sam.name)
        XCTAssertEqual(duplicateName.status, 400)
        let renamedSam = try await perform("adminRename", ["name": "Sam"], target: sam.id, revision: sam.name)
        XCTAssertEqual(renamedSam.status, 200)
        let unchanged = await site.account
        XCTAssertEqual(beforeRename.keys.map(\.ref), unchanged.keys.map(\.ref))
        XCTAssertEqual(beforeRename.keys.map(\.member), unchanged.keys.map(\.member))
        await site.setFullManagement(false)
        let restrictedRename = try await perform("adminRename", ["name": "Alex"], target: "owner", revision: "John")
        XCTAssertEqual(restrictedRename.status, 403)
        await site.setFullManagement(true)
        for rejected in ["john", "OWNER", "", "<script>"] {
            do {
                try await site.renameMember(sam.id, to: rejected)
                XCTFail("Invalid name accepted")
            } catch let error as ConsoleError { XCTAssertEqual(error.status, 400) }
        }
        let persisted = await site.account
        let loaded = try ConsoleAccount.load(JSONEncoder().encode(persisted), host: host)
        XCTAssertEqual(loaded.admins?.first?.name, "Sam")
        XCTAssertEqual(loaded.name(for: "owner"), "John")
        XCTAssertEqual(loaded.handle(for: sam.id), sam.handle)
        XCTAssertEqual(loaded.handle(for: "owner"), account.handle)
        let spoof = await site.handle(try answer(await site.handle(login), backup: true))
        XCTAssertEqual(spoof.status, 401)
        let signedIn = await site.handle(
            try answer(await site.handle(login), handle: sam.handle, backup: true))
        let samCookie = String(try XCTUnwrap(signedIn.cookies.last).split(separator: ";")[0])
        let samView = try request("/view", cookie: samCookie)
        let samDashboard = await site.handle(samView)
        let samCSRF = try XCTUnwrap(
            JSONDecoder().decode([String: String].self, from: samDashboard.body)["csrf"])
        let samID = String(samCookie.split(separator: "=")[1])
        let identity = await site.identity(samID)
        XCTAssertFalse(identity.isOwner)
        XCTAssertEqual(identity.name, "Sam")
        XCTAssertEqual(identity.ownerName, "John")
        XCTAssertEqual(identity.keys.count, 1)
        XCTAssertEqual(identity.sessions.count, 1)
        XCTAssertTrue(identity.audit.contains { $0.contains("Sam signed in") })
        XCTAssertTrue(identity.audit.contains { $0.contains("WebUI · Owner") && $0.contains("Renamed Owner to John") })
        XCTAssertTrue(identity.audit.contains { $0.contains("Renamed " + sam.name + " to Sam") })
        let activeRename = try await perform("adminRename", ["name": "Sam Lee"], target: sam.id, revision: "Sam")
        XCTAssertEqual(activeRename.status, 200)
        let renamedIdentity = await site.identity(samID)
        XCTAssertEqual(renamedIdentity.name, "Sam Lee")
        XCTAssertFalse(renamedIdentity.isOwner)
        XCTAssertEqual(renamedIdentity.memberID, sam.id)
        XCTAssertEqual(renamedIdentity.sessions.map(\.ref), identity.sessions.map(\.ref))
        XCTAssertTrue(renamedIdentity.audit.contains { $0.contains("Sam signed in") })
        XCTAssertFalse(identity.audit.contains { $0.contains(invitation) || $0.contains(revocableToken) })
        var samCommand = try request("/command", cookie: samCookie, csrf: samCSRF)
        for denied in ["trialRoute", "adminInvite", "adminRemove", "adminRename"] {
            samCommand.body = try JSONEncoder().encode(
                ConsoleCommand(id: UUID(), action: denied, target: sam.id, revision: "", fields: [:]))
            let result = await site.handle(samCommand)
            XCTAssertEqual(result.status, 403)
        }
        samCommand.body = try JSONEncoder().encode(
            ConsoleCommand(id: UUID(), action: "keyRemove", target: lastKey, revision: "", fields: [:]))
        let removeOwner = await site.handle(samCommand)
        _ = await site.handle(
            try answer(removeOwner, handle: sam.handle, session: samCookie, csrf: samCSRF, backup: true))
        let denied = await site.handle(samCommand)
        XCTAssertEqual(denied.status, 409)
        samCommand.body = try JSONEncoder().encode(
            ConsoleCommand(id: UUID(), action: "start", target: "service", revision: "", fields: [:]))
        let operated = await site.handle(samCommand)
        XCTAssertEqual(operated.status, 200)
        let blockedUpload = await site.handle(
            try request(
                "/upload", ["offset": 0, "bytes": bytes.base64EncodedString()], cookie: samCookie,
                csrf: samCSRF))
        XCTAssertEqual(blockedUpload.status, 200)
        samCommand.body = try JSONEncoder().encode(
            ConsoleCommand(id: UUID(), action: "stop", target: "service", revision: "", fields: [:]))
        let stepUp = await site.handle(samCommand)
        XCTAssertEqual(stepUp.status, 428)
        let removedAdmin = try await perform("adminRemove", [:], target: sam.id)
        XCTAssertEqual(removedAdmin.status, 200)
        let revokedPermit = await site.handle(
            try answer(stepUp, handle: sam.handle, session: samCookie, csrf: samCSRF, backup: true))
        XCTAssertEqual(revokedPermit.status, 401)
        let retainedUpload = await site.upload
        XCTAssertNil(retainedUpload)
        let revoked = await site.handle(samView)
        XCTAssertEqual(revoked.status, 401)
        let stillActive = await site.handle(view)
        XCTAssertEqual(stillActive.status, 200)
        let add = try await perform("keyAdd", ["name": "Spare"])
        let enrolled = await site.handle(
            try answer(add, create: true, flags: 0x45, session: session, csrf: csrf, backup: true))
        XCTAssertEqual(enrolled.status, 200)
        var remove = try request("/command", cookie: session, csrf: csrf)
        remove.body = try JSONEncoder().encode(
            ConsoleCommand(id: UUID(), action: "keyRemove", target: lastKey, revision: "", fields: [:]))
        let beforeTest = await site.handle(remove)
        _ = await site.handle(try answer(beforeTest, session: session, csrf: csrf))
        let blocked = await site.handle(remove)
        XCTAssertEqual(blocked.status, 400)
        let backupBegin = await site.handle(login)
        let backupFinish = await site.handle(try answer(backupBegin, backup: true))
        let backupCookie = String(try XCTUnwrap(backupFinish.cookies.last).split(separator: ";")[0])
        let backupView = try request("/view", cookie: backupCookie)
        let backupDashboard = await site.handle(backupView)
        let spareCSRF = try XCTUnwrap(
            (JSONSerialization.jsonObject(with: backupDashboard.body) as? [String: String])?["csrf"])
        var newRemove = try request("/command", cookie: backupCookie, csrf: spareCSRF)
        newRemove.body = try JSONEncoder().encode(
            ConsoleCommand(id: UUID(), action: "keyRemove", target: lastKey, revision: "", fields: [:]))
        let confirmation = await site.handle(newRemove)
        _ = await site.handle(
            try answer(confirmation, session: backupCookie, csrf: spareCSRF, backup: true))
        let removed = await site.handle(newRemove)
        XCTAssertEqual(removed.status, 200)
        let orphan = await site.handle(view)
        XCTAssertEqual(orphan.status, 401)
        let lost = await site.handle(login)
        let lostResult = await site.handle(try answer(lost))
        XCTAssertEqual(lostResult.status, 401)
        let stillSignedIn = await site.handle(backupView)
        XCTAssertEqual(stillSignedIn.status, 200)
        for _ in 0..<3 {
            clock.withLock { $0 += 550 }
            _ = await site.handle(backupView)
        }
        clock.withLock { $0 += 152 }
        let expired = await site.handle(backupView)
        XCTAssertEqual(expired.status, 401)
    }
}

extension ManagementTests {
    // Optional isolated browser rehearsal. Disposable identity and demonstration data only.
    func testBrowserFixture() async throws {
        guard let directory = ProcessInfo.processInfo.environment["RURU_FIXTURE"] else { return }
        let folder = URL(fileURLWithPath: directory)
        let store = try LeaseStore(databaseURL: folder.appendingPathComponent("trial.duckdb"))
        let workload = try await ConsoleRehearsal.start(store: store)
        defer { workload.cancel() }
        _ = try await store.setControl(
            .init(priority: ["one", "two"]), for: "bot", operationID: UUID())
        let instance = String(repeating: "a", count: 16)
        _ = await store.reportCandidate(cluster: "bot", node: "one", instance: instance, ready: true)
        _ = await store.reportCandidate(
            cluster: "bot", node: "two", instance: String(repeating: "b", count: 16), ready: true)
        var request = LeaseRequest(
            clusterID: "bot", nodeID: "one", term: 0, instanceID: instance,
            leaseID: String(repeating: "c", count: 32))
        let granted = await store.apply(.acquire, request: request, paired: true)
        XCTAssertEqual(granted.status, 200)
        request = LeaseRequest(
            clusterID: "bot", nodeID: "one", term: 1, instanceID: instance,
            leaseID: String(repeating: "c", count: 32))
        let model = await WitnessAppModel(preview: true)
        var service = GuardedService(
            name: "SwiftBot", clusterID: "bot", kind: .swiftBot, leaseSeconds: 300)
        service.allowsSharedToken = false
        service.requireLeaseSessions = true
        let nodes = [
            WitnessNodeToken(nodeID: "one", token: Data.entropy().web64, name: "AKL · SwiftBot 1"),
            WitnessNodeToken(nodeID: "two", token: Data.entropy().web64, name: "IVC · SwiftBot 2"),
        ]
        let ready = OperationalStatusObservation(
            clusterID: "bot", nodeID: "two", nodeName: nodes[1].name, state: .ready, components: [],
            ageSeconds: 8,
            fresh: true)
        let sample = WitnessSnapshot(
            recoverySeconds: 0,
            leases: [LeaseStatus(clusterID: "bot", ownerNodeID: "one", term: 1, remainingSeconds: 278)],
            events: [
                WitnessEvent(
                    clusterID: "bot", id: 3, time: Date().addingTimeInterval(-8), action: "Standby ready",
                    nodeID: "two", term: 1, nodeName: nodes[1].name),
                WitnessEvent(
                    clusterID: "bot", id: 2, time: Date().addingTimeInterval(-7200), action: "Acquired",
                    nodeID: "one",
                    term: 1, nodeName: nodes[0].name),
                WitnessEvent(
                    clusterID: "bot", id: 1, time: Date().addingTimeInterval(-10800), action: "Paired",
                    nodeID: "two",
                    term: 0, nodeName: nodes[1].name),
            ])
        await model.supplyConsoleSample(
            store: store, service: service, snapshot: sample, nodes: nodes, reports: [ready])
        await model.console.permitFixtureService(service.id, full: true)
        let running = Mutex(true)
        let route = Mutex<ConsoleAuthority?>(nil)
        let server = try ManagementHTTP(port: 0) { req in
            if req.path == "/owl.png" || req.path == "/bot.png" {
                let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                    .deletingLastPathComponent()
                    .deletingLastPathComponent()
                let name = req.path == "/bot.png" ? "ManagementSwiftBot.png" : "ruru-owl.png"
                let data = try? Data(contentsOf: root.appendingPathComponent("Resources/" + name))
                return ConsoleReply(type: "image/png", body: data ?? Data())
            }
            return await route.withLock { $0 }?.handle(req) ?? ConsoleReply(status: 503)
        }
        defer { server.stop() }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            server.start { value in
                if let value {
                    continuation.resume(returning: value)
                } else {
                    continuation.resume(throwing: ConsoleError())
                }
            }
        }
        let actions = ConsoleActions(
            render: { page, id, user in model.renderConsole(page, id, user) },
            execute: { command in
                // Limit the fixture to disposable data, even when the UI displays all controls.
                if command.action == "backup" {
                    let snapshot = try await store.makeSnapshot()
                    let data = try RuruBackup(configuration: model.configuration, leases: snapshot).encoded()
                    return .init(file: data, name: "Ruru-test.json")
                }
                guard command.action == "stop" || command.action == "start" else {
                    throw ConsoleError.denied
                }
                let result = try await model.executeConsole(command)
                running.withLock { $0 = command.action == "start" }
                return result
            })
        let site = ConsoleAuthority(
            account: .init(host: "localhost"), actions: actions, save: { _ in }, localTestPort: port)
        await site.setFullManagement(true)
        route.withLock { $0 = site }
        let code = try await site.invite()
        try Data("\(port)\n\(code)".utf8).write(
            to: folder.appendingPathComponent("ready"), options: .atomic)
        for tick in 0..<900 {
            // Keep the two sample candidates reporting during the rehearsal.
            if tick.isMultiple(of: 40), running.withLock({ $0 }) {
                _ = await store.reportCandidate(
                    cluster: "bot", node: "one", instance: instance, ready: true)
                _ = await store.reportCandidate(
                    cluster: "bot", node: "two", instance: String(repeating: "b", count: 16), ready: true)
            }
            await model.supplyConsoleSample(
                store: store, service: service, snapshot: sample, nodes: nodes, reports: [ready])
            if FileManager.default.fileExists(atPath: folder.appendingPathComponent("done").path) {
                let stopped = await store.apply(.renew, request: request, paired: true)
                XCTAssertEqual(stopped.status, 403)
                workload.cancel()
                try await workload.value
                return
            }
            if running.withLock({ $0 }) {
                let renewed = await store.apply(.renew, request: request, paired: true)
                if running.withLock({ $0 }) { XCTAssertEqual(renewed.status, 200) }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Browser fixture timed out.")
    }
}

extension ManagementTests {
    @MainActor
    func testRealModelPermissionsAndStaleStart() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try LeaseStore(
            databaseURL: directory.appendingPathComponent("test.duckdb"), clock: { 0 })
        _ = try await store.setControl(.init(priority: ["one"]), for: "bot", operationID: UUID())
        let model = WitnessAppModel(preview: true)
        var service = GuardedService(
            name: "Test & <service>", clusterID: "bot", kind: .swiftBot, leaseSeconds: 300)
        service.requireLeaseSessions = true
        service.allowsSharedToken = false
        let secret = Data.entropy().web64
        await model.supplyConsoleSample(
            store: store, service: service, snapshot: .init(recoverySeconds: 0, leases: [], events: []),
            nodes: [WitnessNodeToken(nodeID: "one", token: secret, name: "test")], reports: [])
        let identity = ConsoleIdentity(
            keys: [], sessions: [], audit: [], origin: "https://manage.example.net")
        for page in ConsolePage.names + [
            "Manage", "Choose", "Notifications", "Storage", "Passkeys", "More", "Audit Log",
        ] {
            let page = model.renderConsole(page, service.id, identity)
            XCTAssertFalse(page.contains(secret))
            XCTAssertFalse(page.contains("<service>"))
            XCTAssertTrue(page.contains("<main>"))
        }
        var admin = identity
        admin.name = "Sam"
        admin.isOwner = false
        let remote = model.renderConsole("Remote Access", service.id, admin)
        XCTAssertTrue(remote.contains("data-page='Users'"))
        let usersHTML = model.renderConsole("Users", service.id, admin)
        XCTAssertTrue(usersHTML.contains("People with access"))
        XCTAssertFalse(usersHTML.contains("data-action='adminInvite'"))
        XCTAssertFalse(usersHTML.contains("data-action='adminRemove'"))
        XCTAssertFalse(remote.contains("data-action='adminInvite'"))
        XCTAssertFalse(remote.contains("data-action='trialRoute'"))
        admin.audit = ["WebUI · Sam · start · target " + ConsoleAudit.reference(service.id)]
        let renderedAudit = model.renderConsole("Audit Log", service.id, admin)
        XCTAssertTrue(renderedAudit.contains("Test &amp; &lt;service&gt;"))
        XCTAssertFalse(renderedAudit.contains(secret))
        let serviceHTML = model.renderConsole("Services", service.id, identity)
        XCTAssertTrue(serviceHTML.contains("fieldset disabled"))
        var action = ConsoleCommand(
            id: UUID(), action: "stop", target: service.id, revision: model.serviceScreen(service).rev,
            fields: [:])
        do {
            _ = try await model.executeConsole(action)
            XCTFail("Read only accepted Stop")
        } catch let error as ConsoleError { XCTAssertEqual(error.status, 403) }
        model.console.permitFixtureService(service.id)
        _ = try await model.executeConsole(action)
        let prior = model.serviceScreen(service)
        XCTAssertEqual(prior.status, "Stopped")
        var native = try XCTUnwrap(model.serviceControls["bot"])
        native.running = true
        try await model.changeControl(native, service: service, operation: UUID())
        native = try XCTUnwrap(model.serviceControls["bot"])
        native.running = false
        try await model.changeControl(native, service: service, operation: UUID())
        action.id = UUID()
        action.action = "start"
        action.revision = prior.rev
        do {
            _ = try await model.executeConsole(action)
            XCTFail("Stale Start overrode a newer Stop")
        } catch let error as ConsoleError { XCTAssertEqual(error.status, 409) }
        let saved = await store.serviceControls()
        XCTAssertEqual(saved["bot"]?.running, false)
    }
}

extension ManagementTests {
    @MainActor
    func testUsersPageControlsAndNavigation() {
        let model = WitnessAppModel(preview: true)
        var user = ConsoleIdentity(keys: [], sessions: [], audit: [], origin: "https://" + host)
        user.ownerName = "John"
        user.people = [.init(id: "sample", name: "Max", online: 1)]
        func render() -> String { model.renderConsole("Users", "", user) }
        XCTAssertFalse(render().contains("data-action='adminInvite'"))
        XCTAssertFalse(render().contains("data-action='adminRename'"))
        model.console.permitFixtureService("example", full: true)
        let page = render()
        XCTAssertEqual(page.components(separatedBy: "data-action='adminRename'").count - 1, 2)
        XCTAssertTrue(page.contains("data-target='owner' data-rev='John'"))
        XCTAssertTrue(page.contains("data-target='sample' data-rev='Max'"))
        for label in ["John", "Max", "Invite User", "adminEnd", "adminRemove", "10 minutes"] {
            XCTAssertTrue(page.contains(label), label)
        }
        XCTAssertTrue(ConsolePage.nav("Users").contains("class='selected' data-page='Users'"))
        XCTAssertTrue(ConsolePage.nav("Users", bottom: true).contains("class='selected' data-page='More'"))
        XCTAssertTrue(model.renderConsole("More", "", user).contains("data-page='Users'"))
        user.pending = ("sample-invite", "Admin 1", false, 375)
        XCTAssertTrue(render().contains("6:15 left"))
        XCTAssertTrue(render().contains("data-action='adminCancel'"))
        XCTAssertFalse(render().contains("data-action='adminInvite'"))
        user.pending = nil
        user.isOwner = false
        for action in ["adminInvite", "adminRemove", "adminEnd", "adminCancel", "adminRename"] {
            XCTAssertFalse(render().contains("data-action='" + action + "'"))
        }
    }

    func testWebUIAddressSelectionKeepsTheClientHostSeparate() {
        let zones = [
            CloudflareDomain(id: "1", name: "example.org"),
            CloudflareDomain(id: "2", name: "example.net"),
            CloudflareDomain(id: "3", name: "team.example.net"),
        ]
        var draft = ConsoleAddressDraft()
        XCTAssertNil(draft.hostname)
        draft.select(zones, saved: "", client: "client.team.example.net")
        XCTAssertEqual(draft.hostname, "manage.team.example.net")
        draft.select(zones, saved: "my.console.example.net", client: "client.team.example.net")
        XCTAssertEqual(draft.domain, "example.net")
        XCTAssertEqual(draft.subdomain, "my.console")
        XCTAssertEqual(draft.hostname, "my.console.example.net")
        draft.subdomain = "bad name"
        XCTAssertNil(draft.hostname)
        draft.manual = true
        draft.name = "https://Management.Example.org/"
        draft.select(zones, saved: "management.example.org", client: "")
        XCTAssertFalse(draft.manual)
        XCTAssertEqual(draft.hostname, "management.example.org")
    }

    @MainActor
    func testEnabledWebUIResumesWithoutReopeningEnrolment() async throws {
        let id = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: id))
        defer { prefs.removePersistentDomain(forName: id) }
        let records = Mutex<[String: String]>([:])
        let storage = ConsoleStorage(
            preferences: prefs, folder: FileManager.default.temporaryDirectory.appendingPathComponent(id),
            read: { key in records.withLock { $0[key] } },
            save: { text, key in records.withLock { $0[key] = text } },
            delete: { key in records.withLock { $0[key] = nil } })
        let model = WitnessAppModel(preview: true)
        var configuration = model.configuration
        configuration.publicEndpoint = "https://guard.ruruapp.dev"
        model.publishConfiguration(configuration)
        XCTAssertTrue(model.console.validHostname(host))
        XCTAssertFalse(model.console.enabled)
        let port = Int.random(in: 54000...58000)
        let first = ConsoleHost(storage: storage)
        first.attach(model)
        await Task.yield()
        XCTAssertFalse(first.validAddress("guard.ruruapp.dev", port: port))
        XCTAssertFalse(first.validAddress(host, port: model.configuration.port))
        _ = await first.command(["enable", host, String(port)])
        XCTAssertFalse(first.invitation.isEmpty)
        await first.shutdown()

        // A real process restart releases the socket. Here NWListener.cancel()
        // runs asynchronously in the same process as the next launch.
        func loopbackReleased() throws -> Bool {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            defer { close(fd) }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = UInt16(port).bigEndian
            address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
            let result = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if result == 0 { return true }
            if errno == EADDRINUSE { return false }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        func relaunch() async throws -> ConsoleHost {
            let deadline = ContinuousClock.now + .seconds(3)
            while try !loopbackReleased() {
                guard ContinuousClock.now < deadline else { throw POSIXError(.EADDRINUSE) }
                try await Task.sleep(for: .milliseconds(20))
            }
            let host = ConsoleHost(storage: storage)
            host.attach(model)
            for _ in 0..<150 {
                if host.state != "Disabled" && host.state != "Starting" { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertTrue(host.invitation.isEmpty)
            return host
        }
        let incomplete = try await relaunch()
        XCTAssertEqual(incomplete.state, "Listening")
        XCTAssertEqual(incomplete.count, 0)
        XCTAssertEqual(incomplete.setupTitle, "Continue Setup…")
        _ = await incomplete.command(["approve", "000000"])
        XCTAssertNotNil(incomplete.commandError)
        XCTAssertEqual(incomplete.state, "Listening")
        _ = await incomplete.command(["invite"])
        XCTAssertNil(incomplete.commandError)
        XCTAssertFalse(incomplete.invitation.isEmpty)
        await incomplete.shutdown()

        let key = "management.v1." + host
        var account = ConsoleAccount(host: host)
        account.keys = [.init(name: "Original", raw: .entropy(), publicKey: .entropy(), counter: 0)]
        try storage.store(JSONEncoder().encode(account), key: key)
        let enrolled = try await relaunch()
        XCTAssertEqual(enrolled.state, "Listening")
        XCTAssertEqual(enrolled.count, 1)
        try await enrolled.renameMember("owner", to: "John")
        await enrolled.shutdown()
        let renamed = try await relaunch()
        XCTAssertEqual(renamed.ownerName, "John")
        XCTAssertEqual(renamed.count, 1)
        await renamed.shutdown()

        try storage.delete(key)
        let missing = try await relaunch()
        XCTAssertFalse(missing.enabled)
        XCTAssertTrue(missing.state.contains("Passkey store missing"))
        await missing.shutdown()
    }

    @MainActor
    func testHostRecoveryAndLocalControl() async throws {
        let id = UUID().uuidString
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        let fm = FileManager.default
        try fm.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let prefs = try XCTUnwrap(UserDefaults(suiteName: id))
        defer {
            prefs.removePersistentDomain(forName: id)
            try? fm.removeItem(at: folder)
        }
        let records = Mutex<[String: String]>(["management.v1.manage.example.net": "damaged"])
        let store = ConsoleStorage(
            preferences: prefs, folder: folder,
            read: { key in records.withLock { $0[key] } },
            save: { text, key in records.withLock { $0[key] = text } },
            delete: { key in records.withLock { $0[key] = nil } })
        let model = WitnessAppModel(preview: true)
        let control = ConsoleHost(storage: store)
        control.attach(model)
        await Task.yield()
        let port = Int.random(in: 49152...53999)
        let args = [host, String(port)]
        _ = await control.command(["enable"] + args)
        XCTAssertFalse(control.enabled)
        XCTAssertEqual(control.invitation, "")
        _ = await control.command(["scope", "full"])
        control.includeAlertLinks = true
        _ = await control.command(["reset"] + args)
        XCTAssertFalse(control.includeAlertLinks)
        XCTAssertTrue(control.reservesClientRoute("HTTPS://Manage.Example.net/", port: port + 2))
        XCTAssertTrue(control.reservesClientRoute("client.example.net", port: port))
        XCTAssertFalse(control.reservesClientRoute("client.example.net", port: port + 2))
        XCTAssertTrue(control.enabled)
        XCTAssertFalse(control.invitation.isEmpty)
        XCTAssertEqual(control.scope, .read)
        // The listener binds asynchronously. Ask for status once it has reported ready.
        for _ in 0..<150 where control.state == "Starting" {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(control.state, "Listening")
        let request = folder.appendingPathComponent("request")
        let ref = UUID().uuidString
        let data = try JSONEncoder().encode([ref, "status"])
        XCTAssertTrue(
            fm.createFile(atPath: request.path, contents: data, attributes: [.posixPermissions: 0o600]))
        var reply = ""
        for _ in 0..<150 {
            if let text = try? String(contentsOf: folder.appendingPathComponent(ref), encoding: .utf8) {
                reply = text
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(reply.contains("Listening"), "Host state " + control.state)
        XCTAssertFalse(reply.contains(control.invitation))
        let invite = control.invitation
        _ = await control.command(["cancel"])
        _ = await control.command(["invite"])
        XCTAssertNotEqual(control.invitation, invite)
        let migration = try await control.stage("next.example.net", port + 1)
        XCTAssertNotNil(migration.secret)
        XCTAssertTrue(control.reservesClientRoute("https://next.example.net/", port: port + 2))
        XCTAssertEqual(control.hostname, host)
        await control.discardTrial()
        XCTAssertNil(control.trial)
        XCTAssertFalse(control.reservesClientRoute("next.example.net", port: port + 1))
        XCTAssertEqual(control.hostname, host)
        _ = await control.command(["disable"])
        XCTAssertFalse(control.enabled)
        await control.shutdown()
        let restored = ConsoleHost(storage: store)
        restored.attach(model)
        await Task.yield()
        XCTAssertFalse(restored.enabled)
        XCTAssertFalse(prefs.bool(forKey: "management.enabled"))
        await restored.shutdown()
    }
}
