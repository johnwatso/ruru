# Ruru WebUI implementation plan

16 December 2026 · Development build · Off by default

See the [current dashboard, status rules and component inventory](WEB_UI_OPERATIONS.md),
[setup, operation and recovery](REMOTE_ACCESS.md) and the
[validation record](WEB_UI_ACCEPTANCE.md). The original checklist below
tracks release criteria. Implemented controls still need the on-device
and two-site exercises before sign-off.

The [local build captures](Audit/2026-12/webui-local/README.md) show the
implemented pages using disposable AKL and IVC data. The checklist remains
open where production evidence is still required.

### Goal

From a phone or laptop on another network, open one bookmarked HTTPS address,
sign in with a passkey and operate Ruru without opening a remote desktop.
Keep one inexpensive Ruru Mac at IVC. SwiftBot instances at AKL and IVC use
their existing service connections. No VPN, second authority, Ruru Agent or
cloud account system is required for this design.

### First useful release

From AKL, pair a new SwiftBot, see whether it is ready, move the service to
IVC, confirm the new owner, change automatic return, stop the service on
both Macs and start it again. Do this from a phone with the native window
closed. Deliver this in phase 3 before tackling the remaining settings.

### Completion

Every Ruru administration task in the [coverage checklist](WEB_UI_ACCEPTANCE.md)
works remotely, or has a tested equivalent for cases that need macOS or host
access. The browser must remain available when the lease listener is stopped.
A lost phone, broken route or failed update must have a documented recovery
path. Routine actions must never depend on VNC or an open native dialog.

### Delivery at a glance

| Phase | What becomes possible | Dependency |
| --- | --- | --- |
| 0 | Run the same command safely from either interface | Existing native operations and lease tests |
| 1 | Keep the management connection up while repairing client access | 0 |
| 2 | Sign in with a passkey, recover access and see live status | 1 and all SEC-A-19 checks |
| 3 | Manage services and pairing from a phone | 2 |
| 4 | Manage monitoring, notifications and incidents | 2, can follow 3 independently |
| 5 | Manage access routes, backups, updates and host settings | 2 and the service safety checks in 3 |
| 6 | Complete the VNC-free rehearsal and staged rollout | 3–5 |

The development build uses a host-selected control level. Owner enrolment
starts with read access. Restrict writes to one service, enable services
and monitoring, then unlock host maintenance when ready. This setting is
enforced by the app and can only be changed from a trusted host session.

## Decisions to build around

| Question | Proposed answer |
| --- | --- |
| Where does it run? | In the existing Ruru app, on a dedicated loopback management listener with separate resource limits and its own HTTPS route. Keep one authority process, database, lifetime lock and lease clock. |
| Which address? | Use a stable management name such as `manage.example.net`. Keep the existing SwiftBot endpoint unchanged. Use the same management hostname from home and away. |
| Who can sign in? | One owner can invite up to seven admins with independent passkeys. The Mac limits browser operations for all accounts. No username prompt, password, email link, recovery code, service token or proxy identity grants a browser session. Only the owner manages membership and hostname trials. |
| How do I set it up remotely? | Enable management once from the native app or a proposed local Swift management command over an existing trusted SSH session. The first browser must register and then use a verified passkey. |
| How do I recover? | Register and test an independent backup passkey. If all are lost, explicitly reset browser access on the host through the native app or the same local command. No public reset endpoint. |
| What happens if Ruru is down? | The browser cannot restart a dead process. Provide a host recovery runbook and an opt-in supported restart path. Loss of the Mac, power or all connectivity needs independent host access. |
| What stays separate? | Service and heartbeat credentials, SwiftBot's own administration, the public website, update feeds and any future Agent. Ruru administers its own features, including integrations. |

## Starting point and constraints

Start from scratch. The original browser UI, login and session code, bundled
page assets and optional handler on the lease listener have been removed.
The new console gets its own design, management interface, passkey verifier,
session model and versioned credential store. Leave any old Keychain entries
untouched. Require explicit enrolment and never import old access grants.

The [current app model](../Sources/Ruru/WitnessAppModel.swift) stops Internet
Access when it stops the service listener. Using that same connection for
administration would strand the operator. Keep browser routes off the
[client listener](../Sources/WitnessKit/WitnessHTTPServer.swift). That
listener should continue to respond with a JSON 404 for those paths.
Preserve the existing public health and client API behaviour. Keep the
browser management API private to the app. If a change also adds a client
capability, update RuruClient, its documentation and conformance tests together.

## What the owner sees

[Passkey sign-in](Design/WebUI/Ruru-login.png) ·
[Services on a phone](Design/WebUI/Ruru-phone.png) ·
[Services on desktop](Design/WebUI/Ruru-desktop.png)

These are static design studies with sample AKL and IVC data. They are
outside the app bundle. Start with the question “Which Mac is running my
bot, and can the other one take over?” Give the destination a name in the
action, such as **Switch to IVC**. If a Mac is unavailable, show the reason
in its place. Keep Stop visually separate and confirm its effect on both
Macs. Show **Protected** only with a live owner, current standby evidence
and an eligible automatic fallback. Remove that label on stale evidence.

The **Trouble signing in?** link provides generic device and security key
guidance. It cannot reveal account state, start enrolment or issue a session.

- **Sign in** shows the Ruru name and one **Sign in with passkey** action.
  Reveal no service names, device names, health, version or enrolment status.
- **Overview** leads with issues requiring action, the current service owner,
  available standby and the last successful refresh. Show monitoring even
  when there are no services. Explain whether a failure affects a bot, the
  authority, the management route or only the browser's last refresh.
- **Services** opens the only service directly. Keep a switcher and Add Service
  available. Put the owner and next eligible Mac first, then Start or Stop,
  Switch, priority and automatic return. Place pairing requests, connection
  settings, history and resource sharing within the relevant service.
- **Monitors, Locations and Internet** distinguish checks run at IVC, incoming
  heartbeats and UniFi observations. **Incidents** shows what to do next.
  **Activity** records operator actions, ownership, monitor changes and delivery.
- **Remote Access** separates the address bots use from the address being used
  to manage Ruru. **Settings** includes notifications, passkeys and sessions,
  startup, storage, backups, diagnostics, updates and About.
- Match native names, states and confirmation language. Use a desktop sidebar
  and a compact phone layout with Overview, Services, Incidents and More.
  Put service actions within reach without horizontal scrolling. Show visible
  progress, the observed outcome and a safe retry for interrupted work.
  Support light and dark appearance, keyboard, VoiceOver, reduced motion and
  large text. Never rely on colour alone.

## Delivery phases

### 0 · Establish a single set of operations

- [ ] Inventory native actions against the [coverage checklist](WEB_UI_ACCEPTANCE.md).
  Separate app operations from SwiftUI sheets, file pickers, clipboard calls
  and alerts. Reuse the current model and actors. Both interfaces must invoke
  the same policy, validation, persistence, cancellation and recovery logic.
- [ ] Define typed Swift read models and commands. Return stable object IDs,
  desired state, observed owner, remaining grant, readiness reason, evidence age,
  policy revision, capabilities and allowed actions. Exclude secrets and raw
  configuration. Mark missing evidence unknown. Never infer permissions in JavaScript.
- [ ] For mutations require a unique operation ID, target ID and expected
  revision or equivalent precondition. Bind retries to the same payload.
  Reject stale edits with the current state. Track accepted, in progress,
  completed, failed and uncertain outcomes. Reconcile durable changes after
  a restart before retrying. A browser refresh must never replay a mutation.
- [ ] Baseline renewal latency, missed renewals, CPU, memory, open sockets,
  disk and WAN traffic on the intended hardware. Define release thresholds
  before enabling the browser. Preserve monotonic expiry, restart quarantine,
  non-decreasing terms and persistence before grant acknowledgement.

**Exit test** — Race native and browser commands against the same disposable
service. A delayed Start cannot undo Stop. Dropping a response cannot create
two operations. Closing the window leaves the menu bar authority running.

### 1 · Keep the administration connection available

- [ ] Add an opt-in management listener bound to loopback. Give management
  a separately supervised route to its own HTTPS hostname. Support the existing
  outbound tunnel approach and a trusted reverse proxy. Keep the management
  path independent of client listener stop, service-route pause, client port
  changes and restore. Evaluate resource cost on the Mini. No automatic DNS,
  tunnel, login-item or power changes.
- [ ] Route the management hostname only to the management listener. Route
  the client hostname only to its existing endpoints. Reject unrecognised
  hosts, direct plaintext public access and untrusted forwarding information.
  Treat the TLS terminator and DNS account as trusted infrastructure.
  Even loopback requests require browser authentication.
- [ ] Keep browser work separately bounded, including sockets, body sizes,
  upload staging, authentication work, session memory and history queries.
  Begin with four concurrent normal requests, one heavy job and one visible
  dashboard refresh at a time per tab. Prefer small cached snapshots, pagination
  and conditional polling. Slow or stop polling in background tabs and back
  off under load. Never query DuckDB from browser handlers.
- [ ] Keep remote access disabled until phase 2 passes. Test the listener
  against isolated local fixtures. Design a local Swift command for status,
  initial setup, route repair, disabling management and resetting enrolment.
  Use local OS-authorised control of the running app. Never open a second
  authority database or expose a shell through the browser.

**Exit test** — Using a fixture management connection, stop and start the
client listener and pause its tunnel. Management stays reachable. When
management fails, service grants and renewals continue independently.

### 2 · Passkeys, recovery and the first dashboard

- [ ] Select a maintained WebAuthn verifier with a Swift API. Review its
  security history, licence, dependency cost and support for macOS 15 on
  both architectures. Pin it via XcodeGen. Keep app logic in Swift.
  Use Swift-rendered pages with locally bundled assets and a minimal
  browser bridge for the [Web Authentication API](https://developer.mozilla.org/en-US/docs/Web/API/Web_Authentication_API).
  Review how the browser bridge fits the repository's Swift-only convention
  before implementation. No external scripts, analytics or CDN.
- [ ] Implement the [access lifecycle](#access-and-recovery) and
  [browser safeguards](#browser-safeguards). Test the new implementation against every SEC-A-19 case. Enable only the read views first, behind explicit setup.
- [ ] Deliver Overview, service detail, readiness, lease and recovery state,
  monitors, locations, internet checks, incidents, activity and host health.
  Distinguish a stale page from an offline bot. Disable unsafe actions
  when evidence is stale. Always revalidate on the server.
- [ ] Deliver passkey management, last-used dates, active sessions, sign out
  here or everywhere, and security activity. Record changes and unexpected
  recovery events without sending a notification for every normal login.

**Exit test** — Set up remotely using SSH once. Sign in on phone and desktop,
add and test an independent backup, lose the first device, revoke it and
recover using the backup. Test host-only reset separately. No dashboard data
is available before authentication. No browser sign-in bypass exists.

### 3 · Run SwiftBot and other services remotely

- [ ] Deliver create, edit, remove, rename, service icons, lease settings,
  legacy migration controls, preferred instance, ordered priority, maintenance,
  automatic failover and per-service automatic return. Keep legacy advisory
  settings separate from enforced managed policy.
- [ ] Support **Invite SwiftBot**, **Create & Pair**, join, cancel, reject,
  replace and revoke. Show service, installation, verification digits and
  exactly what will sync, including approved bot credentials. Bind approval
  to the displayed request and transfer key. A pairing code never logs in
  to Ruru. Confirm replacement of an existing identity separately.
- [ ] Implement **Switch here**, **Stop Service** and **Start Service**
  with a live operation view. For a planned switch show destination checks,
  drain, final sync, receipt, release, new grant and observed readiness where
  the clients report them. If a step is unavailable, say so. The browser
  cannot grant ownership, force expiry or invent successful handover.
- [ ] Show Stopping until outstanding permission ends. Explain that the
  default SwiftBot grant can last five minutes. Keep Start explicit. If Ruru
  is disconnected, show the last observation and never queue offline writes.
- [ ] Include credential rotation, grace periods, node display names, known
  servers and coordination catalogue settings, approvals and allowed origins.
  Keep recordings and bot secrets on their existing hosts.

**Exit test** — Perform the first useful release scenario from a phone.
Repeat with a failed sync, dropped reply, stale second tab, a Mac quitting
and an authority restart. The service remains exclusive. The outcome is
visible from both the browser and native console.

### 4 · Monitor devices and handle incidents

- [ ] Deliver check creation, testing, editing, pausing, manual recheck,
  history, latency, availability, locations, heartbeat keys and removal.
  Include all supported native check types and a zero-service setup.
- [ ] Present Bonjour suggestions from the Ruru Mac and optional UniFi
  sites and clients. Save only explicit selections. Label the evidence
  source, site, freshness and unknown states. No claim of access to private
  AKL services from IVC. Use the [monitor safeguards](#browser-safeguards).
- [ ] Deliver incident details, acknowledgement, history, relevant corrective
  actions and searchable Activity. Preserve quiet hours, recovery options,
  reminders, service overrides, destination setup and test delivery for
  macOS, Discord and ntfy. Explain that macOS notifications appear on
  the host Mac. Keep the rule builder retired.
- [ ] Keep automatic failover and attention items visible. A successful
  operator-requested switch or Quit goes to Activity. A failed switch
  opens one actionable incident. Verify overlapping subscriptions and
  links that return to the intended page after a fresh passkey sign-in.

**Exit test** — Add an IVC device and an AKL heartbeat, select one UniFi client,
test a destination, acknowledge an incident and confirm recovery. Simulate
loss of UniFi access and loss of WAN separately. Do not report every
downstream client as failed when evidence is unavailable.

### 5 · Manage the Ruru host, connections and backups

- [ ] Deliver the setup assistant, listener start and pause, bind and port,
  startup behaviour, Dock preference, login-item request and actual status,
  diagnostics, version, update channel, checks and supported update actions.
  Report any macOS interaction required. Keep ShipHook responsible for
  distribution and Sparkle responsible for verified updates.
- [ ] Deliver service and management route setup, diagnostics, connection
  testing, pause, resume, credential replacement and hostname changes.
  Stage changes, verify a new authenticated connection and keep a timed
  rollback. Never remove the sole working management route implicitly.
- [ ] Deliver snapshots, bounded backup download and upload, validation,
  preview of changes, restore and legacy storage migration. Preserve current
  storage safeguards. Make backups exclude browser credentials, sessions,
  tokens and bot secrets. Never accept file paths supplied by browsers.
- [ ] For restore, require fresh passkey verification, confirmation that
  competing authorities and writers are stopped, a pre-restore archive,
  exclusive database ownership and term reconciliation. Keep management
  accessible in maintenance mode. Preserve the working management route
  and owner identity outside restored app settings. Keep affected services
  stopped through quarantine until explicitly started. Preserve damaged
  data for recovery and show a redacted failure report.
- [ ] Offer a controlled app restart only after proving independent relaunch
  and post-update health verification. A permanent Quit or disabling the
  last management path ends browser access. Explain that consequence and
  provide the host-side recovery procedure before confirmation.

**Exit test** — From a remote browser, pause the listener, repair a broken
client route, change its port, export a redacted report, take a backup and
restore a disposable service. Interrupt each operation and verify status or
rollback after reconnecting. Prove that restore cannot replace the web owner.

### 6 · Prove VNC-free operation and release progressively

- [ ] Run the [acceptance matrix](WEB_UI_ACCEPTANCE.md) on a phone and
  computer across separate networks. Test Safari on iPhone and Mac, a
  Chromium desktop browser and an independent security key. Verify keyboard
  and VoiceOver flows at phone, tablet and desktop widths.
- [ ] Run isolated Xcode tests, RuruClient conformance, the full fault suite,
  package validation and real-host comparison against phase 0. Exercise
  concurrent logins, slow connections, discovery and backup downloads during
  lease renewal and encrypted bot sync. No overlaps, post-deadline output,
  lost terms or web-induced renewal failures are acceptable.
- [ ] Verify a universal Release build, then test on the IVC Intel Mini
  running Sequoia and two compatible SwiftBot Macs. Use a disposable service
  before a live cutover. Keep access off by default for upgrades.
- [ ] Roll out read access first, then one managed service, monitoring and
  finally host maintenance. Keep a local disable switch that revokes browser
  sessions and removes only management access. Rehearse rollback without
  changing lease state, pairing identities or the bot-facing route.

**Exit test** — Complete the checklist without VNC, with the main window
closed, and repeat after app restart. Document any unavoidable host action,
measured lease impact and tested recovery steps before declaring parity.

## Access and recovery

1. **Enable once on the host.** Choose a stable management hostname. The
   native app or the local command opens one ten-minute enrolment
   window. Display a single-use invitation over that trusted channel. Enter
   it only on the configured HTTPS origin. Keep invitations out of URLs,
   access logs, analytics, referrers and notification links.
2. **Create the owner.** Tie the invitation to one browser transaction,
   exact origin, relying party ID, owner handle and registration challenge.
   Consume the invitation once when issuing the challenge. Never extend its
   ten-minute deadline. Whoever claims it can register a passkey. Commit the
   verified credential before reporting success and require a separate
   passkey assertion to open the first session. Use the same flow for admins
   invited by the owner through Users. Keep the previous origin's approval
   for an address migration.
3. **Add a backup.** From Settings, verify with an existing passkey, register
   another, label it and test a new sign-in. Recommend a separate provider
   or user-verifying hardware key. A phone and laptop may share a single
   [synced passkey](https://support.apple.com/en-us/102195). Show credentials
   and sessions separately. Warn about the impact of revoking a synced key.
4. **Recover after loss.** Sign in with the backup, end affected sessions,
   remove the lost credential and add a replacement. Block removal of the
   last usable credential through the browser. When all keys are lost,
   use the trusted host procedure to invalidate the credential generation,
   revoke every session, cancel pending registrations and enrol afresh. Record
   this action and notify configured destinations. Leave bot pairing, grants
   and desired service states untouched. A failed Keychain read, empty
   restore or corrupt record must never reopen registration.
5. **Change the hostname safely.** Use the exact management host as the
   WebAuthn relying party ID. Treat a different host as a migration. Require
   fresh verification at the old origin, bootstrap the new origin through
   an explicitly linked short-lived transaction and register a new passkey
   there. Confirm a new login before retiring the old route and sessions.
   If the old origin is already unavailable, recover through the host.
6. **Recover a stopped app.** Use existing host access to inspect status
   and relaunch in the correct user context. If no logged-in user session
   or unlocked Keychain is available, describe the required macOS action.
   The management listener survives a paused service. It still depends on
   the Mac having power and a working network. Enabling remote management must never silently enable
   SSH, automatic login or launch-at-login.

## Browser safeguards

These are the acceptance requirements. See the [local evidence and remaining
tests](WEB_UI_ACCEPTANCE.md) before exposing management.

| Area | Required behaviour |
| --- | --- |
| Passkeys | Require discoverable credentials and user verification at registration and authentication. Verify the exact configured origin, relying party ID hash, challenge, operation type, presence and verification flags, credential ID, stored opaque user handle and signature. Reject cross-origin use and unsupported algorithms. Apply the [WebAuthn registration and assertion procedures](https://www.w3.org/TR/webauthn-3/#sctn-rp-operations), including guidance on counters for synced credentials. |
| Challenges | Generate cryptographically random challenges, consume once and expire after two minutes. Bind each to the browser and purpose. Cancel stale flows on restart, recovery and credential changes. Bound memory and attempts per client and globally. Reserve capacity for signed-in operations and recovery. |
| Sessions | Keep revocable server-side sessions in memory. Store only an opaque, rotated identifier in a Secure, HttpOnly, SameSite=Strict, host-only `__Host-` cookie with Path=/ and no Domain. Start with 30 minutes idle and 12 hours absolute. Refreshes and background polling cannot extend idle life. Revoke on logout, credential removal, reset or restart. Follow [OWASP session guidance](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html). |
| Writes | Reject unexpected Host and Origin values, cross-origin API use, unsafe content types and missing session-bound anti-forgery tokens. No mutation via GET. Check permission, capability, revision and safety conditions for every action on the server. Follow [OWASP CSRF guidance](https://cheatsheetseries.owasp.org/cheatsheets/Cross-Site_Request_Forgery_Prevention_Cheat_Sheet.html). |
| Fresh passkey check | Require a new assertion bound to the exact action, target, revision and proposed change for granting credential access, replacing or revoking identities, service-wide Stop, removing a service, rotating secrets, changing access or security settings, backup export, restore, app updates and authority-wide interruption. The approval is single-use and expires after two minutes. For ordinary switches show the destination and impact, then confirm. |
| Secrets and logs | Use Keychain for host secrets. Accept replacement values through write-only forms. Give compatible clients one-time pairing. When a legacy client or heartbeat needs a new token, reveal it once after fresh verification and offer replacement if lost. Never display stored keys or SwiftBot credentials. Exclude request bodies, cookies, codes, raw endpoints with secrets and file contents from logs, exports and status models. |
| Rendering | Escape untrusted names, device reports, URLs and history. Use a restrictive content security policy, no framing, no third-party code, no caching of protected pages, no secrets in browser storage and no external navigation without a reviewed destination. Authenticated notification links must contain only a local destination and require a session. |
| Monitoring | Retain the current [remote target restrictions](../Sources/WitnessKit/Monitoring.swift) until replacement checks are proven. Test and Save use identical validation. Validate all resolved addresses and the actual connection, constrain ports and protocols, reject redirects and sensitive destinations, and limit bytes and time. Support local devices through scoped, explicitly approved LAN ranges or individually validated discovery records. Never allow arbitrary access to the Ruru host, metadata services, management ports or unrestricted proxying. Use fixed vendor endpoints for UniFi. Follow [OWASP SSRF controls](https://cheatsheetseries.owasp.org/cheatsheets/Server_Side_Request_Forgery_Prevention_Cheat_Sheet.html). |
| Audit | Record time, operator, credential reference, target, requested change, operation ID and result in bounded history. Keep observed client events separate from operator actions. Redact secrets. Account for rejected actions, partial failures and rollbacks. |

### Mandatory authentication regression tests

Use the historical [SEC-A-19 findings](SECURITY_AND_FAILOVER_AUDIT.md)
as test requirements before exposing any new browser route.
Exercise two simultaneous first-owner enrolments, a cancelled or substituted
invitation, mismatched user handles, replay, absent user verification, wrong
origin or host, forged proxy identity, loopback access, cookie scope, idle
expiry despite polling and exhausted pre-authentication capacity. Verify that
a corrupt credential store locks browser access while guarding continues.

### Historical scope

This plan supersedes the 22 October 2026 deferral for planning purposes.
The retired browser code is gone. This plan leaves browser access disabled
and makes no changes to the running installation. The [earlier managed-service
plan](RURU_SWIFTBOT_PLAN.md) and its release gates remain in force.
