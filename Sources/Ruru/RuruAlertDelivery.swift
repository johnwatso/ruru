import Foundation
import RuruAlerting
import UserNotifications

/// Sends alerts to macOS notifications and optional external destinations.
/// Repeats of the same alert within a minute are dropped so a flapping server
/// cannot flood a channel. The webhook URL is a secret and is never logged.
@MainActor
final class RuruAlertDelivery {
    var managementLink: () -> RuruAlertLink? = { nil }
    private var lastSent: [String: Date] = [:]
    private var requestedAuthorization = false
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        return URLSession(configuration: configuration)
    }()

    /// Returns destination-specific failures without preventing other deliveries.
    func deliver(_ alerts: [RuruAlert], preferences: RuruAlertPreferences, webhook: URL?, ntfy: RuruNtfy? = nil) async -> String? {
        var failures: [String] = []
        let now = Date()
        for alert in alerts where alert.isEnabled(in: preferences) {
            let identity = "\(alert.kind)|\(alert.key)"
            if alert.kind != .test, let previous = lastSent[identity], now.timeIntervalSince(previous) < 60 { continue }
            lastSent[identity] = now
            if preferences.notifications { await notify(alert) }
            if preferences.discord || alert.kind == .test, let webhook {
                do { try await post(alert, to: webhook, at: now) }
                catch { failures.append("Discord: \(error.localizedDescription)") }
            }
            if preferences.ntfy || alert.kind == .test, let ntfy {
                do { try await post(alert, ntfy: ntfy) }
                catch { failures.append("ntfy: \(error.localizedDescription)") }
            }
        }
        return failures.isEmpty ? nil : failures.joined(separator: "\n")
    }

    /// Where an alert can go right now.
    struct Credentials: Sendable {
        var webhook: URL?
        var ntfy: RuruNtfy?
    }

    /// Delivers one alert to one destination for an alert rule and reports the outcome.
    /// Rules choose destinations themselves, so this applies no preference gate and no
    /// repeat suppression; the rule engine owns cooldowns. Nothing here throws.
    func send(_ alert: RuruAlert, to destination: AlertDestination, credentials: Credentials) async -> DeliveryOutcome {
        switch destination {
        case .macOS:
            if await Self.notificationAuthorizationStatus() == .denied {
                return DeliveryOutcome(destination: .macOS, ok: false,
                                       message: "macOS notifications are turned off for Ruru in System Settings → Notifications.")
            }
            await notify(alert)
            return DeliveryOutcome(destination: .macOS, ok: true)
        case .discord:
            guard let webhook = credentials.webhook else {
                return DeliveryOutcome(destination: .discord, ok: false, message: "Discord isn't set up.")
            }
            do { try await post(alert, to: webhook, at: Date()); return DeliveryOutcome(destination: .discord, ok: true) }
            catch { return failure(.discord, error) }
        case .retiredNotify:
            return DeliveryOutcome(destination: .retiredNotify, ok: false, message: "Retired destination. Choose a new destination.")
        case .ntfy:
            guard let ntfy = credentials.ntfy else {
                return DeliveryOutcome(destination: .ntfy, ok: false, message: "ntfy isn't set up.")
            }
            do { try await post(alert, ntfy: ntfy); return DeliveryOutcome(destination: .ntfy, ok: true) }
            catch { return failure(.ntfy, error) }
        }
    }

    private func failure(_ destination: AlertDestination, _ error: Error) -> DeliveryOutcome {
        let message = error is URLError ? "The delivery server could not be reached." : error.localizedDescription
        // Network problems and rate limits are worth one more try; a rejected webhook is not.
        let transient = error is URLError || message.contains("rate-limiting")
        return DeliveryOutcome(destination: destination, ok: false, message: message, retryable: transient)
    }

    private nonisolated static func notificationAuthorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    private func notify(_ alert: RuruAlert) async {
        let center = UNUserNotificationCenter.current()
        if !requestedAuthorization {
            requestedAuthorization = true
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.detail
        if alert.severity == .critical { content.sound = .default }
        try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    private func post(_ alert: RuruAlert, to webhook: URL, at date: Date) async throws {
        var request = URLRequest(url: webhook)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Ruru", forHTTPHeaderField: "User-Agent")
        request.httpBody = try RuruDiscordWebhook.payload(for: alert, at: date, management: managementLink())
        let (_, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw RuruBackup.Failure(status == 429
                ? "Discord is rate-limiting this webhook. Alerts will resume shortly."
                : "Discord rejected the alert (HTTP \(status)). Check the webhook still exists.")
        }
    }

    private func post(_ alert: RuruAlert, ntfy: RuruNtfy) async throws {
        let request = try ntfy.request(for: alert, management: managementLink())
        let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirect())
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw RuruBackup.Failure(status == 429
                ? "ntfy is rate-limiting alerts. They will resume shortly."
                : "ntfy rejected the alert (HTTP \(status)). Check the destination and token.")
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 32_768 else { throw RuruBackup.Failure("Unexpected response from ntfy.") }
            data.append(byte)
        }
        guard ntfy.confirms(data) else {
            throw RuruBackup.Failure("ntfy did not confirm publication to this topic.")
        }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
