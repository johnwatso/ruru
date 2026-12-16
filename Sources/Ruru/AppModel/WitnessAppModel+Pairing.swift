import Foundation
import WitnessKit

extension WitnessAppModel {
    /// A single-use code a server can exchange for this service's connection
    /// details, once approved here. Only useful while the listener is running.
    @discardableResult
    func inviteNewService() async throws -> PairingDesk.Code {
        guard state == .running, configuration.guardedServices.count < 32 else {
            throw RuruBackup.Failure("Start the listener and check the service limit first.")
        }
        let code = try await pairing.createServiceInvitation()
        console.recordLocal("Created service invitation")
        await refreshPairingCodes()
        return code
    }

    func approveNewService(_ request: PairingDesk.Request) async throws {
        guard let name = request.proposedService,
              await pairing.pendingRequests().contains(where: { $0.id == request.id }),
              service(for: request.clusterID) == nil else { throw ServiceControlError.stale }
        try await addGuardedService(name: name, clusterID: request.clusterID, kind: .swiftBot,
                                    leaseSeconds: GuardedService.defaultLeaseSeconds(for: .swiftBot), pairedOnly: true)
        try await approvePairing(request)
    }

    func createPairingCode(for clusterID: String) async throws -> PairingDesk.Code {
        guard state == .running, service(for: clusterID) != nil else {
            throw RuruBackup.Failure("Start Ruru's service before pairing a server.")
        }
        let code: PairingDesk.Code
        do { code = try await pairing.createCode(for: clusterID) }
        catch { throw RuruBackup.Failure("Too many pairing codes are active. Wait for one to expire or cancel it.") }
        await refreshPairingCodes()
        console.recordLocal("Created pairing invitation", target: service(for: clusterID)?.id)
        return code
    }

    func cancelPairingCode(_ code: String) async {
        await pairing.cancelCode(code)
        await refreshPairingCodes()
        console.recordLocal("Cancelled pairing code")
    }

    /// The paired server a pairing request would replace, if its node ID is already paired.
    func pairedNode(replacedBy request: PairingDesk.Request) -> WitnessNodeToken? {
        (pairedNodes[request.clusterID] ?? []).first { $0.nodeID == request.nodeID }
    }

    /// Approving a request whose node ID is already paired revokes that
    /// server's token, so it needs the operator's explicit `replacing` choice.
    func approvePairing(_ request: PairingDesk.Request, replacing: Bool = false) async throws {
        guard !busy, !savingConfiguration, !shuttingDown else { throw ServiceControlError.stale }
        try await withServiceChange {
            guard let service = service(for: request.clusterID), hasServiceKey(request.clusterID) else {
                throw RuruBackup.Failure("This service no longer exists or its credential is unavailable.")
            }
            guard await pairing.pendingRequests().contains(where: {
                $0.id == request.id && $0.clusterID == request.clusterID && $0.nodeID == request.nodeID
                    && $0.transferKey == request.transferKey && $0.proposedService == request.proposedService
            }) else { throw ServiceControlError.stale }
            let control = await currentControl(for: service.clusterID)
            if request.transferKey != nil, control == nil && request.proposedService == nil {
                throw RuruBackup.Failure("Enable Ruru selection before adding a managed backup to an existing service.")
            }
            if control != nil && service.kind == .swiftBot && request.transferKey == nil {
                throw RuruBackup.Failure("This SwiftBot service requires pairing with encrypted sync.")
            }
            if let existing = pairedNode(replacedBy: request), !replacing {
                throw RuruBackup.Failure("\(existing.name ?? existing.nodeID) is already paired with this node ID. Approving would revoke its token; choose Replace to do that deliberately.")
            }
            // Each server gets its own token, bound to the node ID it paired with, so
            // it can be revoked alone. Persist and admit it before releasing it.
            let original = pairedNodes
            var nodes = original
            var forService = (nodes[service.clusterID] ?? []).filter { $0.nodeID != request.nodeID }
            guard forService.count < WitnessServiceCredential.maxNodeTokens else {
                throw RuruBackup.Failure("This service already has \(WitnessServiceCredential.maxNodeTokens) paired servers. Revoke one first.")
            }
            let nodeToken = try WitnessKeychain.randomToken()
            forService.append(WitnessNodeToken(nodeID: request.nodeID, token: nodeToken, name: request.nodeName, transferKey: request.transferKey))
            nodes[service.clusterID] = forService
            if request.transferKey != nil, (!service.requireLeaseSessions || service.allowsSharedToken) {
                throw RuruBackup.Failure("Encrypted sync requires individual pairing and lease sessions. Disable the shared token first.")
            }
            if let key = request.transferKey, forService.contains(where: { $0.nodeID != request.nodeID && $0.transferKey == key }) {
                throw RuruBackup.Failure("This transfer identity is already paired.")
            }
            try await applyNodeTokens(nodes)
            do {
                if request.transferKey != nil {
                    try await registerPairedNode(request.nodeID, cluster: service.clusterID, control: control)
                }
                try await pairing.approve(request.id, with: .init(clusterID: service.clusterID, token: nodeToken,
                                                                 leaseSeconds: Double(service.leaseSeconds)))
            } catch {
                // No credential was delivered. Preserve any existing pairing on
                // an expired replacement request, including its transfer key.
                try await applyNodeTokens(original)
                throw error
            }
            await refreshPairingRequests(approved: request)
            console.recordLocal("Approved pairing", target: service.id)
        }
    }

    func rejectPairing(_ request: PairingDesk.Request) async {
        await pairing.reject(request.id)
        await refreshPairingRequests()
        console.recordLocal("Rejected pairing", target: request.id)
    }

    func pairingRequests(for clusterID: String) -> [PairingDesk.Request] {
        pairingRequests.filter { $0.clusterID == clusterID }
    }
}
