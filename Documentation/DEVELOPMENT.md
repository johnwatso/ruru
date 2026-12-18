# Development

Ruru is a native macOS app with a reusable `WitnessKit` framework. Application-owned runtime code is Swift 6. DuckDB's official Swift package wraps a native C++ engine; the optional Cloudflare connector is a bundled upstream helper.

Read [architecture](ARCHITECTURE.md) before changing authority behaviour and [design](DESIGN.md) before changing the UI. The app targets macOS 15.0. The project was validated with Xcode 27; compiling the Icon Composer asset requires a version of Xcode that supports `.icon` files.

## Open and build

Install XcodeGen, then run from the repository root:

```sh
xcodegen
open Ruru.xcodeproj
xcodebuild -project Ruru.xcodeproj -scheme Ruru -configuration Debug build
xcodebuild -project Ruru.xcodeproj -scheme Ruru \
  -configuration Debug -parallel-testing-enabled NO test
xcodebuild -project Ruru.xcodeproj -scheme Ruru \
  -configuration Release ONLY_ACTIVE_ARCH=NO build
```

`project.yml` is the source of truth. Run `xcodegen` after changes to targets, dependencies, resources, or build settings. Ruru itself is built and tested with Xcode; the root `Package.swift` exposes only the standalone `RuruClient` integration library for consuming apps.

Xcode resolves DuckDB Swift at the pinned version **1.1.3** and Sparkle **2.10.1**. The connector is already vendored in `Resources/cloudflared`. The app does not download database extensions or require a package manager at runtime. `Scripts/vendor_cloudflared.py` is a maintenance tool, not part of the app runtime.

The app also declares DuckDB directly so Xcode embeds the shared package
framework used by both WitnessKit and RuruAlerting. Keep this dependency even
though the app's SwiftUI code does not import DuckDB. A successful link alone
does not prove that the distributed bundle can find all its libraries.

## Browser management

Browser code lives in `Sources/Ruru/Management`. The app target and isolated
WitnessKitTests share the Core directory. Server-rendered HTML, styles and
the browser bridge ship as Swift resources. The approved design references
in `Documentation/Design/WebUI` stay outside the application bundle. Keep
management off the client port and update both the [operator guide](REMOTE_ACCESS.md)
and [acceptance record](WEB_UI_ACCEPTANCE.md) as capabilities change.

The optional ManagementTests browser fixture requires a private empty
scratch directory. With TEST_RUNNER_RURU_FIXTURE set to its path, run
`xcodebuild -project Ruru.xcodeproj -scheme Ruru -only-testing:WitnessKitTests/ManagementTests/testBrowserFixture test`.
See the [browser console guide](WEB_UI_OPERATIONS.md#local-verification) for
the automated rehearsal and isolated visual fixtures.
Only the unit test target accepts localhost for WebAuthn. The fixture writes
a ready file with an ephemeral port and disposable invitation. Visit
http://localhost on that port in a fresh browser profile with a virtual
user-verifying CTAP2 authenticator. Register, sign in separately and
open Services. Check that the AKL owner and IVC standby appear. Take the
browser offline for 16 seconds. The protection badge should disappear and
Stop should become unavailable. Reconnect, select Services, confirm Stop
Service and complete a fresh passkey check. Verify Stopping, download a disposable backup in Settings → Storage,
then sign out. The fixture reports before and during renewal latency
and counts verified transfers for a separate loopback service. Create the done file to check renewal refusal.
The fixture closes after 90 seconds. Keep its directory out of source
control and remove it after use. Routine test runs use synthetic signed
assertions and require no hardware key, app launch or real Keychain.

## Tests and preview

The RuruClient package has its own unit tests:
`swift test --package-path Clients/RuruClient`. The Xcode test target also links
it, so `ClientConformanceTests` exercise the public client against the real
server. CI (`.github/workflows/ci.yml`) runs both on macOS 15 and verifies the
universal Release binary.

Tests use temporary storage and injected credentials. The test-only `WitnessStorageProbe` verifies recovery after killing an authority process immediately after an acknowledged grant. It is not bundled in the app.

For a real-time HTTP endurance run, restart and backup rehearsal, or a
suspended write check, follow the [validation fixtures](Audit/2026-12/validation/README.md#reproduction).

For an accelerated memory investigation, build `WitnessStorageProbe` in Release
with Xcode and run the resulting executable:

```sh
xcodebuild -project Ruru.xcodeproj -target WitnessStorageProbe -configuration Release build
/path/to/Release/WitnessStorageProbe --memory-soak /tmp/ruru-storage-memory.json 10000
```

The probe creates and removes its own temporary authority, seeds 49 ownership
events, polls snapshots and renews every fifth poll, checking the term and
retained history. It writes at most 101 resource samples (one per 1,000 cycles,
plus the start/end), including resident memory and physical footprint. The
iteration limit is 100,000. This is a storage-only workload with an advancing
simulated monotonic clock (renewals change the expiry), not a wall-time soak or
coverage of the SwiftUI console, HTTP listener,
monitoring, alert delivery or Cloudflare helper. Run those checks separately on
the Intel/Sequoia deployment before claiming the reported growth is fixed.

Run the application with `--preview` to inspect the native console without creating Keychain data, opening a listener, or registering a login item:

```sh
open /path/to/Ruru.app --args --preview
```

For Preferred Primary UI checks, add `--preview-primary-preference` alongside
`--preview`. This supplies two static, in-memory observed server fixtures and an
existing owner; choosing, clearing or cancelling updates only the preview's
metadata. It opens no database, listener or Keychain. The Preferred Primary
image uses this fixture rather than a live workload.

`--preview --preview-setup` opens the setup assistant with no services, for
checking onboarding without touching storage, Keychain or Cloudflare (Connect
is unavailable in preview; use Skip).

For README captures, `--preview-screenshots` supplies a running/connected display
with Home Mac and Backup Mac history and `https://guard.ruruapp.dev`. Add
`--preview-light` or `--preview-dark` to override only this process's appearance,
without changing system preferences. Capture the window without the cursor.

The screenshots in the README show isolated preview data, not a live authority. Sparkle is disabled in preview mode, including network checks and preference writes. Do not enable login registration, alter power settings, or deploy a tunnel as part of development verification.

The deferred enhanced-monitoring prototype is available only in Debug builds.
Enable **Settings → General → Developer → Enhanced monitoring** to expose
its monitor controls and `/.well-known/ruru` probes. The preference defaults off;
Release builds ignore it and always use the configured HTTP URL directly.

## Updates

`AppUpdater.swift` adapts SwiftMiner's Sparkle integration. ShipHook owns the
release private key and publishing; this app needs only its public Ed25519 key.
`SPARKLE_PUBLIC_ED_KEY` contains the publisher-supplied shared ShipHook public
key, matching SwiftMiner and Squirrel. Never substitute a developer's local key
or disable signature validation.

Run the read-only built-bundle preflight after building:

```sh
swift Scripts/validate_sparkle.swift /path/to/Ruru.app --allow-unconfigured
```

For a universal Release bundle, run the full artifact check:

```sh
swift Scripts/validate_release.swift /path/to/Ruru.app --allow-unconfigured
```

It validates required binaries, every bundled Mach-O's Intel/Apple silicon
slices and Sequoia deployment target, and non-system library references, then
runs the Sparkle preflight. Always launch an isolated preview of the final
bundle as well. Strict mode (without `--allow-unconfigured`) refuses the missing
ShipHook public key; development checks do not certify signing or installation.

Omit `--allow-unconfigured` for release validation; it then rejects a missing
public key. The script checks generated Info.plist values, embedded Sparkle and
the source feeds, and rejects unsigned/malformed published items. It does not
sign, publish, contact ShipHook or prove that a live archive signature is valid.

## App icon

`ruru.icon` is the original Icon Composer source. Xcode compiles it into the app's icon resources, including the fallback used by macOS 15. The README image is exported from that compiled icon. Keep the original Composer asset as the source of truth.

## Signing

Local builds use ad-hoc signing with hardened runtime. `Configuration/Development.entitlements` permits loading the ad-hoc embedded framework. Before public distribution, sign the app and its embedded code with a shared Developer ID team and remove that development entitlement from the distribution configuration. See the [release guide](RELEASING.md).
