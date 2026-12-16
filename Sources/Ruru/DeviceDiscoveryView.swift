import Foundation
import SwiftUI
import WitnessKit

struct DeviceDiscoveryView: View {
    @EnvironmentObject private var model: WitnessAppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var local = LocalSuggestions()
    @State private var remote = false
    @State private var console = ""
    @State private var key = ""
    @State private var sites = [UniFiReader.Item]()
    @State private var site: UniFiReader.Item?
    @State private var clients = [UniFiReader.Item]()
    @State private var busy = false
    @State private var issue: String?
    @State private var location = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Discover devices").font(.title2.bold())
            Picker("Source", selection: $remote) {
                Text("Local network").tag(false)
                Text("UniFi").tag(true)
            }.pickerStyle(.segmented).disabled(busy)
            Text("Only devices you choose to monitor are saved.").foregroundStyle(.secondary)
            if remote {
                remoteContent
            } else {
                HStack {
                    Button("Find local services") { local.browse() }
                    TextField("Location (optional)", text: $location)
                }
                List(local.suggestions, id: \.self) { service in
                    HStack {
                        Text(service.name)
                        Text(service.type).foregroundStyle(.secondary)
                        Spacer()
                        Button("Select") { local.select(service) }
                        Button("Ignore") { local.suggestions.removeAll { $0 == service } }
                    }
                }
                if let selected = local.selected, let host = selected.hostName, selected.port > 0 {
                    HStack {
                        Text("TCP · \(host) · \(selected.port)").lineLimit(1)
                        Spacer()
                        Button("Monitor Port") {
                            let target = MonitorTarget(name: selected.name, kind: .tcp, host: host, port: selected.port,
                                                       location: location, purpose: .device)
                            Task {
                                do { try await model.saveMonitorTarget(target); dismiss() }
                                catch { issue = error.localizedDescription }
                            }
                        }
                    }
                }
                if let issue = local.issue { Text(issue).foregroundStyle(.orange) }
            }
            if let issue { Text(issue).foregroundStyle(.orange) }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
        }.padding(22).frame(width: 560, height: 540).textFieldStyle(.roundedBorder)
            .onDisappear { local.stop() }
            .onChange(of: remote) { local.stop() }
    }

    @ViewBuilder private var remoteContent: some View {
        Text("UniFi Connector reports network presence. Use a read-only API key. Monitoring a client saves the key for this console in Keychain.")
            .font(.callout).foregroundStyle(.secondary)
        TextField("Console ID", text: $console).disabled(busy).onChange(of: console) { clear() }
        SecureField("API key", text: $key).disabled(busy).onChange(of: key) { clear() }
        HStack {
            Button("List Sites") { load(nil) }.disabled(busy || key.isEmpty || !UniFiPresence.validConsole(console))
            Menu(site?.name ?? "Choose Site") {
                ForEach(sites) { item in Button(item.name ?? item.id.uuidString) { load(item) } }
            }.disabled(sites.isEmpty || busy)
            if busy { ProgressView().controlSize(.small) }
        }
        List(clients, id: \.id) { client in
            HStack {
                Text(client.name ?? client.id.uuidString)
                Spacer()
                Button("Monitor Presence") {
                    guard let site else { return }
                    busy = true
                    Task {
                        defer { busy = false }
                        do {
                            try await model.addUniFiMonitor(console: console, key: key, site: site, device: client)
                            dismiss()
                        } catch { issue = error.localizedDescription }
                    }
                }.disabled(busy)
            }
        }
    }

    private func clear() {
        clients = []
        sites = []
        site = nil
        issue = nil
    }

    private func load(_ selection: UniFiReader.Item?) {
        issue = nil
        busy = true
        clients = []
        site = selection
        if selection == nil { sites = [] }
        Task {
            defer { busy = false }
            do {
                let items = try await model.uniFi.list(console: console, site: selection?.id, key: key)
                if selection == nil { sites = items } else { clients = items }
                if items.isEmpty { issue = "No results available." }
            } catch { issue = "UniFi could not provide a complete list. Check console support, permissions and connectivity." }
        }
    }
}
