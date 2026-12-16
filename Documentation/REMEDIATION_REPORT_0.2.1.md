# Ruru 0.2.1 remediation report

Date: 2026-12-14.

Scope:
- The findings in [SECURITY_AND_FAILOVER_AUDIT.md](SECURITY_AND_FAILOVER_AUDIT.md), against Ruru 0.2.0 (`cbf77aa`) and main (`1bf3304`).
- The corrected design in [REMEDIATION_DESIGN_0.2.1.md](REMEDIATION_DESIGN_0.2.1.md).
- The SwiftBot plan in [SWIFTBOT_REMEDIATION_PLAN.md](SWIFTBOT_REMEDIATION_PLAN.md).

State of the work:
- Everything below is in the Ruru working tree on `main`, **uncommitted**.
- Nothing was published, and no production configuration was changed.
- No SwiftBot code, test or binary was run.

**How to read the status column:**

| Status | Meaning |
| --- | --- |
| **Fixed** | Implemented, with a deterministic regression test that fails against 0.2.0 behaviour, and where relevant a chaos scenario rerun showing the changed outcome. |
| **Fixed (opt-in)** | Fixed for clients or services that use the new mechanism. The legacy path keeps 0.2.0 behaviour until the operator turns on the setting named. |
| **Mitigated** | The impact is reduced or bounded. The cause is not removed. |
| **Planned** | Specified in the SwiftBot plan, not implemented. |
| **Open** | Not addressed in 0.2.1. |
| **Accepted** | A deliberate trade-off, unchanged. |

## 1. Verdict

**Ruru's P0 and P1 findings are resolved, with the evidence below. The fundamental ownership invariants were retested and hold in every scenario except one, which is accepted and unchanged.**

**Final retest:**
- the full chaos tier (`Scripts/Chaos/run_chaos.sh --full`) plus `AuthorityCampaign`, on the final code: **83 scenarios plus 2 campaign tests, 0 test failures**;
- the unit suite: **345 WitnessKit and 23 RuruClient tests, 0 failures**.

Archived evidence:
- 0.2.1 results: `Documentation/Audit/2026-12/fixed-chaos-0.2.1/`;
- 0.2.0 baseline: `Documentation/Audit/2026-12/baseline-chaos/`.

**Across all 83 scenarios:**

| Measure | Count |
| --- | --- |
| Participant ownership overlaps | 0 |
| Definite authority overlaps | 0 |
| Term violations | 0 |
| Term reuse | 0 |
| Same-term grants to two instances | 0 |

The one scenario where safety does not hold, as in 0.2.0, is 16 (`sigstop-owner`). A process paused after its own check lands 3 effects up to 3.8 s past its deadline. That is FO-13, accepted: no authority can fence a client that is frozen mid-send, and SwiftBot plan B2 bounds it on the client side.

**Three scenarios that violated safety in 0.2.0 now hold:**
- 17, duplicate identity: 30.0 s of overlap in 0.2.0;
- 17b, zombie restart: 16.5 s of overlap;
- 26a, randomised faults: 2 same-term grants to another instance.

**The chaos rerun found three defects in the first 0.2.1 implementation.** Each was fixed and retested, as described in §2 and §4:
1. A damaged high-water record let DuckDB checkpoint the WAL during a refused start.
2. Plain FIFO eviction lost renewals under fast floods.
3. The analyser could not order a release that was still in flight.

**What remains:**
- the opt-in protections (sessions, shared token) take effect only once SwiftBot 2.0.2 is deployed and the operator tightens the service (stage C of the SwiftBot plan);
- the SwiftBot findings are planned, not implemented;
- the residuals in §6.

## 2. Ownership invariants retested

These are the invariants the audit's safety claims rest on.

1. **S1:** no two different processes hold valid permission for one service at the same time.
2. **S2:** a term, once acknowledged, is never issued again or decreased, through crash, power loss, rollback or restore.
3. **S3:** a restart never lets a grant overlap one that may still be outstanding.
4. **S4:** an expired or released grant is never revived; a delayed message from an earlier session never affects a newer one.
5. **S5:** unauthenticated or other-identity traffic cannot cost a healthy owner its lease.

The scenario numbers are 0.2.0 → 0.2.1, from the archived summaries.

| Scenario | Invariant | 0.2.0 | 0.2.1 |
| --- | --- | --- | --- |
| 17 duplicate identity (same node ID, two processes) | S1 | **1 overlap, 30.0 s**, same term to another instance | 0 overlaps, 0 transitions, the second process refused |
| 17b zombie restart, same identity | S1, S4 | **1 overlap, 16.5 s** | 0 overlaps |
| 04 authority SIGKILL (10 s, 30 s) | S3, FO-06 | 1 ownership loss each; gaps 2.4 s and 5.7 s | 0 transitions, 0 losses, 0 s gap: the session resumes |
| 06 repeated authority restarts (SIGKILL, reopen) | S2, S3 | 1 loss each; gaps 15.2 s and 14.7 s | 0 transitions, 0 losses, 0 s gap; terms never regress |
| 20 storage corruption (29 variants), see §4 | S2, S3 | **SIGKILL plus WAL deleted or truncated: term regressed, 0 s quarantine** (3 variants) | No regression in any variant; every reopen quarantines for the full lease (≈10 s); every refused start leaves the files byte-identical |
| 09 one-way response loss (3 variants) | CH-01, S1 | The standby starved: up to a 52.8 s gap with no owner (retry 250 ms) | The standby takes over: at most one phantom term, maximum gap 19.1 s, 0 overlaps |
| 13 lost success responses | S4 | 3 same-term grants to another instance | 0 |
| 14 duplicated and reordered requests | S4 | 0 overlaps | 0 overlaps |
| 16 owner paused by SIGSTOP | FO-13 (accepted) | Unsafe: 3 late effects | Unsafe: 3 late effects, up to 3.8 s (unchanged by design) |
| 18 rotation and revocation | SEC-N-01/02 | Safe | Safe |
| 22 backup and restore | S2 | Safe; 302 s quarantine | Safe; 303 s quarantine |
| 24a health flood (64 threads) | S5 | Owner lost its lease: 22.4 s with no owner; owner valid 51.6% of the flood (first 0.2.1 run, FIFO eviction) | 0 losses, 0 s gap, **100%** |
| 24e slowloris (24, 32, 64) | S5 | Owner lost its lease (32 and 64): gaps of 7.2 s and 6.1 s; owner valid 28.1% (64, first 0.2.1 run) | 0 losses, **100%** each |
| 24b, c, d, f, g (unauthenticated, web, coordination, slowloris with 30 s lease, mixed) | S5 | Up to 3 losses each | 0 losses in every variant |
| 25 graceful failover, 120 cycles | S1 | Safe | Safe; 79 releases still in flight when the next grant was requested, each ordered by the authority's own transition log (below) |
| 25b crash failover, 15 cycles | S1 | Safe | Safe |
| 26a, b, c randomised faults | all | 26a **unsafe** (2 same-term grants to another instance); 26b and 26c 1 each | All safe, 0 same-term grants to another instance |
| AuthorityCampaign (seeded partitions, real-clock takeover) | S1–S4 | Passed | Passed |

**Availability costs, safety unaffected:**
- 13 (lost responses) gap: 2.1 s → 10.1 s;
- 26a gap: 19.7 s → 28.6 s; 26b: 7.4 s → 17.3 s.

These are the accepted crash-relaunch and lost-acquire trade-offs: a new instance waits for the old grant to expire (R5).

**The analyser's ordering check.** 0.2.1 releases take about 81 ms, because they write the high-water record. So in scenario 25 the standby's acquire was often forwarded while the release was still in flight, and proxy timestamps alone cannot order the two. The chaos authority now exports the store's transition log. Its ids are assigned inside the same serial transaction as each grant and release. A grant is cleared only if that log shows the release was applied first. This happened 79 times; no grant was cleared without that evidence.

**Ambiguous pairs.** The analyser also reports 33 "possible" overlaps, all in 09 (reset, 250 ms retry). Each is a pair where the standby's grant completed after the earliest instant at which one of the partitioned owner's phantom renewals could have expired. Request latency hides the exact expiry instant. The owner never received those renewals (they are the lost responses), and participant overlaps there are 0. The 0.2.0 baseline reported 1 such pair.

## 3. Finding-by-finding status

Test names are in `Tests/WitnessKitTests/` unless prefixed `Client:` (`Clients/RuruClient/Tests/RuruClientTests/RuruClientTests.swift`) or `Chaos:` (`Tests/ChaosTests/`, run by `Scripts/Chaos/run_chaos.sh`).

### 3.1 Failover and storage (Ruru)

| ID | Sev. | Status | Implementation | Regression evidence | Residual risk |
| --- | --- | --- | --- | --- | --- |
| FO-01 | High | **Fixed (opt-in: Require lease sessions)** | Lease sessions: per-process `instanceID`, per-acquire secret `leaseID`, stored as SHA-256. A live session refuses every other instance with 409 and records a `DuplicateInstance` event. Legacy requests never match a session lease. `requireLeaseSessions` refuses legacy requests (403) before reading lease state. | `LeaseSessionTests.testSecondProcessWithTheSameNodeIDCannotShareRenewOrReleaseTheSession`, `…testLegacyRequestsCannotRideRenewOrReleaseASessionLease`, `…testRequiredSessionsRefuseLegacyRequestsBeforeReadingState`; `ChaosRegressionTests.testDuplicateProcessIsRefusedTheLiveGrant`, `…testLegacyDuplicateIdentityIsClosedByRequiringSessions`. Chaos: 17 and 17b, see §2. | Legacy clients sharing a node ID still overlap until the service requires sessions. A crashed session client waits up to L to reacquire (design §2). |
| FO-02 | High | **Fixed** | Durable high-water record `Authority/leases.highwater`: SHA-256 framed, F_FULLFSYNC plus rename plus directory sync, written before any new term is acknowledged and before the DuckDB commit. Startup verifies it **before** DuckDB is opened. It fails closed, leaving files untouched, when the record is missing, damaged, older than the database, or from another authority, or when the database was deleted. 0.2.0 databases migrate with +1,000,000 and a 300 s quarantine. | `HighWaterRecordTests` (14 tests), including rollback, repeated rollback, missing, damaged, older, foreign, deleted DB, migration, interrupted migration, failed write grants nothing, written before every new term, and `testRefusedStartAfterCrashLeavesDatabaseAndWALUntouched`. Chaos: 20 (29 variants), see §4. | R1: rolling back the database **and** the record together to an older consistent copy is not detectable on one Mac. DuckDB itself still does not F_FULLFSYNC, so non-term rows (history, names) can be lost on power failure. |
| FO-03 | High | **Fixed (opt-in)** | Renew and release must match (node, instance, session hash, term). The client never reuses a secret after a grant or a release. | `LeaseSessionTests.testDelayedReleaseCannotEndANewerSessionOfTheSameNode`, `…testCancelledRequestChangesNothing`. Chaos: 14. | Legacy clients: unchanged until sessions are required. |
| FO-05 | Medium | **Mitigated** | A random lineage is stamped in both the record and the DB, so mixing files from two authorities fails closed. | `HighWaterRecordTests.testRecordFromAnotherAuthorityFailsClosed` | A complete copy of the authority folder, running on a second Mac, is still a second authority. Binding to the hardware UUID is P2. |
| FO-06 | High | **Fixed (opt-in)** | During quarantine only the recorded session may resume, at its recorded term. That resumption ends the quarantine for that service. A resume never shortens an outstanding longer grant. | `LeaseSessionTests.testOnlyTheLastSessionResumesDuringQuarantine`, `…testResumeNeverShortensAnOutstandingLongerGrant`, `…testReleaseDuringQuarantineEndsItWithoutReissuingTheTerm`, `…testQuarantineSurvivesRepeatedRestartsUntilResumed`, `…testLegacyOwnerWaitsOutQuarantineAsBefore`. Chaos: 04 and 06, see §2. | Legacy owners still lose ownership at every Ruru restart. The 0.2.1 upgrade itself quarantines for up to 300 s once. |
| FO-07 | Low | **Fixed** | Quarantine is per service: start time plus that service's `maxExpiresIn`, and only where a grant may be outstanding. | `HighWaterRecordTests.testReleasedServicesAreNotQuarantinedButOutstandingOnesAre` | — |
| FO-08 | Low | **Mitigated** | Routing runs in a task that is cancelled when its connection closes or times out. `LeaseStore.apply` refuses a cancelled task before touching state. | `AdmissionTests.testAbandonedRequestNeverChangesOwnership`, `LeaseSessionTests.testCancelledRequestChangesNothing` | A request already inside `apply` when its credential is revoked can still complete. Revocation never shortens a grant (FO-09). |
| FO-09 | Info | Accepted | — | — | Revoked holder keeps acting until its deadline. |
| FO-10 | Low | **Mitigated** | Terms can no longer regress (FO-02), which removes the trigger. No distinct `authority_term_regressed` error was added. | Covered by the FO-02 tests | SwiftBot SB-13 remains (planned B5). |
| FO-11 | Low | **Fixed** | Restore takes the maximum of the backup, the live database and the high-water record, then writes a new record. | `BackupTests.testRestoreStartsAboveTheHighWaterRecordWhenTheDatabaseIsLost` (new), plus the existing restore tests. Chaos: 22. | If the record is also lost, restore falls back to backup plus 1,000,000, as in 0.2.0. |
| FO-12 | Low | Open | — | — | No App Nap or idle-sleep assertion. Liveness only. |
| FO-13 | Medium | Accepted | — | Chaos: 16 (unchanged by design) | Work that passed its check before a process pause can land after the deadline. This is a client-side margin (SB-02 plan). |
| FO-14 | Low | **Fixed (docs)** | STORAGE.md (high-water, per-service quarantine, health), LEASE_REFERENCES.md "Lease sessions", the RuruClient README, OPERATIONS.md and openapi.yaml were corrected. | — (docs) | — |
| FO-15 | Low | Open | — | — | Presence uses `systemUptime`; previous-token grace uses the wall clock (now checked at authentication, SEC-N-08). |
| FO-16 | Info | Accepted | — | — | — |
| FO-17 | Low | Open | — | — | Preferred Primary remains advisory. |
| CH-01 | Medium | **Fixed (authority side)** | One grant per session. The hashes of the last 128 ended sessions per service are refused with 409 `lease_session_ended`, so a node that never hears its answers cannot keep re-acquiring with the same secret. | `ChaosRegressionTests.testOneWayResponseLossCannotStarveAHealthyStandby`, `…testEndedSessionCannotAcquireAgain`. Chaos: 09, see §2. | The record is in memory, so each authority restart allows at most one more phantom grant, after quarantine. Client acquire backoff and jitter are P2. Legacy clients are unchanged. |
| DISK-01 | Low | Open | The storage probe every 15 s reports health accurately. It does not reopen DuckDB. | Chaos: 21 (baseline) | Stays 503 after space is freed, until restart. Fails closed. |

### 3.2 Network and credential security (Ruru)

| ID | Sev. | Status | Implementation | Regression evidence | Residual risk |
| --- | --- | --- | --- | --- | --- |
| SEC-N-01 | High | **Fixed (opt-in for unpaired nodes)** | The shared token gets 403 `forbidden_node` for any node ID that has its own node token, on the lease, presence, operational status and coordination routes. A per-service **Accept the shared service token** setting returns 401 on every route when off. Session releases need the session secret, so even an unpaired session owner cannot be force-released. The revoke dialog warns that the shared token can still act. | `SharedTokenIsolationTests.testSharedTokenCannotActAsAPairedNode`, `…testSharedTokenCannotReportForAPairedNode`, `…testDisallowedSharedTokenIsRefusedEverywhere`, `…testSharedTokenStillServesUnpairedNodesWhenAllowed`; `ChaosRegressionTests.testRevocationNeverGrantsAgainAndSharedTokenCanBeTurnedOff`. Chaos: 18. | While the shared token is accepted, it can still act as an **unpaired** legacy node. A revoked node, now unpaired, can be impersonated until the shared token is turned off. No alert fires on shared-token lease actions. **Correction:** the audit called this "takeover, not split-brain". That is wrong, see §5. |
| SEC-N-02 | Medium | **Fixed** | Rotation offers **No grace (key leaked)**. Grace 0 keeps no previous token, so the old one stops working immediately. | The WitnessKit behaviour is covered: with no previous token, the old token is refused (`SharedTokenIsolationTests`). The app-layer option was checked by code inspection only. | The UI path has no automated test. |
| SEC-N-03 / 04 | High | **Fixed** | Two-pool admission:<ul><li>Untrusted pool: 24 connections, 2 s deadline. `AdmissionGate` classifies each connection on the network queue as soon as its bytes arrive. A connection whose bearer token verifies is never evicted. Eviction order: known-unauthenticated, then in-flight unauthenticated requests (at the ceiling), then unread connections older than 250 ms; otherwise the newcomer is refused. The first version evicted the plain oldest connection, and chaos 24a and 24e-64 showed renewals evicted under about 1,100 connections a second (§2).</li><li>Trusted pool: 16 connections after the bearer token verifies, 5 s deadline.</li><li>Per-identity limit of 4 per class.</li><li>Non-lease routes limited to 6.</li></ul> | `AdmissionTests.testIdleAndSlowSocketsCannotBlockLeaseRenewal` (60 sockets, renewal < 1 s), `…testUnauthenticatedConnectionFloodCannotEvictRenewals` (48 reconnecting flooders, 20 renewals), `…testAdmissionGateClassifiesFromTheFirstBytes`, `…testUntrustedConnectionsAreClosedAfterTheirDeadline`. Chaos: 24a, 24e and 24g now **assert** no ownership change, see §2. | A volumetric flood beyond the Mac's accept rate. That belongs at the edge (Cloudflare). |
| SEC-N-05 | Medium | **Mitigated** | `/health` is answered without the lease actor. Per-identity caps are keyed by (cluster, node, class), so one node's coordination traffic cannot use up its own or another node's renewal slots. Lease requests refused for capacity get 503 plus `Retry-After: 1`. | `AdmissionTests.testHealthAndPerIdentityLimitsWhileTheLeaseActorIsBusy`; `CoordinationTests` concurrency. | The trusted pool (16) is shared. A holder of the shared token can name several node IDs and fill it; two compromised node tokens can too. This is closed for the shared token when it is turned off. A per-credential cap is a follow-up. |
| SEC-N-06 | Low | Open | — | — | Global pairing throttle; per-source throttle is P2. |
| SEC-N-07 | Medium | **Fixed** | Approving a pairing request for an already-paired node ID throws unless the operator explicitly confirms the destructive **Replace…**. The request list shows the node ID and "Replaces paired server …". | Code inspection (app layer, `WitnessAppModel.approvePairing(_:replacing:)`). | No automated UI test. |
| SEC-N-08 | Medium | **Fixed** | The previous shared token's expiry is checked at authentication, without needing a reconfigure. | `SharedTokenIsolationTests.testExpiredPreviousSharedTokenIsRefusedWithoutReconfiguration` | Wall-clock based (FO-15). |
| SEC-N-09 | Medium | **Fixed** | RuruClient sends only over HTTPS or loopback HTTP, refuses redirects, defaults to an ephemeral session, and redacts the token. | `Client: RuruClientTransportAndSessionTests` (9 tests) | Callers that supply their own `URLSession` still get the redirect refusal; its cache settings are theirs. |
| SEC-N-10 | Low | **Fixed** | As SEC-N-01, on presence, operational status (now 403 `forbidden_node`) and coordination reports. | `SharedTokenIsolationTests.testSharedTokenCannotActAsAPairedNode` (participant report), `…testSharedTokenCannotReportForAPairedNode` (operational status and coordination) | Unpaired nodes, while the shared token is accepted. |
| SEC-N-11 | Low | Accepted | — | — | `0.0.0.0` bind is cleartext on the LAN. |
| SEC-N-12 | Low | **Mitigated** | Bounded by the 2 s untrusted deadline and the 8 KiB header cap. | `AdmissionTests.testUntrustedConnectionsAreClosedAfterTheirDeadline` | Per-chunk re-parse remains. |
| SEC-N-13, 14, 15, 16, 17 | Info | Open | — | — | Unchanged (parser strictness, cluster-ID oracle, presence purge, lease-route node ID validation, pasteboard flags). |

### 3.3 Application, release and dependency security (Ruru)

| ID | Sev. | Status | Implementation | Regression evidence | Residual risk |
| --- | --- | --- | --- | --- | --- |
| SEC-A-01 | High | **Fixed** | Sparkle pinned at 2.10.1 (`project.yml`). `validate_sparkle.swift` requires an embedded Sparkle of at least 2.9.6. | `Scripts/validate_sparkle.swift` on the Debug build: "Embedded Sparkle 2.10.1", preflight passed. The bundled framework `Info.plist` shows 2.10.1. | SwiftMiner (2.9.5) and SwiftBot share the signing key and must also be upgraded (SEC-A-05; SwiftBot plan B5). |
| SEC-A-02 | Medium | Open | — | — | Legacy login Keychain items migrate with the user. The data-protection Keychain is P2. |
| SEC-A-03 | Medium | **Mitigated** | `ConnectorRecord`, a 0600 `O_NOFOLLOW` file, records the pid, kernel start time and executable path. At launch Ruru stops a recorded cloudflared only if it is an exact match and orphaned (parent launchd): SIGTERM, then SIGKILL. | `AdmissionTests.testRecordedConnectorIsStoppedAndTheRecordRemoved`, `…testLiveChildOfAnotherProcessIsNotAnOrphan`, `…testReusedPIDOrDifferentProgramIsNeverSignalled` | An orphan persists until Ruru is next launched. Another local process can still bind a free port first (the user did not want dedicated accounts). |
| SEC-A-04 | Medium | Accepted (operational) | — | — | OpenCore host protections are outside the app. |
| SEC-A-05 | Low | Open | — | — | One EdDSA key across four products. `SUVerifyUpdateBeforeExtraction` limits archive-type confusion. |
| SEC-A-06 | Low | **Fixed** | `SUVerifyUpdateBeforeExtraction` YES. The validator requires it. | The built `Info.plist` has `SUVerifyUpdateBeforeExtraction` = true, and the validator passed. | `SURequireSignedFeed` not set. |
| SEC-A-07 | Low | **Fixed (not exercised)** | `validate_release.swift --distribution` checks codesign, Team ID, empty entitlements, spctl and stapler. | Only a non-distribution build was available locally; ShipHook's signed archive must be checked with `--distribution` before release. | — |
| SEC-A-08 | Low | **Mitigated** | `Resources/cloudflared.sha256` is recorded and checked by the validator. The vendoring script verifies Cloudflare's Developer ID on each slice. | `Resources/cloudflared` hashes to the recorded `6583c9d9…a19d`. The copy inside the app is re-signed by the build phase, so it is a different file (`648c2929…`). The validator checks the vendored input plus the bundled copy's hardened-runtime signature, not that the two have identical code. | The bundled binary is still 2026.10.7, while upstream is 2026.12.0. The vendoring script was not run. |
| SEC-A-09 | Low | Open | — | — | `URLSession.shared` is still used for Notify! validation (`RuruAlerts.swift:93`). |
| SEC-A-10, 18 | Low / Info | Open | — | — | Export and settings files are written with the umask mode. |
| SEC-A-11 | Low | Open | — | — | Restore files are not authenticated. |
| SEC-A-12 | Low | Open | — | — | cloudflared inherits the GUI environment. |
| SEC-A-13 | Info | Accepted | — | — | Admin-user deployment. Dedicated accounts were declined. |
| SEC-A-14 | Low | Open | — | — | Actions pinned by tag; XcodeGen unpinned in CI. |
| SEC-A-16 | Info | **Fixed** | `RuruConfiguration` redacts the token from `description`, `debugDescription` and its mirror. | `Client: testTokenNeverAppearsInDescriptions` | — |
| SEC-A-19 | Low | Open (latent) | — | — | Shelved WebUI, excluded from builds. |

### 3.4 SwiftBot

None of these is implemented. The coordinated plan and the order of upgrade are in [SWIFTBOT_REMEDIATION_PLAN.md](SWIFTBOT_REMEDIATION_PLAN.md). Ruru 0.2.1 is compatible with SwiftBot 2.0.1 as a legacy client (plan §1).

| ID | Sev. | Status | Plan | What Ruru 0.2.1 already contributes |
| --- | --- | --- | --- | --- |
| SB-01 | High | **Planned** (B1) | Remove the "Stay as Primary" policy and its output bypass. | — |
| SB-02 | High | **Planned** (B2) | A send-time permit with a generation, a 15 s stop margin, 5 s mutating timeouts, and a cancel-and-drain before release or handback. | — |
| SB-04 | Medium | **Planned** (B3) | Voice, announcer and recording follow ownership. | — |
| SB-05 | High | **Planned** (B4) | Process `flock`, and an enrolment bound to the hardware UUID. | Ruru refuses a second process with the same node ID once SwiftBot sends sessions: chaos 17. |
| SB-06 | Medium | **Planned** (stage D) | Deterministic nonces with `enforce_nonce`, and journal push on change. | — |
| SB-07, 08, 09, 10, 13 | Low | **Planned** (B5) | No-redirect session; treat 401/403 as lost; deadline-aware ownership; release on late reply; persisted term. | RuruClient 0.2.1 refuses redirects by default (SB-07 is closed once SwiftBot uses its default session). |
| SB-14 | Info | **Fixed by configuration** (stage C) | — | Turn off the shared token. |
| SB-03 | Medium | Open | Not in this plan: a will-sleep handler. | B2's re-check after every wait removes the unsafe half: a parked send that resumes after wake. |
| SB-12 | Low | Accepted | — | — |

## 4. Storage chaos (scenario 20)

Each copy of a seeded authority is damaged in one way, then opened.
- The seeded authority acknowledged term 9 and has a 10 s lease.
- It is stopped either by SIGKILL, which leaves commits in the WAL, or cleanly.
- After opening, a new node requests a grant.

Results are in `fixed-chaos-0.2.1/20-corruption-results.json`, against the baseline file of the same name.

| Damage | 0.2.0 | 0.2.1 |
| --- | --- | --- |
| SIGKILL, then WAL deleted, truncated by half, or with its last 64 B truncated | **Opened with 0 s quarantine and term regressed** (granted ≤ 9) | Opens; quarantine ≈ 10 s; next term 10 |
| SIGKILL, then WAL middle flip | Opened, term regressed | Refuses to start; files preserved |
| SIGKILL, then DB middle flip | Refused | Opens: the record proves term 9. Quarantine ≈ 10 s; next term 10 |
| Clean stop, then DB middle flip | Opened | Refuses to start; files preserved |
| Intact (SIGKILL or clean) | Opened, quarantine 10 s | Opened, quarantine 10 s, next term 10 |
| DB truncated, zeroed, header or tail flip; DB deleted with marker kept; marker deleted; WAL tail flip | Refused | Refused; files preserved |
| High-water record deleted, damaged, rolled back to an earlier copy; DB and WAL deleted with markers kept (new in 0.2.1) | — | Refused in every case; files byte-identical before and after |

**Corrected during this work.** The first 0.2.1 run showed that a damaged record, combined with a SIGKILL-era WAL, let DuckDB replay and checkpoint the WAL as the refused open closed. The database file grew and the WAL vanished, although nothing was granted. The fix: `LeaseDatabaseSetup.prepare` verifies the record before DuckDB is constructed. Evidence:
- regression test: `HighWaterRecordTests.testRefusedStartAfterCrashLeavesDatabaseAndWALUntouched`;
- the final run shows `preserved: true` for every refused variant.

## 5. Correction to SEC-N-01

The audit says a leaked shared token gives "a takeover, not split-brain" because the real owner fails safe.

**That is wrong.** After a shared-token force-release:
- a standby acquires within about one poll interval (about 6 s);
- the former owner keeps acting until its next renewal is refused: typically up to 5 s for SwiftBot;
- if its renewals were already failing for another reason, it keeps acting until its local deadline: up to 298 s.

Two node IDs then hold valid permission at the same time. That violates S1.

SEC-N-01 should be read as split-brain-capable: High, and Critical for a leaked token. The 0.2.1 fixes close it in layers:
1. Paired nodes can no longer be impersonated.
2. Session releases need a secret the shared token cannot know.
3. The shared token can be turned off.

## 6. Residual risks that remain after 0.2.1

| # | Risk | Why it remains | How to close |
| --- | --- | --- | --- |
| R1 | Consistent rollback of both the database and the high-water record | One Mac cannot tell an old consistent pair from the current one | Off-host witness of the high-water mark (out of scope: no cloud dependency) |
| R2 | Legacy-protocol clients keep 0.2.0 semantics (FO-01, FO-03, FO-06, CH-01) | Compatibility for SwiftBot 2.0.1 | SwiftBot 2.0.2, then **Require lease sessions** |
| R3 | The shared token can act as unpaired nodes | Compatibility | Pair every node, then turn off **Accept the shared service token** |
| R4 | At most one phantom grant per authority restart under one-way response loss | Ended sessions are remembered in memory only | Persist the ended-session hashes in the high-water record (P2) |
| R5 | A crashed session client waits up to L to reacquire | Safety over availability (design §2) | Host-locked session persistence (P2) |
| R6 | The trusted pool can be filled by a holder of the shared token or by several compromised node tokens | One shared pool of 16 | A per-credential cap (follow-up) |
| R6b | A connection flood above the authority's accept rate fills the kernel listen backlog, so renewals are refused before admission sees them. The chaos floods reached about 1,100–1,200 connections a second on DevMini; the 2012 Mac mini will be lower. | One process accepting on one listener | A Cloudflare rate-limit or WAF rule on the tunnel hostname (operational P0) |
| R7 | An orphaned cloudflared survives until Ruru is relaunched | Reaping happens at launch | A launch agent (out of scope: no login registration) |
| R8 | Discord effects are not fenced; SwiftBot send-time gating is not implemented yet | SwiftBot work is planned only | SwiftBot plan B1–B5 |
| R9 | The open Low and Info items above | Deferred by priority | ROADMAP P2 and P3 |

## 7. What this evidence does not cover

- Every result here comes from DevMini (Apple silicon, macOS 27). No run on the Intel 2012 Mac mini or on macOS 15 Sequoia.
- No real power loss: F_FULLFSYNC ordering was tested through SIGKILL and through file images taken while the authority was open, not by cutting power.
- No signed or notarised build: ShipHook was not invoked.
- No SwiftBot process: SwiftBot runs were not allowed.
- No traffic through a Cloudflare tunnel.
- One unit test was timing-sensitive under full-suite disk load: `AdmissionTests.testHealthAndPerIdentityLimitsWhileTheLeaseActorIsBusy`.
  - It failed once in four full runs. Beta was admitted, but closed at the 5 s processing deadline because a F_FULLFSYNC was slow.
  - The assertion now separates "refused by admission", which is an immediate 503 or 429, from "admitted but storage slow".
  - The final full run passed.
