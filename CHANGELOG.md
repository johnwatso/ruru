# Release notes

## Unreleased

- Ruru 0.3.0 can reuse authenticated lease connections during busy periods.
  Each request still requires valid credentials.
- Faster encrypted transfers between updated clients reduce the wait for
  a standby to confirm a switch. Older clients remain compatible.

- Added opt-in [Remote Access](Documentation/REMOTE_ACCESS.md) for phones
  and computers. Approve owner enrolment on the Mac, sign in with a passkey
  and choose which controls to allow. A separate HTTPS route is required.
- Manage service pairing, failover and automatic return, monitoring,
  incidents, notifications and host maintenance from a browser. The Mac
  remains the recovery path for lost passkeys and operating system approvals.
- Updated the Icon Composer owl with violet light and dark appearances.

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
