import Darwin
import Foundation
import XCTest

/// Root for logs and disposable databases. Overridable with CHAOS_ROOT.
enum ChaosPaths {
    static let root = ProcessInfo.processInfo.environment["CHAOS_ROOT"]
        ?? FileManager.default.temporaryDirectory.appendingPathComponent("RuruChaos").path
    static var logs: URL { URL(fileURLWithPath: root).appendingPathComponent("logs") }
    static var work: URL { URL(fileURLWithPath: root).appendingPathComponent("work") }
}

let chaosToken = "chaos-shared-service-token-0123456789abcdef"

struct NodeTokenSpec: Codable { let nodeID: String; let token: String; var previousToken: String? = nil }
struct ServiceSpec: Codable {
    var clusterID = "bot"
    var token = chaosToken
    var previousToken: String? = nil
    var leaseSeconds: Double = 10
    var nodeTokens: [NodeTokenSpec]? = nil
}

/// One isolated chaos run: an authority subprocess on a temp database, one
/// fault proxy per participant, participant subprocesses, and shared logs.
final class ChaosEnv: @unchecked Sendable {
    let name: String
    let seed: UInt64
    let logDir: URL
    let workDir: URL
    var dbURL: URL
    let orchestrator: JSONLWriter
    let effectsPath: String
    private(set) var authority: Process?
    private var authorityInput: FileHandle?
    private(set) var authorityPort: UInt16 = 0
    private var commandSequence = 0
    private(set) var proxies: [String: FaultProxy] = [:]
    private(set) var participants: [String: Process] = [:]
    private var instanceCounter: [String: Int] = [:]
    let startedNs = ChaosTime.nowNs()
    var services = [ServiceSpec()]
    var extra: [String: Any] = [:]
    var rng: SeededRNG

    static var products: URL { Bundle(for: ChaosEnv.self).bundleURL.deletingLastPathComponent() }

    init(_ name: String, seed: UInt64 = 1, dbDirectory: URL? = nil) throws {
        self.name = name
        self.seed = seed
        rng = SeededRNG(seed: seed ^ 0xC0FFEE)
        logDir = ChaosPaths.logs.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: logDir)
        try FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
        workDir = ChaosPaths.work.appendingPathComponent("\(name)-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        dbURL = (dbDirectory ?? workDir.appendingPathComponent("db")).appendingPathComponent("leases.duckdb")
        orchestrator = JSONLWriter(path: logDir.appendingPathComponent("orchestrator.jsonl").path)
        effectsPath = logDir.appendingPathComponent("effects.jsonl").path
        FileManager.default.createFile(atPath: effectsPath, contents: nil)
        mark("scenario_start", ["seed": seed])
    }

    func mark(_ event: String, _ extra: [String: Any] = [:]) {
        var line = extra
        line["ev"] = event
        orchestrator.write(line)
    }

    // MARK: Authority

    func writeServices(_ specs: [ServiceSpec]) throws -> String {
        let path = workDir.appendingPathComponent("services-\(UUID().uuidString.prefix(6)).json").path
        try JSONEncoder().encode(specs).write(to: URL(fileURLWithPath: path))
        return path
    }

    /// Starts the authority helper. Returns false if it exited (failed closed).
    @discardableResult
    func startAuthority(timeout: Double = 15) throws -> Bool {
        let portFile = workDir.appendingPathComponent("port").path
        try? FileManager.default.removeItem(atPath: portFile)
        let process = Process()
        process.executableURL = Self.products.appendingPathComponent("ChaosAuthority")
        process.arguments = ["--db", dbURL.path, "--port-file", portFile,
                             "--log", logDir.appendingPathComponent("authority.jsonl").path,
                             "--services", try writeServices(services)]
        let input = Pipe()
        process.standardInput = input
        let stderrPath = logDir.appendingPathComponent("authority.stderr").path
        if !FileManager.default.fileExists(atPath: stderrPath) { FileManager.default.createFile(atPath: stderrPath, contents: nil) }
        let stderr = FileHandle(forWritingAtPath: stderrPath)!
        stderr.seekToEndOfFile()
        process.standardError = stderr
        process.standardOutput = stderr
        try process.run()
        authority = process
        authorityInput = input.fileHandleForWriting
        mark("authority_spawn", ["pid": Int(process.processIdentifier)])
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let text = try? String(contentsOfFile: portFile, encoding: .utf8), let port = UInt16(text) {
                authorityPort = port
                for proxy in proxies.values { proxy.setUpstream(port) }
                mark("authority_ready", ["port": Int(port), "pid": Int(process.processIdentifier)])
                return true
            }
            if !process.isRunning {
                mark("authority_exited", ["status": Int(process.terminationStatus)])
                authority = nil
                return false
            }
            usleep(10_000)
        }
        XCTFail("authority did not become ready")
        return false
    }

    func signalAuthority(_ signal: Int32) {
        guard let authority else { return }
        mark("authority_signal", ["sig": Int(signal), "pid": Int(authority.processIdentifier)])
        kill(authority.processIdentifier, signal)
        if signal == SIGKILL || signal == SIGTERM {
            ChaosProcess.awaitExit(authority)
            self.authority = nil
            authorityInput = nil
        }
    }

    /// Sends a command and waits for its acknowledgement line.
    @discardableResult
    func command(_ text: String, timeout: Double = 20) -> [String: Any]? {
        // Writing to the stdin of an authority that has already exited raises
        // SIGPIPE, which silently kills the test process (test20, clean stop).
        guard let authorityInput, authority?.isRunning == true else { return nil }
        commandSequence += 1
        let sequence = "c\(commandSequence)"
        mark("authority_command", ["cmd": text, "seq": sequence])
        Darwin.signal(SIGPIPE, SIG_IGN)
        guard (try? authorityInput.write(contentsOf: Data("\(sequence) \(text)\n".utf8))) != nil else { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            for line in Self.readJSONL(logDir.appendingPathComponent("authority.jsonl")).reversed()
                where line["ev"] as? String == "ack" && line["seq"] as? String == sequence {
                if text.hasPrefix("reopen") || text.hasPrefix("start-listener") { refreshPort() }
                return line
            }
            usleep(20_000)
        }
        return nil
    }

    func refreshPort() {
        let portFile = workDir.appendingPathComponent("port").path
        if let text = try? String(contentsOfFile: portFile, encoding: .utf8), let port = UInt16(text) {
            authorityPort = port
            for proxy in proxies.values { proxy.setUpstream(port) }
            mark("authority_port", ["port": Int(port)])
        }
    }

    func configure(_ specs: [ServiceSpec]) -> Bool {
        services = specs
        let reply = command("configure \(try! writeServices(specs))")
        return reply?["ok"] as? Bool == true
    }

    // MARK: Participants

    func proxy(_ label: String) -> FaultProxy {
        if let proxy = proxies[label] { return proxy }
        let proxy = FaultProxy(name: label, upstream: authorityPort, seed: seed &+ UInt64(proxies.count + 1) &* 7919,
                               logPath: logDir.appendingPathComponent("proxy-\(label).jsonl").path)
        proxies[label] = proxy
        return proxy
    }

    /// Starts a participant subprocess behind its own proxy. `label` names the
    /// network path (proxy); `node` is the identity sent to Ruru.
    @discardableResult
    func startParticipant(_ label: String, node: String? = nil, token: String = chaosToken, retryMs: Int = 1000,
                          effectMs: Int = 5, periodMs: Int = 50, confirmWork: Bool = false,
                          externalEffect: Bool = false, pauseBeforeCommit: Bool = false) throws -> String {
        let node = node ?? label
        instanceCounter[label, default: 0] += 1
        let instance = "\(label)#\(instanceCounter[label]!)"
        let proxy = self.proxy(label)
        let process = Process()
        process.executableURL = Self.products.appendingPathComponent("ChaosParticipant")
        process.arguments = ["--endpoint", "http://127.0.0.1:\(proxy.port)", "--cluster", "bot", "--node", node,
                             "--name", "Chaos \(label)", "--token", token, "--instance", instance,
                             "--log", logDir.appendingPathComponent("p-\(instance).jsonl").path,
                             "--effects", effectsPath, "--retry-ms", "\(retryMs)",
                             "--effect-ms", "\(effectMs)", "--period-ms", "\(periodMs)"]
        if externalEffect { process.arguments?.append(contentsOf: ["--external-effect", "yes"]) }
        if pauseBeforeCommit { process.arguments?.append(contentsOf: ["--pause-before-commit", "yes"]) }
        if confirmWork { process.arguments?.append(contentsOf: ["--confirm-work", "yes"]) }
        let stderrPath = logDir.appendingPathComponent("participants.stderr").path
        if !FileManager.default.fileExists(atPath: stderrPath) { FileManager.default.createFile(atPath: stderrPath, contents: nil) }
        let stderr = FileHandle(forWritingAtPath: stderrPath)!
        stderr.seekToEndOfFile()
        process.standardError = stderr
        process.standardOutput = stderr
        try process.run()
        participants[instance] = process
        mark("participant_spawn", ["inst": instance, "node": node, "pid": Int(process.processIdentifier)])
        return instance
    }

    func signal(_ instance: String, _ signal: Int32) {
        guard let process = participants[instance] else { return }
        mark("participant_signal", ["inst": instance, "sig": Int(signal)])
        kill(process.processIdentifier, signal)
        if signal == SIGKILL {
            ChaosProcess.awaitExit(process)
            mark("participant_dead", ["inst": instance])
            participants[instance] = nil
        }
    }

    func stopGracefully(_ instance: String, timeout: Double = 15) {
        guard let process = participants[instance] else { return }
        mark("participant_signal", ["inst": instance, "sig": Int(SIGTERM)])
        kill(process.processIdentifier, SIGTERM)
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline { usleep(10_000) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL); ChaosProcess.awaitExit(process) }
        mark("participant_dead", ["inst": instance, "graceful": true])
        participants[instance] = nil
    }

    func sleep(_ seconds: Double) async { try? await Task.sleep(for: .milliseconds(Int(seconds * 1000))) }

    /// Current owner instance according to participant logs (latest owner
    /// event whose deadline is in the future and not followed by a loss).
    func currentOwners() -> [String] {
        let now = ChaosTime.nowNs()
        var owners: [String] = []
        for (instance, _) in participants {
            let events = Self.readJSONL(logDir.appendingPathComponent("p-\(instance).jsonl"))
            guard let last = events.last(where: { ["owner", "standby", "unavailable", "maintain_exit"].contains($0["ev"] as? String ?? "") }) else { continue }
            if last["ev"] as? String == "owner", let deadline = (last["deadline"] as? NSNumber)?.int64Value, deadline > now {
                owners.append(instance)
            }
        }
        return owners.sorted()
    }

    func waitForOwner(excluding: Set<String> = [], timeout: Double) async -> (String, Double)? {
        let start = ChaosTime.nowNs()
        while Double(ChaosTime.nowNs() - start) / 1e9 < timeout {
            if let owner = currentOwners().first(where: { !excluding.contains($0) }) {
                return (owner, Double(ChaosTime.nowNs() - start) / 1e9)
            }
            await sleep(0.02)
        }
        return nil
    }

    // MARK: Teardown

    func finish(file: StaticString = #filePath, line: UInt = #line) -> ChaosAnalysis {
        mark("scenario_end")
        let endNs = ChaosTime.nowNs()
        for (instance, process) in participants {
            kill(process.processIdentifier, SIGCONT)
            kill(process.processIdentifier, SIGKILL)
            ChaosProcess.awaitExit(process)
            mark("participant_dead", ["inst": instance, "teardown": true])
        }
        participants = [:]
        if authority != nil {
            _ = command("exit", timeout: 5)
            if let authority, authority.isRunning { kill(authority.processIdentifier, SIGKILL); ChaosProcess.awaitExit(authority) }
            authority = nil
        }
        for proxy in proxies.values { proxy.stop() }
        usleep(200_000)
        let analysis = ChaosAnalysis(logDir: logDir, endNs: endNs)
        analysis.write(name: name, seed: seed, extra: extra)
        try? FileManager.default.removeItem(at: workDir)
        return analysis
    }

    static func readJSONL(_ url: URL) -> [[String: Any]] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        var lines: [[String: Any]] = []
        for slice in data.split(separator: 0x0A) where !slice.isEmpty {
            if let object = try? JSONSerialization.jsonObject(with: Data(slice)) as? [String: Any] { lines.append(object) }
        }
        return lines
    }
}

/// Samples RSS and CPU of a process with `ps`.
final class ResourceSampler: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [(rssKB: Double, cpu: Double)] = []
    private var running = true
    private let pid: Int32

    init(pid: Int32, interval: Double = 0.5) {
        self.pid = pid
        let thread = Thread { [self] in
            while true {
                lock.lock(); let go = running; lock.unlock()
                if !go { return }
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/ps")
                process.arguments = ["-o", "rss=,%cpu=", "-p", "\(pid)"]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                try? process.run()
                ChaosProcess.awaitExit(process)
                let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let parts = text.split(whereSeparator: { $0 == " " || $0 == "\n" }).compactMap { Double($0) }
                if parts.count >= 2 { lock.lock(); samples.append((parts[0], parts[1])); lock.unlock() }
                usleep(useconds_t(interval * 1e6))
            }
        }
        thread.start()
    }

    func stop() -> [String: Any] {
        lock.lock(); running = false; let copy = samples; lock.unlock()
        guard !copy.isEmpty else { return ["samples": 0] }
        let rss = copy.map(\.rssKB), cpu = copy.map(\.cpu)
        return ["samples": copy.count, "rssMaxMB": rss.max()! / 1024, "rssMinMB": rss.min()! / 1024,
                "cpuMaxPct": cpu.max()!, "cpuMeanPct": cpu.reduce(0, +) / Double(cpu.count)]
    }
}


/// `Process.waitUntilExit()` relies on the calling thread's run loop and can
/// hang forever when called from a Swift concurrency thread after SIGKILL (seen
/// in test02 on 2026-12-14). Reap with `waitpid` instead, bounded.
enum ChaosProcess {
    static func awaitExit(_ process: Process, timeout: Double = 20) {
        let pid = process.processIdentifier
        guard pid > 0 else { return }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            var status: Int32 = 0
            let reaped = waitpid(pid, &status, WNOHANG)
            if reaped == pid || (reaped == -1 && errno == ECHILD) { return }
            if !process.isRunning { return }
            usleep(10_000)
        }
        kill(pid, SIGKILL)
    }
}
