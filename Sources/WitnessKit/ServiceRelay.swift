import Foundation

/// Live, bounded ciphertext only. A router replacement (including revocation)
/// discards all slots. No DuckDB, Keychain or lease actor work while copying.
actor ServiceRelay {
    struct Command: Decodable {
        enum Action: String, Decodable { case directory, put, get, acknowledge, cancel }
        let action: Action
        let chunkBytes: Int?
        let leaseID: String?
        let recipient: String?
        let term: Int64?
        let transferID: UUID?
        let offset: Int?
        let total: Int?
        let data: Data?
    }

    private struct Address: Hashable {
        let cluster: String
        let recipient: String
    }

    private final class Slot {
        let id: UUID
        let term: Int64
        let total: Int
        var data = Data()
        let began: ContinuousClock.Instant
        var acknowledged = false
        var expiry: ContinuousClock.Instant

        init(id: UUID, term: Int64, total: Int, now: ContinuousClock.Instant) {
            self.began = now
            self.id = id
            self.term = term
            self.total = total
            expiry = now + .seconds(180)
        }
    }

    private struct Reply: Encodable {
        let owner: String
        let term: Int64
        var chunkBytes: Int?
        var keys: [String: Data]?
        var receipts: [String: UUID]?
        var transferID: UUID?
        var total: Int?
        var offset: Int?
        var data: Data?
    }

    private var slots = [Address: Slot]()
    private static let largeChunk = 32 * 1024
    private static let maximum = 2 * 1024 * 1024

    enum Refresh: Sendable {
        case downloaded(UUID)
        case acknowledged(UUID, uploadAge: Double)
    }

    func handle(_ command: Command, cluster: String, caller: String, owner: String, term: Int64,
                keys: [String: Data]) -> (LeaseReply, Refresh?) {
        let response = process(command, cluster: cluster, caller: caller, owner: owner, term: term, keys: keys)
        guard response.status == 200, let slot = slots[Address(cluster: cluster, recipient: caller)] else {
            return (response, nil)
        }
        if command.action == .get, let offset = command.offset, offset + (command.chunkBytes ?? 2048) >= slot.total {
            return (response, .downloaded(slot.id))
        }
        if command.action == .acknowledge {
            let age = slot.began.duration(to: .now).components
            return (response, .acknowledged(slot.id, uploadAge: Double(age.seconds) + Double(age.attoseconds) / 1e18))
        }
        return (response, nil)
    }

    private func process(_ command: Command, cluster: String, caller: String, owner: String, term: Int64,
                         keys: [String: Data]) -> LeaseReply {
        let now = ContinuousClock.now
        slots = slots.filter { $0.value.expiry > now && ($0.key.cluster != cluster || $0.value.term == term) }
        var reply = Reply(owner: owner, term: term)
        let conflict = LeaseReply.error("relay_changed", status: 409)
        let invalid = LeaseReply.error("invalid_request", status: 400)
        let destination = command.recipient ?? caller
        let address = Address(cluster: cluster, recipient: destination)
        guard command.action == .directory || command.term == term else { return conflict }
        guard !Task.isCancelled else { return .error("request_cancelled", status: 503) }
        let chunk = command.chunkBytes ?? 2048
        guard chunk == 2048 || chunk == Self.largeChunk else { return invalid }
        switch command.action {
        case .directory:
            reply.chunkBytes = Self.largeChunk
            reply.keys = keys
            reply.receipts = Dictionary(uniqueKeysWithValues: slots.compactMap { key, slot in
                guard key.cluster == cluster, slot.acknowledged else { return nil }
                return (key.recipient, slot.id)
            })
        case .put:
            guard caller == owner, destination != caller, keys[destination] != nil,
                  let id = command.transferID, let total = command.total, (28...Self.maximum).contains(total),
                  let offset = command.offset, (0..<total).contains(offset),
                  let bytes = command.data, bytes.count == min(total - offset, chunk) else { return invalid }
            if slots[address]?.id != id {
                guard offset == 0 else { return conflict }
                let used = slots.filter { $0.key != address }.values.reduce(0) { $0 + ($1.acknowledged ? 0 : $1.total) }
                guard used + total <= 8 * 1024 * 1024, slots.count < 128 || slots[address] != nil else {
                    return .error("relay_busy", status: 429)
                }
                slots[address] = Slot(id: id, term: term, total: total, now: now)
            }
            guard let slot = slots[address], slot.total == total, !slot.acknowledged else { return conflict }
            if offset == slot.data.count {
                slot.data.append(bytes)
                slot.expiry = now + .seconds(180)
            } else if offset + bytes.count > slot.data.count || slot.data[offset..<(offset + bytes.count)] != bytes {
                return conflict
            }
            reply.offset = slot.data.count
        case .get, .acknowledge:
            guard caller == destination, caller != owner else { return .error("recipient_required", status: 403) }
            guard let slot = slots[address], slot.term == term else { return conflict }
            if command.action == .acknowledge {
                guard slot.id == command.transferID, slot.acknowledged || slot.data.count == slot.total else { return conflict }
                slot.acknowledged = true
                slot.data = Data()
                slot.expiry = now + .seconds(180)
            } else {
                guard let offset = command.offset, offset >= 0, offset < slot.total,
                      slot.data.count == slot.total, command.transferID == slot.id || (command.transferID == nil && offset == 0)
                else { return conflict }
                reply.transferID = slot.id
                reply.total = slot.total
                reply.offset = offset
                reply.data = slot.data.subdata(in: offset..<min(offset + chunk, slot.total))
            }
        case .cancel:
            guard caller == owner || caller == destination, let id = command.transferID, slots[address]?.id == id else { return conflict }
            slots[address] = nil
        }
        guard let data = try? JSONEncoder().encode(reply) else { return invalid }
        return LeaseReply(status: 200, body: data)
    }
}
