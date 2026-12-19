import AppKit
import SwiftUI

@main
struct RuruApp: App {
    @NSApplicationDelegateAdaptor(WitnessAppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @StateObject private var model = WitnessAppModel()
    @StateObject private var updater = AppUpdater()
    @StateObject private var diagnostics = RuruDiagnosticExportSession()
    @StateObject private var interactionActivity = RuruInteractionActivity()

    var body: some Scene {
        Window("Ruru", id: "witness") {
            WitnessWindowContent().environmentObject(model).environmentObject(updater).environmentObject(diagnostics)
                .environment(\.ruruLeaseAnimationsEnabled, interactionActivity.leaseAnimationsEnabled)
                .background {
                    RuruMouseActivityWindow { [weak delegate] window in
                        delegate?.mainWindow = window
                    }.frame(width: 0, height: 0)
                }
                .ruruDiagnosticExportPresenter(diagnostics)
        }
        .defaultSize(width: 1180, height: 850)
        .commands {
            SidebarCommands()
            CommandGroup(replacing: .newItem) {
                Button("Open Ruru", action: delegate.showConsole)
                    .keyboardShortcut("o")
            }
            CommandGroup(after: .saveItem) {
                DiagnosticReportButton(delegate: delegate, model: model, diagnostics: diagnostics)
            }
            CommandGroup(replacing: .help) {
                Button("Ruru Help") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/johnwatso/ruru/blob/main/Documentation/SETUP.md")!)
                }
                .keyboardShortcut("?", modifiers: .command)
            }
            CommandGroup(replacing: .appInfo) {
                Button("About Ruru") { RuruAboutPanel.show() }
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
        }
        Settings {
            WitnessSettingsView(configuration: model.configuration)
                .environmentObject(model).environmentObject(updater).environmentObject(diagnostics)
                .background { RuruMouseActivityWindow().frame(width: 0, height: 0) }
                .onAppear { interactionActivity.recordInteraction() }
        }
        .windowResizability(.contentSize)
        MenuBarExtra {
            WitnessMenu(delegate: delegate)
                .environmentObject(model).environmentObject(updater).environmentObject(diagnostics)
                .onAppear { interactionActivity.recordInteraction() }
        } label: {
            let icon = model.menuBarIcon
            Image(icon.rawValue, label: Text("Ruru, \(model.statusText), \(icon.description)"))
        }
        // The menu scene lives for the whole session, even with every window closed.
        .onChange(of: scenePhase, initial: true) {
            guard delegate.model == nil else { return }
            delegate.openWindow = openWindow
            delegate.openSettings = openSettings
            delegate.model = model
            delegate.interactionActivity = interactionActivity
            interactionActivity.startMonitoring()
            updater.prepareForInstallation = model.shutdown
            model.console.updater = updater
            updater.start()
        }
        .onChange(of: model.alertSnapshot.openIncidents.count, initial: true) { _, count in
            NSApp.dockTile.badgeLabel = count > 0 ? String(count) : nil
        }
    }
}

@MainActor
final class WitnessAppDelegate: NSObject, NSApplicationDelegate {
    weak var model: WitnessAppModel?
    weak var interactionActivity: RuruInteractionActivity?
    weak var mainWindow: NSWindow?
    var openWindow: OpenWindowAction?
    var openSettings: OpenSettingsAction?

    private var terminating = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !terminating, let model else { return .terminateNow }
        if model.state == .running && !model.configuration.guardedServices.isEmpty {
            let warning = NSAlert()
            warning.messageText = "Quit Ruru and stop all renewals?"
            warning.informativeText = "Current permissions will expire for " + model.configuration.guardedServices.map(\.name).joined(separator: ", ") + ". Close the window to keep Ruru running."
            warning.addButton(withTitle: "Cancel")
            warning.addButton(withTitle: "Quit Ruru")
            guard warning.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        }
        terminating = true
        Task {
            await model.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidBecomeActive(_ notification: Notification) {
        interactionActivity?.recordInteraction()
    }

    func applicationWillTerminate(_ notification: Notification) {
        interactionActivity?.stopMonitoring()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard openWindow != nil else { return true }
        showConsole()
        return false
    }

    @objc func showConsole() {
        interactionActivity?.recordInteraction()
        NSApp.activate()
        if let mainWindow, mainWindow.isMiniaturized || mainWindow.isVisible {
            if mainWindow.isMiniaturized { mainWindow.deminiaturize(nil) }
            mainWindow.makeKeyAndOrderFront(nil)
        } else {
            openWindow?(id: "witness")
        }
    }

    @objc func reviewIncidents() {
        model?.selectedPage = .alerts
        showConsole()
    }

    @objc func showSettings() {
        NSApp.activate()
        openSettings?()
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard let model else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector? = nil, enabled: Bool = true) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled && action != nil
        }
        add("Ruru: " + model.statusText)
        add(model.menuServiceSummary)
        menu.addItem(.separator())
        add("Open Ruru", #selector(showConsole))
        let count = model.alertSnapshot.openIncidents.count
        if count > 0 { add("Review Incidents (\(count))", #selector(reviewIncidents)) }
        add("Settings…", #selector(showSettings))
        menu.addItem(.separator())
        let action = model.state == .running ? #selector(pauseListener) : #selector(startListener)
        add(model.listenerActionTitle, action, enabled: !model.clientRouteBusy)
        return menu
    }

    @objc func startListener() {
        Task {
            guard let model, !model.clientRouteBusy, model.state != .running else { return }
            await model.start()
        }
    }

    @objc func pauseListener() {
        guard let model, !model.clientRouteBusy, model.state == .running else { return }
        let alert = NSAlert()
        alert.messageText = "Pause renewals for all services?"
        alert.informativeText = "Owners will stop when their current permission expires. Individual service settings are preserved."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Pause Listener")
        NSApp.activate()
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        Task {
            guard !model.clientRouteBusy, model.state == .running else { return }
            await model.stop()
        }
    }
}

private extension WitnessAppModel {
    var listenerActionTitle: String { state == .running ? "Pause All Renewals…" : "Start Ruru Listener" }
}

private struct WitnessWindowContent: View {
    var body: some View {
        WitnessDashboard().onAppear {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("--preview-screenshots") {
                if arguments.contains("--preview-dark") {
                    NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
                } else if arguments.contains("--preview-light") {
                    NSApplication.shared.appearance = NSAppearance(named: .aqua)
                }
                if arguments.contains("--preview-light") || arguments.contains("--preview-dark") {
                    Task { @MainActor in
                        if let window = NSApplication.shared.windows.first(where: { $0.title == "Ruru" && $0.canBecomeMain }) {
                            let frame = window.frame
                            window.setFrame(NSRect(x: frame.minX, y: frame.maxY - 850,
                                                   width: 1305, height: 850), display: true)
                        }
                    }
                }
            }
        }
    }
}

private struct WitnessMenu: View {
    @EnvironmentObject private var model: WitnessAppModel
    @EnvironmentObject private var updater: AppUpdater
    @EnvironmentObject private var diagnostics: RuruDiagnosticExportSession
    let delegate: WitnessAppDelegate

    var body: some View {
        Text("Ruru: \(model.statusText)")
        Text(model.menuServiceSummary)
        let count = model.alertSnapshot.openIncidents.count
        if count > 0 {
            Button("Review Incidents (\(count))", action: delegate.reviewIncidents)
        }
        Divider()
        Button("Open Ruru", action: delegate.showConsole)
        let pausing = model.state == .running
        Button(model.listenerActionTitle) {
            if pausing { delegate.pauseListener() }
            else { delegate.startListener() }
        }.disabled(model.clientRouteBusy)
        Divider()
        Button("About Ruru") { RuruAboutPanel.show() }
        Button("Settings…", action: delegate.showSettings)
        DiagnosticReportButton(delegate: delegate, model: model, diagnostics: diagnostics)
        Button("Check for Updates…") { updater.checkForUpdates() }
            .disabled(!updater.canCheckForUpdates)
        Button("Quit Ruru") { NSApplication.shared.terminate(nil) }
    }
}

private struct DiagnosticReportButton: View {
    let delegate: WitnessAppDelegate
    let model: WitnessAppModel
    @ObservedObject var diagnostics: RuruDiagnosticExportSession

    var body: some View {
        Button(diagnostics.isPreparing ? "Preparing Diagnostic Report…" : "Export Diagnostic Report…") {
            delegate.showConsole()
            diagnostics.begin(model: model)
        }.disabled(diagnostics.isPreparing || diagnostics.isExporterPresented)
    }
}

/// The standard About panel, with a link to release notes in its credits.
@MainActor
enum RuruAboutPanel {
    static func show() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let credits = NSAttributedString(string: "Release Notes", attributes: [
            .link: URL(string: "https://github.com/johnwatso/ruru/releases")!,
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .paragraphStyle: style
        ])
        NSApplication.shared.activate()
        NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
