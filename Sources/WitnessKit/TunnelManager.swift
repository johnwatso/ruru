// Adapted from SwiftBot's cloudflared process, path monitoring, retry and health supervision.
import Foundation
import Darwin
import Network

public struct WitnessInternetStatus: Sendable, Equatable {
    public enum State: String, Sendable { case disabled, enabling, enabled, error }
    public var state: State
    public var publicURL: String
    public var detail: String
    public init(state: State = .disabled, publicURL: String = "", detail: String = "") {
        self.state = state; self.publicURL = publicURL; self.detail = detail
    }
}

struct TunnelRuntimeConfiguration: Sendable, Equatable {
    let hostname: String
    let publicURL: String
    let originURL: String
    let tunnelToken: String
}

/// Status callbacks and restarts from an old connector cannot revive a stopped tunnel.
actor TunnelManager {
    private var desired: TunnelRuntimeConfiguration?
    private var process: Process?
    private var processID: UUID?
    private var generation: UInt64 = 0
    private var outputBuffer = ""
    private var restartTask: Task<Void, Never>?
    private var healthTask: Task<Void, Never>?
    private var registrationTask: Task<Void, Never>?
    private var stopping: Task<Bool, Never>?
    private var ownership: ConnectorRecord.Entry?
    private var registered = false
    private var stableProbes = 0
    private var childGeneration: UInt64 = 0
    private var childStarted: ContinuousClock.Instant?
    private var transitions: [WitnessTransportDiagnostics.Connector.Transition] = []
    private var monitor: NWPathMonitor?
    private var monitorID: UUID?
    private var lastPath: String?
    private var failures = 0
    private var healthFailures = 0
    private var lastPublicHealthSuccess: Date?
    private var retryExhausted = false
    private var latestStatus = WitnessInternetStatus()
    private var handler: (@MainActor @Sendable (WitnessInternetStatus) -> Void)?
    private let binaryURL: URL?
    private let retryDelay: Double
    private let monitorNetwork: Bool
    private let session: URLSession
    private let recordURL: URL?
    private let registrationTimeout: Duration
    private let healthInterval: Duration

    init(binaryURL: URL? = nil, retryDelay: Double = 2, monitorNetwork: Bool = true, recordURL: URL? = nil,
         registrationTimeout: Duration = .seconds(90), healthInterval: Duration = .seconds(60),
         session: URLSession? = nil) {
        self.registrationTimeout = registrationTimeout
        self.healthInterval = healthInterval
        self.binaryURL = binaryURL
        self.recordURL = recordURL
        self.retryDelay = retryDelay
        self.monitorNetwork = monitorNetwork
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 15
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        self.session = session ?? URLSession(configuration: config)
    }

    func configure(_ configuration: TunnelRuntimeConfiguration?,
                   logger: @escaping @MainActor @Sendable (String) -> Void,
                   statusHandler: @escaping @MainActor @Sendable (WitnessInternetStatus) -> Void) async {
        handler = statusHandler
        if desired == configuration, configuration != nil,
           process?.isRunning == true || restartTask != nil || retryExhausted { return }
        generation &+= 1
        let ticket = generation
        desired = configuration
        failures = 0
        healthFailures = 0
        lastPublicHealthSuccess = nil
        retryExhausted = false
        guard await stopProcess(), generation == ticket else { return }
        guard let configuration else {
            stopMonitor()
            await publish(.disabled, detail: "Internet access paused")
            return
        }
        startMonitor()
        await startProcess(configuration, ticket: ticket)
    }

    @discardableResult
    func stopForAppTermination() async -> WitnessInternetStatus {
        generation &+= 1
        desired = nil
        stopMonitor()
        let ticket = generation
        guard await stopProcess(), generation == ticket else { return latestStatus }
        if let recordURL, ConnectorRecord.exists(recordURL) {
            latestStatus = WitnessInternetStatus(state: .error, detail: "A previous Cloudflare connector record remains unresolved. Verify the helper before restarting Internet Access.")
        } else {
            latestStatus = WitnessInternetStatus()
        }
        return latestStatus
    }

    private func startProcess(_ configuration: TunnelRuntimeConfiguration, ticket: UInt64) async {
        guard ticket == generation, desired == configuration, process == nil, stopping == nil, !retryExhausted else { return }
        restartTask = nil
        if let recordURL, ConnectorRecord.exists(recordURL) {
            remember("Previous ownership record unresolved")
            await publish(.error, detail: "A prior Cloudflare connector could not be verified. Check its ownership before retrying.")
            return
        }
        guard !configuration.tunnelToken.isEmpty else {
            await publish(.error, detail: "Ruru’s tunnel token is missing. Reconnect in Internet Access.")
            return
        }
        await publish(.enabling, detail: "Connecting to Cloudflare…")
        guard ticket == generation, process == nil else { return }
        childGeneration &+= 1
        childStarted = .now
        registered = false
        stableProbes = 0
        do {
            let binary = try binaryURL ?? Self.resolveCloudflaredBinaryURL()
            let connector = Process()
            let id = UUID()
            connector.executableURL = binary
            connector.arguments = ["tunnel", "--no-autoupdate", "run"]
            // Match SwiftBot: never pass the token in world-readable command arguments.
            var environment = ProcessInfo.processInfo.environment
            environment["TUNNEL_TOKEN"] = configuration.tunnelToken
            connector.environment = environment
            connector.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            connector.standardOutput = pipe
            connector.standardError = pipe
            pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                guard !data.isEmpty else { handle.readabilityHandler = nil; return }
                guard let manager = self else { return }
                let text = String(decoding: data, as: UTF8.self)
                Task { await manager.readOutput(text, id: id) }
            }
            connector.terminationHandler = { [weak self] child in
                guard let manager = self else { return }
                let status = child.terminationStatus
                Task { await manager.exited(id: id, status: status) }
            }
            try connector.run()
            process = connector
            processID = id
            outputBuffer = ""
            remember("Helper launched")
            if let recordURL {
                ownership = ConnectorRecord.write(pid: connector.processIdentifier, to: recordURL)
                guard ownership != nil else {
                    let exited = !connector.isRunning
                    remember("Ownership record unavailable")
                    guard await stopProcess(), generation == ticket else { return }
                    if exited {
                        await retry("Cloudflare disconnected.", ticket: ticket)
                    } else {
                        await publish(.error, detail: "Could not safely record the Cloudflare connector. Check storage and retry.")
                    }
                    return
                }
            }
            let timeout = registrationTimeout
            registrationTask = Task { [weak self] in
                do { try await Task.sleep(for: timeout) } catch { return }
                await self?.registrationExpired(id: id)
            }
        } catch {
            await retry("Cloudflare helper could not start.", ticket: ticket)
        }
    }

    private func registrationExpired(id: UUID) async {
        guard processID == id, !registered else { return }
        let ticket = generation
        remember("Registration timed out")
        guard await stopProcess(), ticket == generation else { return }
        await retry("Cloudflare registration timed out.", ticket: ticket)
    }

    private func readOutput(_ text: String, id: UUID) async {
        guard processID == id, desired != nil else { return }
        outputBuffer += text
        let lines = outputBuffer.components(separatedBy: "\n")
        outputBuffer = String((lines.last ?? "").suffix(8192))
        for line in lines.dropLast() {
            guard processID == id else { return }
            if line.contains("Registered tunnel connection") {
                guard !registered || latestStatus.state == .error else { continue }
                registered = true
                registrationTask?.cancel()
                registrationTask = nil
                remember("Registration confirmed")
                await publish(.enabled, detail: "Connected through Cloudflare Tunnel")
                guard processID == id else { return }
                startHealthCheck(id: id)
            } else if line.contains("error registering the connection") || line.contains("Register tunnel error from server side") {
                remember("Registration rejected")
                await publish(.error, detail: "Cloudflare rejected the tunnel. Reconnect in Internet Access to refresh its token.")
            }
        }
    }

    /// Fixed local descriptions only. The child may print secrets of any length.
    func recentOutput() -> [String] { transitions.map { "#\($0.child) · \($0.detail)" } }

    func diagnostics() -> WitnessTransportDiagnostics.Connector {
        WitnessTransportDiagnostics.Connector(
            state: latestStatus.state,
            retryAttempts: failures,
            retryExhausted: retryExhausted,
            lastPublicHealthSuccess: lastPublicHealthSuccess,
            consecutivePublicHealthFailures: healthFailures,
            transitions: transitions
        )
    }

    private func remember(_ event: String) {
        let elapsed = childStarted.map { " · \($0.duration(to: .now).components.seconds)s since launch" } ?? ""
        transitions.append(.init(date: Date(), child: childGeneration, detail: event + elapsed))
        if transitions.count > 32 { transitions.removeFirst(transitions.count - 32) }
    }

    private func exited(id: UUID, status: Int32) async {
        guard processID == id, desired != nil else { return }
        let ticket = generation
        remember("Helper exited (\(status))")
        guard await stopProcess(), ticket == generation else { return }
        await retry("Cloudflare disconnected.", ticket: ticket)
    }

    /// Launch errors, silent helpers, crashes and persistent route failures
    /// share one budget. A registration message alone cannot restore it.
    private func retry(_ reason: String, ticket: UInt64) async {
        guard generation == ticket, let desired else { return }
        failures += 1
        remember("\(reason) Attempt \(failures) of 5")
        guard failures < 5 else {
            retryExhausted = true
            await publish(.error, detail: "\(reason) Cloudflare stopped after five attempts. Pause and resume Internet Access to retry.")
            return
        }
        let delay = min(30, retryDelay * pow(2, Double(failures - 1)))
        restartTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            await self?.startProcess(desired, ticket: ticket)
        }
        await publish(.enabling, detail: "\(reason) Reconnecting…")
    }

    /// All callers join the same teardown. A cancelled health/timeout task
    /// cannot shorten the wait or let a reentrant configure launch a second child.
    private func stopProcess() async -> Bool {
        restartTask?.cancel(); restartTask = nil
        registrationTask?.cancel(); registrationTask = nil
        healthTask?.cancel(); healthTask = nil
        healthFailures = 0
        registered = false
        outputBuffer = ""
        if let stopping { return await stopping.value }
        guard let child = process else { return true }
        processID = nil
        child.terminationHandler = nil
        (child.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        let pid = child.processIdentifier
        let recordURL = recordURL
        let ownership = ownership
        let termination = Task.detached {
            let identity = ConnectorRecord.entry(for: pid)
            if child.isRunning {
                child.terminate()
                for _ in 0..<30 where child.isRunning { try? await Task.sleep(for: .milliseconds(50)) }
            }
            if child.isRunning, let identity, ConnectorRecord.parent(of: pid) == getpid(),
               ConnectorRecord.entry(for: pid) == identity {
                kill(pid, SIGKILL)
                for _ in 0..<20 where child.isRunning { try? await Task.sleep(for: .milliseconds(50)) }
            }
            guard !child.isRunning else { return false }
            if let recordURL, let ownership { ConnectorRecord.remove(recordURL, matching: ownership) }
            return true
        }
        let teardown = Task {
            let success = await termination.value
            stopping = nil
            if success {
                process = nil
                self.ownership = nil
                remember("Helper stopped")
            } else {
                remember("Could not verify helper exit")
                await publish(.error, detail: "Could not verify that the Cloudflare helper stopped. A replacement will not be started.")
            }
            return success
        }
        stopping = teardown
        return await teardown.value
    }

    private func publish(_ state: WitnessInternetStatus.State, detail: String) async {
        let status = WitnessInternetStatus(state: state, publicURL: desired?.publicURL ?? "", detail: detail)
        latestStatus = status
        await handler?(status)
    }

    private func startMonitor() {
        guard monitorNetwork, monitor == nil else { return }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        let id = UUID()
        monitorID = id
        monitor.pathUpdateHandler = { [weak self] path in
            let signature = "\(path.status):" + path.availableInterfaces.map { "\($0.type):\($0.name)" }.sorted().joined(separator: ",")
            let online = path.status == .satisfied
            guard let manager = self else { return }
            Task { await manager.pathChanged(signature, online: online, source: id) }
        }
        monitor.start(queue: DispatchQueue(label: "dev.ruruapp.ruru.tunnel-network"))
    }

    private func stopMonitor() { monitor?.cancel(); monitor = nil; monitorID = nil; lastPath = nil }

    func pathChanged(_ signature: String, online: Bool, source: UUID? = nil) async {
        guard source == monitorID, let desired else { return }
        let old = lastPath
        guard old != signature else { return }
        lastPath = signature
        remember(online ? "Network available" : "Network unavailable")
        guard old != nil, online, registered, !retryExhausted, restartTask == nil else { return }
        generation &+= 1
        let ticket = generation
        guard await stopProcess(), ticket == generation else { return }
        await startProcess(desired, ticket: ticket)
    }

    private func startHealthCheck(id: UUID) {
        guard healthTask == nil else { return }
        let interval = healthInterval
        healthTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: interval) } catch { return }
                await self?.checkHealth(id: id)
            }
        }
    }

    private func checkHealth(id: UUID) async {
        guard processID == id, let desired, process?.isRunning == true,
              let base = URL(string: desired.publicURL) else { return }
        var parts = URLComponents(url: base.appendingPathComponent("health"), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "probe", value: UUID().uuidString)]
        guard let url = parts?.url else { return }
        var request = URLRequest(url: url)
        request.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
        let started = ContinuousClock.now
        var status = 0
        let ok: Bool
        do {
            let (data, response) = try await session.data(for: request)
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
            ok = response.url == url && WitnessTransportProbe.validHealth(status: status, data: data)
        } catch { ok = false }
        guard processID == id, !Task.isCancelled else { return }
        let duration = started.duration(to: .now).components
        let ms = duration.seconds * 1000 + duration.attoseconds / 1_000_000_000_000_000
        let result = status == 0 ? "no response" : "HTTP \(status)"
        if ok {
            remember("Route reachable · \(result) · \(ms)ms")
            healthFailures = 0
            lastPublicHealthSuccess = Date()
            stableProbes += 1
            if stableProbes >= 2 { failures = 0 }
            return
        }
        stableProbes = 0
        healthFailures += 1
        remember("Route test failed \(healthFailures)/3 · \(result) · \(ms)ms")
        guard healthFailures >= 3 else { return }
        let ticket = generation
        guard await stopProcess(), ticket == generation else { return }
        await retry("Three public health checks failed.", ticket: ticket)
    }

    static func resolveCloudflaredBinaryURL(bundle: Bundle = .main) throws -> URL {
        guard let url = bundle.url(forResource: "cloudflared", withExtension: nil),
              FileManager.default.isExecutableFile(atPath: url.path) else { throw HelperError.missing }
        return url
    }
    enum HelperError: LocalizedError {
        case missing
        var errorDescription: String? { "The bundled cloudflared helper is missing or not executable." }
    }
}

/// SEC-A-03. Records the running connector so that, after Ruru crashes or is
/// killed, the next launch can stop the orphaned connector before anything else
/// can bind the local port it forwards public traffic to. A process is only
/// signalled when its PID, start time and executable all match the record, so
/// a reused PID is never touched.
public enum ConnectorRecord {
    struct Entry: Codable, Equatable, Sendable {
        let pid: Int32
        let startSeconds: Int
        let startMicroseconds: Int32
        let path: String
    }

    static func entry(for pid: Int32) -> Entry? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid else { return nil }
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        return Entry(pid: pid, startSeconds: start.tv_sec, startMicroseconds: start.tv_usec,
                     path: String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }

    static func parent(of pid: Int32) -> Int32? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 || errno != ENOENT
    }

    /// Publish a complete private record atomically without displacing a
    /// different connector's record, following a symlink or exposing secrets.
    @discardableResult
    static func write(pid: Int32, to url: URL) -> Entry? {
        guard pid > 1, let entry = entry(for: pid),
              URL(fileURLWithPath: entry.path).lastPathComponent == "cloudflared",
              let data = try? JSONEncoder().encode(entry) else { return nil }
        let temporary = url.appendingPathExtension(UUID().uuidString)
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        defer { close(fd); unlink(temporary.path) }
        let written = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        guard written == data.count, fsync(fd) == 0, link(temporary.path, url.path) == 0 else { return nil }
        return entry
    }

    private static func read(_ url: URL) -> Entry? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(), (1...16_384).contains(info.st_size) else { return nil }
        var data = Data(count: Int(info.st_size))
        let count = data.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
        guard count == data.count else { return nil }
        return try? JSONDecoder().decode(Entry.self, from: data)
    }

    static func remove(_ url: URL, matching entry: Entry) {
        if read(url) == entry { unlink(url.path) }
    }

    public enum Outcome: Equatable, Sendable { case none, stopped(pid: Int32), stale, unresolved }

    /// Only signal a verified orphan. Retain a live non-orphan or unreadable
    /// record so a second connector cannot overwrite unresolved ownership.
    @discardableResult
    public static func reapOrphan(record url: URL, requireOrphan: Bool = true) -> Outcome {
        guard exists(url) else { return .none }
        guard let recorded = read(url), recorded.pid > 1,
              URL(fileURLWithPath: recorded.path).lastPathComponent == "cloudflared" else { return .unresolved }
        let pid = recorded.pid
        func ended() -> Bool {
            if let current = entry(for: pid) { return current != recorded }
            return kill(pid, 0) != 0 && errno == ESRCH
        }
        func owned() -> Bool {
            (!requireOrphan || parent(of: pid) == 1) && entry(for: pid) == recorded && read(url) == recorded
        }
        if ended() {
            remove(url, matching: recorded)
            return .stale
        }
        guard owned() else { return .unresolved }
        for signal in [SIGTERM, SIGKILL] {
            if owned() { kill(pid, signal) }
            for _ in 0..<40 {
                if ended() {
                    remove(url, matching: recorded)
                    return .stopped(pid: pid)
                }
                usleep(50_000)
            }
        }
        return .unresolved
    }
}
