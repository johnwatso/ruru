# Release notes

## 0.5.0

- See services, protection, infrastructure and active incidents together. Overview adapts to setup, a single service, a fleet or monitoring alone.
- Inspect an individual service's timeline, application reports, ownership and standby readiness. Link monitors to reveal possible shared connectivity incidents.
- Distinguish stale reports, missing observations, distinct UniFi readings and destination-specific alert outcomes. Existing services keep their current standby policy until you set a target.
- Sign in with the refreshed passkey window. The owner with Full management can rename users in the WebUI without replacing their passkeys.
- Add optional, bounded application diagnostics to RuruClient. Existing applications and lease requests remain compatible. Delayed responses cannot restore retired sessions. A new local commit check lets a worker refuse work after expiry.

### Upgrading

Ruru (formerly SwiftMesh Witness) runs on Intel and Apple silicon with macOS 15 or later.
[Back up DuckDB](Documentation/STORAGE.md) before the planned authority restart.
Keep the previous app and settings. An outstanding grant can delay takeover during restart quarantine.
There is no automatic SQLite migration. Replace legacy SQLite authorities offline with a new cluster configuration.

## 0.4.1

- Separates service health from failover protection in the Mac console and WebUI. Inspect readiness checks, standby eligibility, node details and lease evidence before a switch.
- Adds a responsive operational dashboard, searchable activity, incident counts and individual monitor observations with timestamps and failure details.
- Adds protection-loss and restoration alerts, incident reminders and scheduled monitor maintenance. Maintenance can silence monitor notifications while checks and failover continue.
- Distinguishes lease acquisition from application-confirmed recovery. Compatible workers using RuruClient 0.4.0 or later can report a successful workload check. Existing failover policy is unchanged.
- Guides WebUI setup through Cloudflare domain selection, the dedicated HTTPS route and owner passkey registration. Enabled listeners resume after an interrupted first setup.
- Replaces selectable invitation text with a copy button and shows registration on the sign-in page only while an invitation is available.
- Adds a Users page for invitations, sessions and access removal. The Mac manages display names.
- Owner and admin invitations are single-use and expire after ten minutes. Anyone who obtains an unused invitation can register a passkey without a second approval. Share codes privately.

### Upgrading

Ruru (formerly SwiftMesh Witness) requires macOS 15 or later on Intel or Apple silicon.
Schedule the authority restart and [back up DuckDB](Documentation/STORAGE.md) first.
After application confirmations have been recorded, use a compatible version to restore backups.
There is no automatic SQLite migration. Replace a legacy SQLite authority offline with a new cluster configuration.

## 0.3.0

- Redesigns the native macOS 15 Sequoia console around **Overview**,
  **Services**, **Monitors**, **Incidents**, **Activity**, and **Remote Access**,
  with streamlined setup and pairing and the updated violet owl app icon.
- Adds opt-in passkey-only [Remote Access](Documentation/REMOTE_ACCESS.md) on
  a dedicated loopback port behind a separate HTTPS route, supporting an owner
  and up to seven named administrators, a host-controlled permission ceiling,
  step-up verification, and a searchable 500-entry local Audit Log.
- Hardens durability and fencing with a pre-grant high-water record,
  session-bound leases (`instanceID` / `leaseID`), per-service restart
  quarantine (including a 300 s migration quarantine and +1,000,000 term floor
  when upgrading from `0.2.0`), per-server credential isolation, and bounded
  trusted/unauthenticated connection admission.
- Adds managed failover and handover controls, standby readiness verification,
  faster 32 KiB negotiated encrypted state relay (with 2 KiB fallback), and
  authenticated HTTP keep-alive reuse for lease requests during busy periods.
- Expands standalone monitoring with local Bonjour discovery, inbound
  heartbeats, and read-only UniFi Site Manager gateway/WAN health with likely
  cellular backup and primary-recovery alerts.
- Replaces Notify! delivery with `ntfy` (Keychain-backed server, topic, and
  optional access token).
- Updates Sparkle to `2.10.1` with `SUVerifyUpdateBeforeExtraction`, hardens
  release validation, and updates `RuruClient`.
- Pre-release validation status and open checks are recorded in
  [0.3.0 validation](Documentation/Audit/2026-12/validation/README.md); see
  [ownership and storage](Documentation/STORAGE.md) for upgrade notes.

## 0.2.0 — First official pre-1.0 release

- Adds **Alerts**: configurable alert rules with persistent incidents, recovery, cooldowns, quiet hours and flapping control, default rules that follow what you set up, and a native rule builder. Monitoring and Alerts now work without any guarded service, and checks that can't run (no network, Mac asleep) no longer count as outages. Existing notification settings migrate to equivalent rules.
- Introduces **Ruru**, the new name for SwiftMesh Witness, with the owl app icon.
- Renames the Xcode project, application target, and scheme to `Ruru`.
- Replaces SQLite runtime storage with DuckDB through the official Swift package.
- Keeps the existing SwiftMesh JSON lease protocol, durable terms, restart
  quarantine, lifetime database locking, and fail-closed storage behaviour.
- Adds **Guarding**, with independent service ownership groups, separate Keychain
  credentials, service connection details, known servers and scoped activity.
- Supports additional SwiftBot groups and other apps using the lease protocol,
  with no two-participant limit within a service.
- Shows readable server names scoped to each service.
- Adds per-service Preferred Primary selection, clearing and a scoped read-only
  policy API. Current ownership remains independent; coordinated return requires
  compatible client support.
- Adds removal for every service, retaining ownership terms/history and supporting an empty catalog.
- Adds a saved **Show in Dock** option alongside the background menu bar service.
- Adds Sparkle 2.9.5, Stable/Beta update channels, background-check and automatic
  download preferences, and Check for Updates in Settings and both menus, with
  ShipHook's Ed25519 public signing key configured.
- Hardens lease fencing, per-server pairing credentials, Release library
  validation (`Distribution.entitlements`), IPv6 monitoring SSRF filtering, and
  bundled `cloudflared` hardened-runtime signing.
- Aligns Overview with SwiftBot's app-icon summary, adaptive service cards,
  lifecycle controls, Quick Actions and read-only System panel.
- Adds explicit **Set Up DuckDB** to archive SQLite storage and create fresh pairing details.
- Retains built-in Cloudflare Internet Access and the background menu bar service.
- Targets macOS 15.0 or later with universal Intel and Apple silicon Release builds.

Bundle identifiers, Keychain accounts, settings paths and tunnel identities are
preserved. **SQLite data is not migrated.** Existing authority storage prevents
startup from silently creating fresh ownership terms. Replace an old authority
only while every participating client is stopped and unpaired, then use a new cluster
configuration; see [ownership and storage](Documentation/STORAGE.md).

This is Ruru's first official pre-1.0 release, built and signed by ShipHook.
Physical Intel execution, target-Mac resource measurements and a full
paired-bot failure drill remain part of ongoing pre-1.0 validation. See
[the development log](Documentation/ROADMAP.md) for the recorded validation.
