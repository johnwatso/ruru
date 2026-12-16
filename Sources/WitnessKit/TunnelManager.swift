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
    private var monitor: NWPathMonitor?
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

    init(binaryURL: URL? = nil, retryDelay: Double = 2, monitorNetwork: Bool = true, recordURL: URL? = nil) {
        self.binaryURL = binaryURL
        self.recordURL = recordURL
        self.retryDelay = retryDelay
        self.monitorNetwork = monitorNetwork
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 15
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        session = URLSession(configuration: config)
    }

    func configure(_ configuration: TunnelRuntimeConfiguration?,
                   logger: @escaping @MainActor @Sendable (String) -> Void,
                   statusHandler: @escaping @MainActor @Sendable (WitnessInternetStatus) -> Void) async {
        handler = statusHandler
        if desired == configuration, process?.isRunning == true { return }
        generation &+= 1
        let ticket = generation
        desired = configuration
        failures = 0
        healthFailures = 0
        lastPublicHealthSuccess = nil
        retryExhausted = false
        await stopProcess()
        guard generation == ticket else { return }
        guard let configuration else {
            stopMonitor()
            await publish(.disabled, detail: "Internet access paused")
            return
        }
        startMonitor()
        await startProcess(configuration, ticket: ticket)
    }

    func stopForAppTermination() async {
        generation &+= 1
        desired = nil
        stopMonitor()
        await stopProcess()
    }

    private func startProcess(_ configuration: TunnelRuntimeConfiguration, ticket: UInt64) async {
        guard ticket == generation, desired == configuration, process == nil else { return }
        guard !configuration.tunnelToken.isEmpty else {
            await publish(.error, detail: "Ruru’s tunnel token is missing. Reconnect in Internet Access.")
            return
        }
        await publish(.enabling, detail: "Connecting to Cloudflare…")
        guard ticket == generation else { return }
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
            if let recordURL { ConnectorRecord.write(pid: connector.processIdentifier, to: recordURL) }
            process = connector
            processID = id
            outputBuffer = ""
        } catch {
            await publish(.error, detail: "Could not start the bundled Cloudflare helper: \(error.localizedDescription)")
        }
    }

    private func readOutput(_ text: String, id: UUID) async {
        guard processID == id, desired != nil else { return }
        outputBuffer += text
        let lines = outputBuffer.components(separatedBy: "\n")
        outputBuffer = String((lines.last ?? "").suffix(8192))
        for line in lines.dropLast() {
            remember(line)
            if line.contains("Registered tunnel connection") {
                failures = 0
                await publish(.enabled, detail: "Connected through Cloudflare Tunnel")
                guard processID == id else { return }
                startHealthCheck()
            } else if line.contains("error registering the connection") || line.contains("Register tunnel error from server side") {
                await publish(.error, detail: "Cloudflare rejected the tunnel. Reconnect in Internet Access to refresh its token.")
            }
        }
    }

    private var recentLines: [String] = []

    /// The connector's last output, with long token-like values redacted, for
    /// explaining a tunnel that never connects.
    func recentOutput() -> [String] { recentLines }

    /// Non-secret connector state for the operator's diagnostic view. This is
    /// observation only; consuming it cannot restart the connector or touch
    /// lease authority state.
    func diagnostics() -> WitnessTransportDiagnostics.Connector {
        WitnessTransportDiagnostics.Connector(
            state: latestStatus.state,
            retryAttempts: failures,
            retryExhausted: retryExhausted,
            lastPublicHealthSuccess: lastPublicHealthSuccess,
            consecutivePublicHealthFailures: healthFailures
        )
    }

    private func remember(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let redacted = trimmed.split(separator: " ", omittingEmptySubsequences: false).map { word in
            word.count >= 40 ? "[redacted]" : String(word)
        }.joined(separator: " ")
        recentLines.append(String(redacted.prefix(300)))
        if recentLines.count > 20 { recentLines.removeFirst(recentLines.count - 20) }
    }

    private func exited(id: UUID, status: Int32) async {
        guard processID == id, let desired else { return }
        (process?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        process = nil
        processID = nil
        healthTask?.cancel()
        healthTask = nil
        failures += 1
        guard failures < 5 else {
            retryExhausted = true
            await publish(.error, detail: "Cloudflare stopped after five attempts. Pause and resume Internet Access to retry.")
            return
        }
        let ticket = generation
        await publish(.enabling, detail: "Cloudflare disconnected. Reconnecting…")
        guard generation == ticket else { return }
        restartTask?.cancel()
        let delay = min(30, retryDelay * pow(2, Double(failures - 1)))
        restartTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            await self?.startProcess(desired, ticket: ticket)
        }
    }

    private func stopProcess() async {
        restartTask?.cancel(); restartTask = nil
        healthTask?.cancel(); healthTask = nil
        healthFailures = 0
        let child = process
        process = nil
        processID = nil
        outputBuffer = ""
        child?.terminationHandler = nil
        (child?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        if child != nil, let recordURL { ConnectorRecord.remove(recordURL) }
        guard let child, child.isRunning else { return }
        child.terminate()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(1.5))
        while child.isRunning, clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        if child.isRunning { kill(child.processIdentifier, SIGKILL) }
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
        monitor.pathUpdateHandler = { [weak self] path in
            let signature = "\(path.status):" + path.availableInterfaces.map { "\($0.type):\($0.name)" }.sorted().joined(separator: ",")
            let online = path.status == .satisfied
            guard let manager = self else { return }
            Task { await manager.pathChanged(signature, online: online) }
        }
        monitor.start(queue: DispatchQueue(label: "dev.ruruapp.ruru.tunnel-network"))
    }

    private func stopMonitor() { monitor?.cancel(); monitor = nil; lastPath = nil }

    private func pathChanged(_ signature: String, online: Bool) async {
        let old = lastPath
        lastPath = signature
        guard old != nil, old != signature, online, let desired else { return }
        generation &+= 1
        let ticket = generation
        failures = 0
        await stopProcess()
        await startProcess(desired, ticket: ticket)
    }

    private func startHealthCheck() {
        guard healthTask == nil else { return }
        let ticket = generation
        healthTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                await self?.checkHealth(ticket: ticket)
            }
        }
    }

    private func checkHealth(ticket: UInt64) async {
        guard ticket == generation, let desired, process?.isRunning == true,
              let base = URL(string: desired.publicURL) else { return }
        var parts = URLComponents(url: base.appendingPathComponent("health"), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "probe", value: UUID().uuidString)]
        guard let url = parts?.url else { return }
        var request = URLRequest(url: url)
        request.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
        let ok: Bool
        do {
            let (data, response) = try await session.data(for: request)
            let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            // Recovery 503 still proves the tunnel works; a login/HTML redirect doesn't.
            ok = [200, 503].contains(status) && body?["ready"] is Bool
        } catch { ok = false }
        guard ticket == generation else { return }
        if ok {
            healthFailures = 0
            lastPublicHealthSuccess = Date()
            return
        }
        healthFailures += 1
        guard healthFailures >= 3 else { return }
        generation &+= 1
        let next = generation
        failures = 0
        retryExhausted = false
        await stopProcess()
        await startProcess(desired, ticket: next)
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
    struct Entry: Codable, Equatable {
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
                     path: String(cString: buffer))
    }

    static func parent(of pid: Int32) -> Int32? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    static func write(pid: Int32, to url: URL) {
        guard let entry = entry(for: pid), let data = try? JSONEncoder().encode(entry) else { return }
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        _ = data.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
    }

    static func remove(_ url: URL) { unlink(url.path) }

    public enum Outcome: Equatable, Sendable { case none, stopped(pid: Int32), stale }

    /// Stops the recorded connector if it is still running and has been
    /// orphaned (its parent is launchd). Removes the record either way.
    @discardableResult
    public static func reapOrphan(record url: URL, requireOrphan: Bool = true) -> Outcome {
        guard let data = try? Data(contentsOf: url) else { return .none }
        defer { remove(url) }
        guard let recorded = try? JSONDecoder().decode(Entry.self, from: data),
              recorded.pid > 1, URL(fileURLWithPath: recorded.path).lastPathComponent == "cloudflared",
              let live = entry(for: recorded.pid), live == recorded,
              !requireOrphan || parent(of: recorded.pid) == 1 else { return .stale }
        kill(recorded.pid, SIGTERM)
        for _ in 0..<40 where entry(for: recorded.pid) == recorded { usleep(50_000) }
        if entry(for: recorded.pid) == recorded { kill(recorded.pid, SIGKILL) }
        return .stopped(pid: recorded.pid)
    }
}
