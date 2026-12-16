<p align="center">
  <img src="Documentation/Images/app-icon.png" width="120" alt="Ruru owl icon">
</p>

<h1 align="center">Ruru</h1>

<p align="center"><strong>Complicated service coordination, made easy to manage.</strong></p>

<p align="center">
  A native macOS app for managing which server has permission to act and monitoring what's online. Built for SwiftBot, with room for other apps.
</p>

<p align="center">
  <a href="https://ruruapp.dev"><strong>Website</strong></a> ·
  <a href="https://github.com/johnwatso/ruru/releases"><strong>GitHub Releases</strong></a> ·
  <a href="Documentation/SETUP.md">Getting Started</a> ·
  <a href="Documentation/README.md">Documentation</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2015+-blue" alt="macOS 15 or later">
  <img src="https://img.shields.io/badge/swift-6.0-orange" alt="Swift 6">
  <img src="https://img.shields.io/badge/architecture-Intel%20%2B%20Apple%20silicon-blue" alt="Intel and Apple silicon">
  <img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT License">
</p>

> [!NOTE]
> **The published release is 0.2.0.** `main` holds the **0.3.0 development build**, which is currently in pre-release validation. Managed handover, remote administration, UniFi site monitoring and the redesigned console are in testing. Review the [validation record](Documentation/Audit/2026-12/validation/README.md) before planning a cutover.

<!-- Both Overview images use isolated preview fixtures, not a live authority. -->
<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Website/assets/mac-dark.webp">
    <source media="(prefers-color-scheme: light)" srcset="Website/assets/mac-light.webp">
    <img src="Website/assets/mac-light.webp" alt="Ruru Overview showing services, standby readiness, monitors and recent activity">
  </picture>
</p>

## Highlights

- **Guard up to 32 services** (SwiftBot or your own apps), each with its own lease length, durable high-water term fencing, session-bound leases, restart quarantine, and per-server pairing credentials
- **Managed failover and handover** with standby readiness verification, Preferred Primary and automatic return policies, bounded encrypted state relay, and an opt-in resource location catalogue ([managed services guide](Documentation/MANAGED_SERVICES.md))
- **Standalone monitoring** for HTTP/HTTPS endpoints, TCP/Bonjour local devices, inbound heartbeats, and read-only UniFi Site Manager gateway/WAN health with likely cellular backup and primary-recovery detection ([UniFi site monitoring](Documentation/MANAGED_SERVICES.md#unifi-site-health-and-cellular-alerts)) — works with or without guarded services
- **Persistent, deduplicated alerts and incidents** with recovery confirmation, cooldowns, quiet hours, and flapping control delivered via **macOS notifications, Discord, and ntfy**
- **Redesigned native Sequoia console** (`Overview`, `Services`, `Monitors`, `Incidents`, `Activity`, `Remote Access`), readable server names, searchable 500-entry local Audit Log, backup export/restore, and background menu bar operation when the window closes
- **Built-in Internet Access** through bundled Cloudflare Tunnel (`cloudflared`) so remote servers across sites can reach Ruru over HTTPS without port forwarding
- **App integration** via the `RuruClient` Swift package, the documented `/v1/lease/*` HTTP protocol, and `/.well-known/ruru` app-status reporting

## Remote Access (passkey-only WebUI)

<!-- Both WebUI images use isolated preview fixtures, not a live authority. -->
<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Website/assets/Ruru-desktop-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="Website/assets/Ruru-desktop.png">
    <img src="Website/assets/Ruru-desktop.png" alt="Ruru passkey-only WebUI showing SwiftBot active ownership, ready standby and failover controls">
  </picture>
</p>

The opt-in [passkey-only console](Documentation/REMOTE_ACCESS.md) is disabled by default and runs inside Ruru on a dedicated loopback port behind a separate HTTPS proxy. Authentication uses WebAuthn passkeys only, supporting an owner and up to seven named administrators per origin. Access is governed by a host-controlled permission ceiling (starting read-only) with step-up verification for sensitive actions, alongside a shared searchable Audit Log. See the [validation limits](Documentation/WEB_UI_ACCEPTANCE.md) before testing.

## Installation

Ruru requires **macOS 15.0 or later** and runs on an independent Mac that all participating servers can reach. It stays separate from your guarded apps and does not process their workloads.

[GitHub Releases](https://github.com/johnwatso/ruru/releases/tag/v0.2.0) hosts the signed `0.2.0` archive. Read the [0.2.0 audit](Documentation/SECURITY_AND_FAILOVER_AUDIT.md) before using that version. To try the `0.3.0` features on `main`, [build from source](Documentation/DEVELOPMENT.md) and follow the [setup guide](Documentation/SETUP.md) and [operations guide](Documentation/OPERATIONS.md) with disposable data. Keep development builds separate from a live authority.

## For app developers

The repository's root SwiftPM manifest exposes **RuruClient**, Ruru's small, application-neutral Swift client for session-bound lease fencing, one-time-code pairing, capability discovery, participant presence, operational status reporting, managed service control and encrypted state relay, inbound heartbeats, and `/.well-known/ruru` monitoring status ([app status spec](Documentation/APP_STATUS.md)). Ruru itself remains a native Xcode app; consumers link only the `RuruClient` product. Read the [client package guide](Clients/RuruClient/README.md) and the [integration guide](Documentation/INTEGRATIONS.md) before adopting it.

The package is available locally for development now. A versioned remote SwiftPM dependency will be supported when its first `RuruClient` release tag is published.

## Why Ruru?

Ruru exists to make a complicated feature easy to manage. Keeping multiple servers coordinated takes care; setting them up and seeing which one is allowed to act should be straightforward.

It runs on a separate Mac and gives one server at a time permission to act for each service. If a server cannot reach Ruru, it stops acting when that permission expires. The app brings setup, status, monitoring, and ownership history together in one place.

Ruru is the Māori name for New Zealand's native owl, also known as the morepork. In Māori tradition the ruru is regarded as a spiritual guardian, which is where the app takes its name: it watches over ownership and keeps the decision in one place.

## Acknowledgements

Ruru is a sister app to SwiftBot and uses its SwiftMesh lease protocol and native console design. The README follows the presentation used by [SwiftMiner](https://github.com/johnwatso/SwiftMiner).

[DuckDB Swift](https://github.com/duckdb/duckdb-swift) provides the database API, wrapping DuckDB's native engine. [Cloudflare Tunnel](https://github.com/cloudflare/cloudflared) provides the bundled optional connector. [Sparkle](https://sparkle-project.org/) provides app updates, following SwiftMiner's integration. [Swift WebAuthn](https://github.com/brokenhandsio/swift-webauthn) provides passkey verification for the optional Remote Access console. Application-owned runtime code is Swift; dependencies may include native engines and helpers. Dependency licences and attributions are included in [Third-Party Notices](Resources/ThirdPartyNotices.md).

## Development

Open `Ruru.xcodeproj` and select the **Ruru** scheme. `project.yml` is the XcodeGen source of truth. Start with the [development guide](Documentation/DEVELOPMENT.md), [architecture](Documentation/ARCHITECTURE.md), and [design reference](Documentation/DESIGN.md).

## Releases

See the [release notes](CHANGELOG.md) and [release guide](Documentation/RELEASING.md) for building, validating, signing, and packaging a universal app. Current validation and remaining deployment work are recorded in the [development log](Documentation/ROADMAP.md).

Ruru was previously named SwiftMesh Witness. The current bundle identifier is `dev.ruruapp.ruru`. Check the [storage guide](Documentation/STORAGE.md) before upgrading a previous Witness installation. Version 0.2.0 does not migrate old SQLite storage; read [ownership and storage](Documentation/STORAGE.md) before replacing an existing authority.

## License

Ruru is available under the [MIT License](LICENSE). Bundled dependencies retain their own licences.
