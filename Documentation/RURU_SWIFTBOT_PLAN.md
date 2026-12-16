# Ruru and SwiftBot implementation plan

16 December 2026 · Development build · Live adoption pending

**Goal.** A home user can pair an existing SwiftBot, add a fresh standby on another network and leave Ruru to keep one instance active. The operator can see who is running, whether takeover is possible and what needs attention. A standalone SwiftBot continues to work without Ruru.

The [passkey-only remote management plan](WEB_UI.md) builds on the native operations defined here so routine administration no longer needs VNC. Browser work and Ruru Agent are outside this plan. Optional monitoring integrations do not gate remote management.

## Delivery status

The checkboxes below describe **release acceptance**. Leave an item open until
the implementation and its exit evidence both exist. Follow the
[setup and recovery guide](MANAGED_SERVICES.md) for the current build.

| Phase | Implemented in the working trees | Remaining acceptance work |
| --- | --- | --- |
| 0 | Durable lease and credential checks, SwiftBot session client pinned to `01ebe55`, local output gating, passive legacy workers and transport regression tests | Confirm a clean remote SwiftBot build once the separate voice dependency is published. Measure CPU, memory, I/O and renewal latency on both intended hosts. Audit remaining output paths with real clients stopped. |
| 1 | Persisted operator intent, revision checks, ordered selection, maintenance, Stop and Start, typed service decisions and stale-grant tests | Verify mixed-version rollout and restore behaviour on intended hosts. |
| 2 | Native create and join, key comparison, per-installation approval, replacement checks and Keychain integration | Pair two real installations using fresh Keychains and rehearse expiry during creation. Local authority discovery remains open. |
| 3 | Recipient-encrypted relay, checkpoint validation, paged history, credential readback and receipts | Test WAN loss, large libraries and partial saves. The relay shares the listener. Durable transfer resume, bulk state and a transaction across stores remain open. |
| 4 | Managed runtime bypasses peer election, checks selection before activation, requests a final sync on switch or Quit and supports automatic return | Run the two-site matrix and observe actual output. Legacy compatibility code remains for upgrades. Verify the no-successor Quit warning and failed transfer recovery interactively. |
| 5 | Service controls, searchable Activity, acknowledged Incidents, notification preferences and native preview renders | Test keyboard, VoiceOver, dialogs, long names, concurrent incidents and real delivery destinations. Check overlapping subscriptions across separate delivery cycles. |
| 6 | Guided checks, locations, Internet view, heartbeat, certificate checks, opt-in Bonjour and optional UniFi client presence, site health and cellular alerts | Live Bonjour, UniFi gateway and cellular validation, broader outage correlation, ICMP and persistent discovery exclusions remain open. |
| 7 | Rehearsal guide and local fault evidence | Physical host verification, distribution builds, two-site rehearsal and live cutover pending. |

### Validation on 17 December 2026

See the [validation record](Audit/2026-12/validation/README.md) for the
Intel run, grant timing, Discord dispatch checks and remaining release work.

### Candidate verification on 16 December 2026

The [0.3.0 candidate checks](Audit/2026-12/candidate-0.3.0/README.md)
record the current builds, the failed import and recovery rehearsal, and the
limits of the local evidence. The deployment and signing checks remain open.

### Earlier local evidence on 16 December 2026

- Xcode Debug on Apple silicon passed 369 WitnessKit and 23 RuruClient tests.
  The isolated SwiftBot test host passed 131 selected tests. Test credentials
  and app storage were separate from the running installations.
- [Eight loopback RuruChaos runs](Audit/2026-12/managed-preview/README.md) covered smoke, two primary-crash retry intervals,
  two authority kills, duplicate and restarted identities, and credential rotation
  with revocation. All reported zero possible or definite authority overlaps,
  term violations and post-deadline effects. With a 10-second grant the observed
  largest owner gaps were 10.92 seconds at a one-second retry and 14.14 seconds
  at a five-second retry. These measurements do not predict production timings.
- Rendered seven native pages at 900 × 640 and 1305 × 850 in light and dark
  using sample data. [Selected previews](MANAGED_SERVICES.md#native-preview)
  show the revised spacing, incident actions and service controls.
- An ad-hoc Ruru Release build passed `Scripts/validate_release.swift`.
  All ten Mach-O binaries contained arm64 and x86_64 and passed macOS 15
  deployment-target checks. Distribution signing, notarisation, real Intel
  execution and update installation remain open. No real bot login, public
  tunnel change, deployment or live failover was performed.

## Delivery order

| Phase | Deliverable | Depends on | Proof before moving on |
| --- | --- | --- | --- |
| 0 | Safe upgrade baseline and test hosts | Existing audit fixes | A managed bot cannot send after losing permission |
| 1 | Ruru decides ownership and remembers operator intent | 0 | Stop survives restart and only the selected instance can acquire |
| 2 | Create or join a service from SwiftBot | 1 | Two independently authorised installations, one service |
| 3 | Automatic synchronisation over WAN | 2 | A fresh Mac can become ready without copying credentials manually |
| 4 | Handover, failover, failback and SwiftMesh retirement | 1–3 | Two-site drills show exclusive output and correct recovery |
| 5 | Native Services, Activity, Incidents and Notifications | Start with 1, finish with 4 | One understandable outcome per incident |
| 6 | Home monitoring, locations and optional UniFi | Shared status and incident handling in 5 | WAN checks work independently of guarding and UniFi |
| 7 | Staged adoption and release evidence | 0–5 for managed services, 6 for monitoring changes | An operator can migrate, recover and diagnose both sites |

Each new operation gets a native control and a working Swift client as it lands. Phase 5 brings these together. Phase 6 can ship separately. Keep new managed policies opt-in through the mixed-version rollout.

### Initial implementation order

1. **Ruru recovery tests and fixes.** Extend the [store tests](../Tests/WitnessKitTests) with rotation, removal and partial restore fixtures. Fix durable access invalidation and live settings reconciliation in [WitnessAppModel](../Sources/Ruru/WitnessAppModel.swift). Keep the earlier four regressions green.
2. **SwiftBot output tests and fixes.** Exercise `ClusterCoordinator.swift`, `AppModel+MeshRecovery.swift`, `DiscordService.swift` and the REST transport against an isolated session-capable [RuruClient](../Clients/RuruClient/README.md). Start with a send delayed past its deadline. Remove the expired-lease bypass before enabling automatic transfers.
3. **First end-to-end service control.** Implement Stop and Start for one test service across [policy](../Sources/WitnessKit/WitnessServicePolicy.swift), [lease storage](../Sources/WitnessKit/LeaseStore.swift), the typed client and SwiftBot. Demonstrate a disconnected owner, a restart and an unaffected second service before adding candidate order.

## Deployment assumptions

| Site | Intended role | Constraint |
| --- | --- | --- |
| Auckland (AKL) | SwiftBot 1, preferred active | Outbound HTTPS to Ruru. No route to IVC private addresses |
| Invercargill (IVC) | One Ruru authority and SwiftBot 2, standby | Prefer the same Mac where supported. No site-to-site VPN |
| Other homes | Optional monitors or compatible applications | No additional authority, agent or paid hosting required |

**Resolve hardware before a live drill.** The [audited Mini](Audit/2026-12/console-review/README.md) runs Intel macOS 15.8. SwiftBot's current `project.yml` targets arm64 and macOS 26. Keep Ruru on that Mini and use a compatible second Mac for IVC testing. For co-location, use a compatible Apple silicon host or scope a separate SwiftBot port. Do not assume an Intel SwiftBot build. If both apps share a Mac, show the shared outage risk and verify loopback and public connections identify the same authority. Never start two authorities during a move.

**Boundaries.** Keep one authority, one locked database and one lease clock. Keep service, installation, process session and authority identities separate. Use stable identifiers so future Ruru nodes remain possible. Hosted authority, quorum, remote agents, delegated network checks and a host management platform are deferred. A location labels where something lives. It does not create connectivity.

## Phase 0 — Establish the upgrade baseline

- [ ] **Ruru.** Preserve the [four fixes and their evidence](ROADMAP.md). Recheck service removal during credential rotation, re-adding the same name, interrupted persistence and partial restores. Invalidate old access durably. Reconcile restored monitors and delivery settings with running engines. Leave the listener stopped on an incomplete restore.
- [ ] **SwiftBot.** Reconcile the [SwiftBot remediation checklist](SWIFTBOT_REMEDIATION_PLAN.md) with the current checkout and installed builds. Verify the pinned RuruClient revision from a clean checkout. Keep one client per connection, persist minimum terms per service and refuse duplicate processes using one installation identity.
- [ ] **SwiftBot.** Retire “Stay as Primary” for managed instances and migrate saved choices with an explanation. Enforce the monotonic deadline and current ownership generation immediately before Discord sends, retries, voice, automation, scheduled work and shared writes. Cancel and drain on demotion. Reject late renewal replies and explicit loss of authority. Preserve independent standalone operation.
- [ ] **Both.** Record a reproducible baseline for lease latency, missed renewals, CPU, memory, disk and network use on the intended hardware. Establish budgets before adding relay traffic. Use disposable storage, isolated credentials, fake providers and a non-serving SwiftBot test host.

**Exit test.** Delay a queued send past expiry, disconnect Ruru, restart either process and inject stale grants. Observe actual attempted output through a recording transport. No managed send starts without a valid grant. Mark uncertain external effects for review instead of replaying them blindly.

## Phase 1 — Give Ruru control of each service

The legacy [preferred primary](PRIMARY_PREFERENCE.md) is advisory. Managed mode enforces the authority decision at acquisition.

- [ ] **WitnessKit.** Persist desired state (Running or Stopped), policy revision, ordered candidates, preferred instance, automatic failover and optional automatic failback per service. Include maintenance, disabled and revoked states. Store the intent before acknowledging a change. Apply it to grant, renewal and restart-resume paths.
- [ ] **WitnessKit.** Choose the highest-priority eligible installation with current readiness evidence. Give the selected candidate a bounded chance to acquire. Re-evaluate if it disappears. Reject competing acquisitions even if they arrive first. Recheck policy and eligibility at grant time. A selection alone never permits execution.
- [ ] **Both.** Keep the current healthy owner through ordinary priority edits. Require a valid lease for all active work. Maintain one view of intent, actual ownership, expiry, recovery per service, pairing, contact, role, readiness, sync freshness and last observation time. Track gateway and storage health separately.
- [ ] **RuruClient.** Preserve existing public APIs and `/v1/lease/acquire|renew|release` JSON. Negotiate new versioned capabilities. Keep legacy service behaviour until explicit migration. Deny unsupported clients access to managed mode. Update typed APIs, both package manifests where needed, integration docs, OpenAPI and conformance tests alongside each capability.

| Operator action or event | Required outcome |
| --- | --- |
| Stop Service in Ruru | Persist Stopped, deny further grants and renewals, ask all instances to quiesce. Show Stopping until release or expiry of any outstanding permission. Survives app restarts and reboots. |
| Start Service | Persist Running. Choose a ready candidate or explain why start is waiting. Never revive an expired lease. |
| Quit active SwiftBot | Request a planned handover. Keep the service Running. Quitting a standby only removes that candidate. |
| Pause Ruru's listener | Warn that this affects renewals for all services. Preserve each service's desired state. |
| Ruru unreachable | Owner works only within its last safe deadline. Others wait. Reconnect automatically without falling back to standalone. |

**Exit test.** Race Stop against acquire, renewal, resumption and a delayed Start. Reject duplicate or obsolete commands by operation ID and expected policy revision. Restart during each transition. One service in quarantine must leave other services' statuses and alerts accurate.

## Phase 2 — Make pairing the only setup flow for managed SwiftBot

- [ ] **Ruru.** Support an expiring, single-use invitation to request a new service or join an existing one. Permit requests initiated by SwiftBot during an authorised pairing window. Offer optional local discovery and a pasteable HTTPS invitation for WAN. Show verification on both devices, app, instance, destination and permissions before approval.
- [ ] **SwiftBot.** Offer Standalone and Ruru Managed during onboarding and in native preferences. Let the first configured installation propose a service and become its initial data source. Stop standalone output before handing control to Ruru. Additional installations join in a passive state. Preserve existing local data and require a choice before replacing a configured bot.
- [ ] **Both.** Bind an installation's public identity to the approved service and grant it a unique Keychain credential. Make access to replicated bot secrets explicit in the same approval. Distinguish waiting, approved, connected, synchronising and ready. Handle rejection, cancellation, expiry, retries, replacement and revocation. A revoked or disconnected managed client stays passive after its current permission ends.
- [ ] **Developer experience.** Keep the shared Swift package core UI-independent. Provide a minimal working app example for pairing and reporting health without acquiring a lease, plus a guarded example that stops and drains on loss. Offer a reusable connection view as an optional SwiftUI layer after validating the native pairing flow. Keep app-specific setup in SwiftBot.

**Exit test.** Pair two Macs across independent networks with one operator approval per installation. Reject reused invitations, wrong-service access, duplicate identities and replaced credentials. No second Discord connection, manual bearer-token copy or automatic service creation from an unsolicited request.

## Phase 3 — Synchronise automatically across sites

- [ ] **Ruru.** Add a separately budgeted relay capability for outbound HTTPS clients. Enforce service and recipient scope, bounded chunks, backpressure, resume, cancellation and expiry. Keep bulk transfer off the lease listener's small-request execution path. Begin with a live source. Evaluate a bounded encrypted cache only after measuring the Mini.
- [ ] **SwiftBot.** Reuse validated snapshots, manifest checks, monotonic term and revision, cursors, encrypted credential exchange and atomic import. Bind transfer keys to the approved installation, including replacement and revocation. Review the trust model before carrying secrets. Ruru must have no access to plaintext bot credentials. Keep secrets out of logs, diagnostics and backups.
- [ ] **SwiftBot.** Perform an initial snapshot followed by incremental updates from the active owner. Show progress, missing prerequisites and last verified revision. A fresh installation waits for a trusted source when none is available. An interrupted transfer keeps the last verified state. Detect conflicts and prevent stale data from overwriting newer state.

| Copy automatically | Keep local or separate |
| --- | --- |
| Service configuration, automations, scheduled work, cooldowns, execution checkpoints, relevant history and wiki data | Installation keys, Ruru credentials, local paths, hardware preferences, browser sessions, passkeys, Cloudflare and tunnel credentials |
| Approved operational credentials via recipient-encrypted transfer to Keychain | Recording files and playback stay on SwiftBot hosts. Retain the opt-in recording catalogue. Defer bulk media replication. |

**Exit test.** Join a clean standby without opening inbound ports at AKL. Verify required configuration, approved secrets and checkpoints before readiness. Test interrupted transfers, modified and replayed fixtures, owner changes during sync and revocation. Block future transfers after revocation and explain when copied credentials need rotation. Confirm full relay load cannot starve renewals.

## Phase 4 — Transfer ownership and retire SwiftMesh

- [ ] **Planned switch, maintenance or Quit.** Ruru checks the destination first. SwiftBot freezes changes, drains work, sends a final checkpoint and confirms the destination imported it. Release only after output stops. Ruru grants a higher term to the chosen candidate. Confirm application readiness and successful activation separately. One operation ID links every step.
- [ ] **Failed switch.** Before release, abort a manual switch and keep the current owner only while permitted. On Quit with no ready successor, warn the user, honour Quit, leave the service Running and alert if it is left offline. After release or an uncertain shutdown, wait for authoritative state and a new grant. Never restart work based on an old acknowledgement.
- [ ] **Unexpected failure.** After confirmed release or expiry, select the best eligible standby when automatic failover is enabled. Use the last verified service revision and show any uncertainty about recent writes. If essential state is missing, wait and raise one incident. Never use a missed ping, stale monitor, Discord-wide outage or UniFi status alone to transfer ownership.
- [ ] **Return.** Rejoin passively, reconcile the current owner's data, verify readiness and apply per-service failback. With automatic return off, keep the healthy owner. With it on, require sustained readiness and a cooldown before a planned switch. Bound retries to avoid bouncing between Macs.
- [ ] **Retire SwiftMesh.** Remove independent peer elections, peer-only setup and competing role controls from the managed runtime and native UI after migration. Retain useful sync, worker, recording and history behaviour. Workers remain unable to produce Discord output. Reject obsolete policy writes at the shared command boundary, including calls from older clients. Browser presentation changes belong in the next plan.

**Exit test.** Exercise manual switch, Quit, forced termination, simultaneous startup, lost replies, a stale preferred server, failed synchronisation and return with failback on and off. Record grants, output attempts, last acknowledged checkpoints, gaps and uncertain effects. Require zero overlapping valid owners and zero new managed writes after demotion. Do not promise exactly-once delivery of previously submitted Discord requests.

## Phase 5 — Simplify the native console and notifications

- [ ] **Ruru.** Open a single service directly. Offer a service switcher for larger installations. Put current owner, ready alternatives, last contact, renewal deadline, sync and required action above coordination details. Show paired, connected, ready, eligible and active independently. Keep add, pair, priority, maintenance, switch, stop, replace and revoke discoverable. Confirm disruptive actions consistently in the window and menu bar. Closing the window leaves the service running.
- [ ] **Both.** Show why an instance is waiting and when its current permission ends. During a Ruru outage SwiftBot shows remaining time locally and then suspension. A fully offline Ruru cannot deliver its own warning. Do not imply independent outside monitoring.
- [ ] **Navigation.** Use Overview, Services, Monitors, Locations, Internet, Incidents, Activity, Remote Access and Settings. Rename Internet Access to Remote Access in the UI to separate tunnel settings from internet health. Keep guarding and coordination together under the service. Keep notifications in Settings.
- [ ] **Ruru.** Use one searchable Activity timeline for ownership, participant changes, monitors and delivery. Label resumptions and duplicate-instance refusals accurately. Present open, acknowledged, unverified and resolved Incidents. Acknowledging silences reminders. Resolve only on fresh evidence. Require a distinct, freshly ready standby to claim restored protection.
- [ ] **Notifications.** Retire the rule builder. Retain incident persistence, deduplication, quiet hours, optional reminders, recovery tracking and bounded delivery. Move simple switches, destination tests and optional service overrides to Settings. Preserve macOS, ntfy and Discord. Preview migration of custom rules, preserve unmatched settings for review and prevent duplicate delivery. Keep pairing requests actionable.

| Outcome | Default delivery |
| --- | --- |
| Automatic failover succeeded | One notice with old and new owner, measured interruption if known and remaining protection |
| Automatic or manual handover failed, no eligible owner, last ready standby lost, persistent sync failure | One actionable incident with a next step |
| Operator-initiated switch or Quit succeeded, intentional stop or start | Activity only. Notify if the requested operation fails |
| Successful automatic failback or recovery | Optional. Only announce recovery for an incident previously announced |
| Several checks fail for one evidenced cause | One grouped notice. Recheck and surface independent failures after recovery |

**Exit test.** Replay the [GUI audit](Audit/2026-12/console-review/README.md) at 900 × 640 and 1305 × 850 in light and dark, with keyboard navigation, VoiceOver, long names and mixed recovery states. Replay notifications through fake destinations. A planned transfer never briefly reports an outage. An unexpected transfer yields one useful notice, including any loss of protection.

## Phase 6 — Expand monitoring for independent home networks

1. **WAN first.** Replace Add Target with guided Website, Internet, Device, Application, Certificate and Heartbeat choices. Test the address before saving. Keep HTTP(S), TCP and DNS details under Advanced. Add certificate expiry warnings and revocable inbound check-ins for remote jobs. Use multiple connectivity observations and distinguish an unavailable checking Mac from a failed destination.
2. **Locations and history.** Group by AKL, IVC and external services. Show issues first, where each check ran, when it last ran, response trends, availability, maintenance and pause controls. Exclude missed checks from confirmed downtime and label gaps. Preserve bounded storage and the current 32-target limit pending profiling.
3. **Local discovery.** Offer local Bonjour suggestions, user-selected device checks, ping where supported and application templates. Allow ignoring suggestions. Nothing is enrolled, tracked over time or announced until selected. Keep generic application status reporting opt-in and validate the [existing prototype](ENHANCED_MONITORING.md) before enabling it in Release.
4. **Optional UniFi.** Validate the [official APIs](https://help.ui.com/hc/en-us/articles/30076656117655-Getting-Started-with-the-Official-UniFi-API) against supported sites and firmware. Use read-only operations, Keychain credentials, explicit site and device selection, bounded refresh and visible stale data. Separate network presence from application health. If unavailable, leave direct checks and guarding running.

| Observation from IVC | Evidence available without a VPN |
| --- | --- |
| AKL SwiftBot | Its outbound lease and health reports. Missing contact alone cannot identify the cause |
| Public endpoint or remote task | Direct reachability from IVC or a check-in sent by the task |
| IVC LAN or co-located application | Local reachability, selected discovery results and loopback where appropriate |
| AKL gateway and clients | Optional UniFi site health and supported client presence. No direct access to private AKL services |
| AKL private NAS or Plex health | Unknown without an existing reachable endpoint or an application report. Local checks from AKL remain deferred with Agent |

**Exit test.** Run monitoring with zero guarded services and no UniFi. Simulate an IVC outage, an AKL outage, stale cloud data and one remaining failed endpoint. Confirm useful grouping, no false recovery, no automatic enrolment and no impact on lease decisions. Validate the optional integration separately.

## Phase 7 — Roll out one service at a time

1. **Rehearse.** Inventory deployed versions, identities, current terms, pairing and backups. Verify a clean restore and a safe stop on isolated fixtures. Run XcodeGen for project changes, both Xcode schemes' builds and tests, RuruClient conformance, recovery and chaos tests. Repeat the Intel performance baseline under sync and monitoring load. Verify a signed universal Ruru Release and exercise Intel Sequoia and Apple silicon before claiming support.
2. **Upgrade authority first.** Preserve v1 clients in compatibility mode while preparing managed service migration. Schedule the initial high-water migration and up to 300 seconds of quarantine. Keep existing service IDs, terms and per-installation credentials. Confirm real readiness after the wait.
3. **Upgrade standby first, then active.** On legacy peer-only deployments, stop and drain old writers before cutover. Inventory workers and preserve histories and sync cursors. Upgrade each node, verify identity and lease sessions, and rehearse handover under supervision. Keep automatic transfers disabled until every possible writer enforces expiry. Require sessions and disable the shared token only after every eligible installation is individually paired and verified.
4. **Adopt managed mode.** Explicitly retire the old election path before enabling Ruru selection. Record the chosen policy, then exercise AKL loss, IVC takeover, AKL return, Ruru interruption, tunnel-only failure, service Stop across reboot and restart. Check observed output and alerts at each step. Keep the Mini's 300-second lease during initial validation. Compare 30, 120 and 300 seconds only in drills before offering shorter profiles.
5. **Hold or recover.** On stale output, an unexpected grant, lost sync progress or renewal starvation, halt expansion and keep the affected service stopped until all outstanding permissions end. Preserve evidence. Use a compatible build and verified restore with fencing floors and quarantine intact. Never reopen migrated storage with a pre-high-water binary, roll terms back or silently convert a managed node to standalone. Resume only after explicit operator action.

Keep an evidence record per build pair with host, OS, scenario, observed transfer time, last verified revision, output overlap, incident count, resource use and result. Separate local test evidence from two-site results. No production drill or upgrade is implied by this plan.

## Next plan — passkey-only remote management

The [WebUI implementation plan](WEB_UI.md) covers service state, native commands with progress and results, pairing decisions, incidents, monitoring and host maintenance. Use the [remote management checklist](WEB_UI_ACCEPTANCE.md) to verify those workflows without VNC.

This plan adds no browser routes, authentication, sessions, assets or remote control endpoints. Keep credentials out of the status model. Ruru Agent stays deferred beyond this plan with no assigned release.
