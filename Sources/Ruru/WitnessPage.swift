enum WitnessPage: String, CaseIterable, Identifiable {
    case overview = "Overview", guarding = "Services", monitoring = "Monitors", locations = "Locations", connectivity = "Internet", alerts = "Incidents", activity = "Activity", internet = "Remote Access", coordination = "Coordination"
    var id: Self { self }
    var purpose: String {
        switch self {
        case .overview: "Ruru status, service ownership and issues needing attention."
        case .guarding: "Manage which server may perform a service's exclusive work."
        case .coordination: "Manage resource sharing and approved websites for each service."
        case .locations: "Group checks by location."
        case .connectivity: "Review direct Internet checks and remote UniFi sites."
        case .monitoring: "Check whether configured servers and addresses are reachable."
        case .alerts: "Review and acknowledge open incidents."
        case .internet: "Manage the public HTTPS route to this Ruru."
        case .activity: "Review ownership changes, server reports and alert activity."
        }
    }
    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .guarding: "checkmark.shield"
        case .coordination: "square.stack.3d.up"
        case .locations: "map"
        case .connectivity: "network"
        case .monitoring: "waveform.path.ecg"
        case .alerts: "bell.badge"
        case .internet: "globe"
        case .activity: "clock.arrow.circlepath"
        }
    }
}
