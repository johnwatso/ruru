import CryptoKit
import Foundation

/// A separate domain-derived X25519 key. The caller keeps the random seed
/// locally in Keychain. Only publicKey is supplied to a pairing request.
public struct RuruTransferIdentity: Sendable {
    private let key: Curve25519.KeyAgreement.PrivateKey
    public var publicKey: Data { key.publicKey.rawRepresentation }

    public init(seed: Data) throws {
        guard seed.count == 32 else { throw RuruError.invalidRequest }
        let derived = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: seed),
            info: Data("Ruru/transfer-identity/v1".utf8), outputByteCount: 32)
        key = try .init(rawRepresentation: derived.withUnsafeBytes { Data($0) })
    }

    func shared(with peer: Data, context: Data) throws -> SymmetricKey {
        let other = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peer)
        let secret = try key.sharedSecretFromKeyAgreement(with: other)
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("Ruru/relay/v1".utf8),
                                               sharedInfo: context, outputByteCount: 32)
    }
}

public struct RuruRelayDirectory: Decodable, Sendable {
    public let owner: String
    public let term: Int64
    public let keys: [String: Data]
    public let receipts: [String: UUID]
    /// Absent on the original v1 authority. Only the negotiated size is sent.
    public let chunkBytes: Int?
    fileprivate var negotiatedChunk: Int? { chunkBytes == 32 * 1024 ? chunkBytes : nil }
}

public struct RuruTransfer: Sendable {
    public let id: UUID
    public let owner: String
    public let term: Int64
    public let payload: Data
}

private struct RelayCommand: Encodable {
    let action: String
    var leaseID: String?
    var recipient: String?
    var term: Int64?
    var transferID: UUID?
    var offset: Int?
    var total: Int?
    var data: Data?
    var chunkBytes: Int?
}

private struct RelayReply: Decodable {
    let owner: String
    let term: Int64
    let transferID: UUID?
    let total: Int?
    let offset: Int?
    let data: Data?
}

extension RuruLeaseClient {
    /// Reserve a ready successor for a graceful departure. The owner still
    /// needs to quiesce, confirm final state, and release its lease.
    public func planDeparture(lease: RuruLease) async throws -> String {
        guard lease.isValid, let leaseID = lease.leaseID else { throw RuruError.invalidRequest }
        let data = try await send("/v1/service/departure", body: JSONEncoder().encode(["leaseID": leaseID]))
        return try JSONDecoder().decode(String.self, from: data)
    }

    public func relayDirectory(lease: RuruLease? = nil) async throws -> RuruRelayDirectory {
        let command = RelayCommand(action: "directory", leaseID: lease?.leaseID)
        let data = try await send("/v1/service/relay", body: JSONEncoder().encode(command))
        return try JSONDecoder().decode(RuruRelayDirectory.self, from: data)
    }

    private func relay(_ command: RelayCommand) async throws -> RelayReply {
        try Task.checkCancellation()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let encoded = try encoder.encode(command)
        guard encoded.count <= (command.chunkBytes == nil ? 4096 : 48 * 1024) else { throw RuruError.invalidRequest }
        let data = try await send("/v1/service/relay", body: encoded)
        let reply = try JSONDecoder().decode(RelayReply.self, from: data)
        guard reply.term == command.term else { throw RuruError.ownershipLost }
        return reply
    }

    private func context(_ directory: RuruRelayDirectory, recipient: String, id: UUID) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return try encoder.encode([configuration.clusterID, directory.owner, recipient, String(directory.term), id.uuidString])
    }

    /// A lost chunk response can be retried at the same offset. Only one
    /// request per transfer is outstanding at a time.
    private func chunk(_ command: RelayCommand) async throws -> RelayReply {
        for retry in 0...2 {
            do { return try await relay(command) }
            catch let error as RuruError {
                guard retry < 2 else { throw error }
                switch error {
                case .transport, .server(status: 429, code: _): try await Task.sleep(for: .seconds(1 + retry))
                default: throw error
                }
            }
        }
        throw RuruError.invalidRequest
    }

    @discardableResult
    public func publish(_ payload: Data, to recipient: String, using identity: RuruTransferIdentity,
                        directory: RuruRelayDirectory, lease: RuruLease) async throws -> UUID {
        guard lease.isValid, lease.isSessionBound, directory.owner == configuration.nodeID,
              lease.term == directory.term, directory.keys[configuration.nodeID] == identity.publicKey,
              recipient != directory.owner, let key = directory.keys[recipient],
              payload.count <= 2 * 1024 * 1024 - 28 else { throw RuruError.invalidRequest }
        let id = UUID()
        let binding = try context(directory, recipient: recipient, id: id)
        let shared = try identity.shared(with: key, context: binding)
        guard let sealed = try AES.GCM.seal(payload, using: shared, authenticating: binding).combined else {
            throw RuruError.invalidRequest
        }
        var offset = 0
        while offset < sealed.count {
            guard lease.isValid else { throw RuruError.ownershipLost }
            let end = min(offset + (directory.negotiatedChunk ?? 2048), sealed.count)
            let response = try await chunk(.init(action: "put", leaseID: lease.leaseID, recipient: recipient, term: lease.term,
                transferID: id, offset: offset, total: sealed.count, data: sealed.subdata(in: offset..<end),
                chunkBytes: directory.negotiatedChunk))
            guard response.offset == end else { throw RuruError.invalidRequest }
            offset = end
        }
        return id
    }

    public func receive(using identity: RuruTransferIdentity, directory: RuruRelayDirectory) async throws -> RuruTransfer? {
        let node = configuration.nodeID
        guard directory.keys[node] == identity.publicKey, node != directory.owner,
              let peer = directory.keys[directory.owner] else { throw RuruError.invalidRequest }
        var sealed = Data()
        var identifier: UUID?
        var total: Int?
        repeat {
            let reply: RelayReply
            do {
                reply = try await chunk(.init(action: "get", term: directory.term, transferID: identifier, offset: sealed.count,
                                              chunkBytes: directory.negotiatedChunk))
            } catch RuruError.server(status: 409, code: "relay_changed") where identifier == nil { return nil }
            guard let id = reply.transferID, let length = reply.total, (28...2 * 1024 * 1024).contains(length),
                  identifier == nil || (identifier == id && total == length), reply.owner == directory.owner,
                  reply.offset == sealed.count, let data = reply.data, data.count == min(directory.negotiatedChunk ?? 2048, length - sealed.count)
            else { throw RuruError.invalidRequest }
            identifier = id
            total = length
            sealed.append(data)
        } while sealed.count != total
        guard let identifier else { throw RuruError.invalidRequest }
        let binding = try context(directory, recipient: node, id: identifier)
        let shared = try identity.shared(with: peer, context: binding)
        let payload = try AES.GCM.open(.init(combined: sealed), using: shared, authenticating: binding)
        return RuruTransfer(id: identifier, owner: directory.owner, term: directory.term, payload: payload)
    }

    /// Call only after the application's durable import and version checks.
    public func acknowledge(_ transfer: RuruTransfer) async throws {
        _ = try await relay(.init(action: "acknowledge", term: transfer.term, transferID: transfer.id))
    }

    public func cancelTransfer(_ id: UUID, recipient: String, term: Int64, lease: RuruLease? = nil) async throws {
        _ = try await relay(.init(action: "cancel", leaseID: lease?.leaseID, recipient: recipient, term: term, transferID: id))
    }
}

/// A heartbeat has no service membership or lease privileges.
public enum RuruHeartbeat {
    public static func checkIn(endpoint: URL, token: String, session: URLSession = RuruLeaseClient.defaultSession) async throws {
        let configuration = RuruConfiguration(endpoint: endpoint, clusterID: "-", nodeID: "-", token: token)
        _ = try await RuruLeaseClient(configuration: configuration, session: session).send("/v1/monitor/check-in", body: Data("{}".utf8))
    }
}
