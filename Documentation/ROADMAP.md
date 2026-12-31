# Future direction

Ruru should coordinate services across Macs while remaining a lightweight
lease authority on the Intel Mac mini. Guarding, availability, recovery and
monitoring come first. Idle installations could later volunteer for interruptible
work that runs in participating apps.

| Phase | Suggested priority | Decision before proceeding |
| --- | --- | --- |
| 1. Reliability and foundations | First | Prove fencing, verified sync, secure adoption and recovery across sites on target hardware. |
| 2. Managed Tailscale | Optional research | Demonstrate isolated enrolment, independent HTTPS recovery and universal macOS 15 support. |
| 3. Instance capabilities | Next foundation | Show that opt-in capacity reports expire cheaply and never affect takeover decisions. |
| 4. Distributed workloads | Conditional | Prove that bounded pull-based work yields to failover even under faults. |
| 5. SwiftBot Rewind | First candidate | Validate local factual retrieval, permissions, deletion and Discord policy before distributing work. |
| 6. Distributed AI and media | Exploratory | Show a benefit over local execution within privacy, resource and transfer limits. |

The [six-phase plan](FUTURE_COORDINATION.md) records existing building blocks,
research findings, open decisions and validation for each phase. Phase 2 is
optional throughout. This planning update changes no runtime behaviour and
does not relax the [v1 scope gate](ARCHITECTURE.md#v1-scope-and-feature-gate).
No new transport, scheduler or distributed processing has been tested.

## 2026-12-31 — Ruru 0.5.0 release candidate

- Included the adaptive dashboard, passkey sign-in changes, account names and reliability work in one candidate. Kept the lease protocol and existing standby defaults.
- Added a [verified qualification handoff](RELEASING.md#qualification-on-a-separate-shiphook-mac) for an archive built on another Mac. The public report excludes private build logs. The same safety checks run on local and transported results. Fixture tests reject changed candidates, unexpected authors, unsigned evidence, wrong parents and expired work.
- The earlier reliability revision passed 470 Xcode tests and all 43 fault tests. Dashboard development passed 498 Xcode tests. These cannot qualify this release. Keep exact-candidate results, Intel execution, signed distribution and live rollout outcomes in the separate release record.

## 2026-12-31 — WebUI sign-in

- Centred the passkey action under the unframed Ruru owl. Softened the owl’s lavender shading and moved a larger orange shield closer to its right side. Ruru blinks at uneven intervals and stops while waiting for a passkey. The shield lifts on passkey focus or hover. Coloured pulses travel along the connection lines behind the owl. Reduce Motion keeps the artwork still.
- Removed the sign-in button’s grid texture. The larger Lucide fingerprint traces from the centre out over 0.96 seconds on hover or keyboard focus. Reduce Motion keeps the full fingerprint visible.
- Sign-in follows the system appearance, including live changes. The console applies the saved Settings preference after sign-in. Removed the appearance picker and troubleshooting disclosure from sign-in. Invitation setup appears only while an invitation is available.
- Reused the vector layers from `ruru.icon` and Lucide 0.469.0 Shield Check. Removed the separate key and app tiles. The login page uses bundled assets and the existing passkey and invitation routes.
- Added browser checks for shield placement, system appearance changes, saved console preferences, reduced motion, narrow and landscape screens, the default sign-in controls and focus after a rejected sign-in. Checked the updated artwork in eight layouts each in Chromium and WebKit.
- The Debug build and all 24 console view and management tests passed. Chromium and WebKit passed the desktop and mobile interaction checks. Automated accessibility checks found no violations in the tested login states. A virtual authenticator completed registration, sign-in and sign-out on loopback. Physical devices, hardware passkeys and VoiceOver remain unverified.

## 2026-12-31 — Adaptive WebUI and account names

- Overview reflects the whole installation, including setup and monitoring alone.
  Service pages separate reported work, ownership and recovery eligibility. Each
  uses the same authority snapshot and existing readiness assessment.
- Added optional versioned application evidence to the Swift client and
  status API. Bounded, escaped measurements and dependencies inform inspection
  only. Existing participants keep their original contract.
- Added explicit service-to-monitor links, possible shared connectivity incidents,
  scoped activity, observed history and linkable detail views. Incomplete samples
  cannot establish uptime. The owner with Full management can rename a user,
  including their own account, with passkey verification and an audit record.
- Raised release qualification to 470 distinct WitnessKit and 28 RuruClient
  tests. Added a regression for a missing result masked by a duplicate in
  each test bundle. An earlier revision’s evidence cannot qualify this build.
- [Local checks and screenshots](WEB_UI_ACCEPTANCE.md) cover 498 Xcode tests,
  20 installations, both appearances, Chromium, WebKit and a disposable passkey
  rehearsal. The [fixture guide](WEB_UI_FIXTURES.md) describes reproduction.
  Physical Intel, remote, assistive technology and production verification
  remain open. Run fresh release qualification on the exact shipping revision.

## 2026-12-31 — Receiver commit boundary

- Qualification rejected a second delayed acceptance in 26a. Check the captured session, installed lease and both deadlines before committing local work. Preserve refused attempts and exercise a forced pause without a successor in 26d. Keep the term-only external receiver and archived failure as negative controls. Remote delivery still needs receiver enforcement or reconciliation.
- Require all 85 summaries, including local refusal evidence, for a new qualification. A passed test of a local receiver cannot verify Discord delivery.

## 2026-12-31 — Production review fixes under validation

- Retire released terms before network suspension. Guard late acquire and renewal responses. Keep application confirmation bound to the active session. The shared protocol and restart quarantine remain unchanged.
- Report time-limited standby evidence to authenticated clients. Show owner health, candidate contact, role, first blocker and recorded recovery timing separately. Add optional minimum count and maximum confirmed upload age. Existing services keep both settings disabled. A verified short reimport can carry forward return stability only under the same grant.
- Keep detector baselines scoped to eligible services. Record quiet-hour, stale, suppressed and per-destination alert results. Attribute UniFi issues to distinct observations and separate link activity from routing. Reconcile registered connector helpers and surface uncertain ownership without stopping unrelated processes.
- Require completed, candidate-specific qualification for Release builds. Keep the original 26a negative fixture and cover both receiver orders. A term alone cannot reject an expired request that arrives before the next term. Local validation builds are excluded from distribution checks.
- Local checks cover the Xcode suites, encrypted relay, lease races, detector churn, connector fixtures, qualification rejection and loopback observer. See [resilience](RESILIENCE.md) and [release procedure](RELEASING.md). Deployment, physical two-host failover, live notifications, Intel runtime and external publication enforcement remain unverified. A green developer run alone does not authorize publishing.

## 2026-12-19 — Dock, app menus and menu bar owl

- Ruru stays in the Dock and keeps its [owl status item](Images/menu-bar-owl.png) until quit. Removed the native and browser Dock preferences. Older settings and backups ignore the former `showInDock` value.
- The native File menu opens the console and exports diagnostics. Edit follows keyboard focus and Help opens the setup guide. The Dock shows the open incident count and shares status, shortcuts and pause confirmation with the owl menu.
- Debug built successfully. All 413 WitnessKit and 25 RuruClient tests passed. Verified all six application menus in an isolated Apple silicon preview, including File and Dock reopening, diagnostic export cancellation and Select All, Delete and Undo in the Activity filter.
- Checked the compiled owl templates at 1× and 2× in light and dark, minimisation, badge updates, incident navigation and pause cancellation. Physical Intel and Sequoia testing, VoiceOver and live service changes remain unverified.

## 2026-12-18 — Stable 0.4.1 (2026121816)

- **Release gate failed after publication.** The [full fault campaign](Audit/2026-12/chaos-0.4.1/SUMMARY.md) passed 40 of 41 tests. In 26a a suspended worker's simulated action landed 5.336 seconds after its deadline and a receiver checking only the term accepted it. No ownership overlap or term reuse was observed. The release remains available pending review. Verify in-flight work across suspension before deployment.

- Prepared a universal macOS 15 build of the management, monitoring and recovery changes below. The app version avoids the existing SwiftPM 0.4.0 tag. ShipHook owns the stable archive, signing, notarisation and appcast.
- The release snapshot passed 411 WitnessKit tests, 25 RuruClient tests and four lease example tests. The full fault suite was still running when ShipHook published the build. Separate physical hosts, a live Discord cutover and an installed Sparkle upgrade remain unverified for this build.
- ShipHook published [v0.4.1](https://github.com/johnwatso/ruru/releases/tag/v0.4.1) from `ba7cd40`. Verified the live Sparkle signature and length, x86_64 and arm64 slices, Developer ID signature, Gatekeeper acceptance and stapled ticket on the downloaded archive. Updated website downloads from 0.2.0.
- After tagging, fixed Swift compiler compatibility on macOS 15 CI by making admission test captures explicit and simplifying service console revision and freshness expressions. [CI on `dab24d6`](https://github.com/johnwatso/ruru/actions/runs/50219893968) passed tests, universal Release and bundle validation. The tagged application is unchanged.

## 2026-12-18 — Application-confirmed recovery

- Added optional applicationConfirmation v1 reporting through RuruClient. The authority validates a live paired lease session and records a bounded, deduplicated participant event. Native and web history distinguish workload confirmation from grants, renewals and standby readiness. Existing failover policy and lease protocol are unchanged.
- The [signed local rehearsal](Audit/2026-12/APPLICATION_RECOVERY.md) passed with two independent client processes and one disposable authority. The standby received term 2 after 30.85 seconds and its simulated workload acknowledgement after 31.05 seconds. No overlap or late effects were observed.
- The [SwiftBot rerun](Audit/2026-12/APPLICATION_RECOVERY.md#swiftbot-integration-rerun) used SwiftBot’s Gateway parser and confirmation observer with in-memory Discord frames. Term 2 arrived at 30.44 seconds and the participant logged confirmation at 30.65 seconds. Each owner reported once. Both SwiftBot client configurations passed 86 focused tests.
- Published [RuruClient 0.4.0](https://github.com/johnwatso/ruru/tree/0.4.0/Clients/RuruClient) as a package-only tag at `4fba99833d804216a1fbaf280040d9faa3945fd2`. SwiftBot now pins that revision. The [signed rehearsal](Audit/2026-12/APPLICATION_RECOVERY.md#published-ruruclient-040) recorded a term 2 grant at 30.34 seconds and confirmation at 30.49 seconds. Each owner reported once. All 411 WitnessKit and 25 client tests passed. Neither app was deployed. Live Discord, separate physical hosts and cross-site recovery remain unverified.

## 2026-12-18 — Ruru 2.2 resilience and operational intelligence

- Added an observational readiness inspector, native disclosures, monitor evidence inspection, status explanations, and service recovery history. The existing Mac poll supplies protection changes, including disabled automatic failover, to the existing notification engine.
- Added finite monitor notification windows, cancellation, configurable protection delay and optional once-per-incident escalation. Notification windows do not modify monitoring or lease policy. Related incidents show same-location context only.
- All 430 Xcode tests passed. Verified the universal Release bundle and loopback passkey flow. Local ad hoc signing still prevents Release launch under library validation.
- See the [operational guide](RESILIENCE.md) for evidence, permissions, retention and limitations. [Local validation](WEB_UI_ACCEPTANCE.md) includes browser and SwiftUI captures. Still outstanding are hardware passkeys, physical Intel and mobile execution, VoiceOver, real delivery endpoints and a two-site recovery drill. No deployment or publication.

## 2026-12-18 — WebUI 2.1 operational clarity

- Kept the existing console shell. Refined the multi-node topology, added service-scoped node details, distinguished grant ownership from active role and application readiness, and added target-specific handover review. Expired evidence cannot confirm a switch.
- Added drill-down check history to Overview, incident counts, expandable activity records, tab-local Back and Forward navigation and compact account controls. Documented [status meanings and the optional history response](WEB_UI_OPERATIONS.md). No new endpoint, persisted telemetry, production dependency or change to failover policy.
- Debug and universal Release builds, package validation, 400 WitnessKit and 23 RuruClient tests passed. The ad hoc Release cannot launch under library validation without a signing team. Rehearsed sign-in, a lost connection, Stop and backup on loopback. Chromium and WebKit passed six widths in both appearances. The [local verification record](WEB_UI_ACCEPTANCE.md) includes captures and remaining physical device, assistive technology and live site checks. No deployment or release.

## 2026-12-18 — WebUI 2.0

- Reworked the Swift-embedded console, including sign-in and all administration pages. The grouped sidebar becomes a compact tablet rail or four phone destinations. Shared views support light, dark and system appearance.
- Aligned the visible SwiftBot and Ruru icon sizes, replaced the hand-drawn refresh glyph with Lucide rotate-cw and limited the header badge to restricted browser controls. Rechecked 17 console and management tests and the Chromium and WebKit layouts after this adjustment. Physical device checks remain pending.
- Separated management reachability, authority evidence, service activity and failover protection. Added a service catalogue, multi-node lease diagram, check history, incident timelines and searchable Activity. The [console guide](WEB_UI_OPERATIONS.md) documents precedence, telemetry limits and shared components.
- Paused refreshes in hidden tabs, guarded stale commands and preserved drafts across routine updates. The Mac continues to own permissions. No new API, client contract, lease decision, privileged cache or production dependency.
- Debug and universal Release builds passed, along with 400 WitnessKit and 23 RuruClient tests. Added isolated console scenarios, Chromium and WebKit checks and a virtual passkey rehearsal. See the [validation record](WEB_UI_ACCEPTANCE.md) for local evidence. Physical Safari and passkeys, assistive technology, Intel Sequoia operation and the two-site rehearsal remain open. No deployment or release.

## 2026-12-17 — Users and single-use WebUI invitations

- Prepared build `2026121719` for private ShipHook testing against the existing 0.3.0 installation. The public release and Sparkle feeds are unchanged.
- Owner and admin registration now consumes a single-use invitation and commits a verified passkey without a second approval code. The ten-minute invitation deadline also caps the two-minute browser challenge. The first person to claim an invitation can register that account. Sign-in still requires a separate passkey assertion.
- Added **Users** to browser navigation and **More** on small screens. The owner can create and copy one invitation at a time under Full management, review remaining time, revoke pending registrations, end sessions and remove admins. Only the Mac can set display names.
- Removed first-owner approval from the native sheet and local control script. An address migration still requires approval on the previous origin. Service pairing is unchanged.
- Xcode passed all 399 WitnessKit and 23 RuruClient tests, including concurrent claims, expiry during registration, cancellation, credential storage failure, role checks and mobile navigation. A simulated browser script check covered copying the invitation, registration, sign-in guidance and the migration prompt. Deployment to the mini and physical passkey testing remain outstanding.

## 2026-12-17 — Guided WebUI setup and passkey recovery

- Added a [three-step setup sheet](../Sources/Ruru/Management/ConsoleSetup.swift) to Remote Access and Settings. It lists domains from Cloudflare, suggests `manage`, shows the dedicated proxy route and guides owner registration. DNS and tunnel changes remain separate.
- Two CPU reports and a process sample on the Intel mini showed the main thread stuck in macOS text selection while copying the invitation. Replaced selectable invitation text with **Copy invitation**. The sheet now distinguishes an unused invitation, registration in progress and a registered passkey.
- Enabled listeners resume even if Ruru quit before first enrolment. A relaunch never opens an invitation. A missing previously enrolled credential store still locks access. Only unused, unexpired invitations reveal setup on the sign-in page.
- Added Mac-only display names for the owner and admins. They persist with the account and appear in the WebUI and subsequent audit entries. Existing passkeys, handles and permissions are preserved.
- Regenerated the Xcode project and built Debug. All 398 WitnessKit tests and 23 RuruClient tests passed, including restart, invitation expiry, account naming and Cloudflare domain selection coverage.
- Verified the modal from both entry points in the local macOS preview using sample Cloudflare domains. Tested invitation visibility and normal sign-in with a simulated browser page. The new build has not been installed on the mini. A physical passkey run, a live Cloudflare domain lookup from the sheet and a relaunch on Intel Sequoia remain unverified.

## 2026-12-17 — WebUI setup status

- Settings identifies the local listener separately from the HTTPS address and makes that address clickable before owner enrolment. The [setup guide](REMOTE_ACCESS.md) now includes a browser check for the dedicated DNS and proxy route.
- The Xcode Debug build and all 12 management tests passed. The Settings change was verified in the build and has not been installed on the deployment.
- On the Intel Sequoia deployment running 0.3.0, the management listener returned HTTP 200 on loopback with its configured Host header, but that hostname returned NXDOMAIN. The public client health endpoint returned HTTP 200 and `{"ready":true}`. Browser enrolment through a dedicated HTTPS route still needs validation.
- Provisioned a separate management tunnel. Chromium loaded the passkey setup page over public HTTPS, and the existing client health endpoint continued to return HTTP 200. Owner passkey registration was outside the page-load check.

## 2026-12-17 — Prep 0.3.0 (2026121715) for ShipHook

- Fixed the Xcode 16.4 / Swift 6.1 variable shadowing compile error in [ConsoleDashboard.swift](../Sources/Ruru/Management/ConsoleDashboard.swift) found by the macOS 15 CI workflow, and removed the duplicate `BridgeTests 2.swift` file.
- Refreshed `CURRENT_PROJECT_VERSION` to `2026121715` (`MARKETING_VERSION` `0.3.0`) in [project.yml](../project.yml), regenerated [Ruru.xcodeproj](../Ruru.xcodeproj), and updated [CHANGELOG.md](../CHANGELOG.md) for `0.3.0`.
- Validation: `xcodebuild -project Ruru.xcodeproj -scheme Ruru -destination 'platform=macOS' test` passed `395` `WitnessKitTests` and `23` `RuruClientTests` (`0` failures); the universal `Release` build (`arm64` + `x86_64`) and `Scripts/validate_release.swift` passed for all ten bundled binaries, `cloudflared` digest/hardened runtime, and Sparkle `2.10.1` preflight; `git diff --check` passed.
- Limits: local `Release` build is ad-hoc signed without a distribution signing team; ShipHook Developer signing, notarisation, GitHub Release publishing, Sparkle update installation, and the remaining deployment checks in [validation](Audit/2026-12/validation/README.md) remain outside this commit.

## 2026-12-17 — README refresh and main branch consolidation

- Updated `README.md` and `Documentation/Images/app-icon.png` (from `Website/assets/ruru.png`) to reflect the 0.3.0 development build, linking the dark/light Mac and WebUI preview assets while keeping the published `0.2.0` release clearly distinguished.
- Consolidated `codex/ruru-0.3.0` and pending 0.3.0 work (app-model modularisation, UniFi site health and cellular monitoring, and 0.3.0 failover/recovery validation records) onto `main` after removing stray duplicate `Ruru 2.xcodeproj` and `Ruru 3.xcodeproj` directories.
- Verification on the consolidated tree: `xcodegen` regenerated `Ruru.xcodeproj`; the `Ruru` Xcode scheme passed 395 `WitnessKitTests` and 23 `RuruClientTests` (0 failures); `RuruClient` SwiftPM tests passed 23/23 using `/private/tmp/ruru-client-build` as `--scratch-path` (to avoid iCloud Drive FileProvider extended-attribute codesign failures in `.build`); Python lease example tests passed 4/4; `git diff --check` passed.
- Limits: no new release tag, no ShipHook distribution signing or appcast update, and the 0.3.0 release hold recorded in [validation](Audit/2026-12/validation/README.md) remains in place.

## 2026-12-17 — UniFi site monitoring

- Added [Site Manager setup](MANAGED_SERVICES.md#unifi-site-health-and-cellular-alerts), read-only gateway and WAN observations, ISP matching, a separate cellular warning and primary recovery, and native and WebUI history. Monitor keys stay in Keychain. Lease decisions and the public client contract are unchanged.
- The Release build passed universal arm64 and x86_64 validation for all ten binaries and the Sparkle preflight. A temporary copy with development entitlements ran on Apple silicon without a listening TCP socket at the seven-second check. macOS logged a sandbox extension warning for the temporary app path. No Intel launch or distribution signing test for this change.
- The final Ruru scheme passed 395 WitnessKit and 23 RuruClient tests, including eight [UniFi tests](../Tests/WitnessKitTests/UniFiSiteTests.swift) using synthetic responses. Coverage includes switching and recovery, multiple links, delayed data, account isolation, pagination, target validation and WebUI escaping. Reviewed the [Internet view](Audit/2026-12/unifi/sites.png) and [settings](Audit/2026-12/unifi/edit.png) with sample data.
- The connected local controller exposed WAN and WAN3 health. Cloud responses from the deployment, Keychain access, real failover and notification delivery still need an operator rehearsal. No live routes or services changed.

## 2026-12-17 — Failover and recovery validation

- The Ruru scheme passed 387 WitnessKit and 23 client tests. All ten Release binaries passed the universal bundle checks and Sparkle 2.10.1 preflight. Temporary development-signed preview copies launched on Apple silicon and Intel Sequoia without listening sockets. The final Release frameworks passed a separate HTTP handover smoke test on each architecture.
- Added Debug grant timestamps and matched all 436 observed grants in two targeted RuruChaos runs. No definite or ambiguous overlaps and no term violations. Reanalysis of the 83 older scenarios retained both historical uncertainties. The suspension control still produced three late simulated effects. See the [validation report and fixtures](Audit/2026-12/validation/README.md).
- The SwiftBot transport now reserves one second before expiry, bounds each REST attempt and rejects a stale success after suspension. Its isolated suite passed 1,184 tests with four skips. The two-coordinator check passed separately. A two-Mac lease drill denied renewal by the previous owner after failover. A genuine paired SwiftBot deployment and downstream handling of already-dispatched work remain open.
- Both architectures passed restart and ownerless backup restore with real quarantine waits. After 900 preliminary cycles and three transfers on an earlier build, the seven-day HTTP run started with the final Release framework on the Intel mini on 17 December at 09:32 NZDT. No final endurance verdict yet.
- Verified the published 0.2.0 archive against its hosted appcast and rejected a modified ZIP. The original signed app passed verification after an isolated bundle swap. The 0.3.0 candidate still needs signed installation, Sparkle update and recovery verification. The release hold remains. No live service was replaced.

## 2026-12-17 — App model fault testing

- [Full RuruChaos results](Audit/2026-12/app-model-chaos/README.md) cover 39 passing tests and 83 scenarios. No confirmed ownership overlaps, term violations or term reuse. All 104 renewals during load succeeded. Two handovers had ambiguous proxy timings. The suspension drill produced three late simulated actions, all rejected by the receiver checking terms. The previous randomized late action did not recur. The existing release hold remains.
- The Ruru scheme passed 387 WitnessKit and 23 client tests on Apple silicon, including a new app-model test that injects a failed stop during service removal and verifies recovery on retry. No production credentials, live tunnels, Intel hardware or two-site deployment were exercised.

## 2026-12-16 — App model maintenance

- Split the 2,687-line `WitnessAppModel.swift` into a 744-line main model and 11 [feature files](../Sources/Ruru/AppModel). The model retains the lease store, listener, task lifetimes and recovery order. Shared service keys and notification destinations stay in file-scoped state. The lease engine, storage format, HTTP contracts and RuruClient are unchanged.
- Regenerated the Xcode project. The Ruru scheme passed 386 WitnessKit tests and 23 client tests on Apple silicon. Three new tests cover preview modes, service and monitor edits, and cleanup after a failed edit. The Debug overview and alert previews ran with isolated home directories and no listening TCP socket at the seven-second check.
- Built Release without debug symbols. All ten binaries passed universal arm64 and x86_64 bundle validation, and the Sparkle preflight passed. The ad-hoc build has no signing team, so the [isolated Release preview](RELEASING.md#isolated-local-preview) used development entitlements on a temporary copy. It ran on Apple silicon with no listening TCP socket at the seven-second check.
- No live Keychain, login item, tunnel, Intel Sequoia or two-site exercise. See the subsequent fault testing above.

## 2026-12-16 — Ruru 0.3.0 candidate

- Added bounded, independently authenticated HTTP reuse for successful lease requests, separated listener and socket queues and reduced admission work. Preserved lease limits and expiry. The test proxy now closes its upstream hop explicitly.
- Negotiated up to 32 KiB per relay request with a 2 KiB fallback, a paired-node-only body allowance and the existing sealed payload and aggregate limits. Updated RuruClient, the wire reference and mixed-client tests.
- The [candidate checks](Audit/2026-12/candidate-0.3.0/README.md) passed 383 WitnessKit and 23 client tests. The latest isolated SwiftBot snapshot passed 1,145 hosted tests. An additional rehearsal exercised incomplete import, recovery, final receipt, handover and Stop. Ruru's ten universal binaries passed the local bundle checks. The preview needed a development-signed copy. The validator now warns about ad-hoc launch restrictions and checks every embedded signing team for distribution.
- All 38 existing fault tests and a new expiry regression passed. All 104 renewals during load succeeded. A late synthetic action accepted during reset prompted a stricter check and a worker time budget. Repeats passed. Keep release and unattended cutover on hold for the 26a late effect at an unfenced receiver, ambiguous timing in 26b, long recovery in 26c, unpublished voice dependency, site acceptance and signed distribution.

## 2026-12-16 — Ruru 0.3.0 and SwiftBot readiness audit

- [Hold release and unattended cutover](Audit/2026-12/readiness-0.3.0/README.md). The isolated SwiftBot snapshot passed 1,098 tests. A separate two-coordinator rehearsal transferred 64 KiB, advanced the term and stopped both instances. A delayed 1 MiB receipt arrived at 37.43 seconds, after the simulated SwiftBot wait ended at 21.16 seconds.
- Ruru passed 379 of 381 WitnessKit tests under load, 380 of 381 on a split retest, all 23 client tests and all six admission checks on a quieter repeat. The renewal load test missed 20 of 20 and then 18 of 20 responses on busy runs. The Xcode scheme was interrupted on a schema read. The remaining suites passed directly from Xcode-built bundles.
- Six selected fault tests yielded ten records, zero confirmed ownership overlaps, one timing ambiguity and three simulated late effects in the suspension case. A virtual-passkey WebUI rehearsal covered 14 pages. [Evidence](Audit/2026-12/readiness-0.3.0/evidence.txt) and [local fixtures](Audit/2026-12/readiness-0.3.0/fixtures/README.md) are available for retesting.
- SwiftBot changed during validation and still used a local package. The universal build was stopped for disk space. A fixed release pair, full fault campaign, signed updates, Intel Sequoia, real two-site sync, physical passkeys, live alerts and rollback remain open. No production changes.

## 2026-12-16 — Ruru website

- Refreshed the public site with the updated owl, purple wordmark accent, light and dark screenshots, a step-by-step failover demo and setup answers. The download links to 0.2.0. The new Mac console, WebUI, named administrators, audit log and ntfy are labelled as development previews.
- Checked the local page in Chromium and WebKit at 15 widths from 320 to 1640 px. Tested navigation, theme persistence, enlarged previews, demo steps and FAQs. Verified the release and documentation links. Automated axe checks reported no violations in the tested Chromium desktop and phone views.
- Captured sample data using isolated Mac and WebUI fixtures. The browser fixture passed. Physical iPhone and VoiceOver checks remain open.

## 2026-12-16 — App icon cleanup

- Removed reflective outlines from the owl and isolated the wing blur to fix a vertical seam beneath the left ear. Kept the vector artwork, placement and purple backgrounds unchanged.
- Regenerated with XcodeGen and built Debug on Apple silicon. Checked Icon Composer renders from 16 to 1024 px, including dark, tinted and clear appearances, and inspected all four images in the rebuilt app’s fallback `ruru.icns`. Dock and Finder appearance on a Mac running Sequoia remains unverified.

## 2026-12-16 — Native redesign, WebUI administrators, Audit Log and ntfy

- Added a native macOS sidebar, a service toolbar, action-first Overview, three-step setup and a shared assessment of active permission and standby readiness. Services now separates pairing from manual credentials, keeps priority and maintenance in a draft, and opens sharing and history for the selected service. Monitors groups All, Locations and Internet. Updated Settings, incidents, menu commands and interruption warnings. Raised all six Icon Composer owl layers by 48 points.
- Added an owner and up to seven named admins per WebUI origin. The original owner handle and keys survive the upgrade. The host limits access for everyone. Only the owner may approve an admin or move the WebUI address. See [Remote Access](REMOTE_ACCESS.md) for scopes, invitation verification, revocation and recovery.
- Added a searchable 500-entry local Audit Log in Activity on both surfaces. It covers browser actions, selected Mac changes and observed transfers. The log is stored in preferences and has no tamper protection. Current service and monitor names are resolved when viewing a matching target reference.
- Replaced Notify! delivery with ntfy. The Mac can configure a trusted HTTPS server. WebUI configuration uses ntfy.sh. Topic and optional token stay in Keychain. Legacy delivery history can still be read. Review old explicit destinations before enabling new ones.
- Regenerated with XcodeGen and built Apple silicon Debug. Checked native preview navigation, dark service detail, the policy sheet, audit search, monitor filters, Notifications and disabled WebUI settings. Fixed a window sizing issue exposed by switching to Activity. A first full run had a local listener startup failure. The focused rerun passed and the test now waits for the asynchronous bind before requesting status. A subsequent full run passed 381 WitnessKit and 23 RuruClient tests with disposable storage. Tests include synthetic passkeys, scoped management, revoked sessions, expired invitations, ntfy payloads and receipts.
- No production deployment, live Keychain, HTTPS proxy, physical passkey, live ntfy publication, cross-Mac failover or independent security review. Full VoiceOver, macOS 15 hardware, Intel and a new universal Release check remain outstanding. Existing release checks still apply. No changes to the public client or lease protocol.

## 2026-12-16 — Passkey-only Remote Access development build

- Replaced the retired browser interface with a separate loopback listener and a [phone and desktop console](Audit/2026-12/webui-local/README.md). Updated the Icon Composer owl and reused SwiftBot’s fingerprint for passkeys. Matched the website’s purple full stop in both appearances. No client API, authority protocol or RuruClient changes in this step.
- Added host-approved enrolment and recovery, additional passkeys, session controls, confirmation for sensitive changes, staged hostname migration and a [trusted host helper](REMOTE_ACCESS.md). Management is opt-in and starts read-only. The owner can authorise one service, services and monitoring, then full management.
- Added browser controls for pairing, service policy and handover, monitoring, incidents, notifications, client routing, host settings, diagnostics, snapshots and bounded backup and restore. The browser shows observed grants and stale evidence. Local discovery requires a selection. OS consent, independent relaunch and unsupported monitor destinations still need host access.
- Regenerated with XcodeGen. Apple silicon Debug passed 379 WitnessKit and 23 RuruClient tests. Chrome with a virtual passkey exercised enrolment, sign-in, disconnection, Stop, backup download and logout. All 151 concurrent test renewals and 31 encrypted transfers succeeded. See [local results](Audit/2026-12/webui-local/README.md#local-results).
- All ten Mach-O files in the ad-hoc universal Release passed the package validator. All 38 fault tests passed across the initial run and targeted reruns. The initial combined run failed. [83 scenario summaries and rerun details](Audit/2026-12/webui-local/README.md#fault-tests) show zero confirmed ownership overlaps, 11 timing uncertainties and eight simulated late effects in two suspension drills. The no-late-output release gate remains open.
- [Release checks remain open](WEB_UI_ACCEPTANCE.md) for the real HTTPS route, Safari, physical keys, Keychain, VoiceOver, Intel Sequoia load, WAN service management, OS approvals and recovery. No live rollout or tunnel changes.

## 2026-12-16 — Retired the original WebUI

- Removed the old pages, browser authentication, session and operator code, build exclusions and optional browser dispatch on the client listener. The supported RuruClient package and service protocols are unchanged. Existing Keychain records were left alone.
- The [new WebUI plan and design studies](WEB_UI.md#what-the-owner-sees) start from a separate management connection, explicit passkey enrolment and service controls designed for a phone or desktop. The old SEC-A-19 cases remain requirements for the replacement. No browser code or management route is enabled.
- Regenerated with XcodeGen. A clean Apple silicon Debug build and all 392 tests passed (369 WitnessKit and 23 RuruClient). The loopback listener returned 404 for retired pages and browser actions, including POSTs with a valid service token, while health and lease acquisition succeeded. No live deployment, new passkey implementation, browser testing or repeat universal Release check in this step.

## 2026-12-16 — Passkey-only WebUI plan

- [Phased implementation plan](WEB_UI.md) and [remote management checklist](WEB_UI_ACCEPTANCE.md) cover complete Ruru administration from a phone or desktop. This planning decision supersedes the October deferral.
- Proposed a management listener independent of the client route, one owner with multiple verified passkeys, host-assisted enrolment and recovery, and shared operations for the native console and browser. The first usable milestone covers service control and pairing.
- The planning step enabled no browser access. Authentication, remote commands, tunnel setup, performance tests and the VNC-free rehearsal remain future work.

## 2026-12-16 — Managed services development build

- [Phased delivery and acceptance checks](RURU_SWIFTBOT_PLAN.md) cover one Ruru authority, managed SwiftBot and independent standalone use, pairing, WAN sync, failover and failback, native controls, notifications and home monitoring. The audited Intel Mini cannot run the current arm64-only SwiftBot target. Verify a compatible standby host before the two-site drill.
- [Passkey-only WebUI management](WEB_UI.md) follows the managed services work. Optional UniFi work and Ruru Agent do not block it. Both WebUI and Agent are outside the managed services implementation plan.
- Implemented durable service control, selection, creation and join invitations, encrypted relay and graceful departure APIs in WitnessKit and RuruClient. Updated the console, incident acknowledgement, notifications, monitoring, Bonjour selection and optional UniFi client presence. See [operator guide and native previews](MANAGED_SERVICES.md).
- Apple silicon Debug passed 369 WitnessKit and 23 RuruClient tests. Eight local chaos runs passed. SwiftBot passed 131 selected tests in an isolated test host. [Acceptance status](RURU_SWIFTBOT_PLAN.md#delivery-status) separates local evidence from outstanding release gates.
- A local ad-hoc Release build passed `Scripts/validate_release.swift`. All ten bundled binaries had x86_64 and arm64 slices and passed the deployment target and linked-library checks. Sparkle configuration and the connector digest passed preflight.
- Pending a published SwiftPM revision, distribution signing and notarisation, launch on Intel Sequoia, real Keychain and WAN synchronisation, outage and notification trials, live discovery and interactive accessibility checks. No production changes.

## 2026-12-16 — Ruru Agent (deferred)

Ruru Agent is outside the current redesign. Guarding, failover, pairing and
monitoring must work without it. No release is scheduled.

- Revisit a lightweight macOS menu bar app that pairs with Ruru over outbound
  HTTPS and runs approved checks on a remote network without a site-to-site VPN.
- Share the monitoring code through the `RuruClient` Swift package so developers
  can embed the same capabilities in their apps. Operators choose which
  discovered devices to monitor and can revoke each agent independently.
- Keep agent permissions separate from service ownership. If an agent stops
  reporting, mark its checks unknown and raise one incident for the agent.

## 2026-12-16 — Four recovery and failover fixes (unreleased)

- Reproduced all four failures from the [console review](Audit/2026-12/console-review/README.md) in the Ruru scheme. The permanent checks live in [LeaseRecoveryTests](../Tests/WitnessKitTests/LeaseRecoveryTests.swift) and [FailoverProtectionTests](../Tests/WitnessKitTests/FailoverProtectionTests.swift).
- A release changes the in-memory deadline and session only after commit. If it rolls back, a different service's grant cannot cancel the restart wait. Portable backups include ownerless terms for services recorded only in the high-water file. The restore test checks refusal at 299 seconds and a higher term at 300 seconds.
- A promoted server cannot count itself as standby. Loss of the owner leaves protection unverified. Activity, legacy alerts and alert rules require a known owner and fresh standby and readiness reports from the same distinct node to confirm protection.
- Apple silicon Debug build and all 375 tests passed (352 WitnessKit and 23 RuruClient), including the 52 focused checks. RuruChaos storage test 20 passed across 34 variants after clean shutdown and forced termination. Ten granted a higher term and 24 refused to start, preserving the original files.
- RuruChaos test 22 passed with two local participants. After two successive restores, the first owner appeared at 302 seconds with term 2,000,008, above the restored floor of 2,000,007. The drill recorded no overlap or term violations.
- No deployment, signed universal build, Intel validation, full chaos run or live SwiftBot handover. Next, revisit Guarding, failover and pairing with the operator before beginning the passkey-only WebUI.

## 2026-12-16 — Guarding, failover and native console review

- [Audit and recommendations](Audit/2026-12/console-review/README.md) cover the uncommitted changes, an isolated GUI review and a read-only check of the deployed 0.2.0 Intel Mini. The proposed passkey-only browser status view remains unimplemented. No app behaviour or deployment changed.
- Fresh Apple silicon Debug build, 345 WitnessKit and 23 client tests, and Sparkle preflight passed. Four extra isolated checks outside the scheme failed. A failed release could lose restart quarantine, a portable snapshot omitted a high-water-only service, and two transitions announced failover protection without a ready standby. The linked review includes the checks and proposed fixes.
- Next priorities are recovery correctness, evidence of standby readiness, per-service alerts, streamlined pairing and accessible ownership history. The working tree still needs signed universal and Intel validation, a two-server drill, resource profiling and a fresh chaos run. Later SSH timeouts limited live verification.

## 2026-12-14 — 0.2.1 security and failover hardening (uncommitted, unreleased)

Implements the P0 and P1 findings of `SECURITY_AND_FAILOVER_AUDIT.md`, following the corrected design in `REMEDIATION_DESIGN_0.2.1.md`. Evidence and per-finding status are in `REMEDIATION_REPORT_0.2.1.md`. `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` are unchanged; no release was published.

- **Storage and restart:**
  - a durable high-water record (`Authority/leases.highwater`, F_FULLFSYNC) is written before any new term is acknowledged;
  - startup verifies it before DuckDB opens and fails closed when it is missing, damaged, rolled back, from another authority, or when the database was deleted;
  - per-service quarantine, from each service's longest outstanding grant;
  - the 0.2.0 migration raises terms by 1,000,000 and quarantines for 300 s;
  - restore starts above the record.
- **Lease sessions:**
  - `instanceID` and `leaseID` in the lease protocol; legacy requests keep 0.2.0 behaviour and never match sessions;
  - duplicate processes are refused (`DuplicateInstance` event);
  - delayed releases and renewals cannot affect newer sessions;
  - the recorded session resumes during quarantine;
  - one grant per session (`lease_session_ended`);
  - per-service **Require lease sessions**, with the UI listing servers that still use the older protocol.
- **Credentials:**
  - the shared token cannot act or report as a paired node (`403 forbidden_node`);
  - per-service **Accept the shared service token**;
  - **No grace (key leaked)** rotation;
  - the previous shared token's expiry is checked at authentication;
  - re-pairing an existing node ID needs an explicit **Replace…**.
- **Admission:**
  - an untrusted pool (24 connections, 2 s), classified on the network queue so a verified renewal is never evicted;
  - a trusted pool (16 connections, 5 s) with per-identity and non-lease caps;
  - lease requests refused for capacity get 503 with Retry-After;
  - routing is cancelled when the connection closes;
  - `/health` answers without the lease actor, backed by a storage probe every 15 s.
- **RuruClient:** HTTPS or loopback HTTP only, redirects refused, ephemeral default session, redacted token, lease sessions.
- **Release:**
  - Sparkle 2.10.1 with `SUVerifyUpdateBeforeExtraction`;
  - validators check the minimum Sparkle version and the cloudflared SHA-256, and with `--distribution` the signing, Team ID, entitlements, spctl and stapler;
  - the cloudflared connector record lets Ruru reap an exact orphaned helper.
- **Tests:**
  - new WitnessKit suites: `HighWaterRecordTests`, `LeaseSessionTests`, `SharedTokenIsolationTests`, `AdmissionTests` and `ChaosRegressionTests` (moved from chaos);
  - new RuruClient tests: `RuruClientTransportAndSessionTests`;
  - a restore test for the high-water record;
  - the chaos harness (`Tests/Chaos*`, `Scripts/Chaos/run_chaos.sh`) is kept as a repeatable pre-release suite, with assertions updated from characterising 0.2.0 to requiring the fixed behaviour;
  - the 0.2.0 baseline results are archived in `Documentation/Audit/2026-12/baseline-chaos/`.
- **SwiftBot:** a coordinated plan, not implemented: `SWIFTBOT_REMEDIATION_PLAN.md`.
- **Validation:**
  - unit suite: 345 WitnessKit and 23 RuruClient tests, 0 failures;
  - the full chaos tier plus `AuthorityCampaign`: 83 scenarios, 0 test failures;
  - 0 participant overlaps, definite authority overlaps, term violations or term reuse;
  - 17, 17b and 26a, which were unsafe in 0.2.0, are now safe;
  - only scenario 16 is unsafe, as before (FO-13, accepted);
  - results archived in `Documentation/Audit/2026-12/fixed-chaos-0.2.1/`.

  The chaos rerun found and fixed three defects in the first implementation:
  - a refused start that checkpointed the WAL;
  - FIFO eviction that lost renewals under fast floods;
  - an analyser that could not order in-flight releases.
- **Limits:** no Intel or Sequoia run, no real power cut, no signed or notarised build, no tunnel traffic, no SwiftBot process. The open Low and Info findings are listed in the report §3 and §6.

## 2026-12-13 — First Official Pre-1.0 Release Prep (0.2.0 / 2026121314) & ShipHook Audit

- Audited Ruru against ShipHook's macOS archive, signing, notarisation, and Sparkle pipeline:
  - Added a `Sign bundled cloudflared` post-build phase (and `ENABLE_USER_SCRIPT_SANDBOXING: NO`) in `project.yml` so `Contents/Resources/cloudflared` (re-packaged as a universal binary via `lipo`) is signed with `EXPANDED_CODE_SIGN_IDENTITY`, hardened runtime (`--options runtime`), and `--timestamp` (for Developer ID identities) before Xcode seals `Ruru.app`. Previously it retained an ad-hoc non-runtime signature that would fail Apple notarisation.
  - Extended `Scripts/validate_release.swift` to verify `Contents/Resources/cloudflared` carries a hardened runtime signature.
  - Fixed `LeaseStoreTests.testTermExhaustionFailsClosedWithoutOverflowOrUnrenewableGrant()` to seed the exhausted term `(1 << 62) - 1` directly in DuckDB instead of attempting a single-request jump blocked by `AUD-06`.
  - Cleared the unused `token` compiler warning in `Sources/Ruru/WitnessAppModel.swift`.
  - Removed `--allow-unconfigured` from `.github/workflows/ci.yml` so CI strictly enforces the embedded ShipHook Sparkle public key.
  - Refreshed `CURRENT_PROJECT_VERSION` to `2026121314` (keeping `MARKETING_VERSION` `0.2.0`), regenerated `Ruru.xcodeproj`, and updated `CHANGELOG.md` and `Documentation/RELEASING.md`.
- Validation: full Xcode test suite (`WitnessKitTests` + `RuruClientTests`, 0 failures), `RuruClient` SwiftPM tests (14/14), Python lease example tests (4/4), universal Release `xcodebuild archive` (`arm64` + `x86_64`, zero Swift compiler warnings), strict `Scripts/validate_release.swift`, and `codesign --verify --deep --strict` all passed. Confirmed `https://johnwatso.github.io/ruru/appcast.xml` and `/beta/appcast.xml` return HTTP 301 → `https://ruruapp.dev/...` (HTTP 200).
- Limits: Ruru is not yet registered/enabled in ShipHook Developer on this Mac; actual ShipHook Developer ID signing, notarisation, GitHub Release publishing, live Sparkle update installation, physical Intel/Sequoia execution, and multi-day resource checks remain outside this local prep.

## 2026-12-11 — Independent Security Audit Remediation & Release Prep

- Completed repository-level security remediation (`AUD-03`, `AUD-06`, `AUD-07`, `AUD-17`, `AUD-18`, `AUD-21`, `AUD-22l`): bounded client `request.term` on `LeaseStore.acquire` to prevent fencing-term exhaustion; switched Release builds in `project.yml` to `Configuration/Distribution.entitlements` (removing `disable-library-validation`); stopped persisting `cloudflare-api-token` in Keychain after tunnel provisioning; preserved valid pairing codes when pending queue is full; enforced `previousExpires` at auth time in `WitnessAuthorization`; hardened shelved `RuruWebUI` ceremony rate-limiting/session cap and byte-level IPv6 SSRF checks in `Monitoring.swift`; added `permissions: contents: read` to `.github/workflows/ci.yml`.
- Refreshed `CURRENT_PROJECT_VERSION` to `2026121119` (keeping `MARKETING_VERSION` `0.2.0`). Validation: 4/4 `WitnessKitTests/SecurityAuditRegressionTests` pass.
- [ ] *(Optional future hardening)* **macOS App Sandbox migration:** Enable `com.apple.security.app-sandbox` with Sparkle 2 XPC services and re-signed `cloudflared` (`com.apple.security.inherit`), alongside one-time container data migration.

## 2026-11-30 — Frosted owl app icon

- Redrew `ruru.icon` as layered vector SVGs (body, facial mask, wing, eyes,
  beak) from the Recraft reference. The mask is no longer heart-shaped, and the
  wing sits clear of it. The owl is larger and is frosted, translucent glass in
  four groups, which is Icon Composer's limit.
- Light mode uses a yellow, magenta and cyan gradient background layer, styled
  after Rex's icon. Dark mode hides that layer and uses a midnight-to-black
  fill. `ruru-owl.png` was removed, and the README icon was re-exported from
  the compiled `ruru.icns`. The website and the built-in web console use the
  new owl too; the console's tile follows the same gradient, and dark mode
  uses midnight.
- Validation: checked Default, Dark and Mono in Icon Composer; Debug build
  passed with `ruru.icns` and `Assets.car` present. Not checked on a Sequoia or
  Intel Mac, or at menu bar or Finder list sizes.

## 2026-11-08 — ShipHook public key configured

- Set the publisher-supplied shared ShipHook Sparkle public key in `project.yml`
  and regenerated the Xcode project for Debug and Release. The stable and beta
  feed URLs remain configured for ruru; ShipHook handles signing and publishing.
- Updated release, development and architecture documentation to reflect the
  configured key. Validation: Xcode generation and Release build-setting
  inspection passed. No app build or live update installation was performed.

## 2026-11-07 — Website restyle

- Restyled `Website/` after the Teitunnel site: neutral light and dark themes
  that follow the system with a persisted header toggle, Geist and Geist Mono,
  a sticky blurred header, pill buttons, mono eyebrows, macOS-style window
  shadows and scroll reveals that respect Reduce Motion. Ruru's purple stays the
  accent; copy, demo behaviour and class names are unchanged.
- Validation: checked locally in a browser at 1280px in light and dark and at
  375px (no horizontal scroll). Not checked in Safari or on the deployed site.
  App screenshots are dark-only, so they stay dark in the light theme.

## 2026-11-04 — cloudflared update

- Updated the vendored connector from 2026.9.3 to 2026.10.7 using
  `Scripts/vendor_cloudflared.py`. Both upstream archive digests were verified,
  both slices report a minimum of macOS 15, and the arm64 slice was run on this
  Mac. The Intel slice was not run, and the app was not built or tested with it.

## 2026-11-04 — Two-Mac colocated authority (design under revision)

- Support Ruru running on the same Mac as a SwiftBot standby, with the other
  SwiftBot reaching that single authority across a WAN without port forwarding.
  John requires A to remain online if B loses power. The design for meeting that requirement with clear labelling is unresolved and not implemented or validated.
- Pair each SwiftBot independently. Present one canonical authority identity
  across all routes; today's SwiftBot fingerprint compares cluster ID and host,
  so mixing a loopback URL on the standby with a public URL on the Primary can
  trigger a mismatch. Do not assume URL equivalence proves authority identity.
- Current lease semantics: losing B also loses Ruru, and the current owner must
  stop at its confirmed deadline. This does not meet John's requirement that A
  stay online after B loses power. Investigate an independent, durable lease
  authority reachable across both WANs, or explicitly evaluate a weaker mode
  with unbounded split-brain risk; neither is implemented or approved. Do not
  automatically start a second independent authority on A.
- Design advance notice when authority renewal fails while the owner's lease
  remains valid, and local notification when output stops. Alerts must never
  extend the deadline or perform an unfenced bot action.
- Test independent tunnel failures, including the colocated SwiftBot reaching
  Ruru via its shared public address, and both apps' tunnels running together.
  Assess a secure local route with a canonical authority identity separately.
- Measure lease-length and restart-quarantine tradeoffs; show replication and
  return-path readiness independently. Preferred-primary and automatic handback
  should reflect operator policy, never substitute for an ownership grant.
- Document login/session and awake requirements, and validate the combined host
  against SwiftBot's macOS requirement as well as Ruru's supported OS versions.
- Validate tunnel reachability and startup ordering, sleep/wake, standby host
  loss/recovery, authority restart, partitions and no-double-output across two
  WANs. Consider an external monitor and authority backup/recovery procedure;
  restoring old authority state while clients run is unsafe.

## 2026-11-04 — Owner location lookup (in progress)

- Added an optional service-scoped owner-location hint and typed client. The lookup
  reads the lease twice around fresh presence, bounds its lifetime, and reports
  report-time credential provenance; it grants no ownership or peer trust.
- XcodeGen and 15 focused presence, node-token and real-server client tests
  passed on arm64. This is not deployment validation: lookup load isolation, a Release universal build, Intel execution,
  and two-WAN SwiftBot integration remain to be tested. No release or deployment.

# Development log and next steps

### 2026-11-03 — Backup enrollment investigation

- SwiftBot credential sync is being updated to preserve each server's independently paired Ruru token. Ruru pairing alone does not enroll a SwiftMesh backup; discovery, credential approval and initial sync still need a complete integration and two-Mac validation.

### 2026-11-02 — Pairing entry point

- Added a Pair Another Server action beside a guarded service’s paired-server list. It opens the existing single-use Ruru pairing flow; it does not set up SwiftBot sync or credentials.
- SwiftBot onboarding, browser pairing, and authenticated discovery/sync still need a complete Ruru-led workflow and two-Mac validation.


## 2026-10-24 — App icon refresh

- `ruru.icon` now puts the owl on a soft sky-blue gradient instead of
  lavender, with a near-black dark-mode fill. Translucency is
  off for the opaque owl artwork, which is centred and slightly larger.
- The owl asset was cleaned of about 6,900 stray semi-transparent halo pixels,
  cropped and recentred on a 1024 px canvas, and renamed `ruru-owl.png`.
- Validation: checked Default, Dark and Mono previews in Icon Composer; Debug
  build passed and the compiled Sequoia `ruru.icns` fallback was inspected. Not
  checked on a physical Intel/Sequoia Mac or at menu bar/Finder list sizes.

## 2026-10-22 — Quiet transient operational-report gaps

- Stale/unavailable operational reports now have a 60-second notification grace
  measured with monotonic uptime, after the existing freshness limit. A report
  that resumes during the grace produces neither a readiness warning nor a
  recovery notification. Sustained absence still alerts once and resolves with
  fresh ready evidence. This covers both retained stale and missing reports,
  rule-based delivery and the legacy delivery fallback.
- Related failover-protection notifications also wait for confirmation when
  impairment is solely a transient reporting gap. Explicit application-reported
  faults still alert immediately; staleness cannot resolve an existing incident.
  Raw report freshness and node activity remain immediate. Lease authority,
  client contracts, report expiry and ownership behaviour are unchanged.
- Validation: 61 targeted Xcode alert tests passed, including new deterministic
  checks for transient/sustained gaps, missing reports, exact grace boundary,
  repeated polls, fresh recovery, wall-clock changes and faults during grace.
  Debug app build and `git diff --check` passed. No live DevMini/Discord failure drill or
  physical Intel/Sequoia execution was performed.

## 2026-10-22 — No false "is back" alerts for unowned services

- A service with no lease owner and no observed loss (typically after a Ruru
  restart quarantine wipes loss history) now reports its down condition as
  inconclusive instead of clear. Previously that cleared an open "is down"
  incident and sent "SwiftBot is back — Ownership is normal." while SwiftBot
  was not running. Only a live owner now resolves the incident.
- Validation: `AlertSignalTests`, `AlertEngineTests` and `AlertServiceTests`
  pass (46 tests). Not yet re-checked against a live SwiftBot restart cycle.

## 2026-10-22 — Universal test archive 2026102212

- Exported Ruru 0.2.0 (2026102212) as
  `~/Desktop/Ruru-0.2.0-2026102212-universal.zip`, with a SHA-256 sidecar.
  Refreshed the build number in `project.yml` and regenerated with XcodeGen.
  The retained ZIP, receipt, installation notes and validation logs are in
  `Build/Testing/2026102212/`. This export includes the current working tree's
  console/resource fixes, inactivity status symbol and shelved Web UI changes;
  the Discord mention discussion did not add mention support.
- Release build, whole-bundle universal/minimum-OS/dependency checks and strict
  signatures passed before and after ZIP extraction. ZIP integrity/app-only
  content checks passed; built and extracted executable hashes match. The
  extracted bundle stayed running for eight seconds in isolated preview. macOS
  emitted a nonfatal sandbox-extension warning during that local launch; the
  preview process did not exit. All 297 source tests passed before this export's
  build-number-only change; the log is retained with the receipt.
- SHA-256: `f1c326d19dbfe8ec9b5a78125d51dd2727a92bd565f952305255cf081ca4e603`.
- Limits: ad-hoc development export, not notarised; updates remain disabled
  without ShipHook's public key. Physical Intel/Sequoia execution, multi-day RAM
  behaviour and live failure drills remain operator testing. No production
  storage, credentials, login item, power setting or tunnel was changed.

## 2026-10-22 — Rest the lease animation after five minutes

- Five minutes without input in Ruru replaces the lease countdown with a status
  symbol. Healthy renewals use the requested green
  `arrow.trianglehead.2.clockwise.rotate.90.circle.fill` and “In Sync”; late or
  expiring grants show orange/red warnings, recovery shows an orange clock and
  unowned services a neutral clock. “In Sync” describes lease renewals only.
  Older symbol catalogues use the native circular-arrows equivalent.
- Status edges fade briefly with Reduce Motion respected; there is no repeating
  pulse/rotation or idle countdown timeline. Interaction, activation and reopening
  restore the ring anchored to the current grant. An app-owned local input monitor
  and at most one sleeping task use a monotonic deadline; repeated input does not
  create timers or publish unchanged activity flags. Passive polling cannot reset
  inactivity. Settings and menu interaction count too. Shutdown removes the monitor
  and cancels the sleeper. Lease handling, polling, alerts and menu bar lifetime
  remain independent of this presentation state.
- Validation: all 297 Xcode tests passed on the final full run. The first full
  run failed the existing restart-lock and metadata-admission tests; both passed
  a targeted retry and the final full run without changes to those tests or their
  implementations. XcodeGen, Debug app compilation, Release universal build and
  artifact verification passed for x86_64/arm64 with
  macOS 15 deployment targets. Four isolated inactivity/presentation tests cover
  deadline boundaries, deadline extension, publication suppression, timeout/resume,
  cancellation and warning/expiry/recovery states. A native preview driver checked
  the five-minute transition using an injected clock, live status changes without
  input, real AppKit local mouse-event dispatch restoring the ring and window mouse
  movement configuration. Healthy, late, critical, recovering, unowned and resumed
  native views were rendered and inspected.
- Limits: no physical Intel/Sequoia run or multi-day resource soak; this does not
  establish that the reported 8.2 GB growth is fixed. The system Reduce Motion
  toggle, sleep/wake and distribution/update installation were not exercised.

## 2026-10-22 — Shelve all Web UI work

- All Web UI related implementation, design, integration proposals and browser
  validation are deferred until Ruru is active and in use, when need and scope
  will be reassessed. No scheduled resumption. This supersedes Web UI follow-ups
  in earlier entries, including richer standby websites and browser administration.
- Removed Ruru’s browser handler wiring and native enrollment controls. Retained
  prototype sources are excluded from Debug/Release; removed the active WebAuthn
  dependency. Existing saved passkeys are untouched. Native operation, public
  service APIs and participating apps’ existing Web UI metadata remain compatible.
- Recorded the full scope in [Web UI status](WEB_UI.md), architecture, design,
  development and operations guidance. Historical work remains documented.
- Validation: XcodeGen and Debug build passed; all 293 Xcode tests passed,
  including browser-route 404 checks alongside successful health and lease
  requests. Release build passed and its app executable contains x86_64 and
  arm64 slices. Live Intel/Sequoia execution and native UI visual inspection
  were not performed for this change.


## 2026-10-22 — Bound idle Guarding console updates

- The supplied Intel/macOS 15.8 process sample confirms an 8.2 GB physical
  footprint after roughly 5 days 17 hours of uptime. The accompanying screenshot
  shows Guarding details with no active owner. The sample contains substantial
  SwiftUI/AttributeGraph update and layout work; it does not identify the retained
  allocations or prove that SwiftUI owns all of that memory.
- Removed the unconditional 30 Hz countdown view updates. Unowned/recovering
  grants now show a static ring; active countdown text updates once a second and
  only the ring stroke animates between ticks, respecting Reduce Motion.
- Polling now publishes lease snapshots, participant activity, presence,
  operational reports, pairing state, catalogue state and monitor state only
  when their values differ. Exact equality preserves countdown, recovery,
  owner/term, names, history and report-age changes. Sampling, monitoring,
  alerts and the lease authority continue independently of presentation updates.
- Validation: all 293 isolated Xcode tests passed. A native app-model check
  suppressed 10,000 identical snapshots and delivered acquisition, countdown,
  refill, names, owner/term, expiry, recovery, history and unavailable-state
  changes. The 60-second ownerless preview's CPU work fell from about 3.29 to
  0.053 CPU seconds after startup; its physical footprint settled near 38 MB.
  Native ownerless, active, late and recovering renders were checked. Release
  universal build and artifact verification passed for x86_64/arm64 and macOS 15
  deployment targets. Temporary native drivers were not added to the shipped app.
- Limits: these changes remove demonstrated unnecessary UI work; a multi-day
  Intel/Sequoia run is still needed to confirm whether memory growth stops. The
  local arm64 preview did not reproduce the multi-day 8.2 GB use. The actual
  system Reduce Motion toggle and distribution/update installation were not
  exercised; the existing Reduce Motion environment guard remains in place.
  No lease protocol, fencing, persistence, quarantine or client capability changed.

## 2026-10-22 — Investigate reported 8 GB memory use

- Reviewed both supplied Intel/Sequoia diagnostic exports from build
  `2026101617`. They describe one service and bounded ownership history, but
  contain no process memory measurements or process age. They do not identify
  the cause of the reported 8 GB use.
- Diagnostic exports now measure Ruru's own resident bytes, physical footprint
  (including compressed memory charged to the process) and process age, with
  unavailable values handled explicitly. Measurements happen only on export;
  no sampling timer or growing history is added to the authority.
- Added an isolated, bounded `WitnessStorageProbe --memory-soak` workload with
  49 ownership events, snapshots and renewals, stable-term/history checks and
  periodic JSON memory samples. Documented its use and how to capture an
  affected process in Activity Monitor before restarting.
- Validation so far: all 292 Xcode Debug tests passed, including process-resource
  capture, redacted report output and a subprocess soak smoke check. The final
  advancing-clock helper and diagnostics passed a further four focused Xcode
  checks. The arm64
  workload with advancing simulated time completed 10,000 snapshots and 2,000
  renewals against the existing Release framework, ending around 33 MB resident
  and 17 MB physical footprint (peak sampled footprint about 20 MB), with term,
  deadline and history checks passing. A fresh Release universal app build and
  artifact preflight passed for x86_64/arm64 and macOS 15 deployment targets.
  Fixed the read-only Sparkle validator's stale `docs/` appcast references to
  the existing `Website/` directory. ShipHook signing, notarisation and update
  installation remain separate release validation.
- Limits: the 8 GB growth is not reproduced or fixed. Storage-only accelerated
  checks do not cover the SwiftUI console, monitoring/alerts, live HTTP/tunnel
  traffic or multi-day Intel/Sequoia operation. An affected-process capture and
  window-open/window-closed growth comparison remain necessary to locate the
  allocations. No lease protocol, client API, fencing or database policy changed.

## 2026-10-21 — Ordinary SwiftBot standby takeover

- SwiftBot now lets started, configured standbys with a Ruru identity retry
  acquisition through their existing local preflight at a serial five-second
  interval. A non-preferred backup can acquire once the former owner's lease
  expires; only a valid grant permits activation. Workers, stopped nodes and
  legacy nodes gain no automatic election path. Local takeover readiness is
  displayed separately from listener health and operational-status reports.
- SwiftBot checks readiness before and after acquisition, excludes unfinished
  state imports from activation, preserves same-identity leases across hook
  refreshes and rejects stale connection/session replies. RuruClient's existing
  typed minimum-term acquisition API is reused. No authority, client-package API,
  lease wire contract, database, resource budget or generic capability changed.
- Validation: SwiftBot Debug build and 183 selected tests passed using isolated
  stores, fake authorities/output, mock HTTP and loopback sockets. Coverage
  includes outstanding-grant expiry, competing backups, unavailable authority,
  blocked readiness, Stop, bounded retries, state changes during acquisition and
  stale replies. Offscreen light/dark checks covered ready and blocked states in
  SwiftMesh and Overview; the temporary renderer was removed. No live two-Mac/Ruru/Discord,
  sleep/wake, Release universal or target Intel/Sequoia drill was performed.
- Remaining client work: automatic Preferred Primary return scheduling (the
  coordinated handback protocol remains), shared administration/current-owner
  navigation, and the richer standby website. These are SwiftBot workflows;
  Ruru remains the application-neutral lease authority.

## 2026-10-21 — SwiftBot failover host-console separation

- Reviewed SwiftBot's legacy standby restrictions against Ruru's ownership and
  coordination boundaries. The first client-side pass keeps local host controls
  available while guarding shared bot configuration and exclusive output.
  Current Owner, Preferred Primary and reported readiness remain separate facts.
- SwiftBot now permits local appearance, updates, startup, local sign-in, cache
  clearing and companion pairing on standby, with shared credentials/policy
  still guarded. Runtime ownership, standby transport and recovery drive
  lifecycle wording; the UI no longer claims the removed peer watch is active.
- Restored SwiftBot's existing eligible Ruru recovery path after settings apply
  and demotion, including recovery following a Ruru restart,
  guarded by Start/Stop intent. Autostart off and settings saves after Stop do
  not reacquire; a grant arriving after Stop is returned before local ownership.
- No Ruru runtime, lease protocol or public RuruClient capability change is
  needed. Shared editing through the current owner and a richer standby website
  remain the next client-side phase.
- Validation: SwiftBot Debug build and the final 159 selected tests passed with
  no exclusions, including recovery after Ruru restart, preferred-primary
  handback, stopped-intent, late-grant, lease/output, shared/local configuration
  and credential/storage isolation coverage. Offscreen light/dark checks covered
  the affected Discord, Integrations, Web Interface and Updates settings.
  The ordinary-standby acquisition gap is closed by the next client pass above;
  a running listener is not takeover readiness. No live two-Mac/Ruru drill,
  Release update installation or Intel/Sequoia deployment was performed.

## 2026-10-20 — SwiftMiner enhanced support (roadmap, Debug only)

- SwiftMiner, the intended first adopter, serves `/.well-known/ruru` (version,
  miner health, SwiftBot connection and account counts; no account names,
  games or Discord IDs) behind an off-by-default **Settings → Web Dashboard →
  Ruru Monitoring** toggle with local-network and everywhere exposure.
- To match Ruru's own gate, that support is now Debug only in SwiftMiner from
  1.45.1: Release builds hide the setting and always answer 404 at the path. A
  saved exposure value is kept but ignored, so no configuration migration is
  needed when the gate lifts.
- Next: ship both sides together once the Intel Mac mini validation pass in the
  [proposal](ENHANCED_MONITORING.md) is complete; that ships SwiftMiner as the
  committed adopter the proposal requires. Lift SwiftMiner's `#if DEBUG` gate
  in `Settings+WebDashboard.swift` and `IntegrationsSettingsPanes.swift` in the
  same release as Ruru's.

## 2026-10-20 — Enhanced monitoring deferred

- Moved `/.well-known/ruru` enhanced monitoring out of the Release product and
  back to the roadmap pending a committed adopter and the Intel/resource
  validation listed in the [proposal](ENHANCED_MONITORING.md).
- The bounded parser, client builder, prototype UI and tests remain available
  for development. Debug builds have an off-by-default **Settings → General →
  Developer → Enhanced monitoring** toggle. When it is off, and in every
  Release build, Ruru checks the configured HTTP URL normally, does not probe or
  auto-detect `/.well-known/ruru`, and omits reported app status from both
  consoles and Activity.
- Existing `enhancedStatus` configuration is preserved for forward
  compatibility but is ignored at runtime while the gate is off. This avoids a
  destructive configuration migration and keeps the additive `RuruClient`
  contract available without advertising it as a shipping integration.
- Validation: pending in this change; see the final validation note below.

## 2026-10-20 — Website search and sharing metadata

- Moved the complete static site and Sparkle feed tree into the dedicated
  top-level `Website/` folder and updated the Pages workflow and release docs.
- Clarified the landing page title, description and hero copy around Ruru’s
  native macOS service coordination, exclusive ownership and safe server
  failover. The visual structure and runtime demo are unchanged.
- Added a canonical URL, explicit indexing policy, Open Graph and Twitter card
  metadata, a large screenshot preview, and `SoftwareApplication` structured
  data describing platform support, source, licence and core capabilities.
- Added a root crawler policy, one-page XML sitemap and GitHub Pages custom-domain marker for
  `https://ruruapp.dev/`; canonical, structured-data and social-preview URLs use
  that public origin. Local validation covers HTML structure, JSON-LD, XML and
  referenced assets. GitHub Pages was enabled with the existing Actions workflow,
  and the first protected `main` deployment passed. The custom domain is attached,
  but Cloudflare apex DNS records and subsequent HTTPS certificate issuance remain
  the live-hosting validation gap. Production indexing, rendered search/social cards
  and Search Console registration also remain dependent on external crawler refreshes.

## 2026-10-19 — App status for any app (auto-detection, spec, exposure)

- Ruru now looks for `/.well-known/ruru` once whenever an HTTP(S) monitor is added (native or Web console), and turns on **Read app status** only if a valid document comes back. No app-specific code or operator toggle is needed. Edited monitors are never switched on automatically. Check Address now reports an HTTP error (such as 401) as an answer, not as an unreachable address.
- Added a language-neutral developer guide ([APP_STATUS.md](APP_STATUS.md)) with Swift, Node.js, Python and static-file examples, and a JSON Schema ([ruru-status-v1.schema.json](ruru-status-v1.schema.json)) checked against the parser's limits by a test.
- RuruClient: `RuruStatusExposure` (off / local network / everywhere; forwarding headers such as `CF-Connecting-IP` make a request remote even from loopback) and `RuruStatusDocument.response(...)`, which answers 404 when refused and 500 without a body if the document is invalid.
- Validation: Debug builds of Ruru and SwiftMiner. Full Ruru suite: 275 of 276 WitnessKit tests passed. `ClientConformanceTests.testRestartQuarantineIsReportedAsRecovering` failed once with `alreadyRunning` while SwiftMiner was building in parallel, then passed three reruns, so it looks timing-sensitive under load. New schema-consistency and real-SwiftMiner-response tests pass, as do the 12 RuruClient tests. Not verified: auto-detection against a live app in the running console (the Debug Ruru on this Mac predates it), and the Web console path.

## 2026-10-19 — Enhanced monitoring (`/.well-known/ruru`), phases 1–2

- Added [Enhanced monitoring](ENHANCED_MONITORING.md). Apps that Ruru only monitors (no pairing, presence or leases) can serve a bounded JSON status document at `/.well-known/ruru`. An HTTP(S) monitor with **Read app status** sends its one check to that same-origin path and shows the app's version, reported state, components, metric sparklines and same-host `https` links. A degraded or outdated report shows as a warning, never as down. A 2xx/3xx answer without a usable document stays up and records why.
- WitnessKit: `MonitorStatusDocument` parses with strict limits (16 KiB body, 16 components, 16 metrics, 4 links, ASCII machine codes, cleaned display text with control/bidi/zero-width characters removed, finite numbers, no duplicate IDs). `MonitorTarget.enhancedStatus` decodes as off for existing configuration. `MonitorState` keeps only the newest document, up to 120 in-memory samples per current metric, and 20 status events (state change, version change, restart). Nothing new is persisted.
- RuruClient: additive `RuruStatusDocument` builder with `validate()`/`encoded()` matching Ruru's limits. Activity lists reported state, version and restart events. The Web console detail sheet shows app status as plain text, without links. The preview adds an "Example app" fixture.
- Validation: Debug build passed. The full suite passed (276 WitnessKit + 9 RuruClient tests), including new parser, state, loopback probe (valid, non-JSON, 204, redirect, oversized with and without Content-Length, 503) and RuruClient conformance tests. Checked visually in the preview (`--preview --preview-activity --preview-light`): monitoring list, detail sheet and edit sheet. Not verified: a real app serving the document, Web console rendering in a browser, dark mode, Release universal build, and lease latency with 32 enhanced monitors on the Intel Mac mini (required by the exception before release). Phase 3 (alerts on reported state) and phase 4 (private documents) are not implemented.

## 2026-10-16 — Security audit remediation (passkey-only console, per-server credentials)

- **Web console no longer trusts Cloudflare Access headers.** Identity comes only from a discoverable, user-verified passkey. Sign-in options are identical whether or not anyone is enrolled (no operator-email oracle). The first owner supplies an email at enrolment; invitations still fix an operator's email. Failed sign-ins and enrolment-code guesses are limited to 8 a minute per `CF-Connecting-IP` client, ceremonies are capped at 64, and secrets are compared in constant time. Cloudflare Access stays optional and, if used, must bypass `/v1/*` and `/health`.
- **Per-server credentials.** Approving a pairing now issues a token bound to that server's node ID, stored in Keychain (`node-tokens`) and admitted before it is released. A node token is refused (403 `forbidden_node`) if a lease, participant, operational-status or coordination request names another node, and Guarding gains a Paired Servers list with Revoke. The shared service token still works for existing bots, so nothing paired earlier breaks; it can still impersonate any node in its service. Removing a service drops its node tokens. Wire protocol is unchanged, but a bot must use the same node ID for pairing and leases or its new token will be refused.
- **Monitoring filter.** Browser-created monitors now treat IPv4-mapped/compatible IPv6 literals (e.g. `0:0:0:0:0:ffff:7f00:1`) as their IPv4 form, closing a loopback/link-local bypass.
- Validation: builds; full suite passes, with new `NodeTokenTests` and extra SSRF cases. Not run against a live passkey, tunnel, or Intel Mac; the web login flow was not exercised in a browser. Not yet done from the audit: per-source pairing throttle, pre-auth connection-pool reservation for bots, deleting the Cloudflare API token after setup, idle session timeout, and a rotate action for the shared service token.

## 2026-10-16 — Cloudflare-protected operator Web UI foundation

- The existing bounded loopback listener now reserves a separate four-connection
  Web UI budget for `/`, `/web/` and `/api/web/`. The application owns that
  surface; `/v1` remains exclusively owned by the lease router and a regression
  test verifies a Web handler cannot intercept a lease grant.
- Ruru’s browser console is available only at a configured, live HTTPS tunnel
  address. Every route requires the Cloudflare Access authenticated-user email
  header, then a user-verified resident passkey before it can read, add, remove
  or run a monitor check. Passkey public keys and counters are in Keychain;
  browser sessions, CSRF values and registration ceremonies are memory-only and
  expire at restart. First enrolment additionally requires a native-console
  code valid for ten minutes.
- The native Internet Access page exposes the operator address and one-time
  enrolment control. An operator must create the Cloudflare Access application
  for that hostname before use; Ruru rejects a request without the Access
  identity header.
  This change does not provision Access policy through the Cloudflare API yet,
  because that needs a separately scoped Access-management token and a live
  policy/audit flow rather than expanding the existing tunnel token silently.
- Added a conservative SPF merge primitive for the forthcoming no-reply email
  setup: it inserts one provider `include:` before `all`/`redirect=`, retains
  every existing mechanism, rejects malformed/oversized values and never
  deletes or recreates a TXT record. Sending provider setup is intentionally
  still deferred: Cloudflare's free path is limited to verified destination
  addresses, while arbitrary-recipient Email Sending needs a paid Workers plan;
  a provider must be chosen with its credential scope, free allowance and
  delivery requirements explicit.
- Validation: XcodeGen and Debug Xcode build passed; focused HTTP listener and
  SPF tests passed. A live Cloudflare Access policy, browser WebAuthn ceremony,
  Cloudflare email configuration, Release-universal build and Intel Mac mini
  run remain untested.

## 2026-10-16 — Website favicon monitor icons

- A new HTTP(S) monitor with no operator-chosen icon makes one optional, same-origin request for `/favicon.ico` after it saves. The downloaded favicon is display-only and never changes monitoring, alerts, leases or failover; an unavailable, invalid or oversized favicon simply leaves the normal HTTP icon in place.
- Remote downloads are bounded to 2 MiB and 4,194,304 source pixels, do not send cookies, do not use cache and do not follow redirects. Accepted images are normalised to the existing 256×256 local PNG icon format. Operators can still choose or clear an icon manually.
- Validation: URL-protocol tests cover same-origin path selection, normalisation and the download-size rejection. Real favicon variants, including nonstandard link-tag paths and SVG-only icons, remain untested and are not fetched.

## 2026-10-16 — DNS server monitoring

- Monitoring targets now include a **DNS server** option. Ruru sends one bounded UDP A-record lookup directly to the configured resolver and treats only a matching, valid `NOERROR` reply as up. The server, port and query name are saved with the existing target configuration; older targets decode unchanged with `example.com` as their unused DNS query default.
- DNS checks share the existing 32-target, 1–30-second timeout, interval, threshold, history, alert and observation-only limits. They do not query through the system resolver, change DNS settings, or affect lease ownership or failover. UDP-only means a resolver that can answer only over TCP is reported down.
- Validation: unit coverage includes DNS-target validation and a loopback UDP resolver reply. Live public DNS resolver checks, sleep/wake and alert delivery remain to be exercised.

## 2026-10-16 — Intel deployment test export

- Exported Ruru **0.2.0 (2026101608)** from a clean universal Release build.
  Refreshed the build number in `project.yml` and regenerated with XcodeGen.
  The ZIP, checksum, receipt, validation logs and installation notes are in
  `Build/Testing/2026101608/`; earlier exports were left untouched.
- Whole-bundle preflight passed before and after ZIP extraction: every Mach-O
  includes x86_64 and arm64, supports macOS 15 or earlier, and resolves its
  non-system dependencies inside the app. Strict signatures passed on both
  bundles; main-executable hashes match. The extracted app launched in isolated
  preview, with the Sequoia fallback icon present.
- Validation limit: two full Debug Xcode runs each had one failure. The run
  alongside Release compilation lost a loopback connection in
  `CoordinationTests.testCatalogueLoadAndLiveDisablePreserveLeaseRenewal`.
  The subsequent run without compilation reported `alreadyRunning` reopening
  the fixture in
  `ClientConformanceTests.testRestartQuarantineIsReportedAsRecovering`.
  All other tests passed in each run (238 tests total per run). Both failing
  tests then passed together in a focused recheck. No tests were changed or
  excluded; the intermittent failures remain unresolved, not a clean full-suite
  result for this export session.
- This is an ad-hoc test export, not a signed/notarised public release. Updates
  remain disabled without ShipHook's public key. Physical Intel execution and
  live deployment drills remain operator acceptance work. No production
  database, credentials, login item, power setting or tunnel was changed.

## 2026-10-16 — Recovery guidance and independent Ruru visibility

- SwiftBot's existing Ruru health check now flags unreachable/recovering Ruru
  on native Overview, SwiftMesh, WebUI Overview and the backup status page.
  Local Activity records observed outage/recovery edges without duplicate
  entries on unchanged polls. Guidance distinguishes a valid local lease from
  missing permission; no new probes, Discord sends or ownership decisions.
- Open alert incidents now explain what to check and offer a Review action
  opening the affected monitor or service, Internet Access or Overview.
  Unverified incidents still require fresh evidence. Guarding and Coordination
  details link to the same service, and sidebar help explains each capability.
- Corrected restore/removal guidance that assumed a fixed 30-second lease.
  Restore explains the actual maximum quarantine, its start at database reopen,
  settings-only restores, and reconciliation of newer lost terms. Backup copy
  distinguishes included rules from excluded incident/history data.
- Connection Details now explains shared-token trust. Added a concrete
  [individual server credential design](SERVER_IDENTITY.md), including
  node-bound route authorization, revocation, durable failure handling and
  removal of SwiftMesh's shared-token forwarding. Following the operator's
  single-user deployment decision, adoption requires fresh pairing on every
  Mac, without mixed admission, token migration or migration tracking. Lease
  state and terms are retained. This is a proposal, not enabled per-node
  authentication; the follow-up revision was documentation-only and checked
  with `git diff --check`, without changing live credentials or storage.
- Release launch testing found that WitnessKit and RuruAlerting referenced
  Xcode's shared DuckDB package framework without embedding it in the app.
  The app now declares DuckDB directly in `project.yml`; XcodeGen's regenerated
  project embeds the shared product. The repaired universal app launches in an
  isolated preview without storage, Keychain, listener or login-item changes.
- Added a read-only whole-bundle release validator and wired it into CI. It
  checks every Mach-O's Intel/Apple silicon slices, Sequoia compatibility and
  bundled non-system library references, then runs the Sparkle preflight. It
  rejected the earlier missing-DuckDB artifact and passes the repaired bundle
  in development mode. Strict mode still rejects the missing ShipHook public
  key; signing, notarisation, feeds and real update installation remain external
  release work. No release key was generated or exported.
- Validation: XcodeGen, Release-universal build and whole-bundle preflight
  passed. All 238 Ruru Debug Xcode tests passed (231 WitnessKit/app tests and
  7 client-package tests), including incident guidance and maximum restore
  quarantine coverage. Release preview verified incident-to-target navigation, both service
  cross-links and the trust notice. SwiftBot's Debug build and 57 focused tests
  passed; its unchanged coordinator-watch snapshot test failed twice and was
  excluded from the final run (recorded in SwiftBot's roadmap). WebUI scripts
  parse and an isolated backup-page rendering check passed.
- The operator reported deployment testing underway and working well on
  15 October. Exact hardware/build/scenario acceptance remains part of that
  ongoing testing; this change did not run a physical multi-Mac drill or a
  production restore.

## 2026-10-15 — Simpler alert rule builder

- Replaced the three-pane Alerts layout with a searchable rules list and one
  editor at the normal console width. Rule Info opens status, recent triggers
  and notification previews on demand.
- Reduced the main form to Alert me when and Notify me. One condition menu
  groups all existing triggers by source; name and enabled state live in the
  header, and recovery sits beside delivery. More options retains cooldown,
  repeats, quiet hours, severity and Activity recording, with a collapsed
  summary of configured overrides. Saved rules and alert engine contracts
  are unchanged.
- Corrected the editor's event-to-condition switch to restore the recovery
  default using the previous trigger, before replacing it.
- Validation: XcodeGen and Debug Xcode build succeeded; all 41 focused alert
  engine, latency and service tests passed. An isolated, storage-free preview
  exercised the grouped condition menu, event/condition controls, Revert,
  existing advanced values and Rule Info. Preview saves intentionally have
  no backing service; persisted rule edits are covered by the service tests.
  No Release-universal build, Intel Mac mini or Sequoia execution was performed.

## 2026-10-15 — v1 scope control and validation freeze

- Established a v1 feature gate in `ARCHITECTURE.md`: Ruru remains an
  independent lease authority with the operator visibility needed to run it.
  Monitoring and Alerts remain optional, non-authoritative capabilities; they
  are retained because their bounded isolation protects the lease path, not as
  a mandate to grow a general operations platform.
- Paused new monitor types, alert destinations, generic webhooks/email/scripts,
  automation, routing, replication, managed work, application-data transfer,
  automatic discovery and authority replication. Exceptions require a concrete
  integration need, explicit bounds and safety validation.
- Removed the monitor-only setup path and its special-case suppression of
  authority, transport and service setup prompts. Existing monitoring remains
  available as optional visibility once Ruru is set up; its internal isolation
  still lets it report an authority-open failure without delaying lease work.
- The next work is deployment proof: Release-universal and Intel Mac mini
  execution; real notification and tunnel-loss behaviour; sleep/wake; a
  two-server failover drill; backup/restore; and bounded long-running resource
  measurements. Existing, isolated capabilities are not being removed without
  a demonstrated safety, maintenance or operator-cost reason.

## 2026-10-13 — Phase 1–2 operational visibility completion

- Added bounded operational transition monitoring on top of the existing
  in-memory report registry. Ruru records synchronising, readiness, outdated,
  degraded, stale/unavailable, and failover-protection transition edges in the
  existing per-service activity history.
- Alerts now cover a previously ready standby becoming degraded or stale,
  impaired protection while a primary still owns the lease, and both readiness
  and protection recovery. The default alert preference is enabled; event-edge
  detection plus the existing one-minute delivery suppression prevents flapping
  from flooding destinations.
- Activity explicitly distinguishes SwiftBot-reported readiness from
  Ruru-observed staleness/protection. Status-report handling and activity-write
  failures are isolated from lease acquisition, renewal, expiry, and fencing.
- Validation: focused Debug Xcode alert, operational-status, and duration
  suites passed. No multi-Mac or target-Intel run was performed.

## 2026-10-13 — Authority release identity in discovery

- `GET /v1/service` now returns optional `authorityVersion` and
  `authorityBuild`, populated from Ruru's app bundle. `RuruClient` exposes
  both fields so consuming apps can display or log the exact authority release.
- The stable discovery/protocol version and individual capability versions stay
  independent of the app release. Clients must still feature-detect rather than
  treating an app patch as a wire-protocol change.
- Validation is limited to focused Debug Xcode tests; no Release universal
  build or Intel execution was performed for this metadata-only addition.

## 2026-10-13 — Phase 1: operational-status.v1

- Added a generic, versioned `operationalStatus` capability and the separate
  `POST /v1/operational-status/report` route. Its 32-node / 16-component
  in-memory registry is bounded, token-scoped, restart-expiring, and isolated
  from lease storage and lease transactions.
- Ruru's Guarding view shows each fresh node readiness state. `RuruClient`
  exposes typed reporting; its README and integration guide document feature
  detection and bounded reason codes.
- Operational history and alert policy remain later work. This capability does
  not infer reachability, change presence, or influence failover/promotion.

## 2026-10-13 — Phase 0: SwiftBot coordination policy baseline

- The SwiftBot service template now starts new services with a five-minute
  lease, while the application-neutral template remains at 30 seconds.
  Existing service records are unchanged; the lease wire protocol and its
  10–300 second validation range are unchanged.
- Documented the template distinction and service-token trust boundary. The
  next coordination capability will be observational only: it must not grant,
  renew, release, or otherwise influence ownership.

## 2026-10-13 — Minimum-term client acquisition safety

- Added source-compatible `RuruLeaseClient.acquire(minimumTerm:)` for apps
  recovering their own durable fencing state. A grant below the required term
  is explicitly released before the client reports ownership loss; a release
  transport failure remains visible because ownership cannot be ruled out.
- Added isolated package coverage and real-authority client conformance
  coverage for releasing an insufficient grant, then allowing a successor to
  acquire a higher term. Updated the public client and integration guidance.
- Validation: XcodeGen completed, and the focused Xcode run passed all seven
  package/client-conformance tests. A full Debug Xcode run passed 158 of 159
  tests; the unrelated contention fixture
  `CoordinationTests/testSlowMetadataConnectionsLeaveRoomForLeaseRequests`
  intermittently returned 200 where that fixture expected 429. No Release
  universal build or Intel/Sequoia execution was performed.
- This changes neither the existing lease wire protocol nor service-scoped
  identity. SwiftBot data transport, state replication, and outbound-only
  remote connectivity remain separate future work.

## 2026-10-12 — Notify! alert destination

- Added Notify! as an optional alert destination beside macOS notifications and
  Discord. Device/group ID is validated with Notify! and saved in preferences;
  the token is verified before being stored in Keychain.
- Uses the fixed Notify! push API origin, sends the existing alert title/detail,
  and includes Notify! setup, replace/remove, enable/disable and test-send flows.
- No routing-rule builder or lease/client protocol changes.

## 2026-10-12 — Participant power alerts and ephemeral Activity

- Added edge-triggered participant telemetry alerts for UPS transfer to battery,
  battery crossing 20%, external power restoration and planned session ending.
  The first fresh report establishes a baseline to avoid startup false positives;
  participant alerts are opt-in in Settings → Alerts.
- Added a bounded Participant Activity feed to Overview and Activity, backed by
  a dedicated DuckDB table with 256 records retained per service. These records
  remain distinct from ownership history and do not affect lease authority;
  portable backups now include them while older v1 backups remain readable.
  Restart detection remains deferred until boot/version metadata is available
  from the client integration.
- No client-facing report contract or tests were changed.

## 2026-10-12 — SwiftBot planned session-end handoff

- Participant presence can carry an optional `sessionEnding` flag. Ruru's Known
  Servers view displays a fresh system logout/power-off notice; it remains an
  ephemeral observation and does not affect lease authority.
- SwiftBot listens for macOS's workspace will-power-off notification. During
  app termination it cancels periodic presence, reports the notice, drains and
  saves local work, then releases the Ruru lease through the existing route.
  Failed drain/save skips early release so the normal lease deadline applies.
- Updated the typed RuruClient and API/operations documentation. Debug builds
  of both Ruru and SwiftBot passed, and `git diff --check` is clean. Tests were
  not rerun after this lifecycle extension; live logout/power-off remains
  unexercised.

## 2026-10-12 — Participant UPS telemetry contract

- Added optional power-source, external-power, battery percentage and estimated
  remaining-time fields to participant presence v1 and its typed RuruClient API.
  Reports replace prior snapshots, numeric ranges are bounded, and the fields
  remain ephemeral display metadata independent of lease and authority state.
- Updated integration/OpenAPI documentation and real-server client conformance
  coverage. SwiftBot's power-source reader and participant-card UI are being
  handled in the parallel integration lane; no live UPS or production service
  was accessed for this contract change.
- Claude reported 153 Ruru and 926 SwiftBot tests passing for the UPS integration
  before this shutdown flag was added. The current Debug builds also pass; no
  physical UPS state was exercised.

## 2026-10-12 — Transport diagnostic foundation and client contract coverage

- Added a bounded, read-only transport diagnostic backend. It independently
  checks the loopback listener and public `/health` route, carries the
  connector's retry/last-public-success telemetry, and distinguishes ready,
  recovery, unreachable and unconfigured hops. It performs no connector
  lifecycle action and cannot touch lease, storage, authority epoch or service
  state. Native UI wiring is intentionally serialized after the concurrent UI
  changes settle.
- Extended real-server RuruClient conformance coverage for public readiness
  and the fact that restart quarantine refuses an otherwise-valid renewal as
  well as a new acquisition. Release/publish remains deferred: no tag or
  remote change was made.
- Added [the operator runbook](OPERATIONS.md) for the two-client failure drill,
  restart quarantine, UPS/network path and immutable-backup rules. The drill
  is a manual acceptance activity and has not been run against live Macs.
- Validation: XcodeGen, `git diff --check`, the Debug build and the full Xcode
  suite passed. No live tunnel, client, Keychain, database, pairing or network
  state was changed; the documented two-Mac/WAN drill remains outstanding.

## 2026-10-12 — Public RuruClient package foundation

- Added a public SwiftPM manifest at the repository root. The Ruru repository
  now exposes only the application-neutral `RuruClient` library product; the
  native macOS authority remains an Xcode project and is not a package product.
  Remote SwiftPM clients can therefore depend on the versioned Ruru repository,
  which is not possible from a nested package manifest.
- Ruru's Xcode project retains a matching nested client manifest for its local
  dependency. Pointing that project at the root manifest makes Xcode resolve
  the project as its own package and creates invalid `.swiftpm/xcode` metadata.
  The root manifest is for external consumers only; the generated empty
  metadata directory was removed before regenerating the project.
- Added client package documentation covering dependency setup, fencing and
  deadline obligations, semantic-versioning expectations and the release gate:
  the client unit suite plus Ruru's real-server conformance tests must pass.
  The repository README and `Documentation/INTEGRATIONS.md` identify the root
  manifest and product.
- SwiftBot is the intended first adopter. Its existing `MeshWitnessClient` will
  be replaced in a dedicated migration after RuruClient receives a published
  release tag; its app-specific orchestration and persistence remain outside
  the shared package. No SwiftBot source or configuration changed here.
- Validation: XcodeGen, `git diff --check`, Ruru Debug build and the full Xcode
  suite passed (150 tests) with the root package resolved as a local dependency.
  No GitHub tag/release was created and no production/test authority, Keychain,
  pairing, tunnel or service configuration was changed.

## 2026-10-11 — Redacted authority diagnostics

- Added an on-demand plain-text diagnostic report, available from Settings →
  General and the menu bar. It captures the local authority state, bounded lease
  history, per-service lease/capability counts and current participant freshness
  using the snapshots already maintained by the app; it does not introduce
  probes, client metadata fields, durable telemetry or database reads.
- Report labels are local aliases. It excludes bearer tokens, Keychain values,
  Cloudflare credentials, endpoints, reported URLs, hostnames and raw error
  text. Export uses the standard macOS save dialog and reveals the saved file in
  Finder.
- Validation: XcodeGen, `git diff --check` and the full Xcode suite passed
  (150 tests), including report content, bounded-history fields, redaction
  guarantees and the UTC filename. The standard save-dialog flow has not yet
  been exercised manually in a live app window; no production storage,
  Keychain, listener, tunnel or login setting was changed.

## 2026-10-11 — OkiDoki review and retained diagnostics ideas

- Reviewed OkiDoki's ten-commit prototype against Ruru. Its heartbeat shell,
  Cloudflare setup, client scaffolding and general coordination direction are
  superseded by Ruru. No runtime code was imported. Its healthy-peer count is
  not independent failure confirmation, and its in-memory terms and wall-clock
  freshness must not replace Ruru's durable lease fencing or monotonic expiry.
- Archived [OkiDoki](https://github.com/johnwatso/OkiDoki) on GitHub after
  publishing a README notice that Ruru supersedes it. Updated its description
  and homepage to point to Ruru; source and commit history remain available.
- Retained optional future diagnostics from OkiDoki's node model: reported
  application name/version, process uptime and explicitly self-reported
  connectivity observations. These may help explain mismatched client versions,
  recent process restarts or a participant's view of an outage. They are backlog
  ideas, not implemented fields or permission to promote a node.
- If a concrete integration needs them, extend application-neutral participant
  reporting with bounded optional metadata and feature discovery. Preserve old
  clients, the 4 KiB request limit, service isolation, monotonic freshness and
  expiry on restart/removal. Omission should withdraw prior values; label unknown
  or stale observations clearly. Do not add coordinator probes, arbitrary host
  labels, machine identifiers or URLs just to populate diagnostics.
- Before shipping, validate metadata bounds/invalid values, older-client
  compatibility, withdrawal/freshness/restart, cross-service authorization and
  lease renewal latency under reporting load. Uptime is reported telemetry, not
  proof of liveness; connectivity reports never change lease ownership.
- Validation for this review: local source/history and live GitHub metadata
  checked; main matched the clean local checkout, with no other remote branches,
  PRs, issues, tags or releases. Documentation-only change; no app build, live
  deployment or new diagnostics implementation was performed.

## 2026-10-09 — Single-server deployment preference

- Recorded the operator's choice of one Ruru authority and a five-minute
  SwiftBot lease. Additional Ruru servers and authority replication are outside
  the current scope; existing expiry and restart quarantine remain required.
- This is a documented deployment choice. The deployed Mac mini's service
  setting has not been changed from this workspace. Existing Guarding controls
  already support 300 seconds; no runtime or global default change was needed.
- Validation: documentation diff checked; no executable changes in this entry.

## 2026-10-09 — Failover safety review and outstanding-grant fixes

- Reviewed authority exclusivity, durability, expiry, restart quarantine,
  instance locks, restore, service admission, observation/preference separation
  and listener/tunnel lifecycle against the existing primary design references.
  Recorded evidence and operational limits in [the review](FAILOVER_REVIEW.md).
- Fixed lease shortening: renewals retain earlier outstanding permission and
  its persisted quarantine length, even if the shorter renewal reply is lost.
  Invalid stored durations now fail startup closed.
- Hardened RuruClient against stalled renewals, expired/damaged replies and
  mismatched renewal terms; added a stopping margin and awaited stop/drain before
  cancellation releases. The Python example independently expires its worker
  during blocked HTTP, updates renewal deadlines, and has isolated CI checks.
- Validation: final full Xcode suite/build passed with 148 tests, including the
  cancellation-during-renewal regression; 4 Python example tests passed. Universal
  Release passed; app and WitnessKit contain x86_64 + arm64, with macOS 15.0
  verified on all four slices. XcodeGen and `git diff --check` passed.
  No production settings/data or SwiftBot code changed. Real two-Mac partitions,
  suspend/resume, power loss and Intel/Sequoia hardware remain unverified; Ruru
  remains a single authority whose outage pauses guarded work.

## 2026-10-09 — New owner's Web UI in failover alerts

- Participant presence v1 accepts an optional bounded HTTPS `webUIURL` origin,
  independently of catalogue sharing. Credentials, queries, fragments and
  non-root paths are rejected. Omission withdraws a URL, and it disappears from
  stale reports after 45 seconds; restart and credential revocation clear it.
- SwiftBot reports its own configured website, including in standby; RuruClient
  exposes the optional URL too. Failover and recovery embeds show a clickable
  Web UI domain from the fresh current-owner report, matched by cluster/node ID.
  Alert transitions now compare stable node IDs, so duplicate names work and
  cosmetic renaming cannot look like failover. Lease routes/storage are unchanged.
- Updated API/integration docs and all eleven local embed previews. The URL is
  reported metadata, with no reachability claim or background probe. Both apps
  need updated builds for SwiftBot website reporting; older clients remain valid.
- Validation: Ruru's full 138-test suite passed, plus final build/11 alert tests;
  SwiftBot build/22 mesh tests passed. Tests cover website validation, freshness,
  withdrawal, node identity and lease isolation. SwiftBot's final build and all
  22 mesh tests also passed after the formatting fix. All eleven previews passed
  light/dark and narrow-layout checks. Final Release build passed; app and
  WitnessKit contain x86_64 + arm64, and both app slices target macOS 15.0.
  Live Discord/two-Mac failover and actual Intel/Sequoia execution remain unverified.

## 2026-10-08 — Clearer Discord webhook embeds

- Added event icons, severity colours (including blue informational messages),
  category footers and timestamps. Service alerts show the service plus last,
  previous or current owner; failover owners sit side by side. Pairing requests
  show the service and requesting server with a short approval instruction.
- Embed descriptions avoid repeating the names in the fields. Native
  notification wording is preserved. Names and details are escaped for Discord
  formatting, long Unicode text is truncated with an ellipsis, empty fields are
  omitted, and payloads remain bounded with mentions disabled.
- Updated Discord setup copy to explain the names included in alerts.
- Validation: Debug build and all 135 Xcode tests passed; the final description
  changes passed a build and all 9 focused alert tests. Release build passed;
  app and WitnessKit binaries contain x86_64 + arm64, with macOS 15.0 verified
  on both app slices. No live Discord post, client-rendering check or execution
  on Intel/Sequoia hardware was performed.
- Follow-up: rendered all eleven message examples from the actual payload
  serializer in a local Discord-style preview. Inspected light/dark renders and
  checked all examples at 360px and 768px without horizontal overflow or script
  errors. Screenshots are in `.artifacts/webhook-preview/`; exact Discord client
  layout remains unverified.

## 2026-10-08 — Standby participant visibility

- Added application-neutral `participantPresence` v1 discovery and authenticated
  `/v1/participants/report`, independent of lease acquisition. A bounded actor
  holds 32 nodes per service, uses monotonic 45-second freshness/600-second
  retention, starts empty after restart, and clears removed/rotated scopes.
  Presence shares the existing four metadata connection slots; the durable lease
  schema, terms, quarantine and commit path are unchanged.
- Known Servers combines reports with ownership history, shows Current owner
  separately from reported role/recent contact, and displays Last seen, Contact
  stale or Presence unknown. RuruClient exposes `reportPresence(role:)`; SwiftBot
  now sends reports from its monitoring loop on both Primary and Standby, with
  feature detection for older Ruru versions. Both apps need updating for standby
  presence; re-pairing is not required when the service credentials are unchanged.
- Validation: full Ruru suite passed (133 tests), including a real server/client
  standby report while another node holds ownership, unchanged term/renewal,
  scope authentication, validation, bounds, freshness, revocation and mixed
  presence/catalogue load with lease renewals. The first run hit the existing
  restart conformance test's asynchronous lock-release race; isolated recheck and
  the final full run passed. After the client error-mapping change, all 22 focused
  conformance/presence/coordination tests also passed. Final Debug and universal
  Release builds passed; app and WitnessKit contain arm64/x86_64 with a 15.0 app
  deployment target. SwiftBot's final isolated build and 21 mesh tests passed.
- Native preview verified owner, fresh standby and stale contact rows, plus
  details for a node with no ownership history. Server details use a sheet so
  rows remain usable when Activity is below the viewport. The animated lease
  has one stable accessibility label, avoiding the observed macOS 27 label
  recursion; preview renewals now update every second and refill every five.
  Screenshot: `.artifacts/participant-preview/standby-presence.png`.
- UI tooling briefly relaunched a preview without its arguments and opened the
  existing local development authority data. Copied test bundles can now carry
  `RuruScreenshotPreview=true` to retain model/updater isolation on relaunch;
  the Release plist was checked and does not contain it. No remote Mac,
  credentials, login item or tunnel was changed. Actual deployment to the user's
  Macs and Intel/Sequoia execution remain unverified.

## 2026-10-08 — Setup assistant, Cloudflare domain picker and needs-attention list

- First launch opens a setup assistant scoped to getting Ruru itself working
  before any servers: Welcome; Public Address; Keep Ruru Running (login item,
  auto-start, notifications, Discord); Ready (status checklist and Add Your
  First App). Apps and pairing happen afterwards in Guarding.
- Cloudflare setup now starts from the token: it lists the token's domains
  (zones), you pick one and a subdomain, and Ruru connects. The separate
  `/user/tokens/verify` call is gone (it rejects account-owned tokens and had a
  5-second timeout); listing zones is the check, and the header-injection guard
  moved there. Cloudflare transport errors are readable ("didn't respond in
  time", DNS, offline), reads retry once on timeout, every provisioning failure
  names its step, and the tunnel health probe allows 15 s. After provisioning,
  Ruru waits up to 90 s for the connector to register; if it doesn't, the error
  includes the connector's last output lines with long tokens redacted. The
  Internet Access sheet uses the same flow.
- Steps resume from real state; `setup.completed` and `setup.localOnly` are the
  only stored progress. Finish Later leaves a "Finish setting up" item on
  Overview; More → Run Setup Assistant… reopens it.
- Overview's summary lists what needs attention, each with one fixing action:
  finish setup, Ruru stopped, no public address, no services, a service without
  servers, servers waiting to pair.
- Validation: full suite passed (129 tests, zero failures), including domain
  listing, no use of the user-only verify endpoint, step-named failures and the
  header-injection guard. Clicked through every step in `--preview
  --preview-setup` (domains and connection simulated). Not exercised: a real
  Cloudflare account. The original timeout on the Mac mini was not reproduced
  here; the likely causes (5 s token check, unnamed URL timeouts, a connector
  that never registered with no explanation) are addressed, and a repeat will
  now say which step and why.

## 2026-10-08 — Pairing codes

- Connection Details → Pair a Server creates a single-use, 10-minute code
  (8 characters from an unambiguous alphabet, shown as `XXXX-XXXX`). A server
  sends it to unauthenticated `POST /v1/pair`, which uses it up and creates a
  pending request; Ruru notifies the operator, who approves or rejects it on
  the service page or in the sheet. Only then does `POST /v1/pair/status`
  return the cluster ID, token and lease length, once.
- Bounds: 8 live codes, 16 pending requests, 10 wrong codes per minute before
  a one-minute pause. Codes and requests are in memory only; removing a
  service revokes them.
- RuruClient gains `RuruPairing.pair`. OpenAPI and INTEGRATIONS.md document it.
- Validation: full suite passed (126 tests, zero failures), including an
  end-to-end test where RuruClient pairs with the real server, is approved, and
  acquires a lease with the received credentials. Checked the sheet in the
  isolated preview. SwiftBot does not support pairing codes yet; it still
  needs the manual details until it adopts `/v1/pair`.

## 2026-10-08 — Lease shown as a one-time code

- Replaced the service detail's 30-second progress bar (which twitched between
  full and nearly full on every renewal and ignored per-service lengths) with a
  Passwords-style display: the term as grouped monospaced digits and a smooth
  countdown ring with seconds inside, coloured by renewal health.
- The screenshot preview now simulates a renewal every 5 seconds.
- Reduced Preferred Primary from its own panel to one compact row under Known
  Servers with a Change menu; its explanation moved to a tooltip.
- Debug build passed; checked in the isolated preview in light and dark.

## 2026-10-08 — General-purpose services, client package and alerts

- **Equal services.** Removed the built-in SwiftBot service (fixed `swiftbot`
  ID, top-level cluster ID/name/removed flags, special Keychain account,
  `swiftmesh` default). Settings hold one `services` list; a fresh Ruru has
  none. `kind` is a template only; SwiftBot keeps its app icon. Keychain
  accounts are `service-<id>`. Pre-release settings without `services` are
  rejected rather than read as empty (no migration; nothing deployed).
- **Per-service lease length** (10–300 s, default 30), editable without
  interrupting the owner. Each grant stores its length; restart quarantine
  waits out the longest stored grant. Restores use 300 s because the previous
  authority's lengths are unknown.
- **Per-service history**: 256 events kept and 64 shown per service.
- **`GET /v1/service`**: capabilities, lease length, recovery and current lease
  for the caller's token only.
- **RuruClient** Swift package (`Clients/RuruClient`) with `maintain`, fencing
  deadlines measured from send time, and release on cancellation from an
  uncancelled task (a real bug the conformance tests caught). OpenAPI
  description, Python example and a conformance checklist in INTEGRATIONS.md.
- **Alerts**: service down (no takeover within 15 s), failover, and Ruru
  problems (listener, tunnel, snapshots), each with a resolved message. Planned
  releases, stops and restart quarantine never alert. Delivered to macOS
  notifications and an optional Discord webhook (official Discord hosts only,
  stored in Keychain, no mentions, repeats suppressed for a minute). New
  Settings → Alerts tab with Send Test.
- **Naming**: user-facing "witness" text, the Cloudflare tunnel name
  (`ruru-<id>`) and the auth context string now use Ruru.
- **CI**: GitHub Actions on macOS 15 runs the suite, the package tests and a
  universal Release build with architecture and deployment-target checks.
- **Docs**: integration guide rewritten for any app, including behaviour when
  Ruru is unreachable and a Cloudflare rate-limiting recommendation.
- Validation: full Xcode suite passed (121 tests, zero failures), plus
  4 RuruClient package tests; local universal Release build verified x86_64 +
  arm64 at macOS 15.0. `CoordinationTests.testSlowCatalogueConnectionsLeaveRoomForLeaseRequests`
  failed once under full-suite load and passed alone three times (timing-
  sensitive; unchanged code). Not exercised: real notification delivery, a real
  Discord post, CI on GitHub's runners, and the Intel Mac mini.

## 2026-10-08 — Backups, snapshots and safe restore

- Moved the live lease database into `Application Support/Ruru/Authority/`,
  excluded from Time Machine. A backed-up `authority-created` marker makes a
  later missing database fail closed instead of starting at term zero.
- Added daily secret-free lease snapshots (`Snapshots/`, newest 14), Export
  (settings + current terms/history, no tokens or tunnel identity) and Restore
  from an export or snapshot. Restore archives the current database and
  rebuilds it with every term raised to `max(backup, current) + 1,000,000`,
  ownerless, so the next open quarantines for a full lease. LeaseStore now
  quarantines on any non-zero stored expiry (released leases store 0).
- New Settings → Backup tab with a confirmation sheet requiring explicit
  acknowledgements.
- Debug build and full suite passed (106 tests, zero failures; 8 new backup
  tests cover raised terms, quarantine, archives, a missing database, an open
  authority, damaged/foreign files, tunnel stripping, rotation and the
  fail-closed marker). Checked the Backup tab layout in the isolated preview,
  where actions are disabled. Not exercised: Export/Restore panels and the
  restore sheet in a real (non-preview) run, Time Machine itself, and
  SwiftBot's behaviour on a +1,000,000 term jump.

## 2026-10-08 — App presence picker replaces Appearance

- Removed the System/Light/Dark Appearance picker; Ruru always follows the
  system appearance. An `appearance` key saved by earlier builds is ignored and
  dropped on the next save (new test covers decoding and re-encoding).
- Replaced the Show in Dock switch with an Otter-style “Show Ruru in” picker:
  Dock + Menu Bar or Menu Bar, with a selection-specific description. It still
  stores `showInDock`, so existing choices carry over; no Dock-only mode.
- Debug build and full suite passed (98 tests, zero failures); checked the
  General tab in the isolated preview.

## 2026-10-08 — dev.ruruapp.ruru bundle identifier

- Changed bundle identifiers to `dev.ruruapp.ruru` (app), `.kit` and `.tests`;
  internal queue labels to `dev.ruruapp.ruru.*`; Cloudflare User-Agent to
  `Ruru/0.2`. Regenerated the project with XcodeGen.
- At the owner's request (no deployments yet), also renamed the Keychain service
  to `dev.ruruapp.ruru` and the data folder to `Application Support/Ruru`, with
  no migration. Development data under `SwiftMeshWitness` and Keychain items for
  `com.swiftmesh.witness` are left untouched and unused; delete them manually.
- Debug build and full suite passed (98 tests, zero failures); built Info.plist
  reports `dev.ruruapp.ruru`. Keychain access prompts on an existing install and
  Release/universal signing were not verified.

## 2026-10-08 — Instant-apply Settings and standard About panel

- Settings now applies each change immediately and the Save/Revert bar is gone.
  Preference saves run one after another and write the latest values, so quick
  edits cannot trip the model's single-save guard; a failed save shows an inline
  warning and restores the saved value. Launch at login reflects the real
  registration state after each change. Update preferences apply directly.
- Removed the About tab. About Ruru (app menu and menu bar menu, since the app
  menu is hidden without a Dock icon) opens the standard About panel with a
  Release Notes link.
- Debug build and full suite passed (98 tests, zero failures). In
  `--preview-screenshots`, choosing Dark applied instantly and the About panel
  opened from the app menu. The menu bar About item was reviewed in code only.
  Login registration and live Sparkle preference writes were not exercised.

## 2026-10-08 — Native grouped Settings layout

- Rebuilt the Settings window tabs as native grouped forms instead of nested
  console cards: leading labels with secondary descriptions, trailing switches,
  pickers and buttons, section footnotes, and a 540pt window that sizes to each
  tab. Updates uses a channel menu plus a Last checked/Check Now row; About shows
  the app icon, version and build. Save/Revert is a compact footer, hidden on
  About unless a draft is pending. Draft and save behaviour are unchanged.
- Debug build and the full Xcode suite passed (98 tests, zero failures). Checked
  all three tabs in light and dark appearance with `--preview-screenshots`.
  Sequoia/Intel rendering and a universal Release build were not re-verified
  for this layout-only change.

## 2026-10-08 — Separate native preferences window

- Moved Settings out of the console sidebar into a native SwiftUI Settings scene,
  following SwiftMiner’s compact top icon tabs. General (appearance and startup),
  Updates and About share one draft with persistent Save/Revert controls. The
  application menu (⌘,), menu bar and Overview actions open the preferences
  window without changing console navigation. Operational connection controls moved
  to Internet Access → Connection Settings in the console. Each save applies only
  its own fields, preserving edits saved in the other window. The app model and
  updater remain shared with the main window and lifetime menu bar service.
- Added a saved System/Light/Dark appearance preference, defaulting to System for
  existing configurations. Appearance and Dock visibility apply on Save without
  restarting the listener or tunnel. Retained startup/login controls, connection
  settings and the existing Stable/Beta and background update preferences.
- XcodeGen, Debug and universal Release builds passed. The full Xcode suite passed
  with 98 tests and zero failures before the final tab regrouping/connection move;
  the final presentation was rebuilt and verified manually. New temporary-storage coverage verifies appearance
  persistence while preserving service identities and policies; legacy decoding
  retains System appearance. `lipo` confirmed x86_64 and arm64 in the app and
  WitnessKit framework; both app slices target macOS 15.0. Sparkle’s read-only
  preflight passed with the expected missing publishing public key.
- Checked the actual native preferences window in an isolated preview: ⌘, and
  application-menu opening/reopening, General’s combined appearance/startup
  controls, tab drafts, Revert, Save via ⌘S, light/dark appearance and disabled
  preview update controls. Checked the relocated Connection Settings sheet and
  verified a saved connection edit survives saving a pending General draft.
  Closing preferences preserved console navigation. Screenshots and build/
  test logs are retained under `.artifacts/settings-preview` and `.artifacts`.
  Menu-bar opening with the main window closed was reviewed in code, not verified
  independently through the UI automation. Intel/Sequoia execution, live feeds
  and installation remain unverified. Final builds used signing disabled after
  Finder metadata on cached Debug bundles blocked local Xcode signing; the manual
  preview used an ad-hoc-signed temporary copy outside Documents. No production settings, Keychain, login
  items, storage, tunnels or release signing/publishing were changed.

## 2026-10-07 — SwiftBot standby status homepage

- Simplified the sibling SwiftBot standby WebUI to a separate status page for
  all visitors, selected by runtime ownership. A small public role probe restores
  the normal dashboard on takeover and removes it on demotion. Recording/media
  serving and mesh synchronization remain independent of the browser surface;
  Ruru still carries only discovery/ownership metadata.
- SwiftBot XcodeGen/Debug build and 89 focused tests passed, including new raw
  HTTP coverage for the status page, role changes, write denial and retained
  media forwarding. Checked the isolated standby preview and automatic takeover/
  demotion with a bookmarked admin page and open dialog. Screenshots retained
  under `.artifacts/standby-webui`; setup/design guidance updated. No Ruru runtime
  changes, real multi-Mac failover, deployment or production settings changes.

## 2026-10-07 — WebUI-first SwiftBot pairing review

- Redesigned the sibling SwiftBot WebUI Pair SwiftBot dialog and native Join
  confirmation. Joining starts at WebUI → SwiftMesh → Pair SwiftBot; its local
  recordings choice is carried to native confirmation and first-launch review.
  The URL hint only preselects the choice, preserving local confirmation and
  the existing pairing/lease contracts. Ruru operator approval stays explicit.
- SwiftBot XcodeGen and latest Debug build passed, along with 87 focused tests,
  inline JavaScript syntax and diff checks. Checked native dark/light confirmation,
  sharing selection, paired state, first-launch review and WebUI copy/cancel in
  isolated fixtures. Updated previews are under `.artifacts/max-pairing`.
  No Ruru runtime changes, live John/Max pairing, deployment or production
  credentials/settings changes. Previous universal Release validation still
  applies to Ruru; no new Ruru build was required for this SwiftBot UI work.

## 2026-10-07 — Max-side pairing preview

- Added an isolated Debug screenshot scenario in the sibling SwiftBot checkout,
  using its actual native Join confirmation and synthetic connection details.
  Verified sharing selection, Max's own website and paired/Done state; screenshots
  retained under `.artifacts/max-pairing`. SwiftBot XcodeGen/Debug build passed.
- Preview actions use only in-memory fixture state. No Ruru runtime changes,
  deployed pairing, production credentials or first-launch onboarding checks.

## 2026-10-07 — Recording sharing during failover pairing

- Added application-neutral authenticated origin enrollment using the existing
  service connection. Clients can propose a website while reporting is off;
  proposals cannot grant access. Ruru's service cards show pending counts, and
  Website requests exposes exact-origin approval/rejection. Approval preserves
  existing origins and checkpoints the enabled policy before publishing it.
- Pending requests/rejection markers are ephemeral, capped at eight per service
  and 64 total, with fixed 600-second monotonic expiry. Token rotation, service
  removal and explicit disabling clear requests. The existing coordination
  connection quota, request bounds and lease storage/ownership protocol remain.
- SwiftBot offers a local sharing choice in Join confirmation and first-launch
  pairing confirmation, including deep links. It reuses the inherited Ruru
  connection and stable enrollment ID, requests its own website automatically,
  then reports after approval. Failover and sharing remain separate choices;
  Ruru never transports media. Updated both repositories' setup guidance.
- XcodeGen and the full Debug Xcode suite passed: 97 tests, zero failures.
  Coverage includes authentication/scope/version validation, pending/approval,
  withdrawal, rejection/expiry, token/service revocation, per-service/global
  capacity, leases with a full proposal queue, and persisted policy limits.
  SwiftBot passed 101 focused tests, including real pairing with isolated
  credentials and sharing persistence against stale settings saves. Release build
  also passed with signing disabled; `lipo` verified x86_64 + arm64 slices in
  the app and embedded WitnessKit framework, and the app targets macOS 15.0
  in both slices. Execution on Intel/Sequoia remains unverified.
- Native dark approval UI checked in a separate temporary preview bundle:
  pending card count, exact website row, approval removes the request and adds
  its allowed origin. Preview opens no storage, Keychain or listener. Actual
  John/Max connectivity, SwiftBot pairing UI visuals, Intel/Sequoia execution
  and mixed deployed versions were not exercised. Nothing was deployed;
  production credentials, storage, DNS, tunnels and releases were untouched.

## 2026-10-07 — SwiftBot combined recording libraries

- Implemented the client in the sibling SwiftBot working tree. Each sharing Mac
  reports one `swiftbot.recording-library.v1` / `library` location, using the
  existing service-scoped v1 catalogue and stable enrollment node ID. Complete
  recording lists come directly from peers, keeping Ruru's capacity independent
  of file count. Ruru's shared contracts remain application-neutral.
- SwiftBot's combined Recordings view and authenticated public media reads work
  independently of Discord ownership. Playback follows the owning SwiftBot →
  website SwiftBot → viewer. Ruru carries only endpoint/freshness metadata and
  never receives recording lists, paths, thumbnails or media bytes. Browser URLs
  cannot select the destination for mesh credentials.
- Updated architecture, coordination, client API and integration guidance;
  retained the original source review with an implementation follow-up. Setup
  and limits are in SwiftBot's `Documentation/RECORDING_COORDINATION.md`.
- Ruru XcodeGen and the full Debug Xcode suite passed: 92 tests, zero failures.
  No Ruru runtime changes were needed for this integration. SwiftBot validation
  is recorded in its own roadmap. No deployed John/Max setup, actual network
  failover, Intel/Sequoia execution or new universal Release binary was checked.
  Nothing was deployed; credentials, tunnels and release metadata were untouched.

## 2026-10-07 — SwiftBot multi-node recordings review

- Reviewed the clean SwiftBot checkout at `77152d8`: recording discovery,
  public/mesh routing, playback authentication, registrations, failover roles,
  identities and export boundaries. Recorded findings and a staged integration
  in `SWIFTBOT_RECORDINGS_REVIEW.md` and linked it from the documentation index.
- Identified missing public `/v1/media/*` forwarding, saved-role aggregation after
  promotion, browser-controlled authenticated destinations, and limitations in
  freshness, copy identity and remote exports. Ruru can supply independent
  resource discovery; SwiftBot still owns reachable authenticated media serving.
- Compared the proposal with the implemented bounded, ephemeral v1 catalogue.
  Existing query-based playback URLs, rich metadata and full-library scale need
  deliberate client/contracts work. No SwiftBot or Ruru runtime behavior changed.
- XcodeGen and documentation diff checks passed; source review was static.
  No builds, hosted tests, live
  multi-Mac reproduction, credentials, production storage, tunnel changes or
  deployments. Historical failure cause and Intel/Sequoia capacity remain
  unverified; the review lists the required integration scenarios.

## 2026-10-07 — Coordination organized by app and service

- Replaced the shared catalogue page and service picker with separate app/service
  cards. Each opens its own coordination feature settings, connection details,
  resource reports and search, with a back action to the app/service list.
  Service identity, admission policy and API scope remain unchanged.
- Added Add Service directly to Coordination, reusing Guarding’s service creation
  and credential mapping with coordination-specific presentation. Shared app
  icons preserve the SwiftBot logo. Separate groups for the same app remain
  independently configured service entries.
- Separated screenshot fixtures into SwiftBot recordings and a Build Server
  artifact service, illustrating the hierarchy without mixing resources between
  apps. Core resource/catalogue contracts remain application-neutral; future
  integrations can expose additional features within their own service pages.
- Updated architecture, design and coordinator/client guidance with the app-first
  console model. XcodeGen, Debug build and documentation diff checks passed.
  Native dark preview verified app/service cards, both scoped detail pages,
  per-service settings drafts and back navigation. The running authority was
  left untouched; inspection used a separate temporary, ad-hoc-signed preview
  bundle with no storage, Keychain, listener or updater activity.
- This is a navigation/presentation change. No automated tests were added or
  rerun; protocol/runtime behavior was not changed. Light/narrow layouts, a new
  universal Release build and Intel/Sequoia execution were not validated here.

## 2026-10-07 — Swift stale-owner fencing validation

- Added five independently written Swift regression scenarios informed by etcd's
  stale-owner example. Temporary DuckDB authorities and the authenticated JSON
  router issue real Ruru grants; a test-only cooperating resource atomically
  checks terms with its mutation. Rejected writes leave data and fence unchanged.
- Covered delayed writes after takeover at the exact expiry boundary, stale
  renew/release requests, same-node reacquisition, retained terms after authority
  restart/quarantine, and independent service term scopes. A separate scenario
  demonstrates that term comparison alone can accept expired work before the
  successor's term reaches the resource, preserving the need for client deadlines.
- Added `LEASE_REFERENCES.md` with source/license links, provenance, integration
  requirements and validation limits. No upstream source, prose or assets were
  copied/translated and no dependencies were added; the new Swift remains under
  Ruru's MIT license. Future copied adaptations must retain upstream notices.
- XcodeGen, the Debug build and the full Debug Xcode suite passed: 92 tests, zero failures,
  including all five new scenarios. The test build compiled the app and framework
  on arm64. The fixture has in-memory state; resource persistence, SwiftBot output,
  Discord effects, actual machine pauses/network partitions and Intel/Sequoia
  execution were not validated. No new universal Release build was performed.
  Runtime lease behavior, schema and wire protocol remain unchanged.

## 2026-10-07 — First general resource coordinator slice

- Added an application-neutral, versioned resource/location catalogue alongside
  lease guarding. Authenticated capability discovery, batches of up to eight
  upserts/removals and revision-checked 20-location pages are scoped by service.
  Recording and artifact examples exercise namespaces and multiple host locations
  without application-specific fields in the core.
- Operator opt-in defaults off. Saved policy uses stable service metadata IDs and
  up to eight validated HTTPS origins. Removal/re-adding cannot transfer opt-in;
  token rotation, disabling and narrower origins revoke affected observations.
  Settings drafts preserve concurrent catalogue-policy edits. Policy changes
  publish to the catalogue independently of the lease router/listener.
- Observations live in a separate bounded Swift actor with no disk/network I/O.
  ContinuousClock freshness lasts 90 seconds; locations expire after 600 seconds.
  Empty node reports cannot revive old locations. A process restart starts empty;
  listener restart in the same process preserves ageing. The lease schema,
  locks, term/ownership behavior and quarantine are unchanged.
- Added explicit per-node/service/global capacity bounds and at most four
  classified coordination connections within the existing 32 total. Request
  size and five-second deadlines remain unchanged. Unclassified connections
  still share the total budget; this is not general flood protection.
- Added the native Coordination page, service selection, Save/Cancel opt-in and
  origin drafts, resource search, URL copy and fresh/stale states. Screenshot
  mode includes recording/artifact fixtures. Native dark/light layouts, search,
  invalid-origin feedback and disabling/clearing were checked in isolated
  preview. No credentials, production storage, tunnel or login settings changed.
- XcodeGen and the Debug build passed. The full Xcode suite passed 87 tests,
  including new auth/version/isolation, monotonic expiry, namespace/location,
  paging, atomic rejection, capacity, revocation, process restart and quarantine
  cases. Loopback tests exercised 40 reports alongside 10 lease renewals and
  four incomplete metadata connections alongside a successful lease request.
  Tests caught and corrected a Swift exclusivity issue during origin pruning.
- Added `COORDINATION_API.md` with client examples, limits, trust and retry rules.
  SwiftBot reporting/playback integration is not implemented; real client
  adoption, durable catalogues, routing, replication and managed operations
  remain future work. Intel/Sequoia execution, target-Mac latency/resource
  measurements, a new universal Release build and narrow-window visual checks
  were not performed for this slice.

## 2026-10-07 — Simpler README purpose

- Removed the explicit light/dark screenshot links; the README image still
  switches automatically with the reader's appearance. Documentation diff
  checks passed; no runtime validation required for this markup change.
- Replaced the README's version-specific preview note with an early-development
  note explaining that Ruru is being designed around SwiftBot's needs and is
  highly likely to change. Documentation diff checks passed; no runtime or
  deployment validation performed for this wording change.
- Reworded the README introduction and purpose around making complicated service
  coordination easy to manage. Shortened Highlights to the main user-facing
  features while keeping the ownership explanation and preview limitations.
- Reviewed wording against the architecture and checked the documentation diff.
  Documentation-only change; no runtime tests, Release build or target-Mac
  validation performed.

## 2026-10-07 — General coordinator direction

- Recorded Ruru's intended direction as an application-neutral coordinator with
  lease guarding as its first capability. Added `COORDINATION.md` covering shared
  identities, versioned capability contracts, resource/location catalogues,
  freshness, policy and eventual managed operations. SwiftBot recordings are a
  first candidate use case, with a distinct second use case required to assess
  the shared contract before implementation.
- Added this direction to architecture, integration guidance, documentation
  navigation and repository contributor instructions so future work preserves
  lease compatibility, service isolation and bounded authority resources.
- Broader coordination remains future, low-priority work. No runtime, schema,
  protocol, UI or deployment change was made. Reviewed guidance against current
  service identities, shared-token trust and listener limits; documentation
  checks only, with no build, tests, Release or target-Mac validation required
  for this design record.

## 2026-10-07 — Overview card alignment and sidebar cleanup

- Quick Actions and System now share equal card heights in the wide Overview
  layout. Content stays at the top, leaving spare space below Quick Actions.
  The narrow stacked layout retains natural card heights.
- Removed the sidebar's Running/status badge and version footer, including
  its unused model dependency and version helper. Authority status/version
  remain in Overview and the menu bar.
- XcodeGen and the Xcode Debug build passed. Native light/dark previews verified
  equal card outlines and the empty sidebar bottom. Refreshed both cursor-free
  README Overview images and left the preview open. No automated tests,
  narrow-window visual check or universal Release validation were run for this
  UI-only change.
- Re-took both README screenshots after the final layout fix, verifying equal
  Quick Actions/System outlines, no sidebar footer or cursor, and the corrected
  `gaurd.ruruapp.dev` address. Both native captures are 2610 × 1700 pixels.
  Refreshed the dark capture again from the open preview at the user's request;
  visual inspection passed, with the light image retained.

## 2026-10-07 — Screenshot preview and SwiftBot branding

- Added `--preview-screenshots`, which independently enables isolated preview
  mode in the app and updater. It displays a running authority, stable Home Mac
  ownership, Backup Mac history, a Preferred Primary and a connected sample
  HTTPS address at `https://gaurd.ruruapp.dev`. All service and tunnel status is
  display-only; no production storage, Keychain, listener, Cloudflare setup,
  login item or updater is used.
- SwiftBot services now use locally bundled copies of SwiftBot's current light
  and dark app logos in the Guarding list and service detail header. Other app
  kinds retain their generic service icon, with no dependency on SwiftBot's
  project.
- XcodeGen and the Xcode Debug build passed. Native preview verified Overview,
  the SwiftBot logo in the list/detail header, sample owner/preference/history,
  and the Internet Access address. Left the preview running for screenshots;
  window captures omit the cursor. Automated tests, dark-mode Guarding checks
  and universal Release validation were not run for this UI/fixture change.
- Corrected the preview domain to the owned `ruruapp.dev` domain. Rebuilt Debug
  and verified `https://gaurd.ruruapp.dev` in Overview and Internet Access;
  relaunched the isolated preview for screenshots.
- Captured matching cursor-free Overview PNGs in light and dark appearance at
  2610 × 1700 pixels. README uses theme-aware picture sources with direct links
  to both images. Preview-only `--preview-light`/`--preview-dark` flags set this
  process's appearance and a consistent 1305 × 850 window; system appearance
  preferences are untouched. XcodeGen/Debug build and visual inspection of
  both captures passed. No automated tests or Release validation were run for
  these capture controls and documentation updates.

## 2026-10-06 — Per-service Preferred Primary

- Added Guarding → service → Preferred Primary. Choose an observed server or
  enter a stable node ID for an unseen standby; clear restores normal selection.
  Current Owner remains separate and observed servers are not invented from a
  preference. Metadata is keyed by stable service ID, saved durably before
  publication, with revisions that survive relaunch and increment on actual
  changes. Removing/replacing a service clears its preference. Settings drafts
  preserve newer preferences instead of overwriting them.
- Added authenticated read-only `POST /v1/service/policy`, version 1, scoped to
  the existing service credential and cluster. Clearing returns explicit null.
  Live policy edits preserve the listener, store, lease owner, term and expiry;
  policy reads never grant ownership or write audit events. Quarantine still
  blocks grants even when policy reads succeed. Lease request/reply JSON stays
  unchanged. Added the client contract and a Claude implementation prompt.
- All **75 Xcode Debug tests passed**, including isolated durable configuration,
  revision overflow, service isolation/removal, live router changes, unavailable
  preferred-node failover and restart quarantine. Native development preview
  verified known-node selection, manual unseen standby entry, invalid-ID
  rejection, cancellation and clearing while the existing owner stayed put.
  The preview uses in-memory fixture metadata and touches no production storage,
  listener, Keychain or update preferences.
- Universal Release passed, version **0.2.0**, build **2026100615**. Verified
  Intel/Apple silicon slices in all eight bundled Mach-O executables/frameworks,
  macOS 15.0 load commands for Ruru, WitnessKit and the connector, and no SQLite
  linkage or test helper. Strict signatures passed before/after ZIP extraction;
  every bundled file and symlink matched the source. Sparkle's development
  preflight passed with ShipHook's public key still pending and updates disabled.
  The extracted Release preview confirmed manual and observed-server changes
  while preserving the owner; saved a Preferred Primary documentation image
  and stopped the preview. No production settings or credentials were edited.
- Refreshed `Build/Release/Ruru.zip` (**73.8 MB**, 73,813,354 bytes), SHA-256
  `8a90ae1135f40b7f2a5c50774f6c556bd648011971fae594724c29d52b397d20`.
  The prior export is retained under
  `Build/Previous/2026100612-before-preferred-primary/`. This remains an ad-hoc
  development package. Actual Intel/Sequoia execution and coordinated handback
  remain unverified; SwiftBot still needs the client integration. No publishing
  or release-key setup changed for this feature.

## 2026-10-06 — Sparkle support and ShipHook handoff

- Added Sparkle **2.9.5**, matching SwiftMiner's installed package, through its
  Swift API. Adapted its standard updater UI wording, Stable/Beta channels,
  background prompt preference and optional automatic downloads. Added Check
  for Updates to Settings, the application menu and menu bar menu. Preferences
  remain drafts until Save. Sparkle owns scheduling and persisted check/download
  preferences; Ruru stores only its channel selection.
- Default background checks are enabled and automatic downloads disabled.
  Updates use normal install-on-quit behavior rather than mining-specific forced
  restart timing. Requested update relaunches await listener/connector shutdown;
  ordinary termination retains the same shutdown path. Lease terms, protocol,
  database locking and restart quarantine are unchanged. Preview never starts
  Sparkle, checks a feed or writes update preferences.
- ShipHook owns signing, publishing and appcast items. Added empty source feeds
  under `docs/`, generated Info.plist properties in `project.yml`, Sparkle
  licensing, a distribution entitlement file and a read-only Swift configuration
  preflight. The owner confirmed ShipHook's public key is not available yet;
  `SPARKLE_PUBLIC_ED_KEY` is intentionally empty and updates remain disabled.
  The temporary local key generated before that clarification was deleted and
  was never used to sign or publish anything. No private key remains part of
  this setup. No ShipHook job, GitHub release or live authority was changed.
- All **69 Xcode Debug tests passed**, including valid Stable/Beta feed selection
  and rejection of missing/unresolved signing keys or unsafe feeds. The built
  bundle's development preflight passed; strict publishing validation correctly
  fails without ShipHook's public key. Native preview verified the update section
  and unavailable controls. Universal Release passed. Verified arm64/x86_64
  in the app, WitnessKit, connector, Sparkle and its nested helpers; app/authority
  code still targets macOS 15. Strict signatures passed before and after ZIP
  extraction; binary/icon/licence hashes matched and no SQLite linkage or test
  helper was bundled. The extracted Release preview verified the final update
  section; saved a Software Updates documentation image and stopped previews.
- Refreshed the development export at `Build/Release/Ruru.zip` (**73.7 MB**),
  build **2026100612**, SHA-256
  `72458181fe9d1905db24a7da2ca665324a68ba887b112a1b64abb4df66649d7d`.
  Preserved the previous export under `Build/Previous/2026100604-before-sparkle/`.
  No release signature was generated. Live feeds, final archive signatures and end-to-end update/relaunch
  need ShipHook provisioning; actual Intel/Sequoia execution remains untested.

## 2026-10-06 — Service removal, Dock option and SwiftBot Overview

- Added Remove in guarded-service details with a native confirmation. Every
  service, including the original SwiftBot entry, can be removed and stays
  removed after relaunch. An empty catalog is valid and rejects lease requests.
  Admission revocation retains leases, terms and history; another service keeps
  running. Re-adding a cluster gets a new token and preserves fencing against its
  former owner. Inactive Keychain items remain stored but are not admitted.
  Catalog edits also work when startup is blocked and do not access/reset storage.
- Added Settings → Appearance → Show in Dock, off by default. Save applies the
  activation policy without restarting the listener; the menu bar and window
  reopening remain available. Settings persistence now synchronizes the saved
  file and directory before acknowledging catalog changes.
- Diagnosed the reported startup error: old SQLite files remain locally. Added
  explicit Set Up DuckDB, requiring acknowledgement that all clients are stopped
  and unpaired and the old witness is retired. It checkpoints fresh cluster IDs
  and tokens, holds both lock paths, archives legacy files/sidecars/marker, retires
  older binaries before moving data, and creates fresh DuckDB storage. It never
  replaces existing/damaged DuckDB files. Setup leaves auto-start disabled and
  the service stopped; every remaining client needs fresh pairing details.
- Reworked Overview using SwiftBot's current console source: the real app icon
  and status dot, version/node/monotonic uptime facts, named issue review actions,
  visible lifecycle control, four adaptive service cards, Quick Actions and a
  read-only System inspector. Catalog ownership remains in Guarding. Narrow
  windows use 2×2 cards and stacked panels; wide windows use a strip and paired
  panels. All controls use Sequoia APIs, without SwiftBot's macOS 26 glass styles.
- All **66 Xcode Debug tests passed** with zero failures, covering persistent
  primary removal, empty catalogs, live revocation of all lease actions,
  unaffected services, retained terms and non-overlap on re-add, legacy archives,
  failed checkpoints, active locks and refusal to replace damaged/native storage.
  Native isolated previews verified removal while startup is blocked, its
  confirmation/empty state, both setup acknowledgement gates and simulated setup,
  saved Dock preference and window reopening, plus narrow/wide Overview layouts.
  Preview operations never touched real Keychain, storage, listeners or login items.
- Universal Release passed. Verified arm64/x86_64 slices and macOS 15.0 load
  commands in the app, framework and connector, strict signatures before and
  after ZIP extraction, matching binary/icon/licence hashes, and no SQLite
  linkage or bundled test helper. The extracted app's native preview verified
  service removal/re-addition, the new Overview and Dock changes retaining the
  selected page. Refreshed the README's Overview and Guarding screenshots.
- Refreshed `Build/Release/Ruru.zip` (**72.6 MB**), build **2026100604**, with
  SHA-256 `59f5d6a6505fd7862a48a98cf050f3c2a91be3fd351521f5958313486e68c801`.
  Preserved the previous export under
  `Build/Previous/2026100603-before-removal-dock-overview/`.
  Actual Intel/Sequoia execution, target-Mac resource measurements, production Keychain
  provisioning, offline replacement and paired-client drills remain unperformed.
  The owner's actual SQLite files have not been archived or changed.

## 2026-10-06 — SwiftMiner sidebar

- Replaced the sidebar's branding header and sectioned list with a local SwiftUI
  adaptation of SwiftMiner's flat rows, sidebar material, typography, spacing,
  rounded selection highlight and drag selection. Kept all five Ruru destinations
  and the status/version footer. Used a 200pt column so Internet Access fits in
  full; SwiftMiner uses 180pt. Native buttons expose selected state, with reduced
  motion/transparency and increased-contrast fallbacks using macOS 15 APIs.
- Regenerated the project with XcodeGen. Universal Release build passed and
  the application binary contains arm64 and x86_64; strict bundle signature
  verification passed. Checked all destinations, full labels and drag selection
  in the isolated native preview. Refreshed Overview and Guarding README images
  using ephemeral sample services, then stopped that preview process.
- No lease/storage behavior changed, so the existing 58-test backend suite was
  not rerun for this UI-only change. Actual Intel/Sequoia execution and system
  accessibility preference combinations were not exercised. The existing ZIP
  export remains the earlier Guarding build; the new sidebar is in source and
  the verified Release build. No production configuration was changed.

## 2026-10-06 — Independent guarded services

- Added **Guarding** to the native sidebar, with a service list, Add Service and
  Rename flows, per-service ownership, known servers, connection details and
  retained activity. Overview and the menu bar summarize all guarded services.
  SwiftBot is the first service; additional SwiftBot groups and other apps are
  admitted through the same lease protocol, with no two-participant limit.
- Added a persisted service catalog and unique Keychain credentials scoped to
  each configured cluster. Legacy SwiftBot settings, token account, names,
  leases and Cloudflare identity remain intact. Live service addition updates
  admission after persistence without restarting the listener or existing leases.
  Terms and restart quarantine remain shared-store safety invariants.
- Exposed the database’s existing cluster field in activity snapshots; names
  and activity now stay scoped to a service. Known servers reflect successful
  retained ownership participation, not uptime or standby health. No passive
  probes, alerts, discovery or third-party application adapters are claimed.
- All **58 Xcode Debug tests passed**, including independent terms, credentials
  rejected across service boundaries, more than two competing participants,
  invalid registry updates preserving the old listener, legacy catalog decoding,
  separate name scopes and crash quarantine across three services.
- Isolated native preview checks passed for navigation, duplicate-group rejection,
  adding a generic service, its scoped connection sheet and cosmetic rename.
  Updated the README screenshot and added a Guarding preview image. Only ephemeral
  preview state changed; no real Keychain, storage, tunnel or login item was used.
  Universal Release passed. Verified arm64/x86_64 slices and macOS 15.0 load
  commands for app/framework/connector, strict signatures before and after ZIP
  extraction, matching binary/icon/licence hashes, and no SQLite linkage or
  bundled test helper. The extracted Release preview launched successfully.
- Refreshed `Build/Release/Ruru.zip` (**72.3 MB**), build **2026100603**, with
  SHA-256 `c37c247415762ab3eac05cf93be25c0fbc9225e22a5d94e27ac345d744058381`.
  Preserved the prior export under `Build/Previous/2026100602-before-guarding/`.
  Signing/notarisation, actual Intel execution, target-Mac resource measurements,
  real per-service Keychain provisioning and a multi-service deployment drill
  remain outstanding. No live service, remote Mac, tunnel or login setting changed.

## 2026-10-06 — Ruru project, icon, and GitHub preparation

- Renamed the repository folder to `ruru`, generated project to
  `Ruru.xcodeproj`, application target/scheme to `Ruru`, and app source directory
  and entry point to `Sources/Ruru/RuruApp.swift`. Regenerated with XcodeGen.
  Persisted bundle, Keychain, settings and tunnel identities remain unchanged.
- Integrated the owner's `ruru.icon` Icon Composer asset as the application icon.
  Xcode generated `ruru.icns` for the macOS 15 fallback and compiled modern icon
  resources. Exported the compiled icon and captured the native isolated Overview
  for the README without opening storage, Keychain, a listener or login items.
- Prepared a SwiftMiner-style README with centred branding and badges, concise
  highlights, and links to setup, storage, development and release guides.
  The owner approved `johnwatso/ruru` and the MIT licence. Added the licence and
  draft release notes; the app also bundles its own MIT licence. Local
  documentation links all resolve. No repository or
  public release has been created or pushed.
- All **51 Debug tests passed with zero failures** after the Xcode target/scheme
  rename. Universal Release passed from the final folder. Verified x86_64/arm64
  and minimum macOS 15.0 in the app, framework and connector, generated icon
  resources, no SQLite linkage or bundled storage-test helper, and strict
  signatures before and after ZIP extraction. The extracted Release app launched
  successfully in its isolated native preview.
- Refreshed `Build/Release/Ruru.zip` (**72.1 MB**), with an export receipt and
  `Ruru.zip.sha256`. SHA-256:
  `74120c15e5d2da52f66e16da8e57975b8a08f2367c1f2221cc469419f6f9cb48`.
  Preserved the earlier Ruru export under
  `Build/Previous/2026100601-before-project-and-icon/`. Distribution signing and
  notarisation, actual Intel/Sequoia icon rendering and resource measurements,
  and a complete paired-bot failover drill remain outstanding. No production
  storage, live tunnel, login item, power setting or remote Mac changed.

## 2026-10-06 — Ruru and DuckDB Swift

- Renamed the visible application, menu bar, window, sidebar, About and product
  to **Ruru**, version **0.2.0**, build **2026100601**. Kept the internal Xcode
  project/scheme, bundle identifiers, Keychain accounts, settings directory and
  Cloudflare tunnel identity stable.
- Replaced runtime SQLite access with the official DuckDB Swift package pinned
  to stable **1.1.3**. Application-owned code is Swift; wrapped native engines
  and the existing bundled Cloudflare connector are allowed dependencies.
  The engine uses a persistent connection, two workers, a 128 MB database memory
  budget and disabled external access. There is no app SQLite linkage or
  extension download, and no new runtime script.
- At the owner's request, omitted old-data migration. Existing SQLite storage
  prevents creating fresh terms; replacing it requires an explicit offline
  authority reset and bot re-pairing. Fresh installs keep both lifetime lock
  paths and a persisted retirement marker that rejects older app binaries.
  Missing/corrupt state and incomplete setup fail closed.
- Xcode Debug tests passed: **51 tests, zero failures**. Includes SIGKILL of a
  separate native test authority after an acknowledged grant, WAL recovery,
  full restart quarantine, transaction rollback after lease/audit writes,
  retired-app locking and preservation of unsupported/corrupt storage. Existing
  protocol, expiry, fencing, display-name and Cloudflare tests also pass.
- Universal Release passed. Verified x86_64/arm64 slices and minimum macOS 15.0
  for the app, framework and connector, absence of SQLite linkage and test helpers
  in the app, and signatures before and after ZIP extraction. The isolated native
  Release preview launched successfully; Overview, sidebar/menu and Settings/About
  branding were checked visually and through accessibility. A development signing
  entitlement allows the ad-hoc embedded framework while retaining hardened
  runtime; shared-team distribution signing/notarization remains outstanding.
- Exported **Ruru.app** as a **69.0 MB** archive at `Build/Release/Ruru.zip`.
  ZIP SHA-256: `b8254165ab6cfa6391c27a6e40f03d21d662b08bc1013bf60ef8bfe9e3fe2ac1`.
  Finder metadata added by the synced workspace prevented strict verification
  of a loose copied bundle; the archive was produced from the clean build and
  its extracted signatures and binary hashes were verified. The original export
  was preserved. Actual Intel execution, Sequoia/OpenCore resource use and a
  complete paired-bot failover drill remain unverified for this revision. No
  production storage, live tunnel, login item, power setting or remote Mac changed.

## 2026-10-05 — Initial native witness

- Created a separate local Git repository and generated Xcode project.
- Added a native status window/menu bar service, connection details, draft settings,
  Keychain-only bearer credential, and optional launch at login.
- Ported the SwiftBot lease protocol to an independent actor and system SQLite
  authority. Added monotonic expiry, durable terms, commit-before-grant, restart
  quarantine, bounded HTTP handling, and a lifetime database lock.
- Targeted macOS 15.0 and universal Release binaries for the 2012 Intel/OpenCore
  Sequoia Mac mini in Invercargill, with Apple silicon support for development.
- Debug app/test and universal Release builds passed with 24 XCTest tests and
  no failures, including real loopback protocol requests, competing owners,
  repeated restarts, failed commits, missing/corrupt state, and term fencing.
  Verified x86_64/arm64 slices and macOS 15.0 load commands in the Release app.
  The only build warnings were Xcode's skipped AppIntents metadata extraction.
- Launched the isolated native preview without Keychain, listener, or login
  changes. Visual/interaction verification was unavailable because the native
  computer-use connection closed. The actual Sequoia/OpenCore Mac, live HTTPS
  tunnel, login registration, and paired bots remain untested. No remote
  deployment or GitHub repository has been created. Source changes are uncommitted.

## Deployment work

- Validate the redesigned console and startup behavior on the actual
  Sequoia/OpenCore Mac mini. Initial app launch and tunnel setup are confirmed.
- Use the app's Internet Access setup on the witness Mac and pair both bots.
- Choose login/power settings and run controlled failure/return/partition drills.
- If operation before login or automatic recovery after a crash is required,
  add a separately supervised service/helper while retaining WitnessKit semantics.
- Add distribution signing/notarization and updates when publishing
  is requested.

## 2026-10-05 — Built-in Cloudflare Internet Access

- Adapted SwiftBot's Cloudflare setup into the witness: scoped token verification,
  zone discovery, its own persistent tunnel identity, safe DNS creation, and a
  bundled universal connector. Added native setup, status, pause/resume, Keychain
  credentials, startup reconnect, network/health supervision, and quit cleanup.
- Setup refuses other services' DNS records, checkpoints secrets/IDs before
  publication, and never relies on a SwiftBot instance to host the witness route.
  Existing settings load without enabling public access. Cloudflare credentials
  never enter the exported bot connection details.
- Debug app/test build passed with **38 XCTest tests**, including mocked API/DNS
  setup, conflict rejection before writes, checkpoint failure, retry safety,
  legacy settings, fragmented helper output, token passing, and all lease tests.
  Universal Release build passed. App, framework, and helper contain x86_64 and
  arm64 slices with minimum OS 15.0; bundle signature verification passed.
- Both upstream connector archive SHA-256 digests were verified; the arm64 helper
  runs `--version`. This development Mac cannot execute x86_64 binaries (Rosetta
  unavailable), so Intel execution still needs the real Mac mini. Native UI
  inspection failed because the computer-use pipe closed; layout, real Keychain
  setup, live Cloudflare, login operation and physical Mac checks remain pending.
  Source changes remain uncommitted; no real Cloudflare account or Mac mini was
  configured during development.

## 2026-10-05 — Desktop export for the target Mac

- Exported the universal Release app to `~/Desktop/SwiftMeshWitness.app` and a
  42.2 MB transfer archive at `~/Desktop/SwiftMeshWitness.zip`.
- Verified bundle signatures before export and after extracting the ZIP. App,
  framework, and connector hashes match the built app and retain x86_64/arm64
  slices. Development signing remains ad hoc; notarization and actual target
  Mac execution are pending. No settings, Keychain credentials or database were
  included, and no remote installation or configuration was performed.

## 2026-10-05 — SwiftBot console design

- Rebuilt the window around SwiftBot's current native console design: sidebar
  navigation, large page headers, quiet glass surfaces, service status cards,
  inset settings rows, semantic status colors, and the shared Cloudflare artwork.
  Added a local design reference and attribution for the reused visual patterns.
- Overview emphasizes the active owner, lease countdown, authority health, and
  recent ownership events. Internet Access has dedicated setup and management;
  Activity supports searching ownership history; Settings saves explicit drafts.
  Connection details and credential setup use styled native sheets. Stop Service
  and Pause Internet Access require confirmation in the console.
- Kept lease/storage semantics, settings paths, Keychain identities, and
  Cloudflare provisioning unchanged. All visual APIs support macOS 15.0.
- Debug tests passed with **38 tests and zero failures**. Universal Release build
  passed; version **0.1.0**, build **2026100523**, minimum macOS **15.0**. Verified
  Intel/Apple silicon slices for the app, framework, and bundled connector,
  signature validity, and binary hashes after ZIP extraction. Exported the new
  app and **42.6 MB** ZIP to the Desktop; retained the previous export under
  ignored `Build/Previous/2026100518/`. ZIP SHA-256:
  `a7b41555a9b45a66d86d393cbbd36d482defb1a1df4a644527b91a099666bbf3`.
- The owner's screenshot confirmed the original app running with Cloudflare
  connected on the target Mac; `https://witness.swiftbot.dev/health` returned
  HTTP 200 with `ready: true`. A complete failover drill remains unconfirmed.
  The redesigned window could not be visually inspected because the native
  computer-use connection closed. Target-Mac visual/interaction checks remain
  outstanding; no live service or remote Mac was stopped for this redesign.

## 2026-10-05 — Readable Current Owner

- Replaced the large monospaced node ID with a readable bot name and Mac icon.
  Bot Details holds the full selectable/copyable ID and a saved display-name
  draft for existing bot installations. Overview and Activity share the same
  names, including search. Saving a nickname preserves the listener and lease.
- Updated SwiftBot to send its configured SwiftMesh node name as optional
  metadata on acquire/renew/release. Accepted requests persist their own names
  separately from lease identity; failed requests cannot change names. Name
  changes never determine ownership or Primary preference. Older requests,
  settings and lease databases remain compatible.
- Debug witness tests passed: **43 tests, zero failures**. SwiftBot's Debug
  app/test build and all **16 MeshReliabilityTests** passed, including name
  changes preserving an existing deadline. Native visual checks and installing
  the updated SwiftBot on live nodes remain pending. Existing bots can use the
  witness's local nickname control immediately.
- Universal Release and signature checks passed for the app, framework and
  connector, including macOS 15.0 load commands and matching binary hashes after
  ZIP extraction. Refreshed the Desktop app and **42.7 MB** ZIP (version 0.1.0,
  build 2026100523); preserved the prior console export under ignored
  `Build/Previous/2026100523-before-owner-names/`. ZIP SHA-256:
  `e34371f06187f3516fe27d740c8542aa5ea55d6373b9ee5b21c2e6134ae3ed2e`.


## GitHub Pages website — 9 October 2026

- Added a static landing page in `docs/` with the existing Ruru owl icon, actual development-preview screenshots, feature descriptions, and documentation links.
- Added an illustrated looping failover demo covering lease expiry, standby acquisition, primary recovery, and compatible-client handback. Includes pause/resume, restart, reduced-motion behavior and page-visibility suspension. The demo does not claim physical server startup or traffic routing.
- Added a GitHub Actions Pages workflow that publishes all of `docs/`, preserving stable and beta update-feed paths. No application code or existing feed files changed.
- Validation: JavaScript syntax, all local asset references and in-page anchors; desktop and 390px phone layout without horizontal overflow; pause/restart and screenshot tab selection including keyboard navigation; no browser warning/error logs during checks. GitHub deployment has not been performed. Native app builds are not required for these static website additions.


### Website screenshot refresh — 9 October 2026

- Replaced the outdated Guarding and Preferred Primary website images and refreshed Overview for consistency. All three are matching 2610 × 1700 dark-mode native window captures of the current preview console.
- Captured with ScreenCaptureKit's `showsCursor = false`; no images were retouched or synthesized. Preview uses the existing isolated fixtures, including current sidebar navigation, SwiftBot branding, the renewal ring, presence reports and compact Preferred Primary row.
- Verified refreshed images in the local website and updated the downloadable package. Updated Guarding's screenshot caption to describe the service-list view accurately.
- Used a private copy of the existing Debug app with a preview-only launcher and the bundle preview flag; production app source, preferences, storage, Keychain and services were not modified. UI source files predate the successful Debug binary used for capture.
- Additional validation limit: a fresh isolated Debug build compiled but failed at code signing due to resource-fork/Finder metadata in generated resources, including after one metadata-cleanup retry. The website captures use the existing successfully built Debug app; this screenshot update does not claim a fresh native build passed.

### Website screenshot presentation — 9 October 2026

- Hide the macOS purple capture indicator in the unused upper-left titlebar area with a responsive CSS cover shared by all three screenshot tabs. Native screenshot files and app content remain unchanged.
- Verified the rendered local browser preview without the badge, checked screenshot tabs, and refreshed the downloadable website archive. Added a stylesheet cache version so the refreshed presentation loads immediately.

### Service icons and activity feed — 14 October 2026

- Overview and each service page now share one compact, newest-first activity feed that merges ownership changes and server reports. Added a `--preview-activity` launch flag with fixtures covering every activity kind, and aligned the Overview "No issues need attention" row with the app icon.
- Add and Edit Service accept an `.app` (using its Finder icon and name) or a PNG/JPEG/HEIC image, by drag-and-drop onto the sheet or Choose…. Icons are normalised to 256 px PNGs under `Application Support/Ruru/ServiceIcons`, outside `configuration.json`; removing a service deletes its icon. Display-only: no change to the lease protocol or `RuruClient`.
- Validation: unit tests cover normalisation, storage, unsafe IDs, image/app picking; the Add Service sheet was checked in the debug preview. Not verified: a real drag from Finder and the Choose… panel (UI automation could not drive them), and an icon write failure only shows the icon for the current session.

### Monitoring: TCP and HTTP targets — 14 October 2026

- Added a Monitoring page for reachability targets (TCP port or HTTP(S) address). `MonitorTarget`, the probes, the per-target state machine and `MonitorEngine` live in WitnessKit with no UI. Bounds: 32 targets, 30 s–1 h interval, 1–30 s timeout (always shorter than the interval), 1–10 failures before down, 120 retained results and 20 status changes per target.
- HTTP counts status 200–399 as up, does not follow redirects, cancels after the headers, and refuses URLs with credentials. Targets are stored in `configuration.json` (`monitorTargets`, optional on decode, so existing files load unchanged); check results are never persisted.
- Down/recovered transitions raise alerts through the existing delivery path under a new Monitoring toggle (default on), join the Overview activity feed and attention list, and add an Overview Monitoring card. Monitoring never touches leases, ownership or `RuruClient`.
- Validation: unit tests cover validation, the threshold state machine, history bounds, the engine, and real loopback TCP and HTTP probes (open, closed, 200, 503, redirect). UI checked in the debug preview with `--preview-activity` fixtures covering up, down, flapping, paused and unchecked targets.
- Limits: ICMP ping is not implemented. History is in memory only and resets when Ruru restarts, and monitoring status changes are not stored in DuckDB. Not verified: probing real network targets from the running (non-preview) app, and real alert delivery for monitor events.
- Monitor targets accept custom icons (an app's icon or an image) through the same drop/Choose… picker and `ServiceIcons` store as services; removing a target deletes its icon. Checked in the debug preview; a real drag from Finder is unverified.

### Overview redesign — 14 October 2026

- Overview now shows a compact Ruru status card, four summary cards (Guarding, Internet Access, Activity, Monitoring), a Guarded Services table and full-width Recent Activity. Removed Quick Actions, the System card and the Alerts card; System facts moved to Settings → General → System. Alert preferences remain in Settings → Alerts.
- Guarded Services rows open the service in Guarding (`pendingGuardedServiceID`). Row status is derived from lease, participant contact and fresh operational reports only; no lease, coordination or client code changed.
- Validation: Debug build and full test suite pass. Checked in the preview app (`--preview-screenshots`, light mode) at 1305 px and 900 px wide: layout, 2×2 card fallback, no clipping, and a service row opening its Guarding details. Not verified: stopped, degraded-monitoring and empty states visually, dark mode, runtime SwiftUI layout warnings, and the narrow two-line service rows (the table stayed in column layout at 900 px). No new unit tests.

## Alert rules, incidents and independent monitoring — 14 October 2026

Implemented in six sequential phases. The lease authority, its schema, commit path, wire protocol, restart quarantine and fencing are unchanged. Everything below runs beside it and is never awaited by it.

- **Phase 0 — independence.** Monitoring and alert evaluation now start before, and independently of, the lease authority opening, so monitoring continues if authority storage fails. Legacy alert delivery moved off the 1 s refresh loop onto its own serial queue. Monitoring checks gained an *inconclusive* class: a failure while this Mac has no network path (`NWPathMonitor`), or a check that started late after sleep or a stall, neither counts toward a failure threshold nor clears an outage, and is shown grey in history. The monitor-only setup route introduced here was removed on 15 October to keep Ruru focused on its authority role.
- **Phase 1 — engine.** New UI-free `RuruAlerting` framework (Foundation + DuckDB only; it cannot import WitnessKit). `AlertSignal` (event or condition: active / clear / inconclusive), a trigger catalogue that decides which options each trigger offers (events have no thresholds or recovery), `AlertRule`, a pure deterministic `AlertEngineCore` (thresholds, incident lifecycle, deduplication, cooldown, quiet hours, repeat reminders, flapping), an `AlertDispatcher` (per-destination bounded queues, one retry, timeouts) and an `AlertService` actor. Rules live in `alert-rules.json`; incidents, history, pending evidence and monitoring rollups live in a separate `Alerts/alerts.duckdb` (1 thread, 32 MB limit). Delivery reuses the existing macOS, Discord and Notify! code through `RuruAlertTransport`.
- **Restart behaviour.** Open incidents persist and come back **unverified**: visible, unresolved, never shown as healthy, never expired by age, never announced again. Only fresh observations verify or recover them, and only a recovery sends a recovery notice. Pending threshold evidence (first-failure time and count) is persisted at most every 30 s and reused after a restart only if the gap is within the producer's trust window (monitors: max(120 s, 3 × interval + timeout)); otherwise the run restarts. Incidents closed because their rule was disabled or removed, or their monitor/service was removed or paused, are *archived* (distinct resolution, no recovery notice).
- **Phase 2 — monitoring.** Every check is published as a `MonitorObservation`; alerts consume them as evidence. Rule thresholds: monitor's own setting (default, identical to previous behaviour), immediately, N consecutive failed checks, or after a duration. Hourly rollups give 24 h / 7 d / 30 d availability, average latency and inconclusive counts (90-day retention); the monitor detail sheet shows them and its incident history.
- **Phase 3 — Guarding, Coordination, authority, operational status.** The existing detectors are kept (they still produce the legacy alerts used by the fallback path) and now also expose current conditions: primary unreachable (starts at the loss; the rule's duration replaces the fixed 15 s grace, default 15 s), failover completed, ownership transferred (new; includes planned hand-offs), server readiness degraded, failover protection impaired, UPS on battery / low battery / session ending, Ruru service stopped, snapshot failed, Internet Access down, Ruru restarted. Each signal carries its evidence basis — authoritative lease record, observed by Ruru, or reported by the application — which appears in the editor, inspector and Discord footer. Ownership is never judged while stopped or in restart quarantine. Generic signals use application-neutral wording.
- **Capability-aware defaults and migration.** Default rules are created from stable template IDs according to what is configured (monitor → "Endpoint unavailable" with recovery; first guarded service → Guarding and readiness rules; tunnel → connectivity rule). Each template is provisioned once: deleted rules are not recreated, disabled rules are not re-enabled, edited rules are never overwritten. A default starts enabled or disabled according to the user's earlier fixed toggle, so nobody gains or loses notifications. Earlier preferences are left in place; Discord/Notify!/macOS toggles remain the global destination switches. Pairing requests and test alerts remain built-in notices outside the rules. If rules cannot be saved at all, Ruru keeps using its earlier alert path.
- **Phase 4 — UI.** Alerts sidebar page: searchable rules list with switches and context menu, template-driven New Alert Rule menu, editor (When / Then / Recovery / Advanced) that adapts to the trigger, collapsible inspector (status, last triggered, recent triggers, notification preview; a popover when narrow) and a History tab with open incidents and delivery results. Settings → Alerts now covers destinations only and links to Alerts. Activity includes rule-recorded entries. Overview's attention list surfaces open and unverified alerts.
- **Phase 5 — reliability.** A damaged rules file or alert database is set aside (never deleted) with a visible notice and Ruru continues; an unusable alert store degrades to in-memory incidents with a warning.
- **Validation.** Debug build and the full test suite pass. `CoordinationTests.testSlowMetadataConnectionsLeaveRoomForLeaseRequests`, the intermittent fixture already noted above, failed once in an earlier full run and passed alone and in the final full run. New tests cover thresholds, dedupe, recovery, cooldown during recovery, flapping, quiet hours, repeats, restart with open incidents and pending thresholds, archival, validation, provisioning and migration, destination failure/slowness, damaged and unavailable storage, uptime rollups, dispatcher lanes/retry/bounds, detector signals, and that 40 lease renewals stay under 0.5 s while every destination hangs and 150 alerts fire. Release builds are universal (x86_64 + arm64). UI checked in the debug preview (`--preview-alerts`) at 1340 × 800 and at the 900 × 640 minimum (inspector collapses, nothing clipped) and the History tab.
- **Not validated.** No run on Intel hardware (an attempted x86_64 test run under Rosetta on Apple silicon hung and was abandoned, so only the universal link was verified). No real notification, Discord or Notify! delivery, macOS notification permission flow, sleep/wake, real network loss, multi-Mac failover, long-duration soak or memory measurement was exercised; automated tests with fakes do not establish real-world monitoring reliability. The new editor was inspected visually but not exercised for every control; dark mode and VoiceOver are unchecked.
- **Known limits / future.** Alert incidents, history and monitoring rollups are not included in portable backups (rules are; see below). No generic webhook, email or scripted actions (by design). Ownership-transfer detection starts from the first observation after launch. A node that was never ready is not reported as degraded; after a restart, an incident for a node that stays degraded remains unverified until it reports ready. Participant telemetry conditions begin fresh after restart. Alert rule export/import is not implemented.


### Response-time alerts — 14 October 2026

- New **Monitor responds slowly** trigger and **Slow response** default rule (off until enabled). A rule picks a limit in milliseconds (default 100) and a threshold: consecutive slow checks (default 3), immediately, or after a duration. Each rule judges the same measurement against its own limit, so different monitors or severities can use different limits. A fast check recovers it once; failed or inconclusive checks have no response time and neither open nor clear a slow incident.
- "Response time" is the TCP connect time or time to HTTP response headers measured by the monitor, not an ICMP ping (still not implemented).
- Validation: engine tests for per-rule limits, consecutive counts, recovery, inconclusive handling and limit validation; full suite passes. The editor's limit field was built but not clicked through in the running app.

### Alert follow-ups — 14 October 2026

- **Authority failing to open now alerts.** If the lease authority cannot open at launch, the authority poll loop never starts, so "Ruru's service stopped" could not fire. The always-running monitoring loop now evaluates that one condition (it never judges ownership without the authority) and sends it through the rules, or the earlier alert path if rules are unavailable. Covered by a detector test; the launch-failure path itself was not exercised in the running app.
- **Backups include alert rules.** `RuruBackup` gained an optional `alertRules` (rules plus the record of provisioned defaults); older backups read unchanged and older apps ignore it. Restore with "Restore settings" replaces the rules, and defaults the user had deleted are not recreated. Incidents, history and rollups stay out by design. Tested at the file and service level; a real Settings → Backup export/restore through the UI was not run.


### Overview attention summary — 14 October 2026

- The Overview's top card is back to Ruru's own state: icon, name, running badge, host and uptime, and the authority line. It no longer lists warnings, so it keeps the same height however many incidents exist. The page subtitle is removed.
- A single understated "N issues need attention" row appears only when there are actionable problems outside the authority. `WitnessAppModel.overviewAttention` counts distinct issues by stable key: each down monitor target, each open alert by subject and trigger, each pending pairing request and a tunnel error. An alert raised by a monitor that is already counted down is the same issue, not a second one. Authority-source alerts stay in the authority line. **Review** opens a small popover listing each issue (capped at eight) with the page it lives on; choosing one navigates there. Unreachable monitor targets, and alerts raised by monitors, count only for targets whose own setting "Show on Overview when unreachable" (`MonitorTarget.needsAttention`, default off, absent in older configs reads as off) is on.
- Setup states (no services, a service with no servers yet, no public address) no longer count. Duplicate "has no servers yet" items for services sharing a cluster ID are collapsed. `attentionItems` (menu bar icon) is unchanged apart from that dedupe.
- Validation: build and the full test suite pass. The aggregation lives in the app target, which has no unit tests, so the ten scenarios were reasoned from the code, not run in the app; small-window layout and dark mode were not inspected visually.

### Web console review fixes — 16 October 2026

- **Build fixed.** `RuruWebUI.swift` did not compile (the script raw string opened with `#"""` but closed with `"""`), and the script had a JavaScript syntax error that would have stopped the page working. Both fixed; the script now passes `node --check`.
- **Styling.** The page's CSP blocked its own inline `<style>`; `style-src 'unsafe-inline'` added (scripts remain `'self'` only).
- **Monitors.** The console no longer hardcodes `example.com` for DNS monitors and exposes the DNS name, interval, timeout and failure threshold.
- **Access header trust.** `WitnessWebRequest.isLoopbackPeer` reports whether the TCP peer is this Mac. The Web UI refuses any other peer, so a LAN host cannot forge `Cf-Access-Authenticated-User-Email`; the bundled cloudflared connects locally. This does not verify the Access JWT, so it assumes cloudflared is the only local process forwarding traffic. Verifying `Cf-Access-Jwt-Assertion` needs a team domain and audience setting and is not done.
- **Monitor targets from the browser.** `MonitorTarget.isWebPermitted` rejects loopback, `localhost`, link-local (including 169.254.169.254), unspecified, multicast and numeric-form hosts. LAN and internet targets still work. The native console is unchanged. (Superseded by the DNS-rebinding hardening note below: browser-created targets now use numeric addresses only.)
- **Sessions and operators.** Added sign out (`/api/web/logout`) and owner-only operator removal (`/api/web/operators/remove`), which also ends that operator's sessions. Error bodies are now JSON-encoded.
- Passkey sign-count regression is already rejected by the WebAuthn library, so no change was made.
- Validation: build and tests pass except `testSlowMetadataConnectionsLeaveRoomForLeaseRequests`, which failed once in the full run and passed 3 of 3 alone (timing-sensitive). New tests cover loopback detection and the web target restrictions. Passkey, CSRF, role, logout and operator-removal routes, and the page in a real browser with Cloudflare Access, were not exercised.

### Web console redesign — 16 October 2026

- The browser console follows the approved web mockup instead of the native-style layout: floating rounded sidebar (owl mark, Overview, Monitors, Operators for the owner, a live status card, dark-mode switch, Sign Out), a dusk-landscape "Ruru is guarding" banner with a Running card, four summary cards, a searchable monitors table and Recent Events. Overview is deliberately sparse: tables show only the columns that matter (service, owner, status; monitor name, response, status), with full columns on the Guarding and Monitors pages, wide gutters, and no Quick Actions panel (Add Monitor lives on the Monitors card, Check All Now on the Monitors page, Invite Operator on the Operators page). It follows the system light/dark setting with a manual switch (kept in localStorage when available) and collapses to a top bar below 860px. The landscape is drawn in SVG. The owl is the real artwork from `ruru.icon` (the Icon Composer layer, resized to 512 px as `Resources/ruru-owl.png`), served at `/web/ruru.png` on the app icon's lavender gradient; there are no external assets.
- Only live data is shown. Monitors, Incidents (24h, from monitor status changes), Uptime (from each target's last 60 conclusive checks) and Average Response are computed in the browser. Alerts, Notifications and Settings pages and trend arrows from the mockup are not built because the web API has no data for them yet.
- New authenticated `GET /api/web/service` reports whether the authority is running and since when. The monitors API now also returns status changes and flags inconclusive checks. JSON dates are ISO-8601, which also fixes the operator-invitation expiry time.
- Assets live in `RuruWebAssets.swift` and are served from `'self'` (`/`, `/web/app.css`, `/web/app.js`) under a CSP with no inline script or style; all dynamic text uses `textContent`.
- Validation: builds; script syntax-checked; previewed in the in-app browser at 1440 px against mock data in light and dark. Not run against the live app, a real passkey or Cloudflare Access, and not checked on a phone or Safari. The mockup's "Dark Mode" and wallpaper are matched in spirit, not pixel for pixel.
- **Guarded services in the web console (read-only).** New `GET /api/web/guarded` returns, per service: name, kind, lease length, state (owned / waiting / recovering), current owner's readable name, term and remaining seconds, up to 16 servers with role and presence, and the last five ownership events (renewals omitted). It deliberately omits cluster IDs, node IDs, credentials and participant-reported URLs, and no web route can acquire, renew, release or transfer a lease. Overview gains a Guarded Services panel and a Guarding page shows each service with an owner, a countdown ring (green, orange under a third, red in the final seconds), the term in grouped monospaced digits, and a restart-quarantine notice. The countdown is interpolated in the browser between 15-second refreshes. A viewer role is not built. The app-target snapshot (`webGuardedSnapshot`) has no unit test because the test target excludes the app model; it was previewed with mock data only.
- Test note: `testSlowMetadataConnectionsLeaveRoomForLeaseRequests` and `testRestartQuarantineIsReportedAsRecovering` fail intermittently in full runs (about one run in three, including on the committed baseline) and pass alone. They are timing/lock-release sensitive and were not changed.

### Web monitor DNS-rebinding hardening — 16 October 2026

- Browser-created monitor targets now persist `requiresNumericHost`. The web route sets it server-side and accepts only numeric, non-local IP literals, rather than trusting a host name that could resolve to loopback or link-local space after validation. The monitor engine repeats the check immediately before every connection, including after restart and local DHCP/VPN address changes; it also rejects addresses assigned to this Mac and fails closed if it cannot inspect local interfaces. Native-console targets retain their existing host-name support.
- Validation: unit coverage verifies literal-host admission, hostname rejection, persistence of the remote-origin restriction and probe-time enforcement. Live Cloudflare Access/passkey and target Intel execution remain required release validation.

### Known Servers de-duplication — 16 October 2026

- A server that is reinstalled or reset reports under a new node ID, so the old ID lingered in ownership history and Known Servers listed the same name several times. IDs seen only in history, and not reporting, owning, paired or the preferred primary, are now grouped under a collapsed "Earlier identities" disclosure when a live server has the same name. Unnamed servers are never merged, and nothing is deleted. The rule is `KnownNodeGrouping` in WitnessKit; `WitnessAppModel.groupedKnownNodes` supplies its inputs.
- Validation: unit tests cover the grouping rule. The app-model wiring and the disclosure were built but not run in the live app. The preferred primary can still point at an earlier ID (it stays visible by design); re-pick it if so.
- **Stale preferred primary.** When the preferred primary is not reporting and exactly one reporting server carries its name, Guarding shows a "Use Current" button that re-points the preference to it. It is never applied automatically and is hidden when the match is ambiguous. Built but not exercised in the live app; the matching rule has no unit test because it lives in the app model.

### Forget earlier identities and credential rotation — 16 October 2026

- **Forget Earlier Identities.** The "Earlier identities" group has a button that saves those node IDs as dismissed (`GuardedService.dismissedNodeIDs`, optional so old configuration still loads). It only hides them in Known Servers: leases, terms and history are untouched, and an ID that reports, owns, is paired or is the preferred primary reappears.
- **Rotate service key.** Connection Details can replace a service's shared token and keep the old one for 15 minutes, 1 hour or 24 hours. The previous token is written to Keychain before the new one, so a crash never loses it; it is restored if admitting the new token fails; and it is dropped at expiry (checked each second) or when ended early. Grace uses wall-clock time, so a clock set backwards would extend it. Restart keeps unexpired grace periods.
- **Pull.** New `POST /v1/credential/rotate`, advertised by `credentialRotation` and `credentialRotationPending` in `GET /v1/service`. A paired server rotates only its own node token (new token issued, once a minute, old valid 15 minutes so a lost response can be retried). A shared-token holder can only collect an operator-made rotation, else 409. Ruru never pushes a token. `RuruLeaseClient.rotateCredential()` and `collectPendingCredential()` were added without changing existing public API; `openapi.yaml`, `INTEGRATIONS.md` and the client README are updated.
- Validation: six new tests drive the real server through the public client (issue, retry with the old token, end of grace, shared-token collection, no-rotation 409, mapped errors, duplicate-token rejection). The app-model side (`rotateServiceKey`, `rotateCredential`, expiry pruning, dismissal) and the sheets were built but not run in the live app, so Keychain persistence across a real restart and the 1-second expiry timer are unverified. **SwiftBot does not call this yet**; that client change is still to be made. Rotation does not remove stale IDs from Known Servers; Forget does.
