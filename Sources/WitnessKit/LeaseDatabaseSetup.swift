import DuckDB
import Darwin
import Foundation

/// Fresh DuckDB authority setup. Existing SQLite authorities require an explicit
/// offline replacement; never initialize empty terms beside their durable state.
enum LeaseDatabaseSetup {
    static let marker = Data("Ruru-DuckDB-authority-v1".utf8)
    static let retiredMarker = Data("SwiftMeshWitness-authority-replaced-by-duckdb-v1".utf8)

    /// Returns the database and, only when it was created now, its fresh
    /// high-water record (already durable).
    static func prepare(url: URL, legacyURL: URL,
                        highWater: LeaseHighWaterFile) throws -> (DuckDBDatabase, created: LeaseHighWater?, existing: LeaseHighWater?) {
        let files = FileManager.default
        let markerURL = url.appendingPathExtension("initialized")
        let legacyMarkerURL = legacyURL.appendingPathExtension("initialized")
        if files.fileExists(atPath: markerURL.path) {
            guard try Data(contentsOf: markerURL) == marker,
                  files.fileExists(atPath: url.path) else {
                throw WitnessError.database("Previously initialized DuckDB storage is missing or damaged. It will not be reset.")
            }
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw WitnessError.database("The database must be a regular file.")
            }
            guard try Data(contentsOf: legacyMarkerURL) == retiredMarker else {
                throw WitnessError.database("The older-app safety marker is missing or damaged.")
            }
            // Verify the record before DuckDB is constructed: opening replays
            // the WAL, and an open that fails before checkpoints are disabled
            // would checkpoint it into the database while refusing to start.
            let existing = try highWater.load()
            return (try DuckDBDatabase(url: url), nil, existing)
        }
        guard !files.fileExists(atPath: url.path) else {
            throw WitnessError.database("An unmarked DuckDB database exists. It will not be replaced or adopted.")
        }
        guard !files.fileExists(atPath: legacyURL.path),
              !files.fileExists(atPath: legacyURL.path + "-wal"),
              !files.fileExists(atPath: legacyURL.path + "-shm"),
              !files.fileExists(atPath: legacyMarkerURL.path) else {
            throw LegacyAuthorityStorageError()
        }
        // A surviving record means this authority already granted terms: its
        // database was removed, and a fresh one must not restart from term 1.
        guard !highWater.exists else { throw LeaseHighWaterError.databaseReplaced }
        let record = LeaseHighWater.fresh()
        // Record first: an interrupted setup then fails closed on next launch.
        try highWater.write(record)
        return (try createFreshDatabase(url: url, legacyURL: legacyURL, lineage: record.lineage), record, nil)
    }

    static func createFreshDatabase(url: URL, legacyURL: URL, lineage: String) throws -> DuckDBDatabase {
        let files = FileManager.default
        // Mark intent before database creation. An interrupted first setup fails
        // closed, rather than trying to create another authority on next launch.
        // Old app binaries reject this marker and cannot use stale SQLite terms.
        try writeMarker(retiredMarker, to: legacyURL.appendingPathExtension("initialized"))
        try writeMarker(marker, to: url.appendingPathExtension("initialized"))
        let database = try DuckDBDatabase(url: url)
        try database.open { connection in
            try database.execute(connection, "BEGIN TRANSACTION")
            do {
                try DuckDBDatabase.createSchema(connection)
                _ = try database.query(connection, "INSERT INTO authority_meta VALUES ('highwater_lineage', ?)") {
                    try $0.bind(lineage, at: 1)
                }
                try database.execute(connection, "COMMIT")
            } catch {
                try? database.execute(connection, "ROLLBACK")
                throw error
            }
            // Put the schema and lineage stamp in the main file now, so losing an
            // early WAL cannot leave an authority whose stamp is missing.
            try database.execute(connection, "CHECKPOINT")
        }
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        try fullSync(url)
        return database
    }

    static func validTerm(_ term: Int64) -> Bool { term >= 0 && term < (1 << 62) }

    /// Flushes a file through the drive's write cache (`F_FULLFSYNC`).
    static func fullSync(_ url: URL) throws {
        let descriptor = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW)
        guard descriptor >= 0 else { throw WitnessError.database("Cannot open storage to flush it.") }
        defer { Darwin.close(descriptor) }
        guard LeaseHighWaterFile.fullSync(descriptor) else { throw WitnessError.database("Cannot flush storage to stable media.") }
    }

    static func writeMarker(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.synchronize()
        try synchronizeDirectory(url.deletingLastPathComponent())
    }

    static func synchronizeDirectory(_ url: URL) throws {
        let directory = Darwin.open(url.path, O_RDONLY)
        guard directory >= 0 else { throw WitnessError.database("Cannot persist the initialization directory.") }
        defer { Darwin.close(directory) }
        guard fsync(directory) == 0 else { throw WitnessError.database("Cannot persist the initialization marker.") }
    }
}
