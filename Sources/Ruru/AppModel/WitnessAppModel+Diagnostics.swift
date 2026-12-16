import Foundation
import WitnessKit

extension WitnessAppModel {
    /// Produces the secret-free input for a support report. Existing snapshots
    /// already bound history and observation counts, so this does no I/O and
    /// cannot delay lease handling.
    func diagnosticSnapshot(now: Date = Date()) -> RuruDiagnostics.Snapshot {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
        let process = ProcessInfo.processInfo
        let events = snapshot?.events ?? []

        let services = configuration.guardedServices.enumerated().map { index, service in
            let serviceEvents = events.filter { $0.clusterID == service.clusterID }
            let observations = participantObservations.filter { $0.clusterID == service.clusterID }
            let nodeIDs = Set(serviceEvents.map(\.nodeID))
                .union(observations.map(\.nodeID))
                .union(lease(for: service.clusterID).map { [$0.ownerNodeID] } ?? [])
                .sorted()
            let aliases = Dictionary(uniqueKeysWithValues: nodeIDs.enumerated().map { ("participant-\($0.offset + 1)", $0.element) })
            let aliasFor: (String) -> String = { nodeID in
                aliases.first(where: { $0.value == nodeID })?.key ?? "participant-unknown"
            }
            let policy = configuration.coordinationPolicy(for: service.id)
            let locations = coordinationLocations.filter { $0.clusterID == service.clusterID }
            let currentLease = lease(for: service.clusterID)
            return RuruDiagnostics.Snapshot.Service(
                identifier: "service-\(index + 1)", kind: service.kind.rawValue, leaseSeconds: service.leaseSeconds,
                coordinationEnabled: policy.enabled, allowedOriginCount: policy.allowedOrigins.count,
                locationCount: locations.count, freshLocationCount: locations.filter(\.fresh).count,
                pendingPairingCount: pairingRequests(for: service.clusterID).count,
                pendingWebsiteCount: coordinationEnrollments.filter { $0.clusterID == service.clusterID }.count,
                lease: currentLease.map { .init(owner: $0.ownerNodeID.isEmpty ? nil : aliasFor($0.ownerNodeID),
                                                term: $0.term, remainingSeconds: $0.remainingSeconds) },
                participants: observations.sorted { $0.nodeID < $1.nodeID }.map {
                    .init(identifier: aliasFor($0.nodeID), role: $0.role.rawValue, ageSeconds: $0.ageSeconds,
                          fresh: $0.fresh, hasWebUI: $0.webUIURL != nil)
                },
                events: serviceEvents.map {
                    .init(time: $0.time, action: $0.action, participant: aliasFor($0.nodeID), term: $0.term)
                }
            )
        }

        #if arch(arm64)
        let architecture = "arm64"
        #elseif arch(x86_64)
        let architecture = "x86_64"
        #else
        let architecture = "unknown"
        #endif
        return .init(generatedAt: now, appVersion: version, appBuild: build,
                     operatingSystem: process.operatingSystemVersionString,
                     architecture: architecture,
                     authorityState: statusText, listenerPort: listenerPort,
                     recoverySeconds: snapshot?.recoverySeconds ?? 0, hasAuthorityError: error != nil,
                     internetState: internetStatus.state.rawValue, hasInternetError: internetError != nil || internetStatus.state == .error,
                     services: services, resources: .capture())
    }
}
