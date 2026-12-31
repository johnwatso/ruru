# Ruru remote management checklist

Use with the [passkey-only WebUI plan](WEB_UI.md). Remote checks are **pending**.
Mark a row complete only after performing the task remotely and confirming
the outcome independently. Test on a phone and desktop with Ruru's native
window closed and no VNC session. Use disposable credentials, services and
backups. Record the build pair, host OS, browser, result and evidence.

## Adaptive console · 31 December 2026 · Local only

On Apple M1 and macOS 27.2.1 the development build passed 470 WitnessKit tests
and 28 RuruClient tests. See the [fixture guide](WEB_UI_FIXTURES.md) and
[console guide](WEB_UI_OPERATIONS.md). The examples below contain synthetic data.

| What to inspect | Captures |
| --- | --- |
| Priorities across services | [Overview in light mode](Audit/2026-12/adaptive/Overview.png) |
| One reconnecting application | [Service in dark mode](Audit/2026-12/adaptive/Service.png) |
| Phone layout | [Stale reports](Audit/2026-12/adaptive/Stale.png) · [Name editor](Audit/2026-12/adaptive/Rename.png) |

- Chromium and WebKit each passed 848 render checks across 53 views, eight
  viewport sizes and two appearances. The set includes 20 installations
  and seven comparisons. Browser tests exercised selection, navigation,
  focus, disclosure controls, stale output, history, direct links and reload.
- A virtual passkey on an isolated listener exercised enrollment, sign-in,
  renaming Owner to Taylor, cancellation, step-up verification, persistence on
  reload, loss of connectivity, a test stop, backup and logout. The fixture
  recorded 131 renewals during the browser exercise and 27 verified transfers.
  No production credentials or external messages were involved.
- The accessibility scan reported no violations on 212 renders. Automated
  contrast checks were inconclusive on 108. The smallest separately measured
  navigation text ratio was 4.828 to 1. Review other translucent combinations,
  physical touch input and VoiceOver manually before claiming conformance.
- For the 32-service and 32-monitor fixture, Overview rendered in a median
  17.32 ms elapsed and 16.66 ms thread CPU time over ten Debug samples.
  The HTML measured 32,493 bytes. The entire monitor list reached 250,918
  bytes. Remeasure on the target Intel host with production-like histories.
  These local observations do not establish a latency target or remote acceptance.

## Ruru 2.2 · 18 December 2026 · Local only

All examples use synthetic data in the development build on macOS 27.2.1 with Xcode 27. See the [resilience guide](RESILIENCE.md) for evidence limits.

| Area | Captures |
| --- | --- |
| Dashboard | [Overview](Audit/2026-12/webui-2.2/Overview-1440-light.png) · [Observation](Audit/2026-12/webui-2.2/Observation-430-dark.png) |
| Recovery | [Ready](Audit/2026-12/webui-2.2/Readiness-1440-dark.png) · [Degraded standby](Audit/2026-12/webui-2.2/Unavailable-375-light.png) · [History](Audit/2026-12/webui-2.2/Recovery-768-dark.png) |
| Notifications | [Plan](Audit/2026-12/webui-2.2/Maintenance-375-light.png) · [Active window](Audit/2026-12/webui-2.2/Scheduled-430-dark.png) · [Escalation](Audit/2026-12/webui-2.2/Escalation-768-light.png) |
| Native SwiftUI test host | [Light](Audit/2026-12/webui-2.2/Native-light.png) · [Dark](Audit/2026-12/webui-2.2/Native-dark.png) |

- Xcode passed 407 WitnessKit and 23 RuruClient tests with zero failures or skips. Two earlier runs hit an address-in-use race in the same-process listener restart test. The harness now waits up to three seconds for the loopback socket to be released before recreating the host. All original assertions passed in the full run and five additional repetitions. Production socket handling is unchanged.
- Chromium and WebKit passed the interaction suite and 840 layout checks across 35 screens and states, both appearances and widths of 375, 430, 768, 1024, 1440 and 1920 CSS pixels. The 140 Chromium axe scans at 375 and 1440 found no violations of the selected WCAG A and AA rules. This covers automated checks only. Visual review included phone observation focus, long names, stale and restricted views, dashboard density, topology, maintenance and escalation. Adjusted cancellation spacing and native result alignment before recapture.
- The isolated loopback run passed virtual CTAP2 registration and sign-in, readiness inspection, disconnect with expired evidence and disabled controls, reconnect, passkey step-up, Stop, backup and sign-out. The rehearsal verified 24 transfers and 116 concurrent renewals during the browser session. These local counts do not predict field performance.
- Regression coverage includes the original lease and identity tests, grant preservation during assessment, multiple candidates, loss and restoration, inconclusive evidence, restart deduplication, and the scope and step-up requirements for notification windows. No changes to WitnessKit lease logic or the RuruClient protocol.
- The shared readiness and history views and active monitor policy label were rendered with SwiftUI ImageRenderer. Native captures are component tests in an unhosted test target. They do not establish full application launch, native editing or distribution readiness.
- The browser assets total 49,756 bytes before compression. The sample Overview response was 31,105 bytes. The synthetic 44-service, 48-monitor stress case produced 25,667 bytes of Overview and 173,518 bytes of Monitors HTML. The stress fixture exceeds the production monitor scheduler limit of 32. No new script, runtime dependency, transport, background probe or chart package is required.
- The universal Release build passed with debug symbols and indexing disabled to limit temporary disk usage. Verified the macOS 15.0 minimum, both arm64 and x86_64 in all ten binaries, local signature integrity, the cloudflared digest and Sparkle configuration. The app is ad hoc signed without a team. Library validation blocks launch. Physical Safari, hardware passkeys, VoiceOver, Intel Sequoia runtime, real notification delivery and two-site failover remain unverified.

## WebUI 2.1 · 18 December 2026 · Local only

The review used synthetic data on macOS 27.2.1 with Xcode 27. The [operator guide](WEB_UI_OPERATIONS.md)
explains the status rules, reporting limits, response change and reproduction commands.

| Screen | Local browser evidence |
| --- | --- |
| Overview | [2.0](Audit/2026-12/webui-2/overview-after.png) · [2.1](Audit/2026-12/webui-2.1/Overview-1440-light.png) |
| Failover topology | [2.0](Audit/2026-12/webui-2/service.png) · [2.1](Audit/2026-12/webui-2.1/Services-1440-dark.png) · [Multiple standbys](Audit/2026-12/webui-2.1/Standbys-768-light.png) |
| Node and control | [Phone detail](Audit/2026-12/webui-2.1/Node-375-light.png) · [Handover review](Audit/2026-12/webui-2.1/Handover-375-light.png) |
| Observations | [History](Audit/2026-12/webui-2.1/Availability-430-dark.png) · [Activity](Audit/2026-12/webui-2.1/Activity-1024-dark.png) |

- Debug and universal Release builds passed. The app declares macOS 15.0. Deep strict signature verification and `Scripts/validate_release.swift` passed, including arm64 and x86_64 slices, the cloudflared digest and Sparkle preflight. The local Release is ad hoc signed. Library validation blocks launch without a signing team. Browser tests used the isolated development build.
- Xcode ran 400 WitnessKit and 23 RuruClient tests with no failures. The 28 view scenarios include application degradation on either node, absent or stale reports, multiple eligible standbys, switch timeout, expired grants, partial coverage and a 44-service, 48-monitor installation.
- The passkey test rejected a history command without CSRF and checked the authenticated aggregate response. Existing role, scope, identity, request replay, grant fencing, term, restart quarantine and failover eligibility tests passed.
- A separate virtual CTAP2 run used the real loopback listener. It enrolled and signed in, disconnected for 16 seconds, verified protection was hidden and Stop blocked, then reconnected and stopped the disposable service after confirmation and a fresh passkey. Backup, sign-out and renewal refusal passed. An independent loopback workload verified 28 transfers. Its 136 concurrent browser-period renewals had a 34 ms p95 on this development machine. This is not an Intel deployment benchmark.
- Chromium and WebKit each checked 22 page or interaction states in light and dark appearances at 375, 430, 768, 1024, 1440 and 1920 pixels. All 528 combinations passed the overflow checks. Manual review caught the topology remaining above an open detail and a global SVG size overriding the history segment proportions. Both were corrected and covered with browser assertions.
- Interaction checks include node Back and Forward, keyboard entry and cancellation, filtered lists, changed Mac permissions, stale evidence during confirmation, refused and accepted but unconfirmed switches, and 150% text with long names. Axe found no violations in 88 Chromium scans at phone and desktop widths using the WCAG 2 A, 2 AA, 2.1 AA and 2.2 AA tags. Automated checks cannot certify accessibility.
- Combined embedded CSS and JavaScript grew from 36,547 to 45,835 bytes before compression. The fixture Overview HTML was 23,749 bytes. The larger installation produced 46,959 bytes for Overview and 106,108 bytes for Monitors. The six-row dashboard cap limits chart work. Historical aggregation runs only on demand.
- Still open are physical phones, Safari with hardware passkeys, assistive technology, Intel Sequoia operation and the full remote two-site drill. No production infrastructure was contacted for this rehearsal.

## WebUI 2.0 · 18 December 2026 · Local only

[Health rules, component inventory and reproduction steps](WEB_UI_OPERATIONS.md)

This review uses synthetic services and observations in a development build
on macOS 27.2.1 with Xcode 27. The screenshots show fixture data. The local
rehearsal used a temporary database, a disposable invitation and the real
loopback management listener. It did not connect to a deployment.

- Debug and Release builds passed. The Release app and its embedded frameworks contain x86_64 and arm64.
  The app declares macOS 15.0 and passed deep strict signature verification.
- Xcode passed 400 WitnessKit and 23 RuruClient tests. Coverage includes
  passkey expiry, service scope, stale Start refusal, monitor permissions,
  node identity, lease fencing, restart quarantine and standby eligibility.
  The test-only view export exercises 17 scenarios.
- The virtual CTAP2 rehearsal registered an owner, signed in separately,
  lost connectivity for 16 seconds and suppressed the protection claim and
  Stop command. After reconnecting, it confirmed Stop with a fresh passkey,
  observed Stopping, downloaded a test backup and signed out. The store
  refused renewal. A separate workload verified 27 transfers during the run.
- Chromium and WebKit each passed 216 layout checks across 18 destinations,
  both appearances and widths of 375, 430, 768, 1024, 1440 and 1920 pixels.
  The three-node fixture also passed landscape and 150% text checks.
  Axe reported no violations in 72 Chromium scans of the phone and desktop
  views using the WCAG 2 A, 2 AA, 2.1 AA and 2.2 AA tags.
- The browser checks cover narrow navigation, keyboard entry and dismissal,
  search, sorting, incident history, appearance, draft preservation, scope
  restrictions including a policy change during editing, failed commands,
  retry and lease freshness.
- Physical iPhone and iPad Safari, Android devices, Firefox, Edge, VoiceOver,
  hardware passkeys, Intel Sequoia and real two-site recovery remain open.
  Browser automation alone cannot establish WCAG conformance.

| View | Development evidence |
| --- | --- |
| Overview | [Before](Audit/2026-12/webui-2/overview-before.png) · [After](Audit/2026-12/webui-2/overview-after.png) |
| Service relationships | [Protected](Audit/2026-12/webui-2/service.png) · [Limited redundancy](Audit/2026-12/webui-2/single.png) · [Handover requested](Audit/2026-12/webui-2/switching.png) |
| Monitoring | [Phone](Audit/2026-12/webui-2/monitors.png) |

## Local development evidence · 16 December 2026

[Browser captures and test record](Audit/2026-12/webui-local/README.md) ·
[Operation and recovery guide](REMOTE_ACCESS.md)

| Phase | In the development build | Still to verify |
| --- | --- | --- |
| 0 | Swift service views, command IDs and revisions, native model operations, bounded activity history and stale Start refusal | Intel resource baseline, interrupted operations and reconciliation across restart |
| 1 | Dedicated loopback server, strict routing, trusted host commands and staged hostname change | Independent HTTPS route, live rollback and client-route interruption |
| 2 | Single-use ten-minute invitations, Users, separate owner and admin passkeys, scoped sessions, revocation, Audit Log and host reset | Two browsers with physical keys, simultaneous edits, Keychain, Safari, recovery and revocation during a pending operation |
| 3 | Pairing, service configuration, priority, handover, failback, Stop and Start | Real SwiftBot sync, handover and restart across AKL and IVC |
| 4 | Monitoring, selected discovery, incidents, destinations, optional links and history | Local Network consent, UniFi, delivery and private-site observations |
| 5 | Listener and client route controls, startup, update checks, diagnostics, snapshots, bounded backup and restore | Real macOS approvals, interrupted backup and restore, independent relaunch before unattended updates |
| 6 | Read-only, one-service, monitoring and full host rollout settings. Local tests with disposable credentials | Physical devices, accessibility, combined load and the complete remote drill below |

## Can I operate everything I need?

| Phase | Browser task | Evidence required |
| --- | --- | --- |
| 1 | Enable, inspect and disable management from an existing trusted host session | Client listener, lease terms, pairing and renewals remain unchanged. A disabled console serves no private content. |
| 2 | Register the owner, verify a backup passkey and sign in from another network | No password, account lookup, proxy identity or bot token opens a session. Restart cancels incomplete enrolment. |
| 2 | Rename and revoke a passkey, review active sessions and sign out everywhere | Revocation closes associated sessions. Idle expiry works with a dashboard open. A replacement key works before the old one is removed. |
| 2 | Review Overview, host health, incident count, ownership, readiness, deadlines, node contact and updates | Browser and native evidence agree. Stale, unknown, recovering, waiting, stopped and healthy are distinguishable. |
| 3 | Create a custom service, edit name, icon and duration, then remove it | No cross-service changes. Compatibility checks and removal warnings match native behaviour. Reusing a name never restores old access. |
| 3 | Invite SwiftBot to create a service, approve AKL and join IVC | Compare verification digits on both screens. Observe one owner and a verified passive standby. Expired, cancelled or reused invitations fail safely. |
| 3 | Reject, replace or revoke an installation, rename or hide a known server | A hidden device can report again. A revoked one cannot. A failed replacement keeps the prior approved identity intact. |
| 3 | Inspect connection details, require sessions, retire shared access, rotate service and installation keys, end grace | No stored token appears in page data. Use individual pairing or a one-time replacement. Existing clients have a migration path. |
| 3 | Reorder priority, choose automatic takeover and automatic return, enter and leave maintenance | Ineligible instances cannot acquire. An ordinary priority edit keeps the healthy owner. Confirm return timing with the feature on and off. |
| 3 | Switch owner, then interrupt a second switch | One grant at a time. A failed transfer has an actionable outcome. A cancelled browser tab never cancels lease enforcement. |
| 3 | Stop a service, restart Ruru, then start it explicitly | No new grants or renewals while stopped. Display any remaining permission. Other services continue. |
| 3 | Approve or reject resource sharing, configure allowed origins and inspect catalogue locations | Service scope is enforced. Reviewed links go only to allowed destinations. Ruru never exposes recording media or bot secrets. |
| 4 | Create, test, edit, check now, pause, resume and remove monitors | Cover website, application, certificate, TCP, DNS, Internet and heartbeat checks. Verify history, response trends, thresholds, availability and locations. |
| 4 | Discover local services and UniFi clients, replace integration access and issue a heartbeat key | Save selected devices only. Distinguish client presence, private-service reachability and missing evidence. Replaced heartbeat keys stop working. |
| 4 | Acknowledge a problem, review remediation and verify recovery | Reminders stop. Acknowledgement alone never marks a check healthy. Activity remains searchable by service, instance and action. |
| 4 | Configure notifications, quiet hours, overrides, reminders and recoveries | Test macOS, Discord and ntfy. Automatic failover alerts once. A successful manual handover stays in Activity. A failed one needs attention. |
| 5 | Pause and restart the client listener, change port or binding, test and repair the client route | The management address remains accessible. Show affected clients and renewal impact before committing. |
| 5 | Set up, test, pause, resume and replace HTTPS routes and credentials | Demonstrate connection testing, staged migration, rollback and sign-in at a new management hostname. Explain last-route shutdown explicitly. |
| 5 | Run setup, inspect version, change startup behaviour and request login registration | Show actual macOS state and pending OS approval. Never report an unapproved change as active. Exclude Debug-only controls from Release. |
| 5 | Snapshot now, export, validate and restore with or without settings, rehearse legacy storage replacement | Restore preserves management access, current credentials and term safety. Confirm required repairs, archive and quarantine in the browser. |
| 5 | Download a redacted diagnostic report and inspect delivery and transport errors | No secrets, request bodies, unfiltered paths or raw errors in the export. No Finder or host file picker required. |
| 5 | Change channel and update preferences, check, install if supported and reconnect | Only verified app updates. Prove relaunch before offering unattended installation. Record when macOS requires local approval. |

## What if access fails?

| Failure | Expected recovery without VNC |
| --- | --- |
| One device lost | Sign in with an independent passkey, end sessions, revoke the affected credential and test the replacement. |
| All passkeys lost or the credential store damaged | Use trusted host access for an explicit reset. A fresh browser passkey remains compulsory. No network request can trigger first-owner mode. |
| Management route change fails | Retain or roll back to the previous working route. If both routes are lost, repair using existing host access. |
| Client listener stopped or lease database unavailable | Management stays available in a restricted recovery view. No silent database replacement or permission to start a competing authority. |
| Ruru process is gone | Use the tested host relaunch path. Verify one process and one database lock. A brand-new process respects restart quarantine. |
| Mac is offline, locked before user login or awaiting an OS-only approval | Explain which independent host, network or physical action is needed. A browser cannot operate a host it cannot reach. |

## Release evidence

- [ ] All SEC-A-19 regression cases, session expiry, passkey recovery, command
  replay, stale revisions, unsafe monitoring destinations, scoped uploads and
  redaction checks pass with isolated storage.
- [ ] Safari on iPhone and macOS, Chromium desktop and an independent backup
  authenticator complete the required journeys. Include 390-pixel phone width,
  tablet, desktop, dark appearance, text enlargement, keyboard and VoiceOver.
- [ ] Compare idle and loaded results with management disabled and enabled.
  Record renewal latency percentiles, renewal failures, CPU, peak memory,
  disk, sockets and network use. Verify the phase 0 budgets on Intel.
- [ ] Xcode Debug tests, RuruClient conformance, full fault drills and universal
  Release validation pass. Complete the [two-site managed service rehearsal](Audit/2026-12/managed-preview/README.md#two-site-acceptance-record)
  through the WebUI. Rehearse independent management rollback.
- [ ] Update the operating runbook, security remediation record, release notes
  and roadmap with evidence, unresolved limitations and any host-only actions.
