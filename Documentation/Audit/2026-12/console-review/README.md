# Ruru review · 16 December 2026

> **Follow-up on 16 December.** The findings below describe the original audit.
> The four reproductions now have fixes in the working tree. The current checks are
> [LeaseRecoveryTests](../../../../Tests/WitnessKitTests/LeaseRecoveryTests.swift) and
> [FailoverProtectionTests](../../../../Tests/WitnessKitTests/FailoverProtectionTests.swift).
> The two Swift files here preserve the original reproductions against the earlier code.
> See the [roadmap](../../../ROADMAP.md) for validation and remaining release work.

**Hold the next authority release for two recovery fixes and correct the false failover alerts.** Keep the native console and its familiar layout. Make the first screen answer three questions immediately. Who owns each service? Is there evidence a standby is ready? What needs my attention? Carry those answers into a small, passkey-only browser view after the authority and client have been validated together.

## What I checked

I reviewed the working tree based on `1bf3304`, including the uncommitted 0.2.1 changes. The app still identifies itself as 0.2.0 build 2026121314. The [earlier remediation report](../../../REMEDIATION_REPORT_0.2.1.md) describes a separate run. Its chaos results were not rerun here.

| Check | Result |
| --- | --- |
| Xcode 27.0, macOS 27.2.1, Apple silicon | Fresh Debug build passed. The existing DerivedData had a stale Sparkle module and a DuckDB signing artifact. |
| Ruru scheme | 345 WitnessKit and 23 RuruClient tests passed. Sparkle preflight passed with 2.10.1. |
| Additional checks | Both [recovery checks](RecoveryChecks.swift) and both [failover checks](FailoverChecks.swift) failed in a separate XCTest target. The recovery results repeated, including restore to a clean directory. The checks use temporary storage and the Debug framework. They are outside the normal suite. |
| Console | Inspected all seven sidebar pages, service details and Edit, General and Backup preferences, including accessibility labels. Used the built app's isolated 1305 × 850 previews in light and dark appearance. Also used a temporary 900 × 640 dark preview target with the window size adjusted, linked to the built frameworks. |
| Deployment | Read-only SSH inspection of the Intel Macmini6,1 with 16 GB RAM on macOS 15.8. Installed Ruru 0.2.0 build 2026121314 ran for about 56 hours and returned HTTP 200, ready, on loopback. The managed listener correctly used loopback. No unreleased code ran there. |

No production database, pairing, Keychain, notification delivery, power setting, login item or tunnel was changed. No signed universal Release or Intel run of the working tree, real power failure, full VoiceOver session, live failover or browser authentication was verified here. All findings below concern the reviewed source or fixtures unless specified.

## What the Mini tells us

There is **one configured SwiftBot service** with a 300-second lease, a preferred primary, coordination enabled and zero monitoring targets. Fourteen snapshot files were present. The latest snapshot covered two clusters, with just one distinct historical owner per cluster. Retained history can outlive removal. It cannot establish the number of current servers or whether a standby is ready. The health response does not establish these facts either. Later SSH connections timed out, so current coverage and continued reachability remain unverified.

The running process showed about 372 MiB resident memory. Its cumulative CPU time over its reported lifetime was roughly 38% of one logical core on average. That warrants a profile on this hardware before adding another polling surface. It is not a measurement of idle CPU or evidence of a specific bottleneck. First compare the one-second history queries in [snapshot](../../../../Sources/WitnessKit/LeaseStore.swift#L471) against a cached history refreshed on changes. Keep authoritative expiry and alert evaluation independent of UI refresh frequency.

## Rethink Guarding around the service

The live Mini has one guarded service. For a setup like this, open **Guarding** directly on SwiftBot with an obvious service switcher and Add Service. Keep the multi-service list for larger installations. The service page should answer the operator's questions in this order.

| Area | Proposed behaviour |
| --- | --- |
| Ownership | Lead with the current owner, last observed renewal, remaining grant and whether the authority can accept renewals. Keep term and stable IDs available in details. Show “Preferred primary” as an advisory setting, separately from actual ownership. |
| Failover | Show the number of **other** servers reporting standby and ready, how recent that evidence is and any reason they are unavailable. Label missing evidence “Readiness unknown”. Show the last successful failover drill separately. |
| Servers | One row per stable node ID. Show a readable name, access state, observed role, last contact, application readiness and lease protocol. Group historical-only nodes separately. Pairing, current contact, holding a lease and readiness are independent facts. |
| Pair a server | Make this the primary action. Open the existing one-time invite directly. Move raw credentials and rotation into Advanced. Keep Remove and Revoke away from the primary action. |
| Recent changes | Show last transfer, duplicate instance, lost contact and readiness changes in one timeline. Put resource sharing, policy and diagnostics below it. |

### What pairing should feel like

1. Choose the service once. Ruru creates an expiring single-use invitation containing the address and code. The existing format and local approval can stay.
2. Paste it in the participating app. Both sides show the service, server name and a matching short identifier. Offer the full ID for checking. Replacing a paired ID is a separate, explicit decision.
3. Show progress through **Waiting for request → Review server → Approved → Connected**. Approval alone means a credential has been issued. Wait for authenticated contact to show Connected. Give expired, cancelled and rejected requests distinct retry paths.
4. For a backup, finish with a separate readiness check. Explain whether a fresh report says it can take over, what is missing, and whether it uses the supported session protocol. Never require a live ownership transfer to finish pairing. A protocol that has yet to be observed remains unknown.
5. For a new installation of compatible clients, prefer per-node access. Preserve legacy compatibility during upgrades. Prompt to retire the shared token only after verifying all participants. Revocation copy must say that future requests stop, and existing permission can last until the recorded deadline. The [current dialog](../../../../Sources/Ruru/WitnessGuardingViews.swift#L906) promises an immediate stop.

### What an operator can expect

| Event | What Ruru should explain |
| --- | --- |
| Owner stops unexpectedly | With the Mini's 300-second lease, the remaining grant may be nearly five minutes. Show the earliest time a competing acquisition can succeed **if no renewal arrives**. Actual takeover also requires a ready client, connectivity and a successful acquisition. |
| Ruru or its route goes offline | A compliant owner can use its last confirmed permission until its own deadline. No standby can obtain a fresh grant through an unavailable authority. Show the last observation time and mark stale state unknown. |
| Planned handover | The client stops and drains work before releasing. A successor acquires a new term before starting. A preferred primary can guide a compatible client's coordinated return. Avoid an unconditional “force primary” control. |
| Standby becomes owner | Show “Ownership transferred” separately from “Standby coverage restored”. Wait for another fresh, ready standby to establish coverage. |
| Ruru restarts | Distinguish legacy quarantine, eligible same-session resumption on the new protocol, and restore quarantine. A process restart and a listener pause have different effects. |

Keep the five-minute setting until two-server drills measure output overlap, downtime and tolerance for brief route failures. Compare the existing value with a shorter candidate in an isolated environment. A faster takeover also reduces the time an owner can tolerate Ruru being unreachable. Choose the trade-off using measured interruption times. Record renewal latency and CPU with the native window closed and open. Do not turn these drills into automatic live transfers.

## Before the next release

### 1. Preserve the restart wait when a release fails · reproduced

The test used a fixed clock and two services. It forced a database failure during name cleanup after staging a release. The release returned 503. The first service still had 30 seconds of permission. After the second service acquired and the store reopened, the first service had **0 seconds of restart quarantine**, with 30 expected. The test demonstrates a missing safety interval. It did not observe two clients producing output.

In [LeaseStore.swift](../../../../Sources/WitnessKit/LeaseStore.swift#L297), `apply` clears `epochExpiry` and records session completion before the transaction commits. A rollback restores the database but leaves those changes in memory. A [later high-water write](../../../../Sources/WitnessKit/LeaseStore.swift#L418) can consequently mark the other service as finished.

Stage the in-memory expiry and ended-session changes and publish them after commit. Keep the durable term reservation before acknowledgement. Cover release, renewal, session resumption, rollback and writes by another service. A failed release must preserve the full restart wait, while a committed release must keep the existing fast handover.

### 2. Preserve every recorded term in portable backups · reproduced

A simulated missing lease row left the separate high-water record intact. The store still knew term 1. The exported snapshot omitted that service. Restoring it to a fresh directory produced **no term and no quarantine** for that service. The expected results were term 1,000,001 and a 300-second wait. Same-machine restore with an intact local record has an additional source of terms.

[makeSnapshot](../../../../Sources/WitnessKit/LeaseStore.swift#L553) iterates only database rows. [checkpointedTerms](../../../../Sources/WitnessKit/LeaseStore.swift#L596) already merges both sources. Use that union for export, including an ownerless row for any service known only to the record. Verify automatic snapshots and exports on a clean destination. Bound history separately from terms so retired services cannot exhaust the backup's active-service history allowance.

### 3. Stop announcing protection without a standby · reproduced

Both checks began with one ready standby, then degraded it and confirmed an impairment. In one check the same server next reported active and ready. In the other, the service lost its owner while the standby remained degraded. **Both produced a protection-restored alert.** These were local detector results. No notification was sent and no live incident is inferred.

[OperationalAlertMonitor](../../../../Sources/Ruru/RuruAlerts.swift#L330) remembers a previous standby role even after promotion. Its [recovery branch](../../../../Sources/Ruru/RuruAlerts.swift#L380) treats the end of an impairment condition as proof of a healthy standby. [The caller](../../../../Sources/Ruru/WitnessAppModel.swift#L2196) supplies only a set of owned clusters, so the detector cannot exclude the current owner by ID.

Pass the current owner ID per service. Use historical readiness to recognise a loss, and require fresh standby role and readiness from a distinct non-owner to claim recovery. Treat missing evidence as inconclusive in both the detector and the rule engine. Keep this observational. It must never confer or deny a lease.

### 4. Close the service lifecycle gaps · source review

- **Removal and re-addition.** [Removal](../../../../Sources/Ruru/WitnessAppModel.swift#L1084) leaves the previous shared credential's grace record keyed by cluster and ignores failures persisting paired-node removal. [Credential assembly](../../../../Sources/Ruru/WitnessAppModel.swift#L1030) consults these records by cluster. Scope them to the stable service ID, invalidate the old generation durably and fail closed on incomplete removal. Test removal during rotation, re-addition, persistence failure and relaunch with fake storage.
- **Restore.** [Restoring settings](../../../../Sources/Ruru/WitnessAppModel.swift#L1278) replaces the saved monitor list without reconfiguring the running monitor engine and discards alert-rule restore errors. Reconcile live targets and destinations, report partial restore explicitly and leave the authority stopped. Test that removed targets stop being checked and new ones appear immediately.
- **SwiftBot compatibility.** The adjacent SwiftBot checkout pins Ruru at `574cb551` in `project.yml`. That revision's lease request lacks session fields. Its `AppModel+MeshRecovery.swift` also permits output beyond expiry when “Stay as Primary” is selected. Verify the installed clients separately. Upgrade and pair each server, verify session use and stopping at expiry, then require sessions and disable the shared token. Test two servers through loss of contact, restart and handback with actual output observations. Enabling strict mode first could strand older clients.

## GUI audit

**Keep** the native sidebar, clear owner name and countdown, text alongside status colour, separate contact and ownership labels, and the distinction between open and unverified incidents. The accessibility tree exposed the lease term and time together. The main usability problems are missing information and inconsistent state.

| Priority | Evidence and operator impact | Recommended change |
| --- | --- | --- |
| High | [Activity](../../../../Sources/Ruru/WitnessDashboard.swift#L327) with 11 participant events and 5 ownership events put Ownership History below the visible window. Scrolling the participant rows did nothing. Filtering for “acquired” revealed three records. | Keep search fixed above a single scrolling timeline. Filter by source and service. Include monitoring and alerts so Overview → View All retains the events just shown. Expose the difference between 64 displayed and 256 retained per service. |
| High | The [compact feed](../../../../Sources/Ruru/WitnessActivityFeed.swift#L23) and [history](../../../../Sources/Ruru/WitnessDashboard.swift#L427) label every action except Acquired as a release. Resumed and DuplicateInstance are both emitted by the store. | Share one action formatter across all screens. Say “Ownership resumed” and “Duplicate instance refused”. Keep unknown actions neutral. Test titles, search and accessibility text. |
| High | [One global recovery flag](../../../../Sources/Ruru/WitnessAppModel.swift#L744) drives every service badge and [clears ownership alert tracking](../../../../Sources/Ruru/RuruAlerts.swift#L716) during another service's quarantine. The [authority card](../../../../Sources/Ruru/WitnessOverview.swift#L80) can also say normal without consulting the write health used by /health. | Supply per-service recovery times, configured-service scope, storage readiness and observation age in one shared status model. Preserve alerts for the services already running. Show a mixed state such as “1 recovering · 2 serving”. Test an early session resumption alongside a longer legacy wait and a failed write with readable storage. |
| High | The [menu bar](../../../../Sources/Ruru/RuruApp.swift#L143) stops the service immediately. Overview requests confirmation. The menu is a primary control when the window is closed. | Use the same confirmation in both places. Explain the effect on renewals, show affected services, and make Cancel the safe default. |
| Medium | At 900 × 640 the two rows of summary cards push every actual service below the fold. The Guarding detail puts resource sharing above ownership. | Put ownership and standby readiness first. Use a compact summary strip at small sizes. Move optional sharing beneath the servers. Keep the detail screen's current separation of lease and contact. |
| Medium | The [rule list](../../../../Sources/Ruru/WitnessAlertsViews.swift#L196) truncates names even at 1305 points. At 900 points [monitor rows](../../../../Sources/Ruru/WitnessMonitoringViews.swift#L146) cut the failure text while keeping the full history strip. | Allow two-line rule titles, shorten the strip before truncating the failure, and label counts as active, paused or total. Derive incident counts from incidents and failed checks from checks. |
| Medium | [Edit Service](../../../../Sources/Ruru/WitnessGuardingViews.swift#L503) lists only protocols observed since launch. Unnamed servers can look identical. [Connection Details](../../../../Sources/Ruru/WitnessSettingsViews.swift#L386) still offers shared-token copy based on credential presence when shared access is off. | Display each known server's name, short stable ID, pairing and protocol state, including “unknown”. Preview which servers lose access before saving. Hide disabled-token actions and make the inclusion of a secret explicit before copying. |
| Low | The dark alert preview displays two indistinguishable Media Library rows. Its [fixture](../../../../Sources/Ruru/WitnessAppModel.swift#L405) reuses Build Server's metadata ID. Production validation rejects duplicate IDs. | Give fixtures unique IDs and test two valid same-name services. Show cluster identifiers when names collide, including in accessibility labels. |

## A passkey-only WebUI after the recovery work

The deployment justifies revisiting [the earlier deferral](../../../WEB_UI.md). The [prototype](../../../../Sources/Ruru/RuruWebUI.swift#L182) already has discoverable passkey flows but also operator invitations, monitor edits and an email-based role model. [The build](../../../../project.yml#L61) excludes it. Keep that exclusion in place while designing the replacement.

**First version.** A phone-friendly, read-only status page showing owner, takeover wait, standby evidence, current incidents and recent changes. Keep pairing approval, token handling, service changes, handover, tunnel settings and restore native. The browser gets a bounded, redacted snapshot with a timestamp. No service credentials, unfiltered URLs, raw diagnostics or access to DuckDB. A stalled feed must turn visibly stale.

**Sign-in.** One “Sign in with a passkey” button. Require a discoverable WebAuthn credential and user verification during registration and authentication. Use a maintained Swift verifier. Configure one stable HTTPS origin and matching relying party ID. Verify the challenge, origin, relying party hash, ceremony type, signature and verification flags. Consume each short-lived challenge once. Follow [W3C WebAuthn registration and authentication verification](https://www.w3.org/TR/webauthn-3/#sctn-rp-operations).

**Enrollment and loss.** Start enrollment on the trusted Mac with local user confirmation. A short-lived invitation permits registration only. Bind it to the pending request and require approval on the Mac, then a fresh passkey sign-in before showing data. Support two independent passkeys per operator using an opaque operator ID. Manage keys, session revocation and lost-key recovery locally. No password, email link, OTP, shared service token, proxy identity or recovery-code login. Leave old prototype records inactive pending explicit local enrollment.

**Containment.** Use a separate loopback listener and dedicated hostname, disabled by default. Give browser work its own concurrency, memory, request size and timeout limits. Use server-side sessions with revocable opaque host-only Secure, HttpOnly, SameSite=Strict cookies, idle and absolute deadlines, CSRF checks, no caching and a restrictive content security policy. See [OWASP session management guidance](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html). Measure renewal latency with the browser idle, busy and disconnected. Browser failure must never consume lease admission slots or change ownership.

**Before enabling access.** Test Safari on macOS and iPhone, a second browser, backup passkeys, cancellation, wrong origin, repeated or expired challenges, missing user verification, logout, revoked devices, lost-key recovery and an offline authority. Keep the service API and RuruClient contract separate. No browser handler, credentials or public route were enabled by this review.

## Engineering order

1. Move the four audit checks into the Debug test suite with their fixes. Exercise credential lifecycle and partial restore with injected stores. Re-run the existing chaos suite.
2. Give the console and alert engine one tested, application-neutral view of ownership, contact, readiness, protocol and freshness. Extract it from the 2,332-line app model. Keep policy decisions and lease mutations in WitnessKit.
3. Rework pairing and the service screen. Add isolated UI regression cases at both preview sizes, keyboard-only and VoiceOver coverage, mixed quarantine and dense activity. Update architecture and release notes to match the chosen session semantics, listener limits, version and Sparkle pin.
4. Verify a signed universal build, the Intel host under normal load, restore to a clean destination, and SwiftBot stop, failover and return. Then trial the read-only passkey console with a separate traffic budget.
