import Foundation
import RuruAlerting
import WitnessKit

/// Builds display-only data without a reference to the running authority.
@MainActor
struct WitnessAppPreview {
    var consoleSample: ContinuousClock.Instant?
    var configuration = WitnessConfiguration()
    var state: WitnessAppModel.ServiceState = .stopped
    var listenerPort: UInt16?
    var showingSetup = false
    var selectedPage: WitnessPage? = .overview
    var snapshot: WitnessSnapshot?
    var error: String?
    var legacyStorageNeedsReplacement = false
    var serviceStartedAt: ContinuousClock.Instant?
    var participantObservations: [ParticipantObservation] = []
    var participantActivity: [ParticipantActivityRecord] = []
    var coordinationLocations: [CoordinationLocation] = []
    var coordinationEnrollments: [CoordinationEnrollment] = []
    var serviceControls = [String: ServiceControl]()
    var candidateStatus = [String: [String: Bool]]()
    var pairedNodes: [String: [WitnessNodeToken]] = [:]
    var internetStatus = WitnessInternetStatus()
    var monitorStates: [String: MonitorState] = [:]
    var alertSnapshot = AlertSnapshot()
    var alertRulesActive = false
    var monitorIcon: (data: Data, id: String)?
    var simulateRenewals = false

    private static let previewService = GuardedService(id: "00000000-0000-4000-8000-000000000001", name: "SwiftBot",
                                                       clusterID: "swiftbot", kind: .swiftBot)
    private var previewCluster: String { Self.previewService.clusterID }

    init(arguments: [String] = ProcessInfo.processInfo.arguments,
         screenshots: Bool = Bundle.main.object(forInfoDictionaryKey: "RuruScreenshotPreview") as? Bool == true) {
        // Display-only service; previews never touch storage or Keychain.
        configuration.services = [Self.previewService]
        configuration.setup.completed = true
        if arguments.contains("--preview-setup") {
            configuration.services = []
            configuration.setup.completed = false
            state = .running
            listenerPort = UInt16(configuration.port)
            showingSetup = true
            return
        }
        if arguments.contains("--preview-activity") {
            loadScreenshotPreview()
            loadPreviewActivity()
            loadPreviewMonitoring()
            return
        }
        if arguments.contains("--preview-alerts") {
            loadScreenshotPreview()
            loadPreviewMonitoring()
            loadPreviewAlerts()
            selectedPage = .alerts
            return
        }
        if arguments.contains("--preview-screenshots") || screenshots {
            loadScreenshotPreview()
            return
        }
        if arguments.contains("--preview-primary-preference") {
            // Static, ephemeral UI fixtures. No store, listener or credentials.
            snapshot = WitnessSnapshot(recoverySeconds: 0,
                leases: [LeaseStatus(clusterID: previewCluster, ownerNodeID: "backup-mac", term: 7,
                                     remainingSeconds: 26, ownerNodeName: "Backup Mac")],
                events: [WitnessEvent(clusterID: previewCluster, id: 2, time: Date(), action: "Acquired",
                                      nodeID: "backup-mac", term: 7, nodeName: "Backup Mac"),
                         WitnessEvent(clusterID: previewCluster, id: 1, time: Date(), action: "Acquired",
                                      nodeID: "home-mac", term: 6, nodeName: "Home Mac")])
        }
        if arguments.contains("--preview-legacy-storage") {
            legacyStorageNeedsReplacement = true
            state = .failed
            error = LegacyAuthorityStorageError().localizedDescription
        }
        if arguments.contains("--preview-transport-error") {
            loadPreviewTransportError()
        }
        if arguments.contains("--preview-quarantine") {
            loadPreviewQuarantine()
        }
        if arguments.contains("--preview-ownerless") {
            loadPreviewOwnerless()
        }
        if arguments.contains("--preview-authority-error") {
            loadPreviewAuthorityError()
        }
        if arguments.contains("--preview-ups-battery") {
            loadPreviewUPSBattery()
        }
    }

    private mutating func loadScreenshotPreview() {
        // Display-only fixtures: never initialize storage, credentials, a listener,
        // a connector or polling. The lease remains stable while taking screenshots.
        consoleSample = .now
        configuration.services[0].requireLeaseSessions = true
        configuration.services[0].allowsSharedToken = false
        pairedNodes[previewCluster] = [
            WitnessNodeToken(nodeID: "home-mac", token: "fixture", name: "Home Mac"),
            WitnessNodeToken(nodeID: "backup-mac", token: "fixture", name: "Backup Mac")
        ]
        serviceControls[previewCluster] = ServiceControl(priority: ["home-mac", "backup-mac"], automaticFailover: true)
        candidateStatus[previewCluster] = ["backup-mac": true]
        configuration.publicEndpoint = "https://guard.ruruapp.dev"
        configuration.tunnel.hostname = "guard.ruruapp.dev"
        configuration.tunnel.enabled = true
        configuration.tunnel.tunnelID = "00000000-0000-4000-8000-000000000001"
        configuration.tunnel.accountID = "screenshot-preview"
        configuration.servicePrimaryPreferences[Self.previewService.id] = .init(preferredPrimaryNodeID: "home-mac", revision: 1)
        configuration.serviceCoordinationPolicies[Self.previewService.id] = .init(enabled: true, allowedOrigins: ["https://videos.ruruapp.dev"])
        let buildService = GuardedService(id: "00000000-0000-4000-8000-000000000002", name: "Build Server", clusterID: "build-server")
        configuration.services.append(buildService)
        configuration.serviceCoordinationPolicies[buildService.id] = .init(enabled: true, allowedOrigins: ["https://builds.ruruapp.dev"])
        coordinationLocations = [
            .init(clusterID: previewCluster, nodeID: "home-mac", nodeName: "Home Mac",
                resource: .init(namespace: "recordings", resourceID: "session-42", title: "Community catch-up", url: "https://videos.ruruapp.dev/recordings/session-42"), ageSeconds: 12, fresh: true),
            .init(clusterID: previewCluster, nodeID: "backup-mac", nodeName: "Backup Mac",
                resource: .init(namespace: "recordings", resourceID: "session-42", title: "Community catch-up", url: "https://videos.ruruapp.dev/backup/session-42"), ageSeconds: 145, fresh: false),
            .init(clusterID: buildService.clusterID, nodeID: "build-mac", nodeName: "Build Mac",
                resource: .init(namespace: "artifacts", resourceID: "nightly-macos", title: "Nightly macOS build", url: "https://builds.ruruapp.dev/artifacts/nightly-macos"), ageSeconds: 24, fresh: true)
        ]
        coordinationEnrollments = [.init(id: UUID(), clusterID: previewCluster, nodeID: "new-backup-mac",
            nodeName: "New Backup Mac", origin: "https://backup.swiftbot.example", ageSeconds: 20)]
        state = .running
        listenerPort = UInt16(configuration.port)
        serviceStartedAt = .now.advanced(by: .seconds(-18_240))
        internetStatus = WitnessInternetStatus(state: .enabled, publicURL: configuration.publicEndpoint,
                                              detail: "Connected to Cloudflare.")
        let now = Date()
        participantObservations = [
            .init(clusterID: previewCluster, nodeID: "home-mac", nodeName: "Home Mac", role: .active, ageSeconds: 2, fresh: true),
            .init(clusterID: previewCluster, nodeID: "backup-mac", nodeName: "Backup Mac", role: .standby, ageSeconds: 4, fresh: true),
            .init(clusterID: previewCluster, nodeID: "new-standby", nodeName: "New Standby", role: .standby, ageSeconds: 75, fresh: false)
        ]
        snapshot = WitnessSnapshot(recoverySeconds: 0,
            leases: [LeaseStatus(clusterID: previewCluster, ownerNodeID: "home-mac", term: 42,
                                 remainingSeconds: 26, ownerNodeName: "Home Mac")],
            events: [WitnessEvent(clusterID: previewCluster, id: 4, time: now.addingTimeInterval(-180),
                                  action: "Acquired", nodeID: "home-mac", term: 42, nodeName: "Home Mac"),
                     WitnessEvent(clusterID: previewCluster, id: 3, time: now.addingTimeInterval(-900),
                                  action: "Acquired", nodeID: "backup-mac", term: 41, nodeName: "Backup Mac"),
                     WitnessEvent(clusterID: previewCluster, id: 2, time: now.addingTimeInterval(-7_200),
                                  action: "Acquired", nodeID: "home-mac", term: 40, nodeName: "Home Mac"),
                     WitnessEvent(clusterID: previewCluster, id: 1, time: now.addingTimeInterval(-18_240),
                                  action: "Acquired", nodeID: "backup-mac", term: 39, nodeName: "Backup Mac")])
        simulateRenewals = true
    }

    /// Fixture feed covering every ownership and participant activity kind,
    /// spread from seconds to days old across both preview services.
    private mutating func loadPreviewActivity() {
        let now = Date()
        let build = "build-server"
        let owner: [(String, Double, String, String, String, Int64)] = [
            (previewCluster, -45, "Acquired", "home-mac", "Home Mac", 43),
            (previewCluster, -1_500, "Released", "backup-mac", "Backup Mac", 42),
            (build, -5_400, "Acquired", "build-mac", "Build Mac", 9),
            (previewCluster, -40_000, "Acquired", "backup-mac", "Backup Mac", 42),
            (build, -200_000, "Released", "build-mac", "Build Mac", 8)
        ]
        let events = owner.enumerated().map { index, e in
            WitnessEvent(clusterID: e.0, id: Int64(owner.count - index), time: now.addingTimeInterval(e.1),
                         action: e.2, nodeID: e.3, term: e.5, nodeName: e.4)
        }
        let kinds: [(ParticipantActivityKind, Double, String, String, String, String)] = [
            (.onBattery, -120, "home-mac", "Home Mac", "swiftbot", "Mains power lost; 50% remaining."),
            (.lowBattery, -300, "home-mac", "Home Mac", "swiftbot", "12% remaining, about 4 minutes."),
            (.sessionEnding, -420, "home-mac", "Home Mac", "swiftbot", "Shutdown expected within 2 minutes."),
            (.powerRestored, -900, "home-mac", "Home Mac", "swiftbot", "Mains power is back."),
            (.operationalSynchronizing, -2_000, "backup-mac", "Backup Mac", "swiftbot", "Catching up with the active server."),
            (.operationalOutdated, -2_600, "backup-mac", "Backup Mac", "swiftbot", "Behind by 14 changes."),
            (.operationalDegraded, -3_100, "backup-mac", "Backup Mac", "swiftbot", "Media store is read-only."),
            (.operationalUnavailable, -4_000, "build-mac", "Build Mac", "build-server", "No report for 5 minutes."),
            (.operationalReady, -4_800, "backup-mac", "Backup Mac", "swiftbot", "Synchronised and ready to take over."),
            (.failoverProtectionImpaired, -9_000, "backup-mac", "Backup Mac", "swiftbot", "No ready standby is reporting."),
            (.failoverProtectionRestored, -12_000, "backup-mac", "Backup Mac", "swiftbot", "A ready standby is reporting again.")
        ]
        participantActivity = kinds.enumerated().map { index, k in
            ParticipantActivityRecord(id: Int64(kinds.count - index), clusterID: k.4, nodeID: k.2, nodeName: k.3,
                                      time: now.addingTimeInterval(k.1), kind: k.0.rawValue, detail: k.5)
        }
        if let current = snapshot {
            snapshot = WitnessSnapshot(recoverySeconds: 0, leases: current.leases, events: events,
                                       participantActivity: participantActivity)
        }
    }

    /// Fixture targets covering up, down, flapping, paused and not-yet-checked states.
    private mutating func loadPreviewMonitoring() {
        let now = Date()
        func target(_ n: Int, _ name: String, _ kind: MonitorTarget.Kind, host: String = "", port: Int = 0, url: String = "",
                    interval: Int = 60, enabled: Bool = true) -> MonitorTarget {
            MonitorTarget(id: String(format: "00000000-0000-4000-8000-0000000001%02d", n), name: name, kind: kind,
                          host: host, port: port, url: url, intervalSeconds: interval, failureThreshold: 3, enabled: enabled)
        }
        let targets = [
            target(1, "Home NAS", .tcp, host: "192.168.1.20", port: 445),
            target(2, "Router", .tcp, host: "192.168.1.1", port: 443),
            target(3, "Company website", .http, url: "https://example.com/health"),
            target(4, "Build Mac SSH", .tcp, host: "build-mac.local", port: 22),
            target(5, "Media server", .http, url: "http://192.168.1.30:8096/health"),
            target(6, "Backup server", .tcp, host: "backup-mac.local", port: 22, enabled: false),
            target(7, "New printer", .tcp, host: "192.168.1.44", port: 9100)
        ]
        // (target index, pattern of results oldest → newest; false = failed check)
        let patterns: [Int: [Bool]] = [
            0: Array(repeating: true, count: 60),
            1: (0..<60).map { $0 != 17 && $0 != 18 },
            2: Array(repeating: true, count: 40) + [false, false, false] + Array(repeating: true, count: 17),
            3: Array(repeating: true, count: 50) + Array(repeating: false, count: 10),
            4: Array(repeating: true, count: 54) + Array(repeating: false, count: 6)
        ]
        let details = [false: ["Connection refused", "Timed out", "HTTP 503", "Connection refused", "HTTP 503"]]
        var states: [String: MonitorState] = [:]
        for (index, pattern) in patterns {
            var state = MonitorState()
            for (step, ok) in pattern.enumerated() {
                let time = now.addingTimeInterval(-Double(pattern.count - step) * 60)
                state.record(MonitorResult(time: time, ok: ok, latencyMilliseconds: ok ? 4 + (step * 7) % 38 : nil,
                                           detail: ok ? "OK" : details[false]![index]), failureThreshold: targets[index].failureThreshold)
            }
            states[targets[index].id] = state
        }
        // An enhanced monitor whose app reports a degraded component after an update.
        var enhanced = target(8, "Example app", .http, url: "https://app.example.com")
        enhanced.enhancedStatus = true
        var enhancedState = MonitorState()
        for step in 0..<60 {
            let time = now.addingTimeInterval(-Double(60 - step) * 60)
            let late = step >= 50
            let json: [String: Any] = [
                "ruru": 1, "app": ["id": "app.example", "name": "Example", "version": late ? "1.45.0" : "1.44.2", "build": late ? "2026101912" : "2026100809"],
                "state": step >= 55 ? "degraded" : "ready", "reasonCode": step >= 55 ? "account_needs_sign_in" as Any : NSNull() as Any,
                "uptimeSeconds": late ? (step - 50) * 60 + 30 : 86_400 + step * 60,
                "components": [["id": "workers", "name": "Workers", "state": step >= 55 ? "degraded" : "ready",
                                "reasonCode": step >= 55 ? "account_needs_sign_in" as Any : NSNull() as Any],
                               ["id": "database", "name": "Database", "state": "ready"]],
                "metrics": [["id": "accounts", "name": "Accounts", "value": 3, "unit": "count"],
                            ["id": "active", "name": "Active now", "value": step >= 55 ? 2 : 3, "unit": "count"],
                            ["id": "queue", "name": "Queue latency", "value": 40 + (step * 13) % 30, "unit": "ms"]],
                "links": [["rel": "dashboard", "title": "Dashboard", "url": "https://app.example.com/app"]]
            ]
            let document = (try? JSONSerialization.data(withJSONObject: json)).flatMap {
                try? MonitorStatusDocument.parse($0, origin: URL(string: enhanced.url)!).get()
            }
            enhancedState.record(MonitorResult(time: time, ok: true, latencyMilliseconds: 30 + (step * 11) % 25, detail: "HTTP 200",
                                               status: document.map { .document($0) }), failureThreshold: enhanced.failureThreshold)
        }
        states[enhanced.id] = enhancedState
        configuration.monitorTargets = targets + [enhanced]
        monitorStates = states
        // Demonstrates a custom icon on the preview's media server; read-only, nothing is written.
        if let pick = try? RuruServiceIcons.pick(from: URL(fileURLWithPath: "/System/Applications/Calculator.app")) {
            monitorIcon = (pick.png, targets[4].id)
        }
    }

    /// Display-only fixture for the Alerts page: default rules, one customised rule, an
    /// open incident, an incident left unverified by a restart, and delivery history.
    private mutating func loadPreviewAlerts() {
        let now = Date()
        // More than one guarded service, so per-service rules and targets can be tried.
        configuration.services += [
            GuardedService(id: "00000000-0000-4000-8000-000000000002", name: "Media Library", clusterID: "media", kind: .custom),
            GuardedService(id: "00000000-0000-4000-8000-000000000003", name: "Home Automation", clusterID: "home", kind: .custom)
        ]
        var file = AlertRulesFile()
        AlertTemplates.provision(into: &file, capabilities: .init(monitoring: true, guarding: true, internetAccess: true),
                                 legacy: .defaults)
        var rules = file.rules
        if let index = rules.firstIndex(where: { $0.trigger == .monitorUnavailable }) {
            rules[index].notifyOnRecovery = true
            rules[index].cooldownSeconds = 900
        }
        rules.append(AlertRule(name: "NAS latency", trigger: .monitorSlow, scope: AlertScope(ids: [configuration.monitorTargets[0].id]),
                               threshold: .failedChecks(3), limit: 30))
        rules.append(AlertRule(name: "Media Library failover", trigger: .failoverCompleted,
                               scope: AlertScope(ids: ["00000000-0000-4000-8000-000000000002"]), severity: .warning))
        rules.append(AlertRule(name: "Home Automation unreachable", trigger: .primaryUnreachable,
                               scope: AlertScope(ids: ["00000000-0000-4000-8000-000000000003"]), threshold: .after(60),
                               cooldownSeconds: 900, repeatSeconds: 1_800))
        rules.append(AlertRule(name: "Build Mac offline", trigger: .monitorUnavailable,
                               scope: AlertScope(ids: [configuration.monitorTargets[3].id]), threshold: .after(300),
                               repeatSeconds: 1_800, quietHours: QuietHours(startMinute: 22 * 60, endMinute: 7 * 60)))
        let site = SubjectRef(source: .monitoring, kind: "monitor", id: configuration.monitorTargets[3].id, name: "Build Mac SSH")
        let media = SubjectRef(source: .monitoring, kind: "monitor", id: configuration.monitorTargets[4].id, name: "Media server")
        let monitorRule = rules.first { $0.trigger == .monitorUnavailable }!
        let incidents = [
            AlertIncident(ruleID: monitorRule.id, ruleName: monitorRule.name, trigger: .monitorUnavailable, subject: site,
                          severity: .critical, basis: .ruruObserved, title: "Build Mac SSH is unreachable",
                          detail: "build-mac.local:22: Connection refused", openedAt: now.addingTimeInterval(-600),
                          lastNotifiedAt: now.addingTimeInterval(-600), notificationCount: 1, noticeOutstanding: true),
            AlertIncident(ruleID: monitorRule.id, ruleName: monitorRule.name, trigger: .monitorUnavailable, subject: media,
                          severity: .critical, basis: .ruruObserved, verification: .unverified,
                          title: "Media server is unreachable", detail: "http://192.168.1.30:8096/health: HTTP 503",
                          openedAt: now.addingTimeInterval(-7_200), lastNotifiedAt: now.addingTimeInterval(-7_200),
                          notificationCount: 1, noticeOutstanding: true)
        ]
        var history: [AlertHistoryEntry] = []
        func entry(_ id: Int64, _ ago: Double, _ kind: AlertHistoryEntry.Kind, _ title: String, _ subject: String,
                   _ severity: AlertSeverity, deliveries: [DeliveryOutcome] = [], suppressed: String? = nil) {
            history.append(AlertHistoryEntry(id: id, time: now.addingTimeInterval(-ago), ruleID: monitorRule.id, ruleName: monitorRule.name,
                                             trigger: .monitorUnavailable, subjectName: subject, kind: kind, title: title,
                                             detail: "", severity: severity, suppressedReason: suppressed, deliveries: deliveries))
        }
        let ok = DeliveryOutcome(destination: .macOS, ok: true), discord = DeliveryOutcome(destination: .discord, ok: true)
        entry(6, 600, .opened, "Build Mac SSH is unreachable", "Build Mac SSH", .critical, deliveries: [ok, discord])
        entry(5, 3_000, .recovered, "Company website is reachable again", "Company website", .info, deliveries: [ok, discord])
        entry(4, 3_400, .opened, "Company website is unreachable", "Company website", .critical,
              deliveries: [ok, DeliveryOutcome(destination: .discord, ok: false, message: "Discord rejected the alert (HTTP 404)")])
        entry(3, 7_200, .opened, "Media server is unreachable", "Media server", .critical, deliveries: [ok, discord])
        entry(2, 9_000, .opened, "Router is unreachable", "Router", .critical, suppressed: "cooldown")
        var snapshot = AlertSnapshot()
        snapshot.started = true; snapshot.revision = 1
        snapshot.rules = rules; snapshot.openIncidents = incidents; snapshot.history = history.sorted { $0.time > $1.time }
        snapshot.lastTriggered = [monitorRule.id: now.addingTimeInterval(-600)]
        alertSnapshot = snapshot
        alertRulesActive = true
    }

    private mutating func loadPreviewTransportError() {
        state = .running
        listenerPort = UInt16(configuration.port)
        serviceStartedAt = .now.advanced(by: .seconds(-3_600))
        internetStatus = WitnessInternetStatus(state: .error, publicURL: "", detail: "Tunnel connection lost.")
        configuration.tunnel.hostname = "guard.ruruapp.dev"
        configuration.tunnel.enabled = true
        configuration.tunnel.tunnelID = "00000000-0000-4000-8000-000000000001"
        configuration.tunnel.accountID = "screenshot-preview"
        snapshot = WitnessSnapshot(recoverySeconds: 0,
            leases: [LeaseStatus(clusterID: previewCluster, ownerNodeID: "home-mac", term: 42,
                                 remainingSeconds: 280, ownerNodeName: "Home Mac")],
            events: [WitnessEvent(clusterID: previewCluster, id: 1, time: Date().addingTimeInterval(-3_600),
                                  action: "Acquired", nodeID: "home-mac", term: 42, nodeName: "Home Mac")])
    }

    private mutating func loadPreviewQuarantine() {
        state = .running
        listenerPort = UInt16(configuration.port)
        serviceStartedAt = .now.advanced(by: .seconds(-10))
        configuration.publicEndpoint = "https://guard.ruruapp.dev"
        configuration.tunnel.hostname = "guard.ruruapp.dev"
        configuration.tunnel.enabled = true
        configuration.tunnel.tunnelID = "00000000-0000-4000-8000-000000000001"
        configuration.tunnel.accountID = "screenshot-preview"
        internetStatus = WitnessInternetStatus(state: .enabled, publicURL: configuration.publicEndpoint,
                                              detail: "Connected to Cloudflare.")
        snapshot = WitnessSnapshot(recoverySeconds: 245,
            leases: [],
            events: [WitnessEvent(clusterID: previewCluster, id: 1, time: Date().addingTimeInterval(-600),
                                  action: "Acquired", nodeID: "home-mac", term: 41, nodeName: "Home Mac")])
    }

    private mutating func loadPreviewOwnerless() {
        state = .running
        listenerPort = UInt16(configuration.port)
        serviceStartedAt = .now.advanced(by: .seconds(-7_200))
        configuration.publicEndpoint = "https://guard.ruruapp.dev"
        configuration.tunnel.hostname = "guard.ruruapp.dev"
        configuration.tunnel.enabled = true
        configuration.tunnel.tunnelID = "00000000-0000-4000-8000-000000000001"
        configuration.tunnel.accountID = "screenshot-preview"
        internetStatus = WitnessInternetStatus(state: .enabled, publicURL: configuration.publicEndpoint,
                                              detail: "Connected to Cloudflare.")
        snapshot = WitnessSnapshot(recoverySeconds: 0,
            leases: [],
            events: [WitnessEvent(clusterID: previewCluster, id: 2, time: Date().addingTimeInterval(-1_800),
                                  action: "Released", nodeID: "home-mac", term: 40, nodeName: "Home Mac"),
                     WitnessEvent(clusterID: previewCluster, id: 1, time: Date().addingTimeInterval(-7_200),
                                  action: "Acquired", nodeID: "home-mac", term: 40, nodeName: "Home Mac")])
        participantObservations = [
            .init(clusterID: previewCluster, nodeID: "home-mac", nodeName: "Home Mac", role: .standby, ageSeconds: 4, fresh: true),
            .init(clusterID: previewCluster, nodeID: "backup-mac", nodeName: "Backup Mac", role: .standby, ageSeconds: 8, fresh: true)
        ]
    }

    private mutating func loadPreviewAuthorityError() {
        state = .failed
        error = "The database could not be opened. Check storage permissions and disk space."
    }

    private mutating func loadPreviewUPSBattery() {
        state = .running
        listenerPort = UInt16(configuration.port)
        participantObservations = [
            .init(clusterID: previewCluster, nodeID: "home-mac", nodeName: "Home Mac", role: .active,
                  ageSeconds: 3, fresh: true, powerSource: .ups, externalPower: false,
                  batteryPercent: 50, batteryTimeRemaining: 300),
            .init(clusterID: previewCluster, nodeID: "backup-mac", nodeName: "Backup Mac", role: .standby,
                  ageSeconds: 6, fresh: true, powerSource: .ups, externalPower: true,
                  batteryPercent: 100, batteryTimeRemaining: nil)
        ]
        snapshot = WitnessSnapshot(recoverySeconds: 0,
            leases: [LeaseStatus(clusterID: previewCluster, ownerNodeID: "home-mac", term: 42,
                                  remainingSeconds: 28, ownerNodeName: "Home Mac")],
            events: [WitnessEvent(clusterID: previewCluster, id: 1, time: Date().addingTimeInterval(-300),
                                   action: "Acquired", nodeID: "home-mac", term: 42, nodeName: "Home Mac")])
    }
}
