import Foundation
import WitnessKit

extension WitnessAppModel {
    func setupInternetAccess(hostname: String, tokenDraft: String) async throws {
        guard !preview, !shuttingDown, hasAuthority, !busy, !internetBusy, !savingConfiguration else { throw WitnessStorage.ConfigurationError.invalid }
        try validateClientRoute(hostname, port: configuration.port)
        internetBusy = true
        internetError = nil
        defer { internetBusy = false; internetProgress = "" }
        do {
            let token = WitnessInternetSetup.normalizedToken(tokenDraft.isEmpty
                ? (try WitnessKeychain.read("cloudflare-api-token") ?? "") : tokenDraft)
            // Persist the private naming identity before the first Cloudflare write.
            try WitnessStorage.save(configuration)
            let result = try await WitnessInternetSetup().provision(apiToken: token, hostname: hostname,
                settings: configuration.tunnel, port: configuration.port,
                progress: { [weak self] message in
                    await MainActor.run { self?.internetProgress = message }
                }, checkpoint: { [weak self] result in
                    guard let self else { throw CancellationError() }
                    try await self.saveProvisionedTunnel(result, apiToken: token)
                })
            try saveProvisionedTunnel(result, apiToken: token)
            // The tunnel always originates on IPv4 loopback on the witness host.
            if state == .running { await stop() }
            await start()
        } catch {
            internetError = error.localizedDescription
            await syncInternetAccess()
            throw error
        }
    }

    private func saveProvisionedTunnel(_ result: ProvisionedWitnessTunnel, apiToken: String) throws {
        guard !shuttingDown else { throw CancellationError() }
        // Do not retain the broad Cloudflare API token after provisioning:
        // runtime tunnel operation only requires the single-tunnel connector token.
        try? WitnessKeychain.delete("cloudflare-api-token")
        try WitnessKeychain.save(result.connectorToken, account: "cloudflare-connector-token")
        var saved = configuration
        saved.bindAddress = "127.0.0.1"
        saved.publicEndpoint = result.settings.publicURL
        saved.tunnel = result.settings
        try checkpointConfiguration(saved)
    }

    func pauseInternetAccess() async throws {
        guard !preview, !busy, !internetBusy, !savingConfiguration else { return }
        var saved = configuration
        saved.tunnel.enabled = false
        try checkpointConfiguration(saved)
        internetStatus = await internetAccess.stopAndReport()
        transportDiagnostics = nil
        console.recordLocal("Paused service address")
    }

    func resumeInternetAccess() async throws {
        guard !preview, !busy, !internetBusy, !savingConfiguration, configuration.tunnel.isConfigured else { return }
        // Fail before saving if the host credential is missing.
        guard let token = try WitnessKeychain.read("cloudflare-connector-token"), !token.isEmpty else {
            throw WitnessInternetSetup.SetupError.missingToken
        }
        var saved = configuration
        saved.tunnel.enabled = true
        try checkpointConfiguration(saved)
        transportDiagnostics = nil
        if state != .running { await start() }
        else { await syncInternetAccess() }
        console.recordLocal("Resumed service address")
    }

    /// Reads the local listener, Cloudflare connector telemetry, and public
    /// health route. This deliberately has no lifecycle, storage, or lease
    /// side effects, so an operator can run it during an outage investigation.
    func inspectInternetAccess() async {
        guard !preview, !busy, !internetBusy, !transportDiagnosticsBusy else { return }
        transportDiagnosticsBusy = true
        defer { transportDiagnosticsBusy = false }
        let localEndpoint = listenerPort == nil ? nil : URL(string: localURL)
        let endpoint = configuration.publicEndpoint
        let publicEndpoint = endpoint.isEmpty ? nil : URL(string: endpoint)
        let checks = await internetAccess.inspectTransport(localEndpoint: localEndpoint, publicEndpoint: publicEndpoint)
        guard localEndpoint == (listenerPort == nil ? nil : URL(string: localURL)),
              endpoint == configuration.publicEndpoint else { return }
        transportDiagnostics = .init(localListener: checks.localListener, connector: checks.connector,
                                     publicHealth: checks.publicHealth, authority: authorityCheck())
    }

    func syncInternetAccess() async {
        guard !preview, state == .running, configuration.tunnel.enabled else {
            internetStatus = await internetAccess.stopAndReport()
            return
        }
        do {
            guard configuration.bindAddress == "127.0.0.1",
                  let token = try WitnessKeychain.read("cloudflare-connector-token"), !token.isEmpty else {
                throw WitnessInternetSetup.SetupError.missingToken
            }
            await internetAccess.start(settings: configuration.tunnel, token: token) { [weak self] status in
                self?.internetStatus = status
            }
        } catch {
            internetStatus = WitnessInternetStatus(state: .error,
                publicURL: configuration.publicEndpoint, detail: error.localizedDescription)
        }
    }

    // MARK: Cloudflare

    var hasSavedCloudflareToken: Bool {
        !preview && ((try? WitnessKeychain.read("cloudflare-api-token")) ?? nil).map { !$0.isEmpty } == true
    }

    /// The domains a Cloudflare token can manage. An empty draft uses the saved token.
    func cloudflareDomains(tokenDraft: String) async throws -> [CloudflareDomain] {
        if preview {
            try await Task.sleep(for: .milliseconds(400))
            return [.init(id: "preview-1", name: "example.com"), .init(id: "preview-2", name: "ruruapp.dev")]
        }
        let token = tokenDraft.isEmpty ? ((try? WitnessKeychain.read("cloudflare-api-token")) ?? nil) ?? "" : tokenDraft
        let domains = try await WitnessInternetSetup().listDomains(apiToken: token)
        discoveredCloudflareDomains = domains
        return domains
    }

    /// Provisions the tunnel, then waits for the connector to register with
    /// Cloudflare. If it doesn't within `timeout`, the error includes the
    /// connector's recent output instead of leaving setup spinning.
    func connectCloudflare(hostname: String, tokenDraft: String, timeout: Duration = .seconds(90)) async throws {
        if preview {
            // Display-only: walk the progress messages and show a connected tunnel.
            for message in ["Checking Cloudflare access…", "Checking the hostname…", "Creating Ruru’s tunnel…",
                            "Connecting the local Ruru service…", "Creating the HTTPS address…",
                            "Starting Cloudflare’s connector on this Mac…"] {
                internetProgress = message
                try await Task.sleep(for: .milliseconds(450))
            }
            internetProgress = ""
            showPreviewTunnel(hostname: hostname)
            internetStatus = WitnessInternetStatus(state: .enabled, publicURL: configuration.publicEndpoint, detail: "Connected")
            return
        }
        try await setupInternetAccess(hostname: hostname, tokenDraft: tokenDraft)
        internetProgress = "Starting Cloudflare’s connector on this Mac…"
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if internetStatus.state == .enabled { internetProgress = ""; return }
            if internetStatus.state == .error { break }
            try await Task.sleep(for: .milliseconds(500))
        }
        internetProgress = ""
        let lines = await internetAccess.diagnostics().suffix(6)
        let reason = internetStatus.state == .error ? internetStatus.detail
            : "The Cloudflare connector didn’t connect within \(Int(timeout.components.seconds)) seconds."
        throw RuruBackup.Failure(lines.isEmpty ? reason : reason + "\n\nConnector activity\n" + lines.joined(separator: "\n"))
    }

    /// Checks that Ruru answers at its public address through Cloudflare, as a
    /// server elsewhere would. Retries while DNS and the tunnel come up.
    /// Returns nil on success, or a description of the last failure.
    func verifyPublicAddress(attempts: Int = 12) async -> String? {
        guard !preview else { return nil }
        guard let url = URL(string: configuration.publicEndpoint.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/health") else {
            return "Ruru has no public address yet."
        }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        var last = "No response"
        for attempt in 0..<attempts {
            if attempt > 0 { try? await Task.sleep(for: .seconds(5)) }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 10)
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            do {
                let (data, response) = try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if response.url == url, WitnessTransportProbe.validHealth(status: status, data: data) { return nil }
                last = "HTTP \(status)"
            } catch { last = error.localizedDescription }
        }
        return "Ruru isn’t reachable at \(configuration.publicEndpoint) yet (\(last)). DNS can take a few minutes; try again shortly."
    }
}
