import Foundation
import Combine

/// Suggestions are held only while this sheet is open. Resolve a service
/// after explicit selection. Browsing never creates monitor records.
@MainActor
final class LocalSuggestions: NSObject, ObservableObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    @Published var suggestions = [NetService]()
    @Published var issue: String?
    @Published var selected: NetService?
    private var browsers = [NetServiceBrowser]()
    private var timeout: Task<Void, Never>?

    func browse() {
        stop()
        suggestions.removeAll()
        issue = nil
        for type in ["_http._tcp.", "_https._tcp.", "_ssh._tcp.", "_smb._tcp."] {
            let browser = NetServiceBrowser()
            browser.delegate = self
            browsers.append(browser)
            browser.searchForServices(ofType: type, inDomain: "local.")
        }
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { self?.endSearch() }
        }
    }

    func endSearch() {
        for browser in browsers { browser.stop() }
        browsers.removeAll()
    }

    func stop() {
        timeout?.cancel()
        endSearch()
        selected?.stop()
        selected = nil
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard browsers.contains(browser), suggestions.count < 64, !suggestions.contains(service) else { return }
        suggestions.append(service)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        suggestions.removeAll { $0 == service }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        issue = "Discovery unavailable. Check Local Network access on this Mac."
    }

    func select(_ service: NetService) {
        issue = nil
        selected?.stop()
        selected = service
        service.delegate = self
        service.resolve(withTimeout: 5)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard sender === selected else { return }
        objectWillChange.send()
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        if sender === selected { issue = "Could not resolve this device."; selected = nil }
    }
}
