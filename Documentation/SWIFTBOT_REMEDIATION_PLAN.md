# SwiftBot remediation plan (coordinated with Ruru 0.2.1)

Status: **plan only.** Nothing in this document has been implemented in the
SwiftBot repository, and no SwiftBot test or binary was run. SwiftBot's
`xcodebuild test` stops the live Debug bot, and running the SwiftBot binary on
JohnStudio starts a second bot, so each SwiftBot step below must be built and
tested on a machine that is not serving, with the bot stopped.

Scope: SB-01, SB-02, SB-04, SB-05 and SB-06 from the
[security and failover audit](SECURITY_AND_FAILOVER_AUDIT.md), plus the small
client fixes they depend on (SB-07, SB-08, SB-09, SB-10, SB-13). References
are to SwiftBot `main` at 67fca99 (2.0.1) plus the current working tree.

## 1. Compatibility of Ruru 0.2.1 with SwiftBot as it is today

SwiftBot 2.0.1 pins RuruClient at `574cb55` (pre-session). Against Ruru 0.2.1 it
is a **legacy client**, and Ruru keeps the 0.2.0 lease semantics for it:

| Change in Ruru 0.2.1 | Effect on unmodified SwiftBot |
| --- | --- |
| First start on a 0.2.0 database: terms +1,000,000, every service quarantined for up to 300 s | **One outage of up to 300 s** at the upgrade. The legacy owner cannot resume; it demotes at its deadline. Higher terms are accepted (`acquire(minimumTerm:)` is a floor). |
| Later Ruru restarts quarantine only services with an outstanding grant, for that grant's longest possible remainder | Same as 0.2.0 for a legacy owner (it waits), shorter for idle services. |
| Shared token refused for a paired node ID (`403 forbidden_node`) | Only affects a SwiftBot that was paired **and** later had the shared token pasted in by hand. SB-08 treats 403 as unreachable, so it would demote at its deadline. Check every node uses its paired token before upgrading. |
| Two-pool admission, 503 + `Retry-After` when busy | SwiftBot retries 503 until its deadline, as today. |
| `requireLeaseSessions`, `allowsSharedToken` | Off by default, so nothing changes until the operator turns them on (stage C). |

Once SwiftBot uses RuruClient 0.2.1 it becomes a session client automatically:
`acquire`, `renew` and `release` carry `instanceID` and `leaseID`.

- **Renewal after reconfigure keeps working.** `renew(_:)` takes the session
  secret from the `RuruLease` value, and `RuruInstance.current` is process-wide.
  So `AppModel+MeshRecovery.swift:59`, which builds a new `RuruLeaseClient` on
  every reconfigure, still renews `currentRuruLease` correctly.
- **An `acquire` from a new client while the old session is live gets 409.**
  0.2.0 returned the live grant instead. In SwiftBot `acquire` runs only from
  standby or promotion paths, so this should not occur. Still, keep the same
  `RuruLeaseClient` when `sameConnection` is true, so the client's own session
  bookkeeping survives (part of B1).
- **An ended session is refused.** A session whose grant expired or was released
  gets 409 `lease_session_ended`, which RuruClient maps to `ownershipLost`. The
  client then starts a new session on the next `acquire`. No SwiftBot change is
  needed.

## 2. Staged upgrade order

Each stage is safe to stop at. No stage needs SwiftBot and Ruru to change at the
same moment.

**Stage A: Ruru 0.2.1 (SwiftBot unchanged).**

1. In Ruru 0.2.0, confirm every SwiftBot node appears under Paired Servers, so it
   uses a node token.
2. Pick a quiet window: the first 0.2.1 start quarantines for up to 300 s.
3. Install Ruru 0.2.1 through ShipHook. Leave **Require lease sessions** off and
   **Accept the shared service token** on.
4. Verify:
   - `/health` returns ready after the quarantine;
   - one SwiftBot node owns again;
   - Activity shows the migration, and the term rose by about 1,000,000.

**Stage B: SwiftBot 2.0.2.** This contains the changes in §3, built against
RuruClient 0.2.1 (a tagged release, or the 0.2.1 commit pinned in `project.yml`).

1. Upgrade the Standby first.
2. Hand ownership to the upgraded node.
3. Upgrade the former Primary.
4. In Ruru's Edit Service for the SwiftBot service, confirm that no server is
   listed as using the older protocol.

**Stage C: tighten Ruru (configuration only).**

1. Turn on **Require lease sessions** for the SwiftBot service.
2. Once every node is paired, turn off **Accept the shared service token**.
3. If the shared token was ever copied anywhere untrusted, first rotate it with
   **No grace (key leaked)**.

**Stage D: SwiftBot 2.0.3 (SB-06 and the remaining Lows).** No Ruru change is
needed.

Rollback:

- **Ruru 0.2.1 → 0.2.0 is not supported.** 0.2.0 ignores the high-water record,
  so it would reopen with the database's terms. Restore a 0.2.1 backup into 0.2.1
  instead.
- **SwiftBot 2.0.2 → 2.0.1 is safe until stage C.** After stage C, a 2.0.1 node is
  refused, which fails safe: it never owns.

## 3. SwiftBot 2.0.2 changes

### B1 — SB-01: remove "Stay as Primary when Ruru is unreachable"

- Delete the following:
  - `allowsOutputPastLeaseDeadline` from `DiscordService.swift:12-23`, so that
    `outputAllowed` is `outputEnabled && now < deadline` with no bypass;
  - `applyRuruUnreachablePolicy`'s `.stayPrimary` branch
    (`AppModel+MeshRecovery.swift:219-240`);
  - the `ClusterCoordinator.swift:491-500` setter;
  - the WebUI option (`swiftmesh.js:257-266`).
- The only safe way to ride out longer Ruru outages is a longer lease, already
  300 s.
- Migrate a saved `.stayPrimary` preference to the default and show a one-time
  notice.
- Keep one `RuruLeaseClient` per connection: rebuild it only when `!sameConnection`.
- Tests:
  - With Ruru unreachable, `outputAllowed` becomes false exactly at the lease
    deadline, whatever the saved policy.
  - The tests that inject `.unreachable(stillValid: false)` are removed or
    rewritten to use the real renew loop.

### B2 — SB-02: check permission at send time, not before waiting

1. Add one gate, `OutputPermit`, owned by `DiscordService`. It holds:
   - the lease deadline;
   - a **stop margin** of 15 s: output stops when fewer than 15 s of the lease
     remain;
   - an output **generation**, incremented on every demotion, handback freeze or
     connection change.
2. Every mutating Discord request captures `(generation)` when it is created. Then
   `DiscordRESTTransport.perform` calls `permit.check(generation)`:
   - after every rate-limiter wait (`DiscordRateLimiter.swift:84-114`);
   - before each 429 retry (`DiscordRESTTransport.swift:144-151`);
   - immediately before handing the request to `URLSession`.
   A failed check throws `outputRevoked` and sends nothing.
3. Mutating requests have a 5 s timeout (today 60 s, or 90 s for multipart).
   Uploads that need longer re-check between parts, or are refused within the
   stop margin.
4. On demotion, before release, and before handback commit:
   1. Bump the generation.
   2. Cancel in-flight mutating tasks.
   3. Wait for them, bounded by their 5 s timeout.
   Only then release the lease or commit the handback (today the freeze drains
   only automations: `AppModel+MeshRecovery.swift:407-420`).
5. Read-only requests (GETs) are not gated.

Resulting bound: a request leaves only when ≥ 15 s of the lease remain, and gives
up after 5 s. A Discord effect can then land after the deadline only if Discord
or the network holds a request for more than 10 s after it was sent. That
residual is stated, not removed: Discord cannot fence (audit §7).

Tests:

- Rate limiter parks a send, then the deadline passes: nothing is sent.
- A 429 retry after demotion: not retried.
- The generation changes mid-wait: the request is dropped.
- A handback commit waits for an in-flight send.
- A mutating request is cancelled at 5 s.

### B3 — SB-04: voice and announcer follow ownership

- `meshDidDemote` (`AppModel+MeshRecovery.swift:462-473`) calls
  `disconnectVoice()`, clears the announcer and TTS queues and stops recording,
  as `stopBot` does (`AppModel.swift:1147-1150`).
- The voice send path (`AppModel+Voice.swift:363-392`, `VoicePlaybackService`)
  checks the permit for each queued utterance and at least once per second of
  audio. Voice gateway opcodes that change state (join, speaking) are gated like
  REST.
- Tests:
  - Demotion with queued TTS: the queue is empty and the voice is disconnected.
  - An expired permit stops playback within 1 s.
  - Recording stops on demotion.

### B4 — SB-05: one SwiftBot process per node identity

- Take a process-lifetime `flock(LOCK_EX | LOCK_NB)` on a lock file next to the
  mesh enrolment (Application Support, mode 0600, `O_NOFOLLOW`), before any Ruru
  or mesh call.
- If the lock is held:
  - do not start the bot, mesh or Ruru client;
  - show "Another SwiftBot is running with this identity".
- The lock path must be the same for Debug and Release builds that share the
  enrolment.
- Bind the enrolment to the hardware UUID:
  - Store the UUID with the node ID.
  - If it differs at launch (the disk was cloned or migrated), refuse to use the
    enrolment and ask to re-pair, which creates a new node ID.
- Defence in depth: with RuruClient 0.2.1, Ruru itself refuses a second process
  with the same node ID (`409`, `DuplicateInstance` in Activity), even if this
  lock is bypassed.
- Tests:
  - A second instance of the lock fails.
  - The lock is released at exit.
  - A changed hardware UUID refuses the enrolment.

  The test helpers take injectable paths and a fake UUID provider, so tests never
  touch the real Application Support folder or Keychain.

### B5 — client fixes bundled with 2.0.2

| ID | Change |
| --- | --- |
| SB-07 | Use `RuruLeaseClient.defaultSession`, an ephemeral session that refuses redirects in RuruClient 0.2.1, instead of `URLSession.shared` (`AppModel+MeshRecovery.swift:59`). Drop the duplicate redirect handling in `MeshWitnessClient`. |
| SB-08 | Treat `unauthorized` and `forbidden` from renew as **lost**: stop output now and release. Do not wait for the deadline. |
| SB-09 | `hasActiveOwnership` and `acceptsClusterWrites` read the lease deadline (`ClusterCoordinator.swift:427-433`). |
| SB-10 | When a renew reply arrives after the old deadline, demote **and** release, using the grant that came back. |
| SB-13 | Persist the highest Ruru term per cluster and pass it as `minimumTerm`. Treat `ownershipLost` after a minimum-term refusal as "term behind", not as a loop. |
| SEC-A-01 | SwiftBot resolves Sparkle from `majorVersion: 2.8.0` (`project.yml:17-19`). Confirm `Package.resolved` is at 2.9.6 or later (Ruru 0.2.1 pins 2.10.1) and add `SUVerifyUpdateBeforeExtraction`. SwiftMiner and Squirrel share the same signing key (SEC-A-05), so bump them as well. |

## 4. SwiftBot 2.0.3 — SB-06: duplicate effects at a handover

The Standby pulls state every 15 s, and scheduled rules catch up anything due in
the last 300 s. So a run in the old owner's last ~15 s can fire again on the new
owner.

- Give every message create a deterministic nonce derived from the automation
  execution ID, the step index and the target channel. Send it with
  `enforce_nonce: true`, as rank posts already do (`GameTrackingModels.swift:926-948`).
  Before relying on this, verify the deduplication window against Discord's
  current API documentation. The audit could not verify it.
- Push the execution journal and the catch-up cursors to the Standby immediately
  after each step completes, not only on the 15 s pull.
- On promotion, wait for one fresh pull, or the stop margin, before catching up.
- Tests:
  - A step that completed on the old owner never runs again on the new owner,
    given its journal entry.
  - A step whose journal entry was lost runs again with the same nonce.
- Residual: Discord deduplicates nonces only for a limited time, and edits,
  deletes, reactions and moderation have no nonce. Those remain at-most-once only
  within the stop margin.

## 5. Evidence required before calling SwiftBot fixed

Run these on a non-serving Mac with the live bot stopped, against a local Ruru
0.2.1:

1. **SwiftBot unit tests for B1–B5.** The SwiftBot test suite.
2. **Chaos:**
   - Ruru's `Scripts/Chaos/run_chaos.sh` scenarios 02, 04, 06, 09, 16 and 17 with
     ChaosParticipant;
   - then the same fault classes against two SwiftBot instances pointed at a test
     Discord server;
   - recording every message effect with its timestamp and lease term.
3. **Pass criteria:**
   - no Discord effect from a node after its lease deadline;
   - no effect from two nodes in overlapping intervals;
   - a second process with the same identity never starts;
   - voice stops within 1 s of demotion.
