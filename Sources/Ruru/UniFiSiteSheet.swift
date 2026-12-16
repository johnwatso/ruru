import SwiftUI
import WitnessKit

struct UniFiSiteSheet: View {
    @EnvironmentObject private var model: WitnessAppModel
    @Environment(\.dismiss) private var dismiss
    let original: MonitorTarget?
    @State private var key = ""
    @State private var sites = [UniFiSite]()
    @State private var selected: UniFiSite?
    @State private var location: String
    @State private var primary: String
    @State private var cellular: String
    @State private var mapCellular: Bool
    @State private var needsAttention: Bool
    @State private var busy = false
    @State private var issue: String?

    init(original: MonitorTarget? = nil) {
        self.original = original
        _needsAttention = State(initialValue: original?.needsAttention ?? false)
        _location = State(initialValue: original?.location ?? "")
        _primary = State(initialValue: original?.uniFiSite?.primaryISP ?? "")
        _cellular = State(initialValue: original?.uniFiSite?.cellularISP ?? "")
        _mapCellular = State(initialValue: original?.uniFiSite?.cellularISP.isEmpty == false)
    }

    private var draft: MonitorTarget? {
        guard let hostID = original?.uniFiSite?.hostID ?? selected?.hostID,
              let siteID = original?.uniFiSite?.siteID ?? selected?.siteID,
              let label = WitnessNodeName.normalized(location), label.utf8.count <= 64 else { return nil }
        var target = original ?? MonitorTarget(name: label, kind: .tcp, purpose: .internet)
        target.needsAttention = needsAttention
        target.name = label
        target.location = label
        target.uniFiSite = .init(hostID: hostID, siteID: siteID, primaryISP: mapCellular ? primary : "",
                                 cellularISP: mapCellular ? cellular : "")
        guard !mapCellular || target.uniFiSite?.cellularISP.isEmpty == false else { return nil }
        return target.isValid ? target : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("UniFi site monitoring", systemImage: "network").font(.title2.bold())
            Text("Ruru reads gateway status and five-minute WAN reports. Saving this monitor stores its API key in Keychain.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                SecureField(original == nil ? "Site Manager API key" : "Replacement API key (optional)", text: $key)
                    .onChange(of: key) { sites = []; selected = nil; issue = nil }
                if original == nil {
                    Button("List Sites", action: load).disabled(key.isEmpty)
                }
            }
            Link("Manage UniFi API keys", destination: URL(string: "https://unifi.ui.com/settings/api-keys")!)
            if !sites.isEmpty {
                Menu(selected?.name ?? "Choose a site") {
                    ForEach(sites) { site in
                        Button("\(site.name) · \(site.provider ?? "ISP unknown") · …\(site.hostID.suffix(6))/…\(site.siteID.suffix(6))") {
                            selected = site
                            location = site.name
                            primary = site.provider ?? ""
                            cellular = ""
                            mapCellular = false
                            issue = nil
                        }
                    }
                }
            }
            if selected != nil || original != nil {
                Divider()
                LabeledContent("Location") { TextField("e.g. Auckland", text: $location).labelsHidden() }
                if let provider = selected?.provider { Text("Reported ISP · \(provider)").foregroundStyle(.secondary) }
                Toggle("Show site problems on Overview", isOn: $needsAttention)
                Toggle("Report likely cellular use and return to primary", isOn: $mapCellular)
                if mapCellular {
                    Grid(alignment: .leading) {
                        GridRow { Text("Primary ISP"); TextField("Provider name", text: $primary) }
                        GridRow { Text("Cellular ISP"); TextField("Provider name", text: $cellular) }
                    }
                    Text("Enter two distinct names as UniFi reports them. Check the primary name before saving. Ruru can’t distinguish connections that use the same ISP name.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if location.utf8.count > 64 {
                Text("Shorten the location name to 64 bytes or fewer.").foregroundStyle(.orange)
            } else if mapCellular, !cellular.isEmpty, primary.caseInsensitiveCompare(cellular) == .orderedSame {
                Text("The primary and cellular ISP names must be different.").foregroundStyle(.orange)
            }
            if let issue { Text(issue).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(original == nil ? "Monitor Site" : "Save", action: save)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(draft == nil)
            }
        }
        .disabled(busy).interactiveDismissDisabled(busy)
        .textFieldStyle(.roundedBorder).padding(24).frame(width: 540)
    }

    private func load() {
        busy = true
        issue = nil
        selected = nil
        sites = []
        Task {
            defer { busy = false }
            do {
                sites = try await model.uniFi.sites(key: key)
                if sites.isEmpty { issue = "No sites are visible to this key." }
            } catch { issue = "Couldn’t load sites. Check Site Manager access and connectivity." }
        }
    }

    private func save() {
        guard let draft else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await model.saveUniFiSite(draft, replacing: original, key: key)
                dismiss()
            } catch { issue = error.localizedDescription }
        }
    }
}
