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
            if preferences.notifications {
                let result = await notify(alert)
                if !result.ok { failures.append(result.message ?? "macOS could not accept this alert.") }
            }
            if preferences.discord || alert.kind == .test, let webhook {
                do { try await post(alert, to: webhook, at: now) }
                catch { failures.append(failure(.discord, error).message ?? "Discord delivery failed.") }
            }
            if preferences.ntfy || alert.kind == .test, let ntfy {
                do { try await post(alert, ntfy: ntfy) }
                catch { failures.append(failure(.ntfy, error).message ?? "ntfy delivery failed.") }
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
            return await notify(alert)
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
        if let response = error as? RejectedResponse {
            return Self.rejection(destination, status: response.status)
        }
        // URL errors can include the full destination. Keep only a fixed diagnosis.
        let message = error is URLError ? "The delivery server could not be reached."
            : "\(destination.title) did not confirm acceptance."
        return DeliveryOutcome(destination: destination, ok: false, message: message, retryable: error is URLError)
    }

    private struct RejectedResponse: Error { let status: Int }

    nonisolated static func rejection(_ destination: AlertDestination, status: Int) -> DeliveryOutcome {
        DeliveryOutcome(destination: destination, ok: false,
                        message: "\(destination.title) rejected this alert (HTTP \(status)).",
                        retryable: status == 429 || status == 408 || (500...599).contains(status))
    }

    private nonisolated static func notificationAuthorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    static func submitNotification(status: UNAuthorizationStatus,
                                   request: () async throws -> Bool,
                                   add: () async throws -> Void) async -> DeliveryOutcome {
        do {
            let allowed = status == .notDetermined ? try await request() : status == .authorized || status == .provisional
            guard allowed else {
                return DeliveryOutcome(destination: .macOS, ok: false,
                                       message: "macOS notifications are turned off for Ruru in System Settings → Notifications.")
            }
            try await add()
            return DeliveryOutcome(destination: .macOS, ok: true)
        } catch {
            return DeliveryOutcome(destination: .macOS, ok: false, message: "macOS could not accept this notification.")
        }
    }

    private func notify(_ alert: RuruAlert) async -> DeliveryOutcome {
        await Self.submitNotification(status: Self.notificationAuthorizationStatus()) {
            try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } add: {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.detail
            if alert.severity == .critical { content.sound = .default }
            try await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    private func post(_ alert: RuruAlert, to webhook: URL, at date: Date) async throws {
        var request = URLRequest(url: webhook)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Ruru", forHTTPHeaderField: "User-Agent")
        request.httpBody = try RuruDiscordWebhook.payload(for: alert, at: date, management: managementLink())
        let (_, response) = try await session.data(for: request, delegate: NoRedirect())
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw RejectedResponse(status: status)
        }
    }

    private func post(_ alert: RuruAlert, ntfy: RuruNtfy) async throws {
        let request = try ntfy.request(for: alert, management: managementLink())
        let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirect())
        defer { bytes.task.cancel() }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw RejectedResponse(status: status)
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
