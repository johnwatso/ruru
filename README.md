<p align="center">
  <img src="Documentation/Images/app-icon.png" width="120" alt="Ruru owl icon">
</p>

<h1 align="center">Ruru</h1>

<p align="center"><strong>Complicated service coordination, made easy to manage.</strong></p>

<p align="center">
  A native macOS app for managing which server has permission to act. Built for SwiftBot, with room for other apps.
</p>

<p align="center">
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
> **Ruru is in very early development.** I'm designing it around the needs of SwiftBot, so features, setup, and behaviour are highly likely to change.

<!-- Both Overview images use isolated screenshot fixtures, not a live authority. -->
<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Documentation/Images/overview-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="Documentation/Images/overview.png">
    <img src="Documentation/Images/overview.png" alt="Ruru Overview showing a running authority, guarded service and connected HTTPS address">
  </picture>
</p>

## Highlights

- See your services, their current owners, and connection status in one place
- Guard any number of services, from SwiftBot to your own apps, each with its own lease length
- Inspect resource locations reported by servers in an opt-in catalogue
- Choose a Preferred Primary for clients that support it
- Search ownership history using readable server names
- Set up Internet Access through built-in Cloudflare support
- Get alerts in macOS notifications or Discord when a service goes down or fails over
- Integrate any app with the RuruClient Swift package or the documented HTTP protocol
- Keep the service running in the menu bar when the window closes

## Remote management preview

The [passkey-only console](Documentation/REMOTE_ACCESS.md) runs inside Ruru on a dedicated, opt-in loopback port. It needs its own HTTPS address. The owner can invite other administrators with independent passkeys. Activity includes a searchable Audit Log. Notifications support macOS, Discord and ntfy. See the [validation limits](Documentation/WEB_UI_ACCEPTANCE.md) before testing.

## Installation

Ruru requires **macOS 15.0 or later** and an independent Mac that all participating servers can reach. It runs separately from the guarded apps and does not process their workloads.

Public release assets are not published yet. For now, [build Ruru from source](Documentation/DEVELOPMENT.md), move `Ruru.app` into Applications, and follow the [setup guide](Documentation/SETUP.md) to pair SwiftBot or [integrate another app](Documentation/INTEGRATIONS.md). Published builds will be available from [GitHub Releases](https://github.com/johnwatso/ruru/releases).

## For app developers

The repository’s root SwiftPM manifest exposes **RuruClient**, Ruru’s small,
application-neutral Swift client for lease fencing, pairing, capability discovery
and participant presence. Ruru itself remains a native Xcode app; consumers link
only the `RuruClient` product. Read the [client package guide](Clients/RuruClient/README.md)
and the [integration guide](Documentation/INTEGRATIONS.md) before adopting it.

The package is available locally for development now. A versioned remote SwiftPM
dependency will be supported when its first RuruClient release tag is published.

## Why Ruru?

Ruru exists to make a complicated feature easy to manage. Keeping multiple servers coordinated takes care; setting them up and seeing which one is allowed to act should be straightforward.

It runs on a separate Mac and gives one server at a time permission to act for each service. If a server cannot reach Ruru, it stops acting when that permission expires. The app brings setup, status, and ownership history together in one place.

Ruru is the Māori name for New Zealand's native owl, also known as the morepork. In Māori tradition the ruru is regarded as a spiritual guardian, which is where the app takes its name: it watches over ownership and keeps the decision in one place.

## Acknowledgements

Ruru is a sister app to SwiftBot and uses its SwiftMesh lease protocol and native console design. The README follows the presentation used by [SwiftMiner](https://github.com/johnwatso/SwiftMiner).

[DuckDB Swift](https://github.com/duckdb/duckdb-swift) provides the database API, wrapping DuckDB's native engine. [Cloudflare Tunnel](https://github.com/cloudflare/cloudflared) provides the bundled optional connector. [Sparkle](https://sparkle-project.org/) provides app updates, following SwiftMiner's integration. Application-owned runtime code is Swift; dependencies may include native engines and helpers. Dependency licences and attributions are included in [Third-Party Notices](Resources/ThirdPartyNotices.md).

## Development

Open `Ruru.xcodeproj` and select the **Ruru** scheme. `project.yml` is the XcodeGen source of truth. Start with the [development guide](Documentation/DEVELOPMENT.md), [architecture](Documentation/ARCHITECTURE.md), and [design reference](Documentation/DESIGN.md).

## Releases

The planned repository is [johnwatso/ruru](https://github.com/johnwatso/ruru). See the [draft release notes](CHANGELOG.md) and [release guide](Documentation/RELEASING.md) for building, validating, signing, and packaging a universal app. Current validation and remaining deployment work are recorded in the [development log](Documentation/ROADMAP.md).

Ruru was previously named SwiftMesh Witness. Its bundle, Keychain, settings, and tunnel identities are preserved. Version 0.2.0 does not migrate old SQLite storage; read [ownership and storage](Documentation/STORAGE.md) before replacing an existing authority.

## License

Ruru is available under the [MIT License](LICENSE). Bundled dependencies retain their own licences.
