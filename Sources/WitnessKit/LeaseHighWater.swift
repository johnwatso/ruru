import CryptoKit
import Darwin
import Foundation

/// The authority's safety kernel: the highest term ever granted per service,
/// and whether a grant may still be outstanding, in a small file beside the
/// database. It is written and flushed to stable storage (`F_FULLFSYNC`)
/// before any new grant is acknowledged, so terms never decrease and restart
/// quarantine covers every grant that may still be valid, even if DuckDB loses
/// or rolls back committed rows.
///
/// See Documentation/REMEDIATION_DESIGN_0.2.1.md §1.
struct LeaseHighWater: Codable, Equatable, Sendable {
    /// The session the authority last granted for a service.
    struct Session: Codable, Equatable, Sendable {
        var owner: String
        /// Nil for a legacy (0.2.0 protocol) session.
        var instance: String?
        /// SHA-256 of the client's session secret, hex. Nil for a legacy session.
        var leaseHash: String?
    }

    struct Cluster: Codable, Equatable, Sendable {
        /// The highest term ever granted. New sessions always get a greater term.
        var term: Int64
        /// True while any grant for this service may still be valid.
        var outstanding: Bool
        /// The longest remaining time granted to any possibly outstanding grant.
        var maxExpiresIn: Double
        /// The last session granted, which is the only one that can be outstanding.
        var session: Session?
    }

    static let currentFormat = 1
    /// How the record began: a fresh authority, a 0.2.0 migration, or a restore.
    enum Origin: String, Codable, Sendable { case fresh, migration, restore }

    var format = LeaseHighWater.currentFormat
    var lineage: String
    var origin: Origin
    var sequence: Int64
    var clusters: [String: Cluster]
    var controls: [String: ServiceControl]?

    static func fresh(origin: Origin = .fresh) -> LeaseHighWater {
        LeaseHighWater(lineage: UUID().uuidString.lowercased(), origin: origin, sequence: 0, clusters: [:])
    }

    func validate() throws {
        guard format == Self.currentFormat, UUID(uuidString: lineage) != nil, sequence >= 0,
              clusters.count <= 1024 else { throw LeaseHighWaterError.damaged }
        if let controls {
            guard controls.count <= 1024, controls.allSatisfy({ !$0.key.isEmpty && $0.key.utf8.count <= 128 && $0.value.valid })
                else { throw LeaseHighWaterError.damaged }
        }
        for (cluster, value) in clusters {
            guard !cluster.isEmpty, cluster.utf8.count <= 128, LeaseDatabaseSetup.validTerm(value.term),
                  value.maxExpiresIn.isFinite, value.maxExpiresIn >= 0,
                  value.maxExpiresIn <= LeaseStore.leaseDurationRange.upperBound else { throw LeaseHighWaterError.damaged }
        }
    }

    static func hash(_ secret: String) -> String {
        SHA256.hash(data: Data(secret.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

enum LeaseHighWaterError: LocalizedError, Equatable {
    case damaged, missing, rolledBack, lineageMismatch, databaseReplaced, writeFailed

    var errorDescription: String? {
        switch self {
        case .damaged: "The ownership high-water record is damaged. Restore Ruru from a backup; it will not be reset."
        case .missing: "The ownership high-water record is missing. Restore Ruru from a backup; it will not be recreated."
        case .rolledBack: "The ownership high-water record is older than the database. Restore Ruru from a backup."
        case .lineageMismatch: "The ownership high-water record belongs to a different database. Restore Ruru from a backup."
        case .databaseReplaced: "The ownership database was replaced while its high-water record remains. Restore Ruru from a backup."
        case .writeFailed: "The ownership high-water record could not be saved to stable storage."
        }
    }
}

/// Atomic, fully flushed storage for `LeaseHighWater`.
struct LeaseHighWaterFile: Sendable {
    let url: URL

    init(databaseURL: URL) {
        url = databaseURL.deletingPathExtension().appendingPathExtension("highwater")
    }

    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Nil when the file does not exist. Throws when it exists but is invalid.
    func load() throws -> LeaseHighWater? {
        guard exists else { return nil }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              (values.fileSize ?? 0) <= 1 << 20 else { throw LeaseHighWaterError.damaged }
        let data = try Data(contentsOf: url)
        guard let newline = data.firstIndex(of: 0x0A), newline == data.startIndex + 64 else {
            throw LeaseHighWaterError.damaged
        }
        let digest = String(decoding: data[data.startIndex..<newline], as: UTF8.self)
        let payload = data[data.index(after: newline)...]
        let actual = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        guard digest == actual, let record = try? JSONDecoder().decode(LeaseHighWater.self, from: payload) else {
            throw LeaseHighWaterError.damaged
        }
        try record.validate()
        return record
    }

    /// Writes `record` so that, once this returns, it survives power loss.
    func write(_ record: LeaseHighWater) throws {
        try record.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = try encoder.encode(record)
        guard payload.count + 65 <= 1 << 20 else { throw LeaseHighWaterError.writeFailed }
        let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        var data = Data(digest.utf8)
        data.append(0x0A)
        data.append(payload)
        #if DEBUG
        if let hook = LeaseHighWaterFile.testWriteHook, !hook(record) { throw LeaseHighWaterError.writeFailed }
        #endif
        let directory = url.deletingLastPathComponent()
        let temporary = directory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString.prefix(8)).tmp")
        let descriptor = Darwin.open(temporary.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw LeaseHighWaterError.writeFailed }
        var renamed = false
        defer {
            Darwin.close(descriptor)
            if !renamed { unlink(temporary.path) }
        }
        let written = data.withUnsafeBytes { buffer -> Bool in
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(descriptor, buffer.baseAddress! + offset, buffer.count - offset)
                if count < 0 { if errno == EINTR { continue }; return false }
                offset += count
            }
            return true
        }
        guard written, Self.fullSync(descriptor) else { throw LeaseHighWaterError.writeFailed }
        guard rename(temporary.path, url.path) == 0 else { throw LeaseHighWaterError.writeFailed }
        renamed = true
        // Persist the directory entry, then flush the drive cache again.
        let folder = Darwin.open(directory.path, O_RDONLY)
        guard folder >= 0 else { throw LeaseHighWaterError.writeFailed }
        defer { Darwin.close(folder) }
        guard fsync(folder) == 0, Self.fullSync(descriptor) else { throw LeaseHighWaterError.writeFailed }
    }

    /// `fsync(2)` on macOS does not flush the drive's write cache; `F_FULLFSYNC` does.
    /// Fall back to `fsync` only where the filesystem does not support it (some
    /// network and FUSE volumes report ENOTSUP), never on any other error.
    static func fullSync(_ descriptor: Int32) -> Bool {
        if fcntl(descriptor, F_FULLFSYNC) == 0 { return true }
        return (errno == ENOTSUP || errno == EINVAL) && fsync(descriptor) == 0
    }

    #if DEBUG
    /// Test-only fault injection: return false to make the next write fail.
    nonisolated(unsafe) static var testWriteHook: ((LeaseHighWater) -> Bool)?
    #endif
}
