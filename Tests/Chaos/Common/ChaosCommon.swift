import Darwin
import Foundation

/// Shared timeline for every chaos process. All timestamps are nanoseconds of
/// CLOCK_MONOTONIC_RAW, which is system-wide, so the test process, the
/// authority helper and every participant subprocess share one clock.
enum ChaosTime {
    private static let origin: (ContinuousClock.Instant, UInt64) = (ContinuousClock.now, clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW))

    static func nowNs() -> Int64 { Int64(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) }

    /// Converts a ContinuousClock instant onto the shared nanosecond timeline.
    static func ns(_ instant: ContinuousClock.Instant) -> Int64 {
        let delta = origin.0.duration(to: instant).components
        return Int64(origin.1) + delta.seconds * 1_000_000_000 + delta.attoseconds / 1_000_000_000
    }
}

/// Append-only JSON lines. O_APPEND writes of one line are atomic with respect
/// to the file offset, so several processes may share one file.
final class JSONLWriter: @unchecked Sendable {
    private let fd: Int32
    private let lock = NSLock()

    init(path: String) {
        fd = Darwin.open(path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        precondition(fd >= 0, "cannot open \(path)")
    }

    deinit { Darwin.close(fd) }

    func write(_ object: [String: Any]) {
        var object = object
        if object["t"] == nil { object["t"] = ChaosTime.nowNs() }
        guard var data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        data.append(0x0A)
        lock.lock(); defer { lock.unlock() }
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(fd, raw.baseAddress! + offset, raw.count - offset)
                if n <= 0 { break }
                offset += n
            }
        }
    }
}

/// SplitMix64: small, seedable, reproducible.
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

func chaosArguments() -> [String: String] {
    var result: [String: String] = [:]
    var iterator = CommandLine.arguments.dropFirst().makeIterator()
    while let key = iterator.next() {
        guard key.hasPrefix("--") else { continue }
        result[String(key.dropFirst(2))] = iterator.next() ?? ""
    }
    return result
}
