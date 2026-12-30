import Foundation
import WitnessKit

extension WitnessAppModel {
    func guardOwner(for clusterID: String) -> String {
        guard let lease = lease(for: clusterID), lease.remainingSeconds > 0 else { return "No active owner" }
        return nodeDisplayName(for: lease.ownerNodeID, reportedName: lease.ownerNodeName, clusterID: clusterID)
    }
    func lease(for clusterID: String) -> LeaseStatus? {
        snapshot?.leases.first { $0.clusterID == clusterID }
    }
    func service(for clusterID: String) -> GuardedService? { configuration.guardedServices.first { $0.clusterID == clusterID } }
    func serviceName(for clusterID: String) -> String { service(for: clusterID)?.name ?? clusterID }
    func events(for clusterID: String) -> [WitnessEvent] { (snapshot?.events ?? []).filter { $0.clusterID == clusterID } }
    func knownNodes(for clusterID: String) -> [String] {
        var nodes = Set(events(for: clusterID).map(\.nodeID))
        nodes.formUnion(participantObservations.filter { $0.clusterID == clusterID }.map(\.nodeID))
        nodes.formUnion(operationalObservations.filter { $0.clusterID == clusterID }.map(\.nodeID))
        if let owner = lease(for: clusterID)?.ownerNodeID, !owner.isEmpty { nodes.insert(owner) }
        return nodes.sorted()
    }
    /// Known nodes split into current servers and earlier identities. A node ID seen only in
    /// history is an "earlier identity" when a live, same-named server has replaced it
    /// (a reinstall or reset mints a new ID). Anything reporting, owning, paired or preferred stays current.
    func groupedKnownNodes(for clusterID: String) -> (current: [String], earlier: [String]) {
        let all = knownNodes(for: clusterID)
        let service = service(for: clusterID)
        let preferred = service.flatMap { configuration.primaryPreference(for: $0.id).preferredPrimaryNodeID }
        let owner = (lease(for: clusterID)?.remainingSeconds ?? 0) > 0 ? lease(for: clusterID)?.ownerNodeID : nil
        let paired = Set((pairedNodes[clusterID] ?? []).map(\.nodeID))
        func name(_ node: String) -> String? {
            let value = nodeDisplayName(for: node, reportedName: reportedName(for: node, clusterID: clusterID), clusterID: clusterID)
            return value == "Unnamed server" ? nil : value
        }
        func isLive(_ node: String) -> Bool {
            participant(for: node, clusterID: clusterID) != nil || operationalStatus(for: node, clusterID: clusterID) != nil
                || node == owner || paired.contains(node)
        }
        let dismissed = Set(service?.dismissedNodeIDs ?? [])
        let grouped = KnownNodeGrouping.group(nodes: all, names: Dictionary(uniqueKeysWithValues: all.compactMap { node in name(node).map { (node, $0) } }),
                                       live: Set(all.filter(isLive)), pinned: Set([preferred].compactMap { $0 }))
        // Dismissed IDs vanish unless something now makes them current again.
        let hidden = Set(grouped.earlier.filter { dismissed.contains($0) })
        return (grouped.current.filter { !(dismissed.contains($0) && !isLive($0) && $0 != preferred) },
                grouped.earlier.filter { !hidden.contains($0) })
    }

    /// Hides earlier identities from Known Servers. Never edits leases, terms or history.
    func forgetEarlierIdentities(for clusterID: String) async throws {
        guard !busy, !internetBusy, !savingConfiguration, !shuttingDown else { throw WitnessStorage.ConfigurationError.invalid }
        let earlier = groupedKnownNodes(for: clusterID).earlier
        guard !earlier.isEmpty else { return }
        var draft = configuration
        guard let index = draft.services.firstIndex(where: { $0.clusterID == clusterID }) else {
            throw WitnessStorage.ConfigurationError.invalid
        }
        draft.services[index].dismissedNodeIDs = Array((Set(draft.services[index].dismissedNodeIDs).union(earlier)).sorted().suffix(256))
        guard draft.isValid else { throw WitnessStorage.ConfigurationError.invalid }
        try checkpointConfiguration(draft)
    }
    /// A reporting server that carries the preferred primary's name when the preferred ID itself is
    /// silent: the same machine under a newer ID. Nil when absent or ambiguous; never applied automatically.
    func liveReplacementForPreferredPrimary(for clusterID: String) -> String? {
        guard let service = service(for: clusterID),
              let preferred = configuration.primaryPreference(for: service.id).preferredPrimaryNodeID,
              participant(for: preferred, clusterID: clusterID) == nil else { return nil }
        func name(_ node: String) -> String {
            nodeDisplayName(for: node, reportedName: reportedName(for: node, clusterID: clusterID), clusterID: clusterID)
        }
        let wanted = name(preferred)
        guard wanted != "Unnamed server" else { return nil }
        let matches = participantObservations.filter {
            $0.clusterID == clusterID && $0.nodeID != preferred && name($0.nodeID) == wanted
        }
        return matches.count == 1 ? matches[0].nodeID : nil
    }
    func reportedName(for nodeID: String, clusterID: String) -> String? {
        if let name = participant(for: nodeID, clusterID: clusterID)?.nodeName { return name }
        let lease = lease(for: clusterID)
        if lease?.ownerNodeID == nodeID { return lease?.ownerNodeName }
        return events(for: clusterID).first { $0.nodeID == nodeID }?.nodeName
    }
    func participant(for nodeID: String, clusterID: String) -> ParticipantObservation? {
        participantObservations.first { $0.clusterID == clusterID && $0.nodeID == nodeID }
    }
    func operationalStatus(for nodeID: String, clusterID: String) -> OperationalStatusObservation? {
        operationalObservations.first { $0.clusterID == clusterID && $0.nodeID == nodeID }
    }

    func nodeDisplayName(for nodeID: String, reportedName: String?, clusterID: String? = nil) -> String {
        let service = clusterID.flatMap(service(for:))
        return service?.nodeDisplayNames[nodeID] ?? WitnessNodeName.normalized(reportedName) ?? "Unnamed server"
    }

    func saveNodeDisplayName(_ name: String, for nodeID: String, clusterID: String) throws {
        guard !busy, !internetBusy, !savingConfiguration, !shuttingDown else { throw WitnessStorage.ConfigurationError.invalid }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nodeID.isEmpty, nodeID.utf8.count <= 128,
              trimmed.isEmpty || WitnessNodeName.normalized(trimmed) != nil else {
            throw WitnessStorage.ConfigurationError.invalidNodeName
        }
        var draft = configuration
        guard let index = draft.services.firstIndex(where: { $0.clusterID == clusterID }) else {
            throw WitnessStorage.ConfigurationError.invalid
        }
        draft.services[index].nodeDisplayNames[nodeID] = trimmed.isEmpty ? nil : trimmed
        guard draft.isValid else { throw WitnessStorage.ConfigurationError.invalidNodeName }
        // A cosmetic rename must never restart the listener or change a lease.
        try checkpointConfiguration(draft)
        console.recordLocal("Updated device name", target: nodeID)
    }

    func addGuardedService(name: String, clusterID: String, kind: GuardedService.Kind,
                           leaseSeconds: Int = GuardedService.defaultLeaseSeconds, iconPNG: Data? = nil, pairedOnly: Bool = false) async throws {
        guard !busy, !internetBusy, !savingConfiguration, !shuttingDown else { throw WitnessStorage.ConfigurationError.invalid }
        var saved = configuration
        var service = GuardedService(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                     clusterID: clusterID.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind,
                                     leaseSeconds: leaseSeconds)
        if pairedOnly {
            service.requireLeaseSessions = true
            service.allowsSharedToken = false
        }
        saved.services.append(service)
        guard saved.isValid else { throw WitnessStorage.ConfigurationError.invalid }
        try await withServiceChange {
            try await admitService(service, configuration: saved)
            if let iconPNG { setServiceIcon(iconPNG, for: service.id) }
            console.recordLocal("Added service", target: service.id)
        }
    }

    func removeGuardedService(id: String) async throws {
        guard !busy, !internetBusy, !savingConfiguration, !shuttingDown else { throw WitnessStorage.ConfigurationError.invalid }
        guard let service = configuration.guardedServices.first(where: { $0.id == id }) else {
            throw WitnessStorage.ConfigurationError.invalid
        }
        var saved = configuration
        try saved.removeGuardedService(id: id)
        guard saved.isValid else { throw WitnessStorage.ConfigurationError.invalid }
        try await withServiceChange {
            try await revokeService(service, configuration: saved)
            console.recordLocal("Removed service", target: id)
        }
    }

    /// Renames a service or changes its lease length. Neither interrupts the
    /// current owner: a new length applies from the owner's next renewal.
    func updateService(id: String, name: String, leaseSeconds: Int,
                       requireLeaseSessions: Bool? = nil, allowsSharedToken: Bool? = nil,
                       minimumReadyStandbys: Int? = nil, maximumCheckpointAgeSeconds: Int? = nil) async throws {
        guard !busy, !internetBusy, !savingConfiguration, !shuttingDown else { throw WitnessStorage.ConfigurationError.invalid }
        var saved = configuration
        guard let index = saved.services.firstIndex(where: { $0.id == id }) else { throw WitnessStorage.ConfigurationError.invalid }
        saved.services[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.services[index].leaseSeconds = leaseSeconds
        if let maximumCheckpointAgeSeconds { saved.services[index].maximumCheckpointAgeSeconds = maximumCheckpointAgeSeconds }
        if let minimumReadyStandbys { saved.services[index].minimumReadyStandbys = minimumReadyStandbys }
        if let requireLeaseSessions { saved.services[index].requireLeaseSessions = requireLeaseSessions }
        if let allowsSharedToken { saved.services[index].allowsSharedToken = allowsSharedToken }
        if serviceControls[saved.services[index].clusterID] != nil,
           !saved.services[index].requireLeaseSessions || saved.services[index].allowsSharedToken {
            throw RuruBackup.Failure("Ruru-managed services require individual pairing and lease sessions.")
        }
        guard saved.isValid else { throw WitnessStorage.ConfigurationError.invalid }
        let access = !hasListener || preview ? nil : try prepareAccess(for: saved)
        try await withServiceChange {
            try checkpointConfiguration(saved)
            if let access { try await configureListener(access) }
            console.recordLocal("Edited service", target: id)
        }
    }

    func setPreferredPrimary(_ nodeID: String?, for serviceID: String) async throws {
        guard !busy, !internetBusy, !savingConfiguration, !shuttingDown else { throw WitnessStorage.ConfigurationError.invalid }
        var saved = configuration
        guard try saved.setPreferredPrimary(nodeID, for: serviceID) else { return }
        guard saved.isValid else { throw WitnessStorage.ConfigurationError.invalidPrimaryPreference }
        let access = !hasListener ? nil : try prepareAccess(for: saved)
        try await withServiceChange {
            // Publish operator intent only after its durable configuration checkpoint.
            // The same store, leases and authority clock stay alive.
            try checkpointConfiguration(saved)
            do { if let access { try await configureListener(access) } }
            catch {
                await failListener(error.localizedDescription)
                throw error
            }
            console.recordLocal("Changed preferred primary", target: serviceID)
        }
    }

    // MARK: Setup

    /// Records setup choices (completion, local-only testing) without
    /// touching services or the listener.
    func updateSetup(_ change: (inout RuruSetupState) -> Void) async throws {
        var draft = configuration
        change(&draft.setup)
        guard draft.setup != configuration.setup else { return }
        try await saveConfiguration(draft)
    }

    /// A readable, unique cluster ID from a service name: "Media Server" → "media-server".
    func suggestedClusterID(for name: String) -> String {
        let slug = name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
            .split(separator: "-").joined(separator: "-")
        let base = String((slug.isEmpty ? "service" : slug).prefix(48))
        var candidate = base, index = 2
        while configuration.services.contains(where: { $0.clusterID == candidate }) {
            candidate = base + "-\(index)"; index += 1
        }
        return candidate
    }
}
