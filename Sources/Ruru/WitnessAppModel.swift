import AppKit
import ServiceManagement
import RuruAlerting
import SwiftUI
import WitnessKit

@MainActor
final class WitnessAppModel: ObservableObject {
    let console: ConsoleHost
    private(set) var consoleSample: ContinuousClock.Instant?
    enum ServiceState: String { case stopped = "Stopped", starting = "Starting", running = "Running", failed = "Unavailable" }

    @Published private(set) var configuration = WitnessConfiguration() {
        didSet { alertingInputsChanged() }
    }
    @Published var activityCluster: String?
    @Published var selectedPage: WitnessPage? = .overview
    /// A service Overview asked Guarding to open; Guarding consumes it when it appears.
    var pendingGuardedServiceID: String?
    var pendingCoordinationServiceID: String?
    var pendingMonitorTargetID: String?
    @Published private(set) var state: ServiceState = .stopped
    @Published private(set) var coordinationLocations: [CoordinationLocation] = []
    @Published private(set) var coordinationEnrollments: [CoordinationEnrollment] = []
    let catalogue = CoordinationCatalogue()
    let pairing = PairingDesk()
    let participants = ParticipantPresence()
    let operationalStatus = OperationalStatusRegistry()
    let inbox = HeartbeatInbox()
    let uniFi = UniFiReader()
    private(set) lazy var monitor = MonitorEngine(prober: { [inbox, uniFi] target in
        if target.purpose == .heartbeat { return await inbox.read(target) }
        if let selection = target.uniFiSite {
            guard let key = try? WitnessKeychain.read("unifi.site." + target.id) else {
                return .init(ok: false, detail: "Reconnect UniFi Site Manager", inconclusive: true)
            }
            return await uniFi.check(selection, key: key)
        }
        if let selection = target.presence {
            guard let key = try? WitnessKeychain.read("unifi-" + selection.console) else {
                return .init(ok: false, detail: "Reconnect UniFi", inconclusive: true)
            }
            return await uniFi.check(selection, key: key)
        }
        return await MonitorProbe.run(target)
    }, networkAvailable: { NetworkPathGate.shared.isAvailable })
    @Published private(set) var participantObservations: [ParticipantObservation] = []
    @Published private(set) var operationalObservations: [OperationalStatusObservation] = []
    @Published private(set) var participantActivity: [ParticipantActivityRecord] = []
    @Published private(set) var operationalHistoryWriteFailures = 0
    /// Custom service icons by service ID. Display-only; absent means the template icon.
    @Published private(set) var serviceIcons: [String: NSImage] = [:]
    /// Latest check state by monitor target ID. Observation only.
    @Published var monitorStates: [String: MonitorState] = [:] {
        didSet { rememberMaintenance() }
    }
    /// Keep maintenance labels only while the corresponding samples remain in memory.
    var monitoredDuringMaintenance: [String: Set<Date>] = [:]
#if DEBUG
    /// Experimental app-status documents remain available to developers without
    /// making them part of the Release product surface.
    @Published var enhancedMonitoringDeveloperEnabled =
        UserDefaults.standard.bool(forKey: "RuruDeveloperEnhancedMonitoring")
#endif
    @Published private(set) var pairingCodes: [PairingDesk.Code] = []
    @Published private(set) var pairingRequests: [PairingDesk.Request] = []
    /// Servers approved this session, by cluster ID, for the setup assistant.
    @Published private(set) var pairedServers: [String: [String]] = [:]
    /// Per-server credentials issued at pairing, by service cluster ID. Tokens
    /// live in Keychain; the console only ever shows names and node IDs.
    @Published private(set) var pairedNodes: [String: [WitnessNodeToken]] = [:]
    /// The first-run setup assistant. Opens until setup is completed.
    @Published var showingSetup = false

    @Published private(set) var snapshot: WitnessSnapshot?
    @Published private(set) var error: String?
    @Published private(set) var busy = false
    @Published private(set) var launchAtLogin = false
    @Published private(set) var loginNeedsApproval = false
    @Published private(set) var listenerPort: UInt16?
    @Published private(set) var serviceStartedAt: ContinuousClock.Instant?
    @Published private(set) var legacyStorageNeedsReplacement = false
    @Published private(set) var storageArchivePath: String?
    @Published private(set) var lastSnapshotDate: Date?
    @Published private(set) var snapshotError: String?
    private var snapshotTask: Task<Void, Never>?
    @Published var discordConfigured = false
    @Published var ntfyConfigured = false
    @Published var alertDeliveryError: String?
    let alertState = AppAlertState()
    private var monitoringTask: Task<Void, Never>?
    @Published var alertSnapshot = AlertSnapshot() {
        didSet { if oldValue.maintenance != alertSnapshot.maintenance { rememberMaintenance() } }
    }
    /// True when alert rules decide notifications. False only if rules couldn't be
    /// saved, in which case the earlier fixed alert settings keep working.
    @Published var alertRulesActive = false

    @Published var internetStatus = WitnessInternetStatus()
    @Published var internetBusy = false
    @Published var internetProgress = ""
    var discoveredCloudflareDomains: [CloudflareDomain] = []
    @Published var internetError: String?
    /// Results from an explicit, observation-only Remote Access check.
    @Published var transportDiagnostics: WitnessTransportDiagnostics?
    @Published var transportDiagnosticsBusy = false
    let internetAccess: WitnessInternetAccess
    private(set) var shuttingDown = false

    @Published private(set) var serviceControls = [String: ServiceControl]()
    private(set) var candidateObservations = [String: [String: LeaseStore.CandidateObservation]]()
    private(set) var checkpointAges = [String: [String: Double]]()
    @Published private(set) var candidateStatus = [String: [String: Bool]]()
    private var store: LeaseStore?
    private var server: WitnessHTTPServer?
    let credentialState = AppCredentialState()
    /// Replaced shared tokens still admitted until `expires`, so a client can collect the new one.
    struct PreviousServiceToken: Codable, Equatable { var token: String; var expires: Date }
    @Published private(set) var previousServiceTokens: [String: PreviousServiceToken] = [:]
    private(set) var savingConfiguration = false
    private var pollTask: Task<Void, Never>?
    let preview: Bool

    init(preview: Bool = ProcessInfo.processInfo.arguments.contains("--preview") ||
         ProcessInfo.processInfo.arguments.contains("--preview-screenshots") ||
         ProcessInfo.processInfo.arguments.contains("--preview-activity") ||
         ProcessInfo.processInfo.arguments.contains("--preview-alerts") ||
         Bundle.main.object(forInfoDictionaryKey: "RuruScreenshotPreview") as? Bool == true) {
        self.preview = preview
        internetAccess = WitnessInternetAccess(connectorRecord: preview ? nil : WitnessStorage.connectorRecordURL)
        console = ConsoleHost(storage: preview ? .preview : .live)
        if preview {
            applyPreview(WitnessAppPreview())
            console.attach(self, previewOnly: true)
            return
        }
        console.attach(self)
        configureAlertLinks()
        do {
            configuration = try WitnessStorage.load()
            showingSetup = !configuration.setup.completed
            // Service and monitor-target IDs are distinct UUIDs, so one icon table serves both.
            for id in configuration.guardedServices.map(\.id) + configuration.monitorTargets.map(\.id) {
                serviceIcons[id] = RuruServiceIcons.load(serviceID: id)
            }
            loadAlertDestinations()
            // Monitoring does not depend on the lease authority: it starts first, and
            // keeps running even when authority storage fails to open below.
            let monitor = monitor, targets = runtimeMonitorTargets(configuration.monitorTargets)
            Task { await monitor.configure(targets) }
            monitoringTask = beginMonitoring()
            startAlerting()
            try WitnessStorage.checkAuthorityPresent()
            store = try LeaseStore(databaseURL: WitnessStorage.databaseURL)
            // The store's lifetime lock proves no other Ruru runs, so a recorded
            // connector still alive belongs to a crashed predecessor. Stop it
            // before the listener starts, so it cannot forward public traffic
            // to whatever else might bind the port (SEC-A-03).
            if ConnectorRecord.reapOrphan(record: WitnessStorage.connectorRecordURL) == .unresolved {
                internetStatus = .init(state: .error, detail: "A previous Cloudflare connector could not be verified. Check its ownership before restarting Internet Access.")
            }
            try WitnessStorage.recordAuthorityCreated()
            beginSnapshots()
            try loadCredentials()
            refreshLoginStatus()
            beginPolling()
            if configuration.startAutomatically {
                Task {
                    await start()
                    if selectedPage == .overview, configuration.setup.completed, state == .running,
                       configuration.guardedServices.count == 1, overviewAttention.items.isEmpty,
                       !attentionItems.contains(where: { $0.tier == .authority }) { selectedPage = .guarding }
                }
            }
        } catch {
            legacyStorageNeedsReplacement = error is LegacyAuthorityStorageError
            self.error = error.localizedDescription
            state = .failed
        }
    }

    private func applyPreview(_ fixture: WitnessAppPreview) {
        consoleSample = fixture.consoleSample
        configuration = fixture.configuration
        state = fixture.state
        listenerPort = fixture.listenerPort
        showingSetup = fixture.showingSetup
        selectedPage = fixture.selectedPage
        snapshot = fixture.snapshot
        error = fixture.error
        legacyStorageNeedsReplacement = fixture.legacyStorageNeedsReplacement
        serviceStartedAt = fixture.serviceStartedAt
        participantObservations = fixture.participantObservations
        participantActivity = fixture.participantActivity
        coordinationLocations = fixture.coordinationLocations
        coordinationEnrollments = fixture.coordinationEnrollments
        serviceControls = fixture.serviceControls
        candidateStatus = fixture.candidateStatus
        pairedNodes = fixture.pairedNodes
        internetStatus = fixture.internetStatus
        monitoredDuringMaintenance = [:]
        alertSnapshot = fixture.alertSnapshot
        monitorStates = fixture.monitorStates
        alertRulesActive = fixture.alertRulesActive
        if let icon = fixture.monitorIcon { setServiceIcon(icon.data, for: icon.id) }
        guard fixture.simulateRenewals else { return }
        // Simulate the owner renewing every five seconds, so the lease ring
        // shows its normal refill cycle instead of draining to "late".
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, let current = self.snapshot else { return }
                self.consoleSample = .now
                self.snapshot = WitnessSnapshot(recoverySeconds: 0, leases: current.leases.map {
                    LeaseStatus(clusterID: $0.clusterID, ownerNodeID: $0.ownerNodeID, term: $0.term,
                                remainingSeconds: $0.remainingSeconds <= 26 ? 30 : $0.remainingSeconds - 1,
                                ownerNodeName: $0.ownerNodeName)
                }, events: current.events)
            }
        }
    }

    func showPreviewTunnel(hostname: String) {
        precondition(preview)
        configuration.tunnel.hostname = hostname
        configuration.tunnel.tunnelID = "00000000-0000-4000-8000-000000000009"
        configuration.tunnel.accountID = "preview"
        configuration.tunnel.enabled = true
        configuration.publicEndpoint = configuration.tunnel.publicURL
    }

    // MARK: Lifecycle

    func start() async {
        guard !busy, state != .running else { return }
        guard !preview, let store, configuration.isValid else {
            if !preview, error == nil { error = "The ownership database is unavailable." }
            return
        }
        busy = true
        state = .starting
        error = nil
        do {
            let server = try makeListener(store: store)
            self.server = server
            listenerPort = try await server.start(bindAddress: configuration.bindAddress, port: UInt16(configuration.port))
            state = .running
            console.recordLocal("Started client listener")
            await refreshHeartbeatTokens()
            serviceStartedAt = .now
            if pollTask == nil { beginPolling() }
        } catch {
            await server?.stop()
            server = nil
            state = .failed
            serviceStartedAt = nil
            self.error = error.localizedDescription
            console.recordLocal("Client listener failed to start")
        }
        busy = false
        await syncInternetAccess()
        await refresh()
    }

    func stop() async {
        guard !busy else { return }
        busy = true
        internetStatus = await internetAccess.stopAndReport()
        transportDiagnostics = nil
        await server?.stop()
        server = nil
        listenerPort = nil
        state = .stopped
        serviceStartedAt = nil
        console.recordLocal("Paused renewals")
        busy = false
    }

    var clientRouteBusy: Bool { busy || internetBusy || savingConfiguration }

    func validateClientRoute(_ address: String, port: Int) throws {
        guard !console.reservesClientRoute(address, port: port) else {
            throw RuruBackup.Failure("Choose a client address and port separate from Remote Access.")
        }
    }

    func saveConfiguration(_ draft: WitnessConfiguration) async throws {
        // Service, monitor and link edits have dedicated operations. An older
        // settings draft must not overwrite them or revive a removed check.
        var draft = draft
        draft.services = configuration.services
        draft.servicePrimaryPreferences = configuration.servicePrimaryPreferences
        draft.serviceCoordinationPolicies = configuration.serviceCoordinationPolicies
        draft.monitorTargets = configuration.monitorTargets
        draft.serviceMonitorLinks = configuration.serviceMonitorLinks
        guard draft.isValid else { throw WitnessStorage.ConfigurationError.invalid }
        try validateClientRoute(draft.publicEndpoint, port: draft.port)
        guard !busy, !internetBusy, !savingConfiguration else { throw WitnessStorage.ConfigurationError.invalid }
        savingConfiguration = true
        defer { savingConfiguration = false }
        guard draft.tunnel == configuration.tunnel,
              !draft.tunnel.isConfigured || draft.port == configuration.port else {
            throw WitnessStorage.ConfigurationError.invalid
        }
        if preview {
            configuration = draft
            return
        }
        let wasRunning = state == .running
        let listenerChanged = draft.bindAddress != configuration.bindAddress || draft.port != configuration.port
        // Save before changing the listener, so a disk error keeps the old service.
        try WitnessStorage.save(draft)
        if wasRunning && listenerChanged { await stop() }
        configuration = draft
        if wasRunning && listenerChanged { await start() }
        console.recordLocal("Saved settings")
    }

    func shutdown() async {
        shuttingDown = true
        await console.shutdown()
        pollTask?.cancel()
        snapshotTask?.cancel()
        monitoringTask?.cancel()
        cancelAlertDelivery()
        await monitor.stop()
        await internetAccess.stop()
        await server?.stop()
    }

    func setLaunchAtLogin(_ enabled: Bool) async {
        guard !preview else { return }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try await SMAppService.mainApp.unregister() }
            refreshLoginStatus()
        } catch { self.error = "Launch at login: \(error.localizedDescription)" }
    }

    func refreshLoginStatus() {
        guard !preview else { return }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        loginNeedsApproval = SMAppService.mainApp.status == .requiresApproval
    }

    // MARK: Service changes

    var hasListener: Bool { server != nil }
    var hasAuthority: Bool { store != nil }
    var isPolling: Bool { pollTask != nil }

    /// Callers validate their operation before entering. Keep the busy flag set
    /// across suspension points, including any rollback after a failed write.
    func withServiceChange(_ operation: @MainActor () async throws -> Void) async rethrows {
        busy = true
        defer { busy = false }
        try await operation()
    }

    func configureListener(_ access: ServiceAccess) async throws {
        try await access.apply(to: server)
    }

    func failListener(_ message: String, afterStop: () -> Void = {}) async {
        await server?.stop()
        server = nil
        listenerPort = nil
        state = .failed
        serviceStartedAt = nil
        error = message
        afterStop()
        internetStatus = await internetAccess.stopAndReport()
    }

    /// For edits that can be published immediately after the settings write.
    func checkpointConfiguration(_ saved: WitnessConfiguration) throws {
        if !preview { try WitnessStorage.save(saved) }
        configuration = saved
    }

    /// Service admission and revocation perform their own ordered checkpoints.
    func publishConfiguration(_ saved: WitnessConfiguration) {
        configuration = saved
    }

    func publishPairedNodes(_ nodes: [String: [WitnessNodeToken]]) {
        pairedNodes = nodes
    }

    func publishPreviousServiceTokens(_ tokens: [String: PreviousServiceToken]) {
        previousServiceTokens = tokens
    }

    func discardRevokedCredentials(for cluster: String) {
        pairedNodes[cluster] = nil
        previousServiceTokens[cluster] = nil
    }

    func refreshPairingCodes() async {
        pairingCodes = await pairing.activeCodes()
    }

    func refreshPairingRequests(approved request: PairingDesk.Request? = nil) async {
        if let request { pairedServers[request.clusterID, default: []].append(request.nodeName ?? request.nodeID) }
        pairingRequests = await pairing.pendingRequests()
    }

    func refreshCoordination(for serviceID: String, policy: CoordinationPolicy) async {
        if !policy.enabled, let cluster = configuration.guardedServices.first(where: { $0.id == serviceID })?.clusterID {
            coordinationLocations.removeAll { $0.clusterID == cluster }
        }
        if !preview {
            coordinationLocations = await catalogue.snapshot()
            coordinationEnrollments = await catalogue.pendingEnrollments()
        }
    }

    func removePreviewEnrollment(_ request: CoordinationEnrollment) {
        precondition(preview)
        coordinationEnrollments.removeAll { $0.origin == request.origin && $0.clusterID == request.clusterID }
    }

    func removeEnrollment(id: UUID) {
        coordinationEnrollments.removeAll { $0.id == id }
    }

    func clearServiceObservations(_ cluster: String) {
        coordinationLocations.removeAll { $0.clusterID == cluster }
        coordinationEnrollments.removeAll { $0.clusterID == cluster }
        participantObservations.removeAll { $0.clusterID == cluster }
        operationalObservations.removeAll { $0.clusterID == cluster }
    }

    /// Best effort: an icon that cannot be written still shows for this session.
    func setServiceIcon(_ png: Data?, for serviceID: String) {
        if let png, let image = NSImage(data: png) {
            if !preview { try? RuruServiceIcons.save(png, serviceID: serviceID) }
            serviceIcons[serviceID] = image
        } else {
            if !preview { RuruServiceIcons.remove(serviceID: serviceID) }
            serviceIcons[serviceID] = nil
        }
    }

    // MARK: Authority operations

    func currentControl(for cluster: String) async -> ServiceControl? {
        await store?.serviceControls()[cluster]
    }

    func registerPairedNode(_ node: String, cluster: String, control: ServiceControl?) async throws {
        guard let store else { throw ServiceControlError.invalid }
        var intent = control ?? ServiceControl(priority: [], automaticFailover: true)
        if !intent.priority.contains(node) { intent.priority.append(node) }
        serviceControls[cluster] = try await store.setControl(intent, for: cluster, operationID: UUID())
    }

    func retireControl(for service: GuardedService) async throws {
        if let store, var intent = await store.serviceControls()[service.clusterID] {
            intent.running = false
            intent.priority = []
            intent.maintenance = []
            serviceControls[service.clusterID] = try await store.setControl(intent, for: service.clusterID, operationID: UUID())
        }
    }

    func forgetCandidate(cluster: String, node: String) async {
        await store?.forgetCandidate(cluster: cluster, node: node)
    }

    func failedTransfers() async -> [String: String]? {
        await store?.failedTransfers()
    }

    func recordParticipantActivity(_ transition: ParticipantActivityTransition) async throws {
        guard let store else { return }
        let record: ParticipantActivityRecord
        do {
            record = try await store.recordParticipantActivity(
                clusterID: transition.clusterID, nodeID: transition.nodeID,
                nodeName: transition.nodeName, kind: transition.kind.rawValue,
                detail: transition.detail, at: transition.date)
        } catch {
            operationalHistoryWriteFailures += 1
            throw error
        }
        participantActivity.insert(record, at: 0)
        participantActivity = Array(participantActivity.prefix(128))
    }

    func authorityCheck() -> WitnessTransportDiagnostics.Hop {
        guard let store else { return .init(health: .unavailable, detail: "Authority storage is closed", checkedAt: Date()) }
        let reason = store.health.readiness(clusterIDs: configuration.guardedServices.map(\.clusterID))
        return .init(health: reason == .ready ? .ready : reason == .quarantine ? .recovering : .unavailable,
                     detail: reason.rawValue, checkedAt: Date())
    }

    func recovering(_ cluster: String) -> Bool {
        guard let store else { return isRecovering }
        return store.health.recoverySeconds(cluster) > 0
    }

    func changeControl(_ value: ServiceControl, service: GuardedService, operation: UUID) async throws {
        guard !busy, !shuttingDown, let store, let current = self.service(for: service.clusterID),
              current.id == service.id else { throw ServiceControlError.stale }
        let cluster = current.clusterID
        let paired = Set((pairedNodes[cluster] ?? []).map(\.nodeID))
        let previous = serviceControls[cluster]
        if value.running {
            guard current.requireLeaseSessions, !current.allowsSharedToken, !value.priority.isEmpty,
                  Set(value.priority).isSubset(of: paired) else { throw ServiceControlError.invalid }
            if previous == nil {
                guard paired == Set(value.priority), paired.allSatisfy({ candidateStatus[cluster]?[$0] != nil }) else {
                    throw RuruBackup.Failure("Every paired installation must report support for Ruru selection before switching.")
                }
            }
        }
        busy = true
        defer { busy = false }
        let saved = try await store.setControl(value, for: cluster, operationID: operation)
        serviceControls[cluster] = saved
        console.recordLocal(previous?.running != saved.running ? (saved.running ? "Started service" : "Stopped service") : "Saved failover policy", target: service.id)
    }

    func transfer(_ cluster: String, to node: String, revision: Int64, operation: UUID = UUID()) async throws {
        guard !busy, !shuttingDown, let store, pairedNodes[cluster]?.contains(where: { $0.nodeID == node }) == true
        else { throw ServiceControlError.invalid }
        let current = service(for: cluster)
        let before = current.map { serviceScreen($0, summaryRevision: "") }
        let started = ContinuousClock.now
        let requested = Date()
        try await store.requestTransfer(cluster: cluster, to: node, revision: revision, operationID: operation)
        if let current, let before {
            for i in console.attempts.indices where console.attempts[i].cluster == cluster && console.attempts[i].outcome == nil {
                console.attempts[i].outcome = "Superseded · outcome unconfirmed"
            }
            let target = consoleNode(node, current)
            let prior = before.granted ? before.owner?.name ?? "Unknown" : "Unverified"
            console.attempts.insert(.init(cluster: cluster, serviceID: current.id, destination: node, name: target.name,
                                          origin: prior, priorTerm: before.granted ? Int64(before.term) : nil,
                                          preferred: target.priority == 1, requested: requested, started: started), at: 0)
            console.attempts = Array(console.attempts.prefix(64))
        }
        console.moves[cluster] = (node, .now)
        console.recordLocal("Requested handover to " + ConsoleAudit.reference(node), target: service(for: cluster)?.id)
        serviceControls = await store.serviceControls()
    }

    /// Lease protocol last used by each node of a service in this Ruru process:
    /// true for the session protocol, false for legacy (0.2.0) clients.
    func leaseProtocols(clusterID: String) async -> [String: Bool] {
        await store?.leaseProtocols()[clusterID] ?? [:]
    }

    // MARK: Polling

    private func beginPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                await self?.pruneExpiredCredentials()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    /// Publishing an identical value still invalidates every EnvironmentObject
    /// reader. An idle authority must not rebuild the whole console each poll.
    func publishAuthoritySnapshot(_ updated: WitnessSnapshot?) {
        if snapshot != updated { snapshot = updated }
        let activity = updated?.participantActivity ?? []
        if participantActivity != activity { participantActivity = activity }
    }

    private func refresh() async {
        let updatedParticipants = await participants.snapshot().filter { observation in
            configuration.guardedServices.contains { $0.clusterID == observation.clusterID }
        }
        if participantObservations != updatedParticipants { participantObservations = updatedParticipants }
        let updatedOperational = await operationalStatus.snapshot().filter { observation in
            configuration.guardedServices.contains { $0.clusterID == observation.clusterID }
        }
        if operationalObservations != updatedOperational { operationalObservations = updatedOperational }
        let updatedCodes = await pairing.activeCodes()
        if pairingCodes != updatedCodes { pairingCodes = updatedCodes }
        let updatedRequests = await pairing.pendingRequests()
        if pairingRequests != updatedRequests { pairingRequests = updatedRequests }
        let updatedEnrollments = await catalogue.pendingEnrollments()
        if coordinationEnrollments != updatedEnrollments { coordinationEnrollments = updatedEnrollments }
        let updatedLocations = await catalogue.snapshot().filter { location in
            configuration.guardedServices.contains { $0.clusterID == location.clusterID && configuration.coordinationPolicy(for: $0.id).enabled }
        }
        if coordinationLocations != updatedLocations { coordinationLocations = updatedLocations }
        do {
            let controls = await store?.serviceControls() ?? [:]
            if serviceControls != controls { serviceControls = controls }
            checkpointAges = await store?.checkpointAges() ?? [:]
            candidateObservations = await store?.candidateObservations() ?? [:]
            let candidates = candidateObservations.mapValues { $0.compactMapValues { $0.validForSeconds > 0 ? $0.ready : nil } }
            if candidateStatus != candidates { candidateStatus = candidates }
            publishAuthoritySnapshot(try await store?.snapshot())
            consoleSample = .now
            for i in console.attempts.indices where console.attempts[i].outcome == nil {
                let cluster = console.attempts[i].cluster
                let grant = lease(for: cluster)
                if state == .running && !recovering(cluster) {
                    console.attempts[i].observe(grant, now: .now)
                }
            }
            if let failure = await server?.failure() {
                state = .failed
                serviceStartedAt = nil
                error = failure
                internetStatus = await internetAccess.stopAndReport()
            }
        } catch {
            self.error = error.localizedDescription
            state = .failed
            serviceStartedAt = nil
            internetStatus = await internetAccess.stopAndReport()
            // A storage failure closes the listener; it never resets ownership.
            await server?.stop()
            server = nil
        }
        await evaluateAlerts()
    }

    // MARK: Storage lifecycle

    func replaceLegacyStorage() async throws {
        guard legacyStorageNeedsReplacement, store == nil, server == nil,
              !busy, !internetBusy, !savingConfiguration, !shuttingDown else { throw WitnessStorage.ConfigurationError.invalid }
        var saved = configuration
        saved.servicePrimaryPreferences = [:]
        saved.serviceCoordinationPolicies = [:]
        // Every service gets a fresh ownership group, so no old term is reused.
        for index in saved.services.indices {
            saved.services[index].clusterID = "service-" + UUID().uuidString.lowercased()
            saved.services[index].nodeDisplayNames = [:]
        }
        saved.startAutomatically = false
        guard saved.isValid else { throw WitnessStorage.ConfigurationError.invalid }
        busy = true
        defer { busy = false }
        if preview {
            configuration = saved
            legacyStorageNeedsReplacement = false
            storageArchivePath = "/Preview/Legacy Archives"
            state = .stopped
            error = nil
            return
        }
        do {
            let url = WitnessStorage.databaseURL
            let archive = try LegacyAuthorityReplacement.archiveAndReplace(databaseURL: url) {
                try provisionReplacementKeys(for: saved)
            }
            storageArchivePath = archive.path
            legacyStorageNeedsReplacement = false
            store = try LeaseStore(databaseURL: url)
            try WitnessStorage.recordAuthorityCreated()
            beginSnapshots()
            state = .stopped
            error = nil
            beginPolling()
            await refresh()
        } catch {
            self.error = error.localizedDescription
            throw error
        }
    }

    // MARK: Backup

    /// Daily snapshot while the authority is open; the newest 14 are kept.
    private func beginSnapshots() {
        snapshotTask?.cancel()
        lastSnapshotDate = WitnessStorage.latestSnapshotDate()
        snapshotTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.lastSnapshotDate.map({ Date().timeIntervalSince($0) >= 86_400 }) ?? true {
                    await self.takeSnapshot()
                }
                do { try await Task.sleep(for: .seconds(3_600)) } catch { return }
            }
        }
    }

    func takeSnapshot() async {
        guard !preview, let store else { return }
        do {
            let snapshot = try await store.makeSnapshot()
            try WitnessStorage.writeSnapshot(snapshot)
            lastSnapshotDate = snapshot.createdAt
            snapshotError = nil
        } catch { snapshotError = error.localizedDescription }
    }

    func snapshotForBackup() async throws -> LeaseSnapshot? {
        try await store?.makeSnapshot()
    }

    /// Explicit disaster restore. Stops the service, archives the current
    /// database and rebuilds it with every term raised by LeaseRestore.termMargin,
    /// then leaves the authority stopped and quarantined for a full lease.
    func restoreBackup(_ backup: BackupContents, includeSettings: Bool) async throws {
        guard !preview, !internetBusy, !savingConfiguration, !shuttingDown else { throw WitnessStorage.ConfigurationError.invalid }
        guard !legacyStorageNeedsReplacement else {
            throw RuruBackup.Failure("Set Up DuckDB before restoring a backup.")
        }
        let imported = try includeSettings
            ? backup.configuration.map { try RuruBackup.importedConfiguration($0, current: configuration) } : nil
        guard imported != nil || backup.leases != nil else { return }
        if let imported { try validateClientRoute(imported.publicEndpoint, port: imported.port) }
        if server != nil || state == .running { await stop() }
        guard !busy else { throw WitnessStorage.ConfigurationError.invalid }
        busy = true
        defer { busy = false }
        pollTask?.cancel()
        snapshotTask?.cancel()
        do {
            if let leases = backup.leases {
                let known = try await store?.checkpointedTerms()
                store = nil
                snapshot = nil
                var attempts = 0
                while true {
                    do {
                        try LeaseRestore.restore(databaseURL: WitnessStorage.databaseURL, snapshot: leases, knownTerms: known)
                        break
                    } catch LeaseRestoreError.authorityInUse where attempts < 20 {
                        // The released store closes once in-flight reads finish.
                        attempts += 1
                        try await Task.sleep(for: .milliseconds(100))
                    }
                }
            }
            if let imported { try await restoreSettings(imported, rules: backup.alertRules) }
        } catch {
            reopenAfterRestore()
            throw error
        }
        reopenAfterRestore()
        if let error { throw RuruBackup.Failure(error) }
        console.recordLocal("Restored backup")
    }

    private func reopenAfterRestore() {
        do {
            if store == nil {
                store = try LeaseStore(databaseURL: WitnessStorage.databaseURL)
                try WitnessStorage.recordAuthorityCreated()
            }
            state = .stopped
            error = nil
            beginSnapshots()
        } catch {
            state = .failed
            self.error = error.localizedDescription
        }
        beginPolling()
    }
}

#if CONSOLE_TESTS
extension WitnessAppModel {
    // Unit-test target only. No Keychain, startup, host control or real listeners.
    func supplyConsolePreview(_ fixture: WitnessAppPreview, reports: [OperationalStatusObservation]) {
        precondition(preview)
        applyPreview(fixture)
        operationalObservations = reports
    }

    func supplyConsoleSample(store: LeaseStore, service: GuardedService, snapshot: WitnessSnapshot,
                              nodes: [WitnessNodeToken], reports: [OperationalStatusObservation]) async {
        precondition(preview)
        self.store = store
        configuration.services = [service]
        state = .running
        pairedNodes = [service.clusterID: nodes]
        participantObservations = nodes.map { node in
            ParticipantObservation(clusterID: service.clusterID, nodeID: node.nodeID, nodeName: node.name,
                                   role: snapshot.leases.first?.ownerNodeID == node.nodeID ? .active : .standby,
                                   ageSeconds: 8, fresh: true)
        }
        operationalObservations = reports
        serviceControls = await store.serviceControls()
        checkpointAges = await store.checkpointAges()
        candidateObservations = await store.candidateObservations()
        candidateStatus = await store.candidateStatus()
        publishAuthoritySnapshot(snapshot)
        consoleSample = .now
    }
}
#endif
