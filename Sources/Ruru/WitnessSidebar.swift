import SwiftUI

struct WitnessSidebar: View {
    @EnvironmentObject private var model: WitnessAppModel
    @Binding var selection: WitnessPage?
    @SceneStorage("ruru.monitor.view") private var lastMonitor = WitnessPage.monitoring.rawValue

    private var destination: Binding<WitnessPage?> {
        Binding(get: {
            switch selection {
            case .locations, .connectivity: .monitoring
            case .coordination: .guarding
            default: selection
            }
        }, set: { page in
            guard let page else { return }
            selection = page == .monitoring ? WitnessPage.monitorViews.first { $0.rawValue == lastMonitor } ?? page : page
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                if let owl = NSImage(data: ConsolePage.owl) {
                    Image(nsImage: owl).resizable().scaledToFit()
                        .frame(width: 30, height: 30).padding(3)
                        .background(Color(red: 0.36, green: 0.24, blue: 0.84).gradient,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityHidden(true)
                }
                (Text("Ruru") + Text(".").foregroundColor(.ruruPurple))
                    .font(.title.bold()).accessibilityLabel("Ruru")
            }.padding(.horizontal, 18).padding(.vertical, 14)
            List(selection: destination) {
                Section {
                    row(.overview)
                    row(.guarding)
                    row(.monitoring)
                }
                Section {
                    row(.alerts).badge(model.alertSnapshot.openIncidents.count)
                    row(.activity)
                }
                Section { row(.internet) }
            }.listStyle(.sidebar)
            Divider()
            SettingsLink { Label("Settings…", systemImage: "gearshape") }
                .buttonStyle(.plain).padding(18)
        }
    }

    private func row(_ page: WitnessPage) -> some View {
        Label(page.rawValue, systemImage: page.symbol)
            .padding(.vertical, 4).tag(page).help(page.purpose)
    }
}

extension WitnessPage {
    static let monitorViews: [Self] = [.monitoring, .locations, .connectivity]
}
