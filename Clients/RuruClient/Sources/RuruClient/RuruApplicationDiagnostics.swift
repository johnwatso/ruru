import Foundation

/// The display-only extension of an operational report. Compiled by both the
/// public SDK and WitnessKit so they enforce the same label and metric bounds.
/// This payload intentionally has no readiness, permissions, links or actions.
public struct RuruApplicationDiagnostics: Codable, Equatable, Sendable {
    public static let maxReportBytes = 4_096
    public static let maxMetrics = 8

    public struct App: Codable, Equatable, Sendable {
        public let id: String
        public let name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }

    public struct Label: Codable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let dependency: Bool
        public init(id: String, name: String, dependency: Bool = false) {
            self.id = id; self.name = name; self.dependency = dependency
        }
    }

    public struct Metric: Codable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let value: Double
        public let unit: String?
        public init(id: String, name: String, value: Double, unit: String? = nil) {
            self.id = id; self.name = name; self.value = value; self.unit = unit
        }
    }

    public let version: Int
    public let app: App
    public let reasonCode: String?
    public let labels: [Label]
    public let metrics: [Metric]

    public init(app: App, reasonCode: String? = nil, labels: [Label], metrics: [Metric] = []) {
        version = 1
        self.app = app
        self.reasonCode = reasonCode
        self.labels = labels
        self.metrics = metrics
    }

    func isValid(for components: [(namespace: String, id: String, reasonCode: String?)]) -> Bool {
        guard version == 1, Self.code(app.id), Self.label(app.name),
              reasonCode.map(Self.code) ?? true,
              labels.count <= 16, labels.count == components.count, metrics.count <= Self.maxMetrics,
              components.allSatisfy({ $0.namespace == app.id && ($0.reasonCode.map(Self.code) ?? true) }),
              labels.allSatisfy({ Self.code($0.id) && Self.label($0.name) }) else { return false }
        let ids = Set(labels.map(\.id))
        guard ids.count == labels.count, ids == Set(components.map { $0.id }),
              Set(metrics.map(\.id)).count == metrics.count else { return false }
        return metrics.allSatisfy { metric in
            Self.code(metric.id) && Self.label(metric.name) && metric.value.isFinite && abs(metric.value) <= 1e12 &&
                (metric.unit.map { ["count", "ms", "s", "%", "bytes", "MiB", "requests/s"].contains($0) } ?? true)
        }
    }

    private static func code(_ value: String) -> Bool {
        (1...48).contains(value.utf8.count) && value.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 || $0 == 95
        }
    }

    // A short static label, never an arbitrary summary, log message or URL.
    // Reject unsafe scalars rather than removing them to form a different name.
    private static func label(_ value: String) -> Bool {
        guard value.utf8.count <= 96, (1...48).contains(value.count),
              value.unicodeScalars.allSatisfy({ scalar in
                  if scalar == " " || scalar == "-" { return true }
                  switch scalar.properties.generalCategory {
                  case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .otherLetter, .decimalNumber: return true
                  default: return false
                  }
              }) else { return false }
        let words = value.split(omittingEmptySubsequences: false) { $0 == " " || $0 == "-" }
        // An uninterrupted ASCII run of 32+ bytes could be an entire bearer
        // credential, even if it contains hyphens (for example, a UUID).
        guard !value.split(separator: " ").contains(where: {
            $0.utf8.count >= 32 && $0.utf8.allSatisfy { $0 < 128 }
        }) else { return false }
        let forbidden = ["bearer", "authorization", "password", "passphrase", "secret", "credential",
                         "credentials", "cookie", "webhook", "token", "key", "apikey", "privatekey", "accesskey"]
        return words.count <= 6 && words.allSatisfy {
            (1...24).contains($0.count) && !forbidden.contains($0.lowercased())
        }
    }

    /// Conservative text for a component ID or reason code from any client.
    /// A valid wire identifier alone does not make safe display text.
    public static func displayText(forCode code: String) -> String? {
        guard code.utf8.count < 32, code.utf8.allSatisfy({
            (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }) else { return nil }
        let text = code.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        guard label(text) else { return nil }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
