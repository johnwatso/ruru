import AppKit
import WitnessKit

/// The shared tokens and rotation bookkeeping are accessible only in this file.
@MainActor
final class AppCredentialState {
    fileprivate var sharedTokens: [String: String] = [:]
    fileprivate var rotationInFlight = false
    fileprivate var lastNodeRotation: [String: Date] = [:]
}

extension WitnessAppModel {
    // MARK: Startup and recovery

    func loadCredentials() throws {
        for service in configuration.guardedServices {
            credentialState.sharedTokens[service.clusterID] = try WitnessKeychain.loadOrCreate(account: service.keychainAccount)
        }
        publishPairedNodes(try loadNodeTokens())
        publishPreviousServiceTokens(Self.liveServiceTokens(try loadPreviousServiceTokens(), current: credentialState.sharedTokens))
        publishPairedNodes(Self.liveNodeTokens(pairedNodes))
    }

    func migrateCredentialIndexes() throws {
        _ = try loadNodeTokens()
        _ = try loadPreviousServiceTokens()
    }

    func restoreCredentials(for imported: WitnessConfiguration) throws {
        publishPairedNodes(Self.liveNodeTokens(try loadNodeTokens()))
        credentialState.sharedTokens = [:]
        for service in imported.guardedServices {
            credentialState.sharedTokens[service.clusterID] = try WitnessKeychain.loadOrCreate(account: service.keychainAccount)
        }
        publishPreviousServiceTokens(Self.liveServiceTokens(try loadPreviousServiceTokens(), current: credentialState.sharedTokens))
    }

    func provisionReplacementKeys(for saved: WitnessConfiguration) throws {
        var tokens: [String: String] = [:]
        for service in saved.guardedServices {
            let token = try WitnessKeychain.randomToken()
            try WitnessKeychain.save(token, account: service.keychainAccount)
            tokens[service.clusterID] = token
        }
        try WitnessStorage.save(saved)
        publishConfiguration(saved)
        credentialState.sharedTokens = tokens
    }

    // MARK: Listener admission

    func makeListener(store: LeaseStore) throws -> WitnessHTTPServer {
        for service in configuration.guardedServices where credentialState.sharedTokens[service.clusterID] == nil {
            credentialState.sharedTokens[service.clusterID] = try WitnessKeychain.loadOrCreate(account: service.keychainAccount)
        }
        let appBundle = Bundle.main
        let authorityVersion = appBundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let authorityBuild = appBundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return try WitnessHTTPServer(store: store, services: accessCredentials(), catalogue: catalogue, pairing: pairing,
                                     participants: participants, operationalStatus: operationalStatus,
                                     authorityVersion: authorityVersion, authorityBuild: authorityBuild,
                                     heartbeats: inbox, credentialRotator: { [weak self] cluster, node, usedPrevious in
                                         await self?.rotateCredential(clusterID: cluster, nodeID: node, usedPrevious: usedPrevious) ?? .failed
                                     })
    }

    private func accessCredentials(configuration: WitnessConfiguration? = nil, tokens: [String: String]? = nil) throws -> [WitnessServiceCredential] {
        let configuration = configuration ?? self.configuration
        let tokens = tokens ?? credentialState.sharedTokens
        return try configuration.guardedServices.map { service in
            guard let token = tokens[service.clusterID] else { throw WitnessStorage.ConfigurationError.invalid }
            return WitnessServiceCredential(clusterID: service.clusterID, token: token,
                                            previousToken: previousServiceTokens[service.clusterID].flatMap { $0.expires > .now && $0.token != token ? $0.token : nil },
                                            previousTokenExpires: previousServiceTokens[service.clusterID]?.expires,
                                            nodeTokens: Self.liveNodeTokens(pairedNodes)[service.clusterID] ?? [],
                                            primaryPreference: configuration.primaryPreference(for: service.id),
                                            coordinationPolicy: configuration.coordinationPolicy(for: service.id),
                                            leaseSeconds: Double(service.leaseSeconds),
                                            requireLeaseSessions: service.requireLeaseSessions,
                                            allowsSharedToken: service.allowsSharedToken,
                                            maximumCheckpointAgeSeconds: service.maximumCheckpointAgeSeconds)
        }
    }

    /// Prepare against the draft before saving it. The caller can apply the result
    /// after the checkpoint without gaining access to the raw service tokens.
    struct ServiceAccess {
        fileprivate let credentials: [WitnessServiceCredential]

        func apply(to server: WitnessHTTPServer?) async throws {
            try await server?.configureServices(credentials)
        }
    }

    func prepareAccess(for draft: WitnessConfiguration) throws -> ServiceAccess {
        try ServiceAccess(credentials: accessCredentials(configuration: draft))
    }

    func applyCatalogueAccess(_ access: ServiceAccess) async throws {
        try await catalogue.configureServices(access.credentials)
    }

    // MARK: Service membership

    func admitService(_ service: GuardedService, configuration saved: WitnessConfiguration) async throws {
        var tokens = credentialState.sharedTokens
        if !preview {
            let token = try WitnessKeychain.randomToken()
            tokens[service.clusterID] = token
            let access = hasListener ? try ServiceAccess(credentials: accessCredentials(configuration: saved, tokens: tokens)) : nil
            try WitnessKeychain.save(token, account: service.keychainAccount)
            // Metadata must survive restart before the new service is admitted.
            try WitnessStorage.save(saved)
            if let access { try await configureListener(access) }
        }
        credentialState.sharedTokens = tokens
        publishConfiguration(saved)
    }

    func revokeService(_ service: GuardedService, configuration saved: WitnessConfiguration) async throws {
        var tokens = credentialState.sharedTokens
        tokens.removeValue(forKey: service.clusterID)
        try await retireControl(for: service)
        var remainingNodes = pairedNodes
        var remainingGrace = previousServiceTokens
        remainingNodes[service.clusterID] = nil
        remainingGrace[service.clusterID] = nil
        if !preview {
            let access = hasListener ? try ServiceAccess(credentials: accessCredentials(configuration: saved, tokens: tokens)) : nil
            do {
                // Never publish a removed catalogue while restart can still admit
                // its old credentials. Read the indexes first on failed startup.
                remainingNodes = try loadNodeTokens()
                remainingGrace = try loadPreviousServiceTokens()
                remainingNodes[service.clusterID] = nil
                remainingGrace[service.clusterID] = nil
                try saveNodeTokens(remainingNodes)
                try savePreviousServiceTokens(remainingGrace)
                try WitnessKeychain.delete(service.keychainAccount)
                try WitnessStorage.save(saved)
            } catch {
                await failListener("Could not finish revoking service access. Restart Ruru before retrying.") {
                    credentialState.sharedTokens[service.clusterID] = nil
                    discardRevokedCredentials(for: service.clusterID)
                }
                throw error
            }
            do { if let access { try await configureListener(access) } }
            catch {
                await failListener(error.localizedDescription)
            }
        }
        credentialState.sharedTokens = tokens
        publishConfiguration(saved)
        setServiceIcon(nil, for: service.id)
        clearServiceObservations(service.clusterID)
        await pairing.revoke(clusterID: service.clusterID)
        publishPairedNodes(remainingNodes)
        publishPreviousServiceTokens(remainingGrace)
        if !preview, let access = try? accessCredentials() {
            try await catalogue.configureServices(access)
            try await participants.configureServices(access)
            try await operationalStatus.configureServices(access)
        }
        // Durable leases and terms remain in DuckDB. Already granted permission
        // expires normally; old tokens cannot acquire or renew through the router.
    }

    // MARK: Manual pairing

    func hasServiceKey(_ cluster: String) -> Bool { credentialState.sharedTokens[cluster] != nil }
    func hasCredential(for clusterID: String) -> Bool { credentialState.sharedTokens[clusterID]?.isEmpty == false }

    func copyToken(clusterID: String) { copy(credentialState.sharedTokens[clusterID] ?? "") }
    func copy(_ text: String) {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func copyConnectionDetails(clusterID: String) {
        guard !configuration.publicEndpoint.isEmpty,
              let token = credentialState.sharedTokens[clusterID] else { return }
        let details = ["endpoint": configuration.publicEndpoint, "clusterID": clusterID, "token": token]
        guard let data = try? JSONEncoder().encode(details), let text = String(data: data, encoding: .utf8) else { return }
        copy(text)
    }

    // MARK: Credential rotation

    static let nodeRotationGraceSeconds: Double = 900
    static let minimumNodeRotationInterval: Double = 60
    static let serviceRotationGraceOptions: [(label: String, seconds: Double)] =
        [("15 minutes", 900), ("1 hour", 3_600), ("24 hours", 86_400), ("No grace (key leaked)", 0)]

    /// Replaces a service's shared token. The old one keeps working for `graceSeconds` and, during
    /// that time, its holder can call `/v1/credential/rotate` to collect the new one. Nothing else
    /// about the service, its lease or its paired servers changes.
    @discardableResult
    func rotateServiceKey(clusterID: String, graceSeconds: Double) async throws -> String {
        guard !busy, !internetBusy, !savingConfiguration, !shuttingDown, !credentialState.rotationInFlight,
              Self.serviceRotationGraceOptions.contains(where: { $0.seconds == graceSeconds }),
              service(for: clusterID) != nil, let old = credentialState.sharedTokens[clusterID], let service = service(for: clusterID) else {
            throw WitnessStorage.ConfigurationError.invalid
        }
        credentialState.rotationInFlight = true
        defer { credentialState.rotationInFlight = false }
        let fresh = try WitnessKeychain.randomToken()
        // With no grace the old key, and any older one still in grace, stops
        // working at once and cannot collect the new key (SEC-N-02).
        var allPrevious = previousServiceTokens
        allPrevious[clusterID] = graceSeconds > 0
            ? PreviousServiceToken(token: old, expires: Date().addingTimeInterval(graceSeconds)) : nil
        var tokens = credentialState.sharedTokens
        tokens[clusterID] = fresh
        let priorPrevious = previousServiceTokens
        if !preview {
            // The old token is recorded before it is replaced, so a crash never loses it.
            try savePreviousServiceTokens(allPrevious)
            do {
                try WitnessKeychain.save(fresh, account: service.keychainAccount)
                publishPreviousServiceTokens(allPrevious)
                credentialState.sharedTokens = tokens
                if hasListener { try await configureListener(prepareAccess(for: configuration)) }
            } catch {
                try? WitnessKeychain.save(old, account: service.keychainAccount)
                try? savePreviousServiceTokens(priorPrevious)
                credentialState.sharedTokens[clusterID] = old
                publishPreviousServiceTokens(priorPrevious)
                if hasListener, let access = try? prepareAccess(for: configuration) { try? await configureListener(access) }
                throw error
            }
        } else {
            publishPreviousServiceTokens(allPrevious)
            credentialState.sharedTokens = tokens
        }
        console.recordLocal("Rotated service key", target: service.id)
        return fresh
    }

    /// Ends a service-key grace period early. Holders of the old token must re-pair or be given the new one.
    func endServiceKeyGrace(clusterID: String) async {
        guard previousServiceTokens[clusterID] != nil else { return }
        var remaining = previousServiceTokens
        remaining[clusterID] = nil
        publishPreviousServiceTokens(remaining)
        console.recordLocal("Ended service key grace period", target: service(for: clusterID)?.id)
        if !preview { try? savePreviousServiceTokens(remaining) }
        if !preview, hasListener, let access = try? prepareAccess(for: configuration) { try? await configureListener(access) }
    }

    /// Serves `POST /v1/credential/rotate` after the router authenticated the caller.
    func rotateCredential(clusterID: String, nodeID: String?, usedPrevious: Bool) async -> WitnessRotationOutcome {
        guard !shuttingDown, !preview, service(for: clusterID) != nil else { return .failed }
        guard let nodeID else {
            // Shared token: only collect what an operator already rotated.
            guard usedPrevious, let current = credentialState.sharedTokens[clusterID],
                  let previous = previousServiceTokens[clusterID], previous.expires > .now else { return .notPending }
            return .issued(token: current, previousValidSeconds: max(0, previous.expires.timeIntervalSinceNow))
        }
        guard let node = (pairedNodes[clusterID] ?? []).first(where: { $0.nodeID == nodeID }) else { return .failed }
        if usedPrevious {
            guard let expires = node.previousExpires, expires > .now else { return .failed }
            return .issued(token: node.token, previousValidSeconds: max(0, expires.timeIntervalSinceNow))
        }
        let key = clusterID + "\u{0}" + nodeID
        if let last = credentialState.lastNodeRotation[key], Date().timeIntervalSince(last) < Self.minimumNodeRotationInterval { return .throttled }
        guard !credentialState.rotationInFlight else { return .throttled }
        credentialState.rotationInFlight = true
        defer { credentialState.rotationInFlight = false }
        do {
            let fresh = try WitnessKeychain.randomToken()
            let expires = Date().addingTimeInterval(Self.nodeRotationGraceSeconds)
            var nodes = pairedNodes
            nodes[clusterID] = (nodes[clusterID] ?? []).map {
                $0.nodeID == nodeID
                    ? WitnessNodeToken(nodeID: nodeID, token: fresh, name: $0.name, previousToken: $0.token, previousExpires: expires, transferKey: $0.transferKey)
                    : $0
            }
            // Persisted and admitted before it is released, like every other grant.
            try await applyNodeTokens(nodes)
            credentialState.lastNodeRotation[key] = Date()
            return .issued(token: fresh, previousValidSeconds: Self.nodeRotationGraceSeconds)
        } catch { return .failed }
    }

    /// Drops replaced credentials whose grace period ended.
    func pruneExpiredCredentials() async {
        let now = Date()
        let expiredService = previousServiceTokens.contains { $0.value.expires <= now }
        let expiredNode = pairedNodes.values.contains { $0.contains { ($0.previousExpires ?? .distantFuture) <= now && $0.previousToken != nil } }
        guard !preview, expiredService || expiredNode, !credentialState.rotationInFlight else { return }
        credentialState.rotationInFlight = true
        defer { credentialState.rotationInFlight = false }
        if expiredService {
            let kept = previousServiceTokens.filter { $0.value.expires > now }
            publishPreviousServiceTokens(kept)
            try? savePreviousServiceTokens(kept)
        }
        if expiredNode { try? await applyNodeTokens(Self.liveNodeTokens(pairedNodes, now: now)) }
        else if hasListener, let access = try? prepareAccess(for: configuration) { try? await configureListener(access) }
    }

    private static func liveNodeTokens(_ nodes: [String: [WitnessNodeToken]], now: Date = .now) -> [String: [WitnessNodeToken]] {
        nodes.mapValues { tokens in
            tokens.map { node in
                guard let previous = node.previousToken else { return node }
                if let expires = node.previousExpires, expires > now, previous != node.token { return node }
                return WitnessNodeToken(nodeID: node.nodeID, token: node.token, name: node.name, transferKey: node.transferKey)
            }
        }
    }

    private static func liveServiceTokens(_ previous: [String: PreviousServiceToken], current: [String: String]) -> [String: PreviousServiceToken] {
        previous.filter { $0.value.expires > .now && current[$0.key] != nil && current[$0.key] != $0.value.token }
    }

    private static let previousServiceTokenAccount = "service-previous-tokens"
    private func loadPreviousServiceTokens() throws -> [String: PreviousServiceToken] {
        try ServiceTokenIndex<PreviousServiceToken>.load(WitnessKeychain.read(Self.previousServiceTokenAccount), services: configuration.guardedServices) {
            try WitnessKeychain.save($0, account: Self.previousServiceTokenAccount)
        }
    }

    private func savePreviousServiceTokens(_ tokens: [String: PreviousServiceToken]) throws {
        let index = ServiceTokenIndex(tokens, services: configuration.guardedServices)
        try WitnessKeychain.save(index.encoded(), account: Self.previousServiceTokenAccount)
    }

    // MARK: Paired nodes

    /// Stops one server's credential working immediately. Other servers, and the
    /// service's shared token, are untouched.
    func revokeNode(clusterID: String, nodeID: String) async throws {
        guard !busy, !shuttingDown else { throw ServiceControlError.stale }
        try await withServiceChange {
            var nodes = pairedNodes
            nodes[clusterID] = (nodes[clusterID] ?? []).filter { $0.nodeID != nodeID }
            if nodes[clusterID]?.isEmpty == true { nodes[clusterID] = nil }
            try await applyNodeTokens(nodes)
            console.recordLocal("Revoked paired key", target: nodeID)
        }
    }

    func applyNodeTokens(_ nodes: [String: [WitnessNodeToken]]) async throws {
        let live = Set(configuration.guardedServices.map(\.clusterID))
        let kept = nodes.filter { live.contains($0.key) }
        let previous = pairedNodes
        // Keychain first: a restart must never forget a credential already admitted.
        try saveNodeTokens(kept)
        publishPairedNodes(kept)
        if hasListener {
            do { try await configureListener(prepareAccess(for: configuration)) }
            catch {
                publishPairedNodes(previous)
                try? saveNodeTokens(previous)
                throw error
            }
        }
        for (cluster, old) in previous {
            for entry in old where kept[cluster]?.contains(where: { $0.nodeID == entry.nodeID && ($0.token == entry.token || $0.previousToken == entry.token) }) != true {
                await forgetCandidate(cluster: cluster, node: entry.nodeID)
            }
        }
    }

    private static let nodeTokenAccount = "node-tokens"
    private func loadNodeTokens() throws -> [String: [WitnessNodeToken]] {
        try ServiceTokenIndex<[WitnessNodeToken]>.load(WitnessKeychain.read(Self.nodeTokenAccount), services: configuration.guardedServices) {
            try WitnessKeychain.save($0, account: Self.nodeTokenAccount)
        }
    }

    private func saveNodeTokens(_ tokens: [String: [WitnessNodeToken]]) throws {
        let index = ServiceTokenIndex(tokens, services: configuration.guardedServices)
        try WitnessKeychain.save(index.encoded(), account: Self.nodeTokenAccount)
    }
}
