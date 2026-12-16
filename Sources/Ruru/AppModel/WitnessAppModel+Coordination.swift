import Foundation
import WitnessKit

extension WitnessAppModel {
    func setCoordinationPolicy(_ policy: CoordinationPolicy, for serviceID: String) async throws {
        guard !busy, !internetBusy, !savingConfiguration, !shuttingDown else { throw WitnessStorage.ConfigurationError.invalid }
        var saved = configuration
        try saved.setCoordinationPolicy(policy, for: serviceID)
        let access = preview ? nil : try? prepareAccess(for: saved)
        guard !hasListener || access != nil else { throw WitnessStorage.ConfigurationError.invalid }
        try await withServiceChange {
            try checkpointConfiguration(saved)
            // Publish catalogue intent independently of the lease router/listener.
            // Metadata policy changes cannot interrupt existing ownership requests.
            if let access { try await applyCatalogueAccess(access) }
            await refreshCoordination(for: serviceID, policy: policy)
            console.recordLocal("Saved sharing policy", target: serviceID)
        }
    }

    func approveCoordinationEnrollment(id: UUID, serviceID: String) async throws {
        let requests = preview ? coordinationEnrollments : await catalogue.pendingEnrollments()
        guard let request = requests.first(where: { $0.id == id }),
              configuration.guardedServices.contains(where: { $0.id == serviceID && $0.clusterID == request.clusterID }) else {
            throw EnrollmentError.expired
        }
        var saved = configuration
        try saved.approveCoordinationOrigin(request.origin, for: serviceID)
        // Reuse the checkpoint-before-publication path; no remote policy writes.
        try await setCoordinationPolicy(saved.coordinationPolicy(for: serviceID), for: serviceID)
        if preview { removePreviewEnrollment(request) }
        console.recordLocal("Approved sharing request", target: serviceID)
    }

    func rejectCoordinationEnrollment(id: UUID) async {
        if !preview { await catalogue.rejectEnrollment(id: id) }
        removeEnrollment(id: id)
        console.recordLocal("Rejected sharing request", target: id.uuidString)
    }

    private enum EnrollmentError: LocalizedError {
        case expired
        var errorDescription: String? { "This request has expired or been withdrawn. Wait for the server to request access again." }
    }
}
