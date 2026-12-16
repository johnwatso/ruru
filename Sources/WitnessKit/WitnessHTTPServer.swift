import Foundation
import Network

/// A small HTTP/1 listener for a dedicated HTTPS tunnel or reverse proxy.
/// Connections, request size, and read duration are bounded for older Macs.
public actor WitnessHTTPServer {
    private var configuringServices = false
    private var router: WitnessRouter
    private let rotator: WitnessCredentialRotator?
    public nonisolated let catalogue: CoordinationCatalogue
    public nonisolated let pairing: PairingDesk
    public nonisolated let participants: ParticipantPresence
    public nonisolated let operationalStatus: OperationalStatusRegistry
    private let authorityVersion: String?
    private let authorityBuild: String?
    private let queue = DispatchQueue(label: "dev.ruruapp.ruru.http", qos: .utility)
    private var listener: NWListener?
    private var listenerID = UUID()
    private var startContinuation: CheckedContinuation<UInt16, any Error>?
    private var startupTimeout: Task<Void, Never>?
    private var failureMessage: String?
    private var connections: [UUID: Connection] = [:]
    var coordinationConnectionCount: Int { connections.values.filter(\.coordination).count }
    private var probe: Task<Void, Never>?
    public nonisolated let heartbeats: HeartbeatInbox
    private nonisolated let gate: AdmissionGate

    /// Admission (SEC-N-04). A connection starts untrusted: it must send a
    /// complete request within `untrustedDeadline`. Each connection is
    /// classified on the network queue as soon as its bytes arrive (see
    /// `AdmissionGate`), before the actor reads it: one whose bearer token
    /// verifies is never evicted. When the untrusted pool is full a newcomer
    /// evicts, in order, the oldest connection known not to be authenticated,
    /// then (at the connection ceiling) an in-flight unauthenticated request,
    /// then an unread connection older than `untrustedGrace`. With no such
    /// connection a burst is admitted above the limit, and only at
    /// `connectionCeiling` is the newcomer refused. So neither idle or slow sockets nor a fast
    /// unauthenticated flood can evict a renewal that is only waiting to be
    /// read (chaos 24a). A request whose bearer token authenticates moves to
    /// the trusted pool, which unauthenticated traffic can never fill; within
    /// it each identity, and non-lease routes, are capped.
    static let untrustedLimit = 24
    static let untrustedGrace: Duration = .milliseconds(250)
    static let connectionCeiling = 72
    static let trustedLimit = 16
    static let trustedPerIdentity = 4
    static let trustedNonLease = 6
    static let untrustedDeadline: Duration = .seconds(2)
    static let processingDeadline: Duration = .seconds(5)
    static let storageProbeInterval: Duration = .seconds(15)

    private struct Connection {
        let network: NWConnection
        var buffer = Data()
        var timeout: Task<Void, Never>
        let accepted: UInt64
        let acceptedAt = ContinuousClock.now
        var coordination = false
        /// Set once the request is complete: no longer evictable.
        var complete = false
        /// The authenticated identity, once admitted to the trusted pool.
        var trusted: String?
        var nonLease = false
        var work: Task<Void, Never>?
    }
    private var acceptCounter: UInt64 = 0

    public init(store: LeaseStore, clusterID: String, token: String, authorityVersion: String? = nil,
                authorityBuild: String? = nil) throws {
        rotator = nil
        heartbeats = HeartbeatInbox()
        router = try WitnessRouter(store: store, clusterID: clusterID, token: token,
                                   authorityVersion: authorityVersion, authorityBuild: authorityBuild)
        gate = AdmissionGate(router: router)
        catalogue = router.catalogue
        pairing = router.pairing
        participants = router.participants
        operationalStatus = router.operationalStatus
        self.authorityVersion = authorityVersion
        self.authorityBuild = authorityBuild
    }

    public init(store: LeaseStore, services: [WitnessServiceCredential], catalogue: CoordinationCatalogue? = nil,
                pairing: PairingDesk? = nil, participants: ParticipantPresence? = nil,
                operationalStatus: OperationalStatusRegistry? = nil, authorityVersion: String? = nil,
                authorityBuild: String? = nil,
                heartbeats: HeartbeatInbox = HeartbeatInbox(), credentialRotator: WitnessCredentialRotator? = nil) throws {
        self.heartbeats = heartbeats
        rotator = credentialRotator
        router = try WitnessRouter(store: store, services: services, catalogue: catalogue, pairing: pairing, participants: participants,
                                  operationalStatus: operationalStatus, authorityVersion: authorityVersion,
                                  authorityBuild: authorityBuild, rotator: credentialRotator)
        gate = AdmissionGate(router: router)
        self.catalogue = router.catalogue
        self.pairing = router.pairing
        self.participants = router.participants
        self.operationalStatus = router.operationalStatus
        self.authorityVersion = authorityVersion
        self.authorityBuild = authorityBuild
    }

    /// Changes admission only; the database, lease deadlines and listener stay alive.
    public func configureServices(_ services: [WitnessServiceCredential]) async throws {
        guard !configuringServices else { throw WitnessError.invalidConfiguration }
        let updated = try WitnessRouter(store: router.store, services: services, catalogue: catalogue, pairing: pairing, participants: participants,
                                        operationalStatus: operationalStatus, authorityVersion: authorityVersion,
                                        authorityBuild: authorityBuild, rotator: rotator)
        configuringServices = true
        defer { configuringServices = false }
        try await catalogue.configureServices(services)
        try await participants.configureServices(services)
        try await operationalStatus.configureServices(services)
        router = updated
        gate.update(updated)
    }

    public func start(bindAddress: String = "127.0.0.1", port: UInt16 = 38990) async throws -> UInt16 {
        guard listener == nil, ["127.0.0.1", "0.0.0.0", "::1"].contains(bindAddress),
              let endpointPort = NWEndpoint.Port(rawValue: port) else { throw WitnessError.invalidConfiguration }
        let beforePreparation = listenerID
        try await configureServices(router.services)
        guard listener == nil, listenerID == beforePreparation else { throw WitnessError.stopped }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(bindAddress), port: endpointPort)
        parameters.allowLocalEndpointReuse = false
        let networkListener = try NWListener(using: parameters)
        let generation = UUID()
        listenerID = generation
        failureMessage = nil
        listener = networkListener
        // Unwrap the weak reference before creating each Task: Swift 6.1 rejects
        // sending a captured `weak var` into a Task closure.
        // /health reports storage health without taking the lease actor; a
        // periodic probe keeps that health current when no grants are written.
        probe?.cancel()
        let store = router.store
        probe = Task {
            while !Task.isCancelled {
                await store.probeStorage()
                do { try await Task.sleep(for: Self.storageProbeInterval) } catch { return }
            }
        }
        networkListener.newConnectionHandler = { [weak self] connection in
            guard let server = self else { connection.cancel(); return }
            Task { await server.accept(connection, generation: generation) }
        }
        networkListener.stateUpdateHandler = { [weak self] state in
            guard let server = self else { return }
            Task { await server.listenerChanged(state, generation: generation) }
        }
        return try await withCheckedThrowingContinuation { continuation in
            startContinuation = continuation
            networkListener.start(queue: queue)
            startupTimeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                await self?.startTimedOut(generation: generation)
            }
        }
    }

    public func stop() {
        probe?.cancel()
        probe = nil
        startupTimeout?.cancel()
        startupTimeout = nil
        startContinuation?.resume(throwing: WitnessError.stopped)
        startContinuation = nil
        listener?.cancel()
        listener = nil
        listenerID = UUID()
        for id in Array(connections.keys) { close(id) }
    }

    public func failure() -> String? { failureMessage }

    private func listenerChanged(_ state: NWListener.State, generation: UUID) {
        guard generation == listenerID else { return }
        switch state {
        case .ready:
            startupTimeout?.cancel()
            startupTimeout = nil
            if let port = listener?.port?.rawValue {
                startContinuation?.resume(returning: port)
                startContinuation = nil
            }
        case .failed(let error):
            startupTimeout?.cancel()
            startupTimeout = nil
            failureMessage = error.localizedDescription
            startContinuation?.resume(throwing: error)
            startContinuation = nil
            listener?.cancel()
            listener = nil
        case .cancelled:
            startupTimeout?.cancel()
            startupTimeout = nil
            startContinuation?.resume(throwing: WitnessError.stopped)
            startContinuation = nil
            listener = nil
        default: break
        }
    }

    private func startTimedOut(generation: UUID) {
        guard generation == listenerID, startContinuation != nil else { return }
        failureMessage = WitnessError.listenerUnavailable.localizedDescription
        startContinuation?.resume(throwing: WitnessError.listenerUnavailable)
        startContinuation = nil
        listener?.cancel()
        listener = nil
    }

    private func accept(_ network: NWConnection, generation: UUID) {
        guard listener != nil, generation == listenerID else { network.cancel(); return }
        let states = gate.states()
        let pending = connections.filter { !$0.value.complete && states[$0.key] != .authenticated }
        let atCeiling = connections.count >= Self.connectionCeiling
        if pending.count >= Self.untrustedLimit || atCeiling {
            func oldest(_ candidates: [UUID: Connection]) -> UUID? {
                candidates.min(by: { $0.value.accepted < $1.value.accepted })?.key
            }
            let now = ContinuousClock.now
            let victim = oldest(pending.filter { states[$0.key] == .unauthenticated })
                ?? (atCeiling ? oldest(connections.filter { $0.value.complete && $0.value.trusted == nil }) : nil)
                ?? oldest(pending.filter { $0.value.acceptedAt.duration(to: now) >= Self.untrustedGrace })
            if let victim {
                close(victim)
            } else if atCeiling {
                // Never evict a connection that may be a renewal still in its grace.
                network.cancel()
                return
            }
            // Otherwise a burst arrived faster than the network queue could
            // classify it: admit above the soft limit, bounded by the ceiling.
        }
        guard connections.count < Self.connectionCeiling else { network.cancel(); return }
        let id = UUID()
        acceptCounter += 1
        gate.register(id)
        connections[id] = Connection(network: network, timeout: deadline(id, after: Self.untrustedDeadline), accepted: acceptCounter)
        network.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                guard let server = self else { return }
                Task { await server.close(id) }
            default: break
            }
        }
        network.start(queue: queue)
        receive(id)
    }

    private func deadline(_ id: UUID, after duration: Duration) -> Task<Void, Never> {
        Task { [weak self] in
            do { try await Task.sleep(for: duration) } catch { return }
            await self?.close(id)
        }
    }

    private func receive(_ id: UUID) {
        let gate = gate
        connections[id]?.network.receive(minimumIncompleteLength: 1, maximumLength: 8_192) { [weak self] data, _, complete, error in
            // Classify on the network queue, before waiting for the actor.
            gate.observe(data, id: id)
            guard let server = self else { return }
            let failed = error != nil
            Task { await server.received(data, id: id, complete: complete, failed: failed) }
        }
    }

    private func received(_ data: Data?, id: UUID, complete: Bool, failed: Bool) async {
        guard !failed, connections[id] != nil else { close(id); return }
        if let data { connections[id]?.buffer.append(data) }
        guard let buffer = connections[id]?.buffer else { return }
        guard buffer.count <= HTTPParser.maxHeaderBytes + HTTPParser.maxBodyBytes + 4 else {
            send(.error("request_too_large", status: 413), id: id)
            return
        }
        if connections[id]?.coordination == false,
           let end = buffer.range(of: Data("\r\n".utf8)),
           let line = String(data: buffer[..<end.lowerBound], encoding: .utf8),
           let path = line.split(separator: " ").dropFirst().first,
           path.hasPrefix("/v1/coordination/") || path.hasPrefix("/v1/participants/") || path.hasPrefix("/v1/operational-status/") {
            guard coordinationConnectionCount < 4 else {
                send(.error("coordination_busy", status: 429), id: id)
                return
            }
            connections[id]?.coordination = true
        }
        switch HTTPParser.parse(buffer) {
        case .incomplete:
            if complete { close(id) } else { receive(id) }
        case .reject(let status): send(.error("invalid_request", status: status), id: id)
        case .request(let request):
            guard var connection = connections[id] else { return }
            connection.complete = true
            connection.timeout.cancel()
            connection.timeout = deadline(id, after: Self.processingDeadline)
            if let identity = router.authenticates(request.headers["authorization"]) {
                let lease = request.path.hasPrefix("/v1/lease/")
                // Lease and other requests have separate per-identity budgets, so
                // an identity's reports can never crowd out its own renewals. The
                // shared token is keyed by the node it names, so unpaired servers
                // sharing it do not share one budget.
                var node = identity.nodeID
                if node == nil, lease { node = (try? JSONDecoder().decode(LeaseRequest.self, from: request.body))?.nodeID }
                let relay = request.path == "/v1/service/relay"
                let key = [identity.clusterID, node ?? "*", lease ? "lease" : (relay ? "relay" : "other")].joined(separator: "\u{0}")
                let trusted = connections.values.filter { $0.trusted != nil }
                let admitted = trusted.count < Self.trustedLimit
                    && (!relay || trusted.filter { $0.trusted?.hasSuffix("\u{0}relay") == true }.count < 4)
                    && trusted.filter({ $0.trusted == key }).count < Self.trustedPerIdentity
                    && (lease || trusted.filter(\.nonLease).count < Self.trustedNonLease)
                guard admitted else {
                    connections[id] = connection
                    // Lease callers retry with backoff on 503; others see 429 as before.
                    send(.error("authority_busy", status: lease ? 503 : 429), id: id, retryAfter: 1)
                    return
                }
                connection.trusted = key
                connection.nonLease = !lease
            }
            let router = router
            let inbox = heartbeats
            // Routed in its own task, cancelled if the connection closes or its
            // deadline passes, so abandoned work never reaches the lease store.
            connection.work = Task { [weak self] in
                if request.method == "POST", request.path == "/v1/monitor/check-in" {
                    let ok = await inbox.accept(request.headers["authorization"])
                    await self?.finish(LeaseReply(status: ok ? 200 : 401, body: Data("{}".utf8)), id: id)
                    return
                }
                let reply = await router.route(request)
                await self?.finish(reply, id: id)
            }
            connections[id] = connection
        }
    }

    private func finish(_ response: LeaseReply, id: UUID) {
        guard connections[id] != nil, connections[id]?.work?.isCancelled == false else { return }
        send(response, id: id)
    }

    private func send(_ reply: LeaseReply, id: UUID, retryAfter: UInt? = nil) {
        let reasons = [200: "OK", 202: "Accepted", 410: "Gone", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 409: "Conflict",
                       429: "Too Many Requests", 500: "Internal Server Error", 411: "Length Required", 413: "Content Too Large", 431: "Request Header Fields Too Large", 503: "Service Unavailable"]
        var bytes = Data("HTTP/1.1 \(reply.status) \(reasons[reply.status] ?? "Error")\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(reply.body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n".utf8)
        if let retryAfter { bytes.append(Data("Retry-After: \(retryAfter)\r\n".utf8)) }
        bytes.append(Data("\r\n".utf8))
        bytes.append(reply.body)
        connections[id]?.network.send(content: bytes, completion: .contentProcessed { [weak self] _ in
            guard let server = self else { return }
            Task { await server.close(id) }
        })
    }

    private func close(_ id: UUID) {
        guard let connection = connections.removeValue(forKey: id) else { return }
        gate.remove(id)
        connection.timeout.cancel()
        connection.work?.cancel()
        connection.network.cancel()
    }
}

/// Classifies each connection from the network queue as soon as its bytes
/// arrive, independent of how far behind the server actor is. Eviction reads
/// it, so under a connection flood a renewal whose bearer token verifies is
/// protected from the moment its headers arrive, not from the moment the
/// actor reaches it.
final class AdmissionGate: @unchecked Sendable {
    enum State: Sendable { case unknown, unauthenticated, authenticated }
    private let lock = NSLock()
    private var router: WitnessRouter
    private var classified: [UUID: State] = [:]
    private var prefixes: [UUID: Data] = [:]

    init(router: WitnessRouter) { self.router = router }

    func update(_ router: WitnessRouter) { lock.withLock { self.router = router } }
    func register(_ id: UUID) { lock.withLock { classified[id] = .unknown } }
    func remove(_ id: UUID) { lock.withLock { classified[id] = nil; prefixes[id] = nil } }
    func states() -> [UUID: State] { lock.withLock { classified } }

    func observe(_ data: Data?, id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard let state = classified[id], state != .authenticated, let data, !data.isEmpty else { return }
        var prefix = prefixes[id] ?? Data()
        prefix.append(data)
        guard let end = prefix.range(of: Data("\r\n\r\n".utf8)) else {
            // Bytes without a complete header block are treated as
            // unauthenticated until a later chunk completes an authenticated one.
            classified[id] = .unauthenticated
            prefixes[id] = prefix.count <= HTTPParser.maxHeaderBytes ? prefix : nil
            return
        }
        prefixes[id] = nil
        var authorization: String?
        if let head = String(data: prefix[..<end.lowerBound], encoding: .utf8) {
            for line in head.components(separatedBy: "\r\n").dropFirst() {
                guard let colon = line.firstIndex(of: ":"),
                      line[..<colon].trimmingCharacters(in: .whitespaces).lowercased() == "authorization" else { continue }
                authorization = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        classified[id] = router.authenticates(authorization) != nil ? .authenticated : .unauthenticated
    }
}
