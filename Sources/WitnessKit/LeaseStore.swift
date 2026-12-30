import DuckDB
import Foundation

/// Readiness that `/health` can read without the store actor or DuckDB, so a
/// flood of health checks never competes with lease renewals.
public final class LeaseStoreHealth: @unchecked Sendable {
    /// A storage confirmation (commit or probe) older than this is not "ready".
    static let confirmationFreshness: Double = 60
    private let lock = NSLock()
    private let clock: @Sendable () -> Double
    private let files: [URL]
    private var recovering: [String: Double]
    private var writeHealthy = true
    private var lastConfirmed: Double

    init(clock: @escaping @Sendable () -> Double, files: [URL], recovering: [String: Double]) {
        self.clock = clock; self.files = files; self.recovering = recovering
        lastConfirmed = clock()
    }

    private func locked<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }

    func recoveryDeadline(_ clusterID: String) -> Double { locked { recovering[clusterID] ?? 0 } }
    public func recoverySeconds(_ clusterID: String) -> Double { max(0, recoveryDeadline(clusterID) - clock()) }
    func maxRecoverySeconds() -> Double {
        let now = clock()
        return locked { recovering.values.map { max(0, $0 - now) }.max() ?? 0 }
    }
    func endRecovery(_ clusterID: String) { locked { _ = recovering.removeValue(forKey: clusterID) } }
    func confirmed(write: Bool) { let now = clock(); locked { lastConfirmed = now; if write { writeHealthy = true } } }
    func failed() { locked { writeHealthy = false } }

    /// True only when storage is present and recently confirmed, the last
    /// durable write succeeded, and none of `clusterIDs` is in restart quarantine.
    public func isReady(clusterIDs: [String]) -> Bool {
        readiness(clusterIDs: clusterIDs) == .ready
    }

    /// Local operator evidence. Keep file paths and service IDs off /health.
    public enum Readiness: String, Sendable {
        case ready = "Storage confirmed and all services out of quarantine"
        case missingFile = "An authority storage file is missing"
        case failedWrite = "Last durable write failed"
        case staleConfirmation = "Storage confirmation is at least 60 seconds old"
        case quarantine = "At least one service is in restart quarantine"
    }

    public func readiness(clusterIDs: [String]) -> Readiness {
        guard files.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else { return .missingFile }
        let now = clock()
        return locked {
            if !writeHealthy { return .failedWrite }
            if now - lastConfirmed >= Self.confirmationFreshness { return .staleConfirmation }
            if clusterIDs.contains(where: { (recovering[$0] ?? 0) > now }) { return .quarantine }
            return .ready
        }
    }
}

/// A serialized, durable authority. All live deadlines use one monotonic epoch.
///
/// Safety across restarts comes from the high-water record (`LeaseHighWater`),
/// not from DuckDB rows: terms never decrease and quarantine covers every grant
/// that may still be outstanding, even if the database loses committed rows.
public actor LeaseStore {
    #if DEBUG
    // Only the chaos helper installs this observer. Never pass session secrets
    // or expose decision times on the wire.
    private var grantObserver: (@Sendable (String, LeaseAction, LeaseGrant, Double, Double) -> Void)?

    @_spi(Chaos) public func observeGrants(
        _ observer: @escaping @Sendable (String, LeaseAction, LeaseGrant, Double, Double) -> Void
    ) {
        grantObserver = observer
    }
    #endif

    /// Default grant length. Each service may choose its own within `leaseDurationRange`.
    public static let leaseDuration: Double = 30
    public static let leaseDurationRange: ClosedRange<Double> = 10...300
    /// Added to every term of a 0.2.0 database the first time 0.2.1 opens it:
    /// 0.2.0 could lose acknowledged grants on power loss, and had no record.
    public static let migrationTermMargin: Int64 = 1_000_000
    /// Per-service ownership history kept on disk, and the newest shown per service.
    static let eventsKeptPerService = 256
    static let eventsShownPerService = 64
    /// Informational participant activity is retained separately from ownership.
    public static let participantEventsKeptPerService = 256
    private let database: DuckDBDatabase
    private let instanceLock: DatabaseInstanceLock
    private let legacyLock: DatabaseInstanceLock
    private let clock: @Sendable () -> Double
    private let highWaterFile: LeaseHighWaterFile
    /// The last record durably written. Never ahead of what is on disk.
    private var candidates: [String: CandidateReports] = [:]
    private var highWater: LeaseHighWater
    public nonisolated let health: LeaseStoreHealth
    private var currentClusters: Set<String> = []
    /// Authority expiry of the current process's session per service.
    private var epochExpiry: [String: Double] = [:]
    private var reportedDuplicates: Set<String> = []
    /// Lease protocol each node last used in this process (true = session),
    /// so an operator can see when every server is ready for required sessions.
    /// Bounded: only authenticated, validated requests are recorded.
    private var protocols: [String: [String: Bool]] = [:]
    /// Recently ended sessions (hash of the secret) per service. A session gets
    /// one grant: once released, expired or replaced it never acquires again.
    /// Bounded and in memory only; after a restart the quarantine covers them.
    private var endedSessions: [String: [String]] = [:]
    static let endedSessionsKept = 128

    private func endSession(_ cluster: String, _ leaseHash: String) {
        guard !leaseHash.isEmpty, endedSessions[cluster]?.contains(leaseHash) != true,
              endedSessions[cluster] != nil || endedSessions.count < 256 else { return }
        endedSessions[cluster, default: []].append(leaseHash)
        if endedSessions[cluster]!.count > Self.endedSessionsKept { endedSessions[cluster]!.removeFirst() }
    }

    public init(databaseURL: URL, clock: (@Sendable () -> Double)? = nil) throws {
        guard databaseURL.pathExtension == "duckdb" else { throw WitnessError.invalidConfiguration }
        let directory = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                              attributes: [.posixPermissions: 0o700])
        let legacyURL = databaseURL.deletingPathExtension().appendingPathExtension("sqlite")
        // Retain the original lock throughout this process, so an older app
        // cannot run concurrently while we set up or serve the new authority.
        let legacyLock = try DatabaseInstanceLock(url: legacyURL.appendingPathExtension("lock"))
        let instanceLock = try DatabaseInstanceLock(url: databaseURL.appendingPathExtension("lock"))
        let highWaterFile = LeaseHighWaterFile(databaseURL: databaseURL)
        let (database, created, existing) = try LeaseDatabaseSetup.prepare(url: databaseURL, legacyURL: legacyURL,
                                                                           highWater: highWaterFile)
        let origin = ContinuousClock.now
        let monotonic = clock ?? {
            let elapsed = origin.duration(to: ContinuousClock.now).components
            return Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        }
        let record: LeaseHighWater = try database.open { connection in
            // Until every fail-closed check below has passed, leave the files
            // exactly as found: no schema change and no shutdown checkpoint.
            try database.execute(connection, "PRAGMA disable_checkpoint_on_shutdown")
            let leases = try connection.query("SELECT cluster, term, expires FROM leases")
            var storedTerms: [String: Int64] = [:]
            for row in 0..<leases.rowCount {
                let term = try leases.integer(1, row: row), expiry = try leases.number(2, row: row)
                guard LeaseDatabaseSetup.validTerm(term), expiry >= 0 else { throw Self.damagedLease() }
                storedTerms[try leases.string(0, row: row)] = term
            }
            let metaTables = try connection.query("SELECT count(*) FROM duckdb_tables() WHERE table_name='authority_meta'")
            var storedLineage: String?
            if try metaTables.integer(0) > 0 {
                let lineageRows = try connection.query("SELECT value FROM authority_meta WHERE key='highwater_lineage'")
                storedLineage = lineageRows.rowCount > 0 ? try lineageRows.string(0) : nil
            }

            var record: LeaseHighWater
            var stamp = false
            if let created {
                record = created
            } else if let loaded = existing {
                if let storedLineage {
                    guard storedLineage == loaded.lineage else { throw LeaseHighWaterError.lineageMismatch }
                } else {
                    // Only a 0.2.0 migration can leave a record before the database
                    // is stamped (interrupted between the two). Finish it.
                    guard loaded.origin == .migration else { throw LeaseHighWaterError.lineageMismatch }
                    stamp = true
                }
                record = loaded
            } else {
                guard storedLineage == nil else { throw LeaseHighWaterError.missing }
                // First start of 0.2.1 on a 0.2.0 database: it had no record and
                // could have lost acknowledged grants, so raise every term and
                // treat every service as possibly owned for the longest lease.
                record = .fresh(origin: .migration)
                record.sequence = 1
                for (cluster, term) in storedTerms {
                    guard term < (1 << 62) - Self.migrationTermMargin - 2 else { throw LeaseHighWaterError.damaged }
                    record.clusters[cluster] = .init(term: term + Self.migrationTermMargin, outstanding: true,
                                                     maxExpiresIn: Self.leaseDurationRange.upperBound, session: nil)
                }
                stamp = true
            }
            // A database ahead of its record means the record was rolled back.
            for (cluster, term) in storedTerms where term > 0 {
                guard let known = record.clusters[cluster], term <= known.term else { throw LeaseHighWaterError.rolledBack }
            }
            // Missing tables also fail startup. Ordinary startup never creates
            // empty replacements for missing durable state.
            _ = try connection.query("SELECT id, time, action, cluster, node, term FROM events LIMIT 0")
            _ = try connection.query("SELECT cluster, node, name FROM node_names LIMIT 0")
            if created == nil, existing == nil { try highWaterFile.write(record) }
            try database.execute(connection, "PRAGMA enable_checkpoint_on_shutdown")
            // Additive, non-authoritative migrations, only after the checks.
            // They never change lease rows, terms, or restart quarantine.
            try database.execute(connection, "CREATE TABLE IF NOT EXISTS participant_events (id BIGINT PRIMARY KEY, time DOUBLE NOT NULL, kind VARCHAR NOT NULL, cluster VARCHAR NOT NULL, node VARCHAR NOT NULL, node_name VARCHAR NOT NULL, detail VARCHAR NOT NULL)")
            // Databases created before per-service lease lengths granted 30 seconds.
            try database.execute(connection, "ALTER TABLE leases ADD COLUMN IF NOT EXISTS duration DOUBLE DEFAULT 30")
            try database.execute(connection, "ALTER TABLE leases ADD COLUMN IF NOT EXISTS instance VARCHAR DEFAULT ''")
            try database.execute(connection, "ALTER TABLE leases ADD COLUMN IF NOT EXISTS lease_hash VARCHAR DEFAULT ''")
            try database.execute(connection, "CREATE TABLE IF NOT EXISTS authority_meta (key VARCHAR PRIMARY KEY, value VARCHAR NOT NULL)")
            let durations = try connection.query("SELECT duration FROM leases")
            for row in 0..<durations.rowCount where !Self.leaseDurationRange.contains(try durations.number(0, row: row)) {
                throw Self.damagedLease()
            }
            _ = try connection.query("SELECT id, time, kind, cluster, node, node_name, detail FROM participant_events LIMIT 0")
            if stamp {
                _ = try database.query(connection, "INSERT INTO authority_meta VALUES ('highwater_lineage', ?) ON CONFLICT (key) DO UPDATE SET value=excluded.value") {
                    try $0.bind(record.lineage, at: 1)
                }
                try database.execute(connection, "CHECKPOINT")
                try LeaseDatabaseSetup.fullSync(databaseURL)
            }
            return record
        }
        self.database = database
        self.instanceLock = instanceLock
        self.legacyLock = legacyLock
        self.clock = monotonic
        self.highWaterFile = highWaterFile
        self.highWater = record
        // Never clear quarantine on restart: a repeated crash must wait again.
        // Prior-process leases are never marked current. Only services whose
        // record says a grant may be outstanding wait, for the longest such grant.
        let start = monotonic()
        var recovering: [String: Double] = [:]
        for (cluster, value) in record.clusters where value.outstanding && value.maxExpiresIn > 0 {
            recovering[cluster] = start + value.maxExpiresIn
        }
        health = LeaseStoreHealth(clock: monotonic, files: [databaseURL, highWaterFile.url], recovering: recovering)
    }

    public func serviceControls() -> [String: ServiceControl] { highWater.controls ?? [:] }

    @discardableResult
    public func setControl(_ control: ServiceControl, for cluster: String, operationID: UUID) throws -> ServiceControl {
        let previous = highWater.controls?[cluster]
        if let previous, previous.operationID == operationID { return previous }
        guard control.revision == (previous?.revision ?? 0) else { throw ServiceControlError.stale }
        guard control.valid, !cluster.isEmpty, cluster.utf8.count <= 128 else { throw ServiceControlError.invalid }
        var saved = control
        saved.revision += 1
        saved.operationID = operationID
        saved.stoppedThroughTerm = previous?.stoppedThroughTerm ?? 0
        if !saved.running {
            saved.stoppedThroughTerm = max(saved.stoppedThroughTerm, highWater.clusters[cluster]?.term ?? 0)
        }
        var next = highWater
        next.sequence += 1
        if next.controls == nil { next.controls = [:] }
        next.controls?[cluster] = saved
        try highWaterFile.write(next)
        highWater = next
        candidates[cluster]?.requested = nil
        candidates[cluster]?.failedTarget = nil
        candidates[cluster]?.offer = nil
        if var evidence = candidates[cluster] {
            evidence.refreshes.removeAll()
            evidence.checkpoints = evidence.checkpoints.filter { saved.priority.contains($0.key) }
            evidence.reports = evidence.reports.filter { saved.priority.contains($0.key) }
            candidates[cluster] = evidence
        }
        return saved
    }

    func planDeparture(cluster: String, owner: String, leaseID: String) -> String? {
        guard let policy = highWater.controls?[cluster], policy.running,
              relayOwner(cluster: cluster, node: owner, leaseID: leaseID)?.node == owner else { return nil }
        let now = clock()
        let target = policy.priority.first { node in
            guard node != owner, !policy.maintenance.contains(node),
                  let report = candidates[cluster]?.reports[node] else { return false }
            return now - report.received < CandidateReports.freshness
        }
        if let target { candidates[cluster]?.requested = (target, now + 60) }
        return target
    }

    public func failedTransfers() -> [String: String] {
        let now = clock()
        for key in Array(candidates.keys) { candidates[key]?.expireRequest(now: now) }
        return candidates.compactMapValues { $0.failedTarget }
    }

    public func requestTransfer(cluster: String, to node: String, revision: Int64, operationID: UUID = UUID()) throws {
        guard let policy = highWater.controls?[cluster] else { throw ServiceControlError.invalid }
        if operationID == policy.operationID { return }
        guard policy.revision == revision else { throw ServiceControlError.stale }
        let now = clock()
        guard policy.running, currentOwner(cluster, now: now) != node, policy.priority.contains(node), !policy.maintenance.contains(node),
              let report = candidates[cluster]?.reports[node], now - report.received < CandidateReports.freshness else {
            throw ServiceControlError.invalid
        }
        try setControl(policy, for: cluster, operationID: operationID)
        candidates[cluster, default: .init()].requested = (node, now + 60)
    }

    func relayOwner(cluster: String, node: String, leaseID: String?) -> (node: String, term: Int64)? {
        let now = clock()
        guard let owner = currentOwner(cluster, now: now), let record = highWater.clusters[cluster],
              let session = record.session, session.instance != nil, health.recoveryDeadline(cluster) <= now,
              highWater.controls?[cluster]?.running != false, record.term > (highWater.controls?[cluster]?.stoppedThroughTerm ?? 0)
        else { return nil }
        if owner == node {
            guard let leaseID, session.leaseHash == LeaseHighWater.hash(leaseID) else { return nil }
        }
        return (owner, record.term)
    }

    private func currentOwner(_ cluster: String, now: Double) -> String? {
        guard (epochExpiry[cluster] ?? 0) > now, let known = highWater.clusters[cluster], known.outstanding else { return nil }
        return known.session?.owner
    }

    /// Read-only projection for authenticated service discovery. No writes or selection.
    func standbyEvidence(for service: WitnessServiceCredential, lease: LeaseStatus?,
                         presence: [ParticipantObservation], reports: [OperationalStatusObservation],
                         elapsed: Double) -> WitnessServiceDescription.StandbyEvidence? {
        let cluster = service.clusterID
        let now = clock()
        guard let control = highWater.controls?[cluster], control.running,
              let lease, currentOwner(cluster, now: now) == lease.ownerNodeID,
              highWater.clusters[cluster]?.term == lease.term, lease.term > control.stoppedThroughTerm,
              health.recoveryDeadline(cluster) <= now else { return nil }
        var ttl = min(30, lease.remainingSeconds) - elapsed
        var ready = 0
        let paired = Set(service.nodeTokens.map(\.nodeID))
        for node in control.priority where node != lease.ownerNodeID && paired.contains(node) && !control.maintenance.contains(node) {
            guard let candidate = candidates[cluster]?.reports[node],
                  let heartbeat = presence.first(where: { $0.nodeID == node && $0.clusterID == cluster }),
                  heartbeat.role == .standby, heartbeat.fresh, heartbeat.sessionEnding != true,
                  let report = reports.first(where: { $0.nodeID == node && $0.clusterID == cluster }),
                  report.fresh, report.state == .ready else { continue }
            var checkpointWindow = Double.infinity
            if service.maximumCheckpointAgeSeconds > 0 {
                guard let receipt = candidates[cluster]?.checkpoints[node], receipt.term == lease.term else { continue }
                checkpointWindow = Double(service.maximumCheckpointAgeSeconds) - (now - receipt.began)
            }
            let remaining = min(checkpointWindow, CandidateReports.freshness - (now - candidate.received),
                                ParticipantPresence.freshSeconds - heartbeat.ageSeconds,
                                OperationalStatusRegistry.freshSeconds - report.ageSeconds) - elapsed
            guard remaining > 0 else { continue }
            ttl = min(ttl, remaining)
            ready += 1
        }
        guard ttl > 0 else { return nil }
        return .init(automaticFailover: control.automaticFailover, readyCount: ready, validForSeconds: ttl)
    }

    public struct CandidateObservation: Sendable {
        public let age: Double
        public let validForSeconds: Double
        public let ready: Bool
    }

    /// Last contact remains useful after eligibility has expired. Per-node
    /// memory stays bounded by the service enrollment limit.
    public func candidateObservations() -> [String: [String: CandidateObservation]] {
        let now = clock()
        return candidates.mapValues { evidence in
            var observations = [String: CandidateObservation]()
            for (node, time) in evidence.lastContact {
                let age = max(0, now - time)
                let validity = max(0, CandidateReports.freshness - age)
                let ready = evidence.reports[node].map { now - $0.received < CandidateReports.freshness } ?? false
                observations[node] = CandidateObservation(age: age, validForSeconds: validity, ready: ready && validity > 0)
            }
            return observations
        }
    }

    public func candidateStatus() -> [String: [String: Bool]] {
        candidateObservations().mapValues { $0.compactMapValues { $0.validForSeconds > 0 ? $0.ready : nil } }
    }

    public func checkpointAges() -> [String: [String: Double]] {
        let now = clock()
        var ages = [String: [String: Double]]()
        for (cluster, evidence) in candidates where currentOwner(cluster, now: now) != nil {
            for (node, receipt) in evidence.checkpoints where receipt.term == highWater.clusters[cluster]?.term {
                ages[cluster, default: [:]][node] = max(0, now - receipt.began)
            }
        }
        return ages
    }

    func observeRelayRefresh(_ event: ServiceRelay.Refresh, cluster: String, node: String, owner: String, term: Int64) {
        let now = clock()
        guard currentOwner(cluster, now: now) == owner, owner != node, highWater.clusters[cluster]?.term == term,
              let policy = highWater.controls?[cluster], policy.running, policy.priority.contains(node) else { return }
        if case .acknowledged(let id, let age) = event, candidates[cluster]?.checkpoints[node]?.id != id {
            candidates[cluster, default: .init()].checkpoints[node] = (id, term, now - age)
        }
        guard policy.automaticFailback, policy.priority.first == node, !policy.maintenance.contains(node) else { return }
        switch event {
        case .downloaded(let id):
            candidates[cluster]?.downloaded(node: node, transfer: id, term: term, now: now)
        case .acknowledged(let id, _):
            candidates[cluster]?.acknowledged(node: node, transfer: id, term: term, now: now)
        }
    }

    public func forgetCandidate(cluster: String, node: String) {
        candidates[cluster]?.checkpoints[node] = nil
        candidates[cluster]?.refreshes[node] = nil
        candidates[cluster]?.reports[node] = nil
        candidates[cluster]?.lastContact[node] = nil
        if candidates[cluster]?.requested?.node == node {
            candidates[cluster]?.failedTarget = node
            candidates[cluster]?.requested = nil
        }
    }

    func reportCandidate(cluster: String, node: String, instance: String, ready: Bool) -> ServiceDecision? {
        let now = clock()
        let policy = highWater.controls?[cluster]
        let limit = WitnessServiceCredential.maxNodeTokens
        if candidates[cluster] != nil || candidates.count < 256,
           candidates[cluster]?.lastContact[node] != nil || (candidates[cluster]?.lastContact.count ?? 0) < limit {
            candidates[cluster, default: .init()].update(node: node, instance: instance, ready: ready, now: now)
        }
        guard let policy else { return nil }
        return candidates[cluster, default: .init()].select(policy, owner: currentOwner(cluster, now: now), now: now)
    }

    public func leaseProtocols() -> [String: [String: Bool]] { protocols }

    private func recordProtocol(_ request: LeaseRequest) {
        let nodes = protocols[request.clusterID]
        guard nodes != nil || protocols.count < 256 else { return }
        guard nodes?[request.nodeID] != nil || (nodes?.count ?? 0) < 256 else { return }
        protocols[request.clusterID, default: [:]][request.nodeID] = request.usesSession
    }

    public func apply(_ action: LeaseAction, request: LeaseRequest,
                      leaseDuration duration: Double = LeaseStore.leaseDuration,
                      requireSessions: Bool = false, paired: Bool = false) -> LeaseReply {
        guard Self.leaseDurationRange.contains(duration), !request.clusterID.isEmpty, request.clusterID.utf8.count <= 128,
              !request.nodeID.isEmpty, request.nodeID.utf8.count <= 128,
              request.term >= 0, request.term < (1 << 62),
              !request.usesSession || request.hasValidSession else {
            return .error("invalid_request", status: 400)
        }
        // Checked before any lease state is read, so a legacy request can
        // neither observe, create, extend nor release any session.
        recordProtocol(request)
        if requireSessions, !request.usesSession { return .error("lease_session_required", status: 403) }
        // A request whose connection already closed must not change ownership.
        guard !Task.isCancelled else { return .error("request_cancelled", status: 503) }
        let now = clock()
        let cluster = request.clusterID
        if let policy = highWater.controls?[cluster], action != .release {
            guard policy.running else { return .error("service_stopped", status: 403) }
            guard paired, request.usesSession, policy.priority.contains(request.nodeID),
                  !policy.maintenance.contains(request.nodeID) else { return .error("ineligible_instance", status: 403) }
            if action == .renew {
                guard request.term > policy.stoppedThroughTerm else { return .error("ownership_expired_or_changed", status: 409) }
            } else {
                let owner = currentOwner(cluster, now: now)
                let choice = candidates[cluster, default: .init()].select(policy, owner: owner, now: now)
                guard choice.selectedNodeID == request.nodeID,
                      candidates[cluster]?.reports[request.nodeID]?.instance == request.instanceID,
                      owner == nil || (highWater.clusters[cluster]?.term ?? 0) > policy.stoppedThroughTerm else {
                    return .error("ownership_held", status: 409)
                }
            }
        }
        let leaseHash = request.leaseID.map(LeaseHighWater.hash)
        if health.recoveryDeadline(cluster) > now {
            return resume(action, request: request, leaseHash: leaseHash, duration: duration, now: now)
        }
        do {
            return try database.open { connection in
                try database.execute(connection, "BEGIN TRANSACTION")
                do {
                    let previous = try readLease(connection, clusterID: cluster)
                    let live = previous.map { $0.epochIsCurrent && $0.expiry > now && !$0.owner.isEmpty } ?? false
                    let same = previous.map { Self.sameSession($0, request, leaseHash) } ?? false
                    let floor = max(previous?.term ?? 0, highWater.clusters[cluster]?.term ?? 0)
                    let reply: LeaseReply
                    let committedExpiry: Double
                    var endingLeaseHash: String?
                    switch action {
                    case .acquire:
                        if live, let previous {
                            guard same, request.usesSession || request.term <= previous.term else {
                                try database.execute(connection, "ROLLBACK")
                                if previous.owner == request.nodeID { recordDuplicate(request, holder: previous) }
                                return .error("ownership_held", status: 409)
                            }
                            // A retry from the holder of this session (its response was lost).
                            committedExpiry = previous.expiry
                            reply = try .grant(LeaseGrant(ownerNodeID: previous.owner, term: previous.term,
                                                        expiresInSeconds: previous.expiry - now,
                                                        leaseSessions: request.usesSession ? true : nil))
                        } else if request.usesSession, same || leaseHash.map({ endedSessions[cluster]?.contains($0) == true }) == true {
                            // A session gets one grant. Once it expired or was released,
                            // its secret never acquires again: a node whose responses
                            // are lost cannot keep recapturing each expiry (CH-01), and a
                            // delayed acquire cannot revive a released session.
                            try database.execute(connection, "ROLLBACK")
                            return .error("lease_session_ended", status: 409)
                        } else {
                            // Prevent a single compromised or buggy node from jumping the fencing
                            // term near (1 << 62) and permanently exhausting the cluster's term space.
                            guard request.term <= floor + 100 else {
                                try database.execute(connection, "ROLLBACK")
                                return .error("invalid_request", status: 400)
                            }
                            guard max(floor, request.term) < (1 << 62) - 1 else {
                                try database.execute(connection, "ROLLBACK")
                                return .error("authority_term_exhausted", status: 503)
                            }
                            let term = max(floor, request.term) + 1
                            // Durable before acknowledgement, and before DuckDB: the
                            // record alone decides terms and quarantine after a restart.
                            let session = LeaseHighWater.Session(owner: request.nodeID, instance: request.instanceID,
                                                                 leaseHash: leaseHash)
                            guard writeHighWater(cluster, .init(term: term, outstanding: true, maxExpiresIn: duration,
                                                                session: session), now: now) else {
                                try database.execute(connection, "ROLLBACK")
                                return .error("authority_unavailable", status: 503)
                            }
                            try writeLease(connection, clusterID: cluster, owner: request.nodeID, term: term,
                                           expiry: now + duration, duration: duration,
                                           instance: request.instanceID ?? "", leaseHash: leaseHash ?? "")
                            try log(connection, action: "Acquired", request: request, term: term)
                            endingLeaseHash = previous?.leaseHash
                            committedExpiry = now + duration
                            reply = try .grant(LeaseGrant(ownerNodeID: request.nodeID, term: term, expiresInSeconds: duration,
                                                        leaseSessions: request.usesSession ? true : nil))
                        }
                    case .renew, .release:
                        guard live, let previous, same, previous.term == request.term else {
                            try database.execute(connection, "ROLLBACK")
                            return .error("ownership_expired_or_changed", status: 409)
                        }
                        if action == .release {
                            try writeLease(connection, clusterID: cluster, owner: "", term: request.term,
                                           expiry: 0, duration: duration, instance: "", leaseHash: "")
                            try log(connection, action: "Released", request: request, term: request.term)
                            endingLeaseHash = leaseHash
                            committedExpiry = 0
                            reply = .released
                        } else {
                            // A lost renewal response leaves the owner trusting its
                            // earlier grant. Never shorten that outstanding permission
                            // when the operator reduces the configured lease length.
                            let remaining = max(duration, previous.expiry - now)
                            if let known = highWater.clusters[cluster], remaining > known.maxExpiresIn {
                                var raised = known
                                raised.maxExpiresIn = remaining
                                guard writeHighWater(cluster, raised, now: now) else {
                                    try database.execute(connection, "ROLLBACK")
                                    return .error("authority_unavailable", status: 503)
                                }
                            }
                            try writeLease(connection, clusterID: cluster, owner: request.nodeID, term: request.term,
                                           expiry: now + remaining, duration: remaining,
                                           instance: previous.instance, leaseHash: previous.leaseHash)
                            committedExpiry = now + remaining
                            reply = try .grant(LeaseGrant(ownerNodeID: request.nodeID, term: request.term,
                                                        expiresInSeconds: remaining,
                                                        leaseSessions: request.usesSession ? true : nil))
                        }
                    }
                    try writeNodeName(connection, request: request)
                    try database.execute(connection, "COMMIT")
                    // Other services use epochExpiry to retire outstanding grants.
                    // A rolled-back release must leave the original grant intact.
                    currentClusters.insert(cluster)
                    if action == .acquire, !live, highWater.controls?[cluster] != nil {
                        if let target = candidates[cluster]?.requested?.node, target != request.nodeID {
                            candidates[cluster]?.failedTarget = target
                        } else if candidates[cluster]?.failedTarget == request.nodeID {
                            candidates[cluster]?.failedTarget = nil
                        }
                        candidates[cluster]?.requested = nil
                        candidates[cluster]?.offer = nil
                        candidates[cluster]?.refreshes.removeAll()
                        candidates[cluster]?.checkpoints.removeAll()
                        candidates[cluster]?.lastGrant = now
                    }
                    epochExpiry[cluster] = committedExpiry
                    if let endingLeaseHash { endSession(cluster, endingLeaseHash) }
                    health.confirmed(write: true)
                    if action == .release { recordQuiescent(cluster, term: request.term, now: now) }
                    #if DEBUG
                    if let grantObserver, action != .release,
                       let grant = try? JSONDecoder().decode(LeaseGrant.self, from: reply.body) {
                        grantObserver(cluster, action, grant, now, committedExpiry)
                    }
                    #endif
                    return reply
                } catch {
                    try? database.execute(connection, "ROLLBACK")
                    throw error
                }
            }
        } catch {
            health.failed()
            return .error("authority_unavailable", status: 503)
        }
    }

    /// During restart quarantine, only the one session that may still be
    /// outstanding (the last granted, identified by its secret) may continue,
    /// as a renew, or end it, as a release. Anything else waits.
    private func resume(_ action: LeaseAction, request: LeaseRequest, leaseHash: String?,
                        duration: Double, now: Double) -> LeaseReply {
        let cluster = request.clusterID
        guard action != .acquire, request.usesSession, let known = highWater.clusters[cluster], known.outstanding,
              let session = known.session, session.owner == request.nodeID, session.instance == request.instanceID,
              let leaseHash, session.leaseHash == leaseHash, known.term == request.term else {
            return .error("authority_recovering", status: 503)
        }
        // Never shorter than any permission this session may already hold.
        let expiresIn = max(duration, known.maxExpiresIn)
        if expiresIn > known.maxExpiresIn {
            var raised = known
            raised.maxExpiresIn = expiresIn
            guard writeHighWater(cluster, raised, now: now) else { return .error("authority_unavailable", status: 503) }
        }
        do {
            try database.open { connection in
                try database.execute(connection, "BEGIN TRANSACTION")
                do {
                    if action == .renew {
                        try writeLease(connection, clusterID: cluster, owner: request.nodeID, term: request.term,
                                       expiry: now + expiresIn, duration: expiresIn,
                                       instance: request.instanceID ?? "", leaseHash: leaseHash)
                        try log(connection, action: "Resumed", request: request, term: request.term)
                    } else {
                        try writeLease(connection, clusterID: cluster, owner: "", term: request.term,
                                       expiry: 0, duration: duration, instance: "", leaseHash: "")
                        try log(connection, action: "Released", request: request, term: request.term)
                    }
                    try writeNodeName(connection, request: request)
                    try database.execute(connection, "COMMIT")
                } catch {
                    try? database.execute(connection, "ROLLBACK")
                    throw error
                }
            }
        } catch {
            health.failed()
            return .error("authority_unavailable", status: 503)
        }
        currentClusters.insert(cluster)
        health.confirmed(write: true)
        // The only grant that could be outstanding is now this epoch's, or released.
        health.endRecovery(cluster)
        if action == .release {
            endSession(cluster, leaseHash)
            epochExpiry[cluster] = 0
            recordQuiescent(cluster, term: request.term, now: now)
            return .released
        }
        epochExpiry[cluster] = now + expiresIn
        let grant = LeaseGrant(ownerNodeID: request.nodeID, term: request.term,
                               expiresInSeconds: expiresIn, leaseSessions: true)
        #if DEBUG
        grantObserver?(cluster, action, grant, now, now + expiresIn)
        #endif
        return (try? .grant(grant))
            ?? .error("authority_unavailable", status: 503)
    }

    /// A request belongs to the stored session only if it uses the same
    /// protocol: legacy requests never match a session-protocol lease.
    private static func sameSession(_ stored: StoredLease, _ request: LeaseRequest, _ leaseHash: String?) -> Bool {
        guard stored.owner == request.nodeID else { return false }
        if request.usesSession {
            return !stored.leaseHash.isEmpty && stored.instance == request.instanceID && stored.leaseHash == leaseHash
        }
        return stored.leaseHash.isEmpty
    }

    /// Writes the record with `cluster` set to `value`. Services whose possible
    /// grants have all ended are marked not outstanding, so a later restart does
    /// not quarantine them. Returns false (and nothing changes) if the write fails.
    private func writeHighWater(_ cluster: String, _ value: LeaseHighWater.Cluster, now: Double) -> Bool {
        var next = highWater
        next.sequence += 1
        for (other, var known) in next.clusters where other != cluster && known.outstanding {
            if health.recoveryDeadline(other) <= now, (epochExpiry[other] ?? 0) <= now {
                known.outstanding = false
                known.session = nil
                next.clusters[other] = known
            }
        }
        next.clusters[cluster] = value
        do {
            try highWaterFile.write(next)
            highWater = next
            return true
        } catch {
            health.failed()
            return false
        }
    }

    /// After a durable release by the session holder, nothing is outstanding.
    /// If this write fails the record still says outstanding, which only costs a
    /// quarantine after the next restart.
    private func recordQuiescent(_ cluster: String, term: Int64, now: Double) {
        guard var known = highWater.clusters[cluster], known.term == term else { return }
        known.outstanding = false
        known.session = nil
        _ = writeHighWater(cluster, known, now: now)
    }

    /// One history entry per (service, node, instance) per process when another
    /// process claims a node that is already live: a duplicate installation, a
    /// cloned Mac, or a restart while the earlier process may still be running.
    private func recordDuplicate(_ request: LeaseRequest, holder: StoredLease) {
        let key = request.clusterID + "\u{1F}" + request.nodeID + "\u{1F}" + (request.instanceID ?? "legacy")
        guard holder.instance != (request.instanceID ?? ""), reportedDuplicates.count < 1024,
              reportedDuplicates.insert(key).inserted else { return }
        try? database.open { connection in
            try log(connection, action: "DuplicateInstance", request: request, term: holder.term)
        }
    }

    /// A bounded read that keeps `/health` truthful while no lease traffic is
    /// writing. It never clears a write failure; only a later commit does.
    public func probeStorage() {
        do {
            _ = try database.open { try $0.query("SELECT count(*) FROM leases") }
            guard highWaterFile.exists else { health.failed(); return }
            health.confirmed(write: false)
        } catch { health.failed() }
    }

    public func snapshot() throws -> WitnessSnapshot {
        let now = clock()
        return try database.open { connection in
            let result = try connection.query("SELECT l.cluster, l.owner, l.term, l.expires, n.name FROM leases l LEFT JOIN node_names n ON n.cluster=l.cluster AND n.node=l.owner ORDER BY l.cluster")
            var leases: [LeaseStatus] = []
            for row in 0..<result.rowCount {
                let cluster = try result.string(0, row: row)
                let term = try result.integer(2, row: row), expiry = try result.number(3, row: row)
                try validateStoredTerm(term, expiry: expiry)
                leases.append(LeaseStatus(clusterID: cluster, ownerNodeID: try result.string(1, row: row), term: term,
                    remainingSeconds: currentClusters.contains(cluster) ? max(0, expiry - now) : 0,
                    ownerNodeName: WitnessNodeName.normalized(result[4].cast(to: String.self)[row])))
            }
            // The newest events per service, so a busy service cannot hide others.
            let history = try connection.query("SELECT e.id, e.time, e.action, e.node, e.term, n.name, e.cluster FROM (SELECT *, row_number() OVER (PARTITION BY cluster ORDER BY id DESC) AS position FROM events) e LEFT JOIN node_names n ON n.cluster=e.cluster AND n.node=e.node WHERE e.position <= \(Self.eventsShownPerService) ORDER BY e.id DESC")
            var events: [WitnessEvent] = []
            for row in 0..<history.rowCount {
                events.append(WitnessEvent(clusterID: try history.string(6, row: row), id: try history.integer(0, row: row),
                    time: Date(timeIntervalSince1970: try history.number(1, row: row)),
                    action: try history.string(2, row: row), nodeID: try history.string(3, row: row),
                    term: try history.integer(4, row: row), nodeName: WitnessNodeName.normalized(history[5].cast(to: String.self)[row])))
            }
            let participantRows = try connection.query("SELECT id, time, kind, cluster, node, node_name, detail FROM (SELECT *, row_number() OVER (PARTITION BY cluster ORDER BY id DESC) AS position FROM participant_events) activity WHERE position <= \(Self.eventsShownPerService) ORDER BY id DESC")
            var participantActivity: [ParticipantActivityRecord] = []
            for row in 0..<participantRows.rowCount {
                participantActivity.append(ParticipantActivityRecord(
                    id: try participantRows.integer(0, row: row), clusterID: try participantRows.string(3, row: row),
                    nodeID: try participantRows.string(4, row: row), nodeName: try participantRows.string(5, row: row),
                    time: Date(timeIntervalSince1970: try participantRows.number(1, row: row)),
                    kind: try participantRows.string(2, row: row), detail: try participantRows.string(6, row: row)))
            }
            return WitnessSnapshot(recoverySeconds: health.maxRecoverySeconds(), leases: leases,
                                   events: events, participantActivity: participantActivity)
        }
    }

    // One entry per service in the existing bounded high-water catalogue. Only a fast
    // path for duplicate acknowledgements. The journal survives authority restarts.
    private var confirmedTerms: [String: Int64] = [:]

    /// Diagnostic only. Validate and record in one actor turn without renewing,
    /// selecting, consuming a candidate report or changing the service policy.
    func recordApplicationReady(_ report: LeaseRequest) throws -> Bool {
        let cluster = report.clusterID
        guard report.hasValidSession,
              let owner = relayOwner(cluster: cluster, node: report.nodeID, leaseID: report.leaseID),
              owner.node == report.nodeID, owner.term == report.term,
              highWater.clusters[cluster]?.session?.instance == report.instanceID else { return false }
        if confirmedTerms[cluster] == report.term { return true }
        let detail = ParticipantActivityRecord.confirmationDetail(report.term)
        let recorded = try database.open { connection in
            try database.query(connection, """
                SELECT COUNT(*) FROM participant_events
                WHERE cluster=? AND node=? AND kind='applicationReady' AND detail=?
                """) {
                try $0.bind(cluster, at: 1)
                try $0.bind(report.nodeID, at: 2)
                try $0.bind(detail, at: 3)
            }.integer(0) > 0
        }
        if !recorded {
            _ = try insertParticipantActivity(clusterID: cluster, nodeID: report.nodeID,
                nodeName: WitnessNodeName.normalized(report.nodeName) ?? report.nodeID,
                kind: "applicationReady", detail: detail, at: Foundation.Date())
        }
        confirmedTerms[cluster] = report.term
        return true
    }

    /// Persist a participant transition as informational history. This API
    /// enforces bounds even though the caller uses report-derived identifiers.
    public func recordParticipantActivity(clusterID: String, nodeID: String, nodeName: String,
                                          kind: String, detail: String, at date: Foundation.Date = Foundation.Date()) throws -> ParticipantActivityRecord {
        guard kind != "applicationReady" else { throw WitnessError.invalidConfiguration }
        return try insertParticipantActivity(clusterID: clusterID, nodeID: nodeID, nodeName: nodeName,
                                             kind: kind, detail: detail, at: date)
    }

    private func insertParticipantActivity(clusterID: String, nodeID: String, nodeName: String,
                                           kind: String, detail: String, at date: Foundation.Date) throws -> ParticipantActivityRecord {
        let allowedKinds: Set<String> = ["applicationReady", "onBattery", "lowBattery", "powerRestored", "sessionEnding",
                                         "operationalReady", "operationalSynchronizing", "operationalOutdated",
                                         "operationalDegraded", "operationalUnknown", "operationalUnavailable",
                                         "failoverProtectionImpaired", "failoverProtectionRestored"]
        guard !clusterID.isEmpty, clusterID.utf8.count <= 128,
              !nodeID.isEmpty, nodeID.utf8.count <= 128,
              allowedKinds.contains(kind), date.timeIntervalSince1970.isFinite,
              let safeName = WitnessNodeName.normalized(nodeName),
              !detail.isEmpty, detail.utf8.count <= 1024,
              detail.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw WitnessError.invalidConfiguration
        }
        return try database.open { connection in
            let nextID = try connection.query("SELECT COALESCE(MAX(id), 0)+1 FROM participant_events").integer(0)
            _ = try database.query(connection, "INSERT INTO participant_events VALUES (?, ?, ?, ?, ?, ?, ?)") {
                try $0.bind(nextID, at: 1)
                try $0.bind(date.timeIntervalSince1970, at: 2); try $0.bind(kind, at: 3)
                try $0.bind(clusterID, at: 4); try $0.bind(nodeID, at: 5)
                try $0.bind(safeName, at: 6); try $0.bind(detail, at: 7)
            }
            _ = try database.query(connection, "DELETE FROM participant_events WHERE cluster=? AND id NOT IN (SELECT id FROM participant_events WHERE cluster=? ORDER BY id DESC LIMIT \(Self.participantEventsKeptPerService))") {
                try $0.bind(clusterID, at: 1); try $0.bind(clusterID, at: 2)
            }
            return ParticipantActivityRecord(id: nextID, clusterID: clusterID, nodeID: nodeID,
                nodeName: safeName, time: date, kind: kind, detail: detail)
        }
    }

    /// One service's current lease and the authority's recovery state, for
    /// `GET /v1/service`. Ownership from a previous process is never reported live.
    public func status(for clusterID: String) throws -> (lease: LeaseStatus?, recoverySeconds: Double) {
        let now = clock()
        return try database.open { connection in
            let recovery = health.recoverySeconds(clusterID)
            let known = highWater.clusters[clusterID]?.term ?? 0
            // A restored database may omit a later grant. A managed client
            // must never interpret this as an unused service and bootstrap.
            guard let stored = try readLease(connection, clusterID: clusterID), stored.term >= known else {
                guard known > 0 else { return (nil, recovery) }
                return (LeaseStatus(clusterID: clusterID, ownerNodeID: "", term: known, remainingSeconds: 0), recovery)
            }
            let live = stored.epochIsCurrent && stored.expiry > now && !stored.owner.isEmpty
            return (LeaseStatus(clusterID: clusterID, ownerNodeID: live ? stored.owner : "", term: stored.term,
                                remainingSeconds: live ? stored.expiry - now : 0), recovery)
        }
    }

    /// A consistent, secret-free copy of terms, history and reported names.
    public func makeSnapshot() throws -> LeaseSnapshot {
        try database.open { connection in
            let leaseRows = try connection.query("SELECT cluster, owner, term, expires FROM leases")
            var leases: [LeaseSnapshot.Lease] = []
            for row in 0..<leaseRows.rowCount {
                let term = try leaseRows.integer(2, row: row), cluster = try leaseRows.string(0, row: row)
                try validateStoredTerm(term, expiry: try leaseRows.number(3, row: row))
                // A backup must never carry a term below one already granted.
                leases.append(.init(clusterID: cluster, ownerNodeID: try leaseRows.string(1, row: row),
                                    term: max(term, highWater.clusters[cluster]?.term ?? 0)))
            }
            // A portable restore has no local high-water record to fill in missing rows.
            let storedClusters = Set(leases.map(\.clusterID))
            for (cluster, known) in highWater.clusters where !storedClusters.contains(cluster) {
                leases.append(.init(clusterID: cluster, ownerNodeID: "", term: known.term))
            }
            leases.sort { $0.clusterID < $1.clusterID }
            let eventRows = try connection.query("SELECT id, time, action, cluster, node, term FROM events ORDER BY id")
            var events: [LeaseSnapshot.Event] = []
            for row in 0..<eventRows.rowCount {
                events.append(.init(id: try eventRows.integer(0, row: row),
                                    time: Date(timeIntervalSince1970: try eventRows.number(1, row: row)),
                                    action: try eventRows.string(2, row: row), clusterID: try eventRows.string(3, row: row),
                                    nodeID: try eventRows.string(4, row: row), term: try eventRows.integer(5, row: row)))
            }
            let nameRows = try connection.query("SELECT cluster, node, name FROM node_names ORDER BY cluster, node")
            var names: [LeaseSnapshot.NodeName] = []
            for row in 0..<nameRows.rowCount {
                names.append(.init(clusterID: try nameRows.string(0, row: row), nodeID: try nameRows.string(1, row: row),
                                   name: try nameRows.string(2, row: row)))
            }
            let participantRows = try connection.query("SELECT id, time, kind, cluster, node, node_name, detail FROM participant_events ORDER BY id")
            var participantEvents: [LeaseSnapshot.ParticipantEvent] = []
            for row in 0..<participantRows.rowCount {
                participantEvents.append(.init(id: try participantRows.integer(0, row: row),
                    time: Date(timeIntervalSince1970: try participantRows.number(1, row: row)),
                    kind: try participantRows.string(2, row: row), clusterID: try participantRows.string(3, row: row),
                    nodeID: try participantRows.string(4, row: row), nodeName: try participantRows.string(5, row: row),
                    detail: try participantRows.string(6, row: row)))
            }
            let snapshot = LeaseSnapshot(createdAt: Date(), leases: leases, events: events, nodeNames: names,
                                         participantEvents: participantEvents, controls: highWater.controls)
            try snapshot.validate()
            return snapshot
        }
    }

    /// Checkpoints and returns every stored term, for a restore that is about to
    /// replace this database. Call only after the listener has stopped.
    public func checkpointedTerms() throws -> [String: Int64] {
        try database.open { connection in
            try database.execute(connection, "CHECKPOINT")
            let result = try connection.query("SELECT cluster, term FROM leases")
            var terms: [String: Int64] = [:]
            for row in 0..<result.rowCount {
                let term = try result.integer(1, row: row)
                guard LeaseDatabaseSetup.validTerm(term) else { throw Self.damagedLease() }
                terms[try result.string(0, row: row)] = term
            }
            for (cluster, known) in highWater.clusters { terms[cluster] = max(terms[cluster] ?? 0, known.term) }
            return terms
        }
    }

    #if DEBUG
    /// Test-only fault injection uses the same connection, rather than opening a
    /// second DuckDB instance on a file owned by the running authority.
    func executeStorageSQL(_ sql: String) throws {
        try database.open { try database.execute($0, sql) }
    }
    #endif

    private struct StoredLease {
        let owner: String
        let term: Int64
        let expiry: Double
        let epochIsCurrent: Bool
        let instance: String
        let leaseHash: String
    }

    private func readLease(_ connection: Connection, clusterID: String) throws -> StoredLease? {
        let result = try database.query(connection, "SELECT owner, term, expires, COALESCE(instance, ''), COALESCE(lease_hash, '') FROM leases WHERE cluster=?") {
            try $0.bind(clusterID, at: 1)
        }
        guard result.rowCount > 0 else { return nil }
        let term = try result.integer(1), expiry = try result.number(2)
        try validateStoredTerm(term, expiry: expiry)
        return StoredLease(owner: try result.string(0), term: term, expiry: expiry,
                           epochIsCurrent: currentClusters.contains(clusterID),
                           instance: try result.string(3), leaseHash: try result.string(4))
    }

    private func validateStoredTerm(_ term: Int64, expiry: Double) throws {
        guard LeaseDatabaseSetup.validTerm(term), expiry.isFinite, expiry >= 0 else { throw Self.damagedLease() }
    }

    private static func damagedLease() -> WitnessError {
        .database("The stored ownership term, expiry or duration is damaged; no fresh authority will be created.")
    }

    private func writeLease(_ connection: Connection, clusterID: String, owner: String, term: Int64,
                            expiry: Double, duration: Double, instance: String, leaseHash: String) throws {
        _ = try database.query(connection, "INSERT INTO leases (cluster, owner, term, expires, duration, instance, lease_hash) VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT (cluster) DO UPDATE SET owner=excluded.owner, term=excluded.term, expires=excluded.expires, duration=excluded.duration, instance=excluded.instance, lease_hash=excluded.lease_hash") {
            try $0.bind(clusterID, at: 1); try $0.bind(owner, at: 2)
            try $0.bind(term, at: 3); try $0.bind(expiry, at: 4); try $0.bind(duration, at: 5)
            try $0.bind(instance, at: 6); try $0.bind(leaseHash, at: 7)
        }
    }

    private func log(_ connection: Connection, action: String, request: LeaseRequest, term: Int64) throws {
        _ = try database.query(connection, "INSERT INTO events SELECT COALESCE(MAX(id), 0)+1, ?, ?, ?, ?, ? FROM events") {
            try $0.bind(Date().timeIntervalSince1970, at: 1); try $0.bind(action, at: 2)
            try $0.bind(request.clusterID, at: 3); try $0.bind(request.nodeID, at: 4); try $0.bind(term, at: 5)
        }
        _ = try database.query(connection, "DELETE FROM events WHERE cluster=? AND id NOT IN (SELECT id FROM events WHERE cluster=? ORDER BY id DESC LIMIT \(Self.eventsKeptPerService))") {
            try $0.bind(request.clusterID, at: 1); try $0.bind(request.clusterID, at: 2)
        }
    }

    private func writeNodeName(_ connection: Connection, request: LeaseRequest) throws {
        if let name = WitnessNodeName.normalized(request.nodeName) {
            _ = try database.query(connection, "INSERT INTO node_names VALUES (?, ?, ?) ON CONFLICT (cluster, node) DO UPDATE SET name=excluded.name WHERE node_names.name != excluded.name") {
                try $0.bind(request.clusterID, at: 1); try $0.bind(request.nodeID, at: 2); try $0.bind(name, at: 3)
            }
        }
        try database.execute(connection, "DELETE FROM node_names WHERE NOT EXISTS (SELECT 1 FROM leases WHERE leases.cluster=node_names.cluster AND leases.owner=node_names.node) AND NOT EXISTS (SELECT 1 FROM events WHERE events.cluster=node_names.cluster AND events.node=node_names.node)")
    }
}
