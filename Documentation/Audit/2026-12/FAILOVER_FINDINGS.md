# Failover/ownership core findings (subagent report, saved by integrator; condensed but complete)
Scope 0.2.0 cbf77aa & HEAD 1bf3304 (identical core). Model: `failover_model.py` in this folder (python3 -I). DuckDB 1.1.3 source inspected.
Integrator verified FO-02: duckdb-swift Sources/Cduckdb/duckdb/src/common/local_file_system.cpp:673-678 FileSync = plain fsync(fd), no F_FULLFSYNC anywhere in checkout.

## Invariants
Notation L lease 10-300; m=min(2,d/10); ρ clock-rate error. Assumptions A1 one authority per DB (file lock); A2 storage keeps acknowledged commits; A3 |ρ|d<m; A4 one process per nodeID; A5 every side effect checks deadline and completes within m.
S1 at most one holding PROCESS per service: VIOLATED (FO-01, FO-03, FO-04, FO-02 power loss, FO-05 second authority).
S1' at most one holding nodeID: HOLDS under A1-A3,A5 (actor serializes; other-node acquire only after stored expiry (LeaseStore.swift:84,88); client deadline <= send+d-m <= authority+d-m; restart grants nothing before init+longest stored duration).
S2 terms monotonic: holds under A1,A2 (restart keeps term :96-107; restore +1e6 LeaseBackup.swift:183-187); violated by power loss, second authority; same-node live re-acquire reuses term (:88-94).
S3 durable before reply: holds for process crash (WAL written+fsynced storage_manager.cpp:297-303, write_ahead_log.cpp:412-424); violated for power loss (FO-02).
S4 no restart/restore overlaps earlier grant: holds given S3 (renew stores remaining :128-130; quarantine from init :67; expiry never cleared; restore 300 s).
S5 expired renewals never revive: HOLDS (:84,115).
S6 client deadline <= authority expiry: HOLDS (send-time; renew race bounds blocking RuruClient.swift:197-212,443-460; 2ρL@100ppm/300s=0.06 s << m).
S7 no reentrancy read->commit: HOLDS (apply synchronous; currentClusters updated after COMMIT :136-138).
S8 revocation admits no new requests: holds except already-authenticated in-flight (FO-08).
L1 failover <= remaining + ~6 s (polls 5 s ±20% RuruClient.swift:405,486; SwiftBot ClusterCoordinator.swift:288-290).
L2 grants resume after restart within longest stored duration: holds, but global & inflated (FO-07).
L3 owner survives authority outage < remaining-m: holds for network outages; FAILS for authority restarts (FO-06).
L4 no permanent lockout: weak (FO-10).

## Findings
FO-01 High/High Confirmed: concurrent valid grants for processes sharing nodeID. LeaseStore.swift:88-94 (live, owner==nodeID, req term<=stored -> existing grant); :115 renew/release check nodeID+term only; RuruClient.swift:166,174-176 fresh process highestTerm 0; SwiftBot nodeID persisted MeshCredentialEnrollment (ClusterModels.swift:420; AppModel+MeshRecovery.swift:56-59). Root cause: ownership bound to self-asserted durable nodeID; crash-relaunch re-grant indistinguishable from concurrent duplicate. Trace T1 L=300: t0 P1 acquires term1; t10 P2 same nodeID acquires -> term1 290 s; both renew extending for both; t20 P2 releases, t22 bot-b acquires term2; P1 learns at next renew (5 s SwiftBot / L/3 maintain). Overlap unbounded with identical terms -> fencing can't separate. Realistic: launching bot binary twice on live host. Fix (backward compatible): optional instanceID = SHA256(IOPlatformUUID || install nonce) + client flock single-instance; column leases.owner_instance default ''; live same-node acquire re-grants only if stored instance empty / request has none (legacy) / equal, else 409 ownership_held; renew/release with non-empty stored instance & differing/missing request -> 409 ownership_expired_or_changed; DuplicateInstance event + Critical alert; capabilities.leaseInstance v1; echo instanceID in grant; existing fields/codes unchanged. Phase 1 detect/alert; phase 2 per-service require toggle. Interim: alert when one (nodeID,term) renews from two source addresses. Tests: different instance 409; wrong-instance renew/release 409; legacy unchanged; same-instance relaunch immediate; mismatch event+alert.

FO-02 High / conf Med-High / Theoretical (mechanism confirmed) / low likelihood: grants not durable across power loss. project.yml:27-29 DuckDB 1.1.3; FileSync plain fsync (local_file_system.cpp:673-678) via wal.Flush()->writer->Sync(); LeaseStore.swift:136-139 reply after COMMIT; :44-53 quarantine counts only expiry>0; LeaseDatabaseSetup.swift:65-72 markers plain fsync. Apple fsync(2): data may stay in drive cache/reordered; only F_FULLFSYNC guarantees stable storage. Trace T3: row released (owner '', term1, expiry0); t100 bot-b acquires term2 & gets reply; t101 power cut, WAL tail lost; t190 restart, longest stored duration 0 -> no quarantine; bot-c acquires term2 again while bot-b valid to ~398. S1,S2,S4 violated with equal terms. Fix: after COMMIT before reply fcntl(F_FULLFSYNC) on fd for .wal/.duckdb (flushes whole device cache); on failure 503 + degraded; same for markers & restore rename. Defence in depth: on every start raise all terms by K (e.g. 1000) in one fully-synced txn and quarantine >= longest CONFIGURED lease. Cost ~1-20 ms/commit SSD. Tests: flush failure 503 with row committed; quarantine >= configured on released-only DB; durable startup bump; manual power-cut drill.

FO-03 Medium Confirmed (model T2): delayed release frees re-acquired same-term lease. LeaseStore.swift:114-123, 88-94; RuruClient.swift:215,416; SwiftBot AppModel+MeshRecovery.swift:79,100-107 (release try?). R1 release delayed (CF edge may hold origin request ~100 s); client re-acquires (same term since lease still live); R1 lands, releases; bot-b acquires term2 while bot-a trusts deadline. Fix: random leaseID minted per acquire incl. re-grants; release carrying leaseID must match; legacy without keeps semantics; client: after uncertain release don't re-acquire until old deadline. Test: late release with stale leaseID rejected.

FO-04 Medium Confirmed by design: shared token any nodeID (WitnessHTTP.swift:146-149, 218-221; /v1/service exposes owner & term 331-340). Fix: per-service disable shared-token lease actions; UI shows nodes still on shared token; alert on shared-token lease action.

FO-05 Medium (high impact/low likelihood) Theoretical: no authority identity. LeaseModels.swift:21-25 grant has no authority field; CloudflareTunnelClient.swift:97-108 adopts existing tunnel with same name; WitnessInternetAccess.swift:9,12 tunnel name ruru-<instanceID> from config. Good: RuruBackup.swift:30-35 resets tunnel on export; WitnessInternetAccess.swift:82-86 refuses hostname pointing to other tunnel; RuruBackup.swift:72-102 keeps Authority/ out of Time Machine & fails closed if DB missing. Gaps: full clone (Migration Assistant direct, CCC, VM copy; exclusion honouring untested) copies DB, tunnel ID, Keychain -> two cloudflared connectors on one tunnel, CF load-balances, two authorities identical terms diverge. Fresh install starts term1; SwiftBot minimumTerm only delays (FO-10). Fix: authority table (authorityID, hardware UUID, lineage); fail closed if hardware UUID differs; restore rotates ID, appends lineage; return authorityID in grants & /v1/service; clients pin; alert on foreign tunnel connector.

FO-06 Medium availability Confirmed (model T4): every Ruru restart ends current ownership. LeaseStore.swift:77-78 all 503 in quarantine; RuruClient.swift:373-393. Owner stops at last renew + L - m; quarantine ends crash + R + L; gap ≈ R + 2-12 s at any L. Sparkle update ~10-20 s; mini reboot minutes. Fix (Chubby §2.9): during quarantine accept renew whose (nodeID,term)==stored (owner,term) & row not ownerless; expiry=now+L new epoch, mark current; others still wait; restored rows fully quarantined. Requires FO-02 first. Tests: renew in quarantine OK; other node 503; wrong term 409; restored rows refuse.

FO-07 Low Confirmed: quarantine global & inflated by stale rows. LeaseStore.swift:44-53,67; LeaseBackup.swift:240-243; WitnessAppModel.swift:1124-1125. Removed services/restored never-reacquired rows keep expiry>0 duration 300 forever -> every restart 300 s for all services. Fix: per-cluster recoveringUntil; after served quarantine durably set stale old-epoch rows expiry 0.

FO-08 Low Confirmed: in-flight requests outlive router swap. WitnessHTTPServer.swift:231 (await router.route on copy), 66-77; WitnessHTTP.swift:360-372 auth before await store.apply; 5 s timeout (166-169) doesn't cancel apply. Revoked-before-apply can still be granted (reply delivered if <5 s). Lease-length change mid-flight uses old length — safe (quarantine reads stored duration). Late apply after listener stop can commit after checkpointedTerms; covered by restore 1e6 + 300 s. Fix: router generation re-checked in store hop / revocation drains in-flight. Test: hook between auth and apply; revoke during -> no grant.

FO-09 Info accepted: revocation doesn't end ownership (WitnessAppModel.swift:2096-2104, 1124-1125). Correct (ending early violates S1) but holder acts up to L, sees 401, retries until deadline. UI "still owns until <t>"; optional credential_revoked code.

FO-10 Low Theoretical: term-regression lockout. LeaseStore.swift:99-102 +100 cap; RuruClient.swift:452,187-194; SwiftBot AppModel+MeshRecovery.swift:74-82. Authority term >100 below client highest -> 400 for process life; minimumTerm raises 1 per acquire/release -> gap 5000 takes hours. Fix: distinct authority_term_regressed + alert; minimumTerm steps up to +100.

FO-11 Low Theoretical: restore margin overrun. LeaseBackup.swift:176 (try? readTerms -> empty); termMargin 1e6 (:146). Compromised node +100/acquire passes 1e6 in ~14 h if live DB unreadable. Fix: synced term high-water file.

FO-12 Low untested: no App Nap/idle sleep protection; no beginActivity/IOPMAssertion; LSUIElement (project.yml:110). Safety fine (ContinuousClock). Liveness: no failover while authority asleep; owners stop; race on wake. Recommend beginActivity([.userInitiated,.idleSystemSleepDisabled,.latencyCritical]) while listening (in-process assertion, not settings change; needs owner approval).

FO-13 Medium accepted: process pauses (Kleppmann). Unsafe if pause > (deadline - check) + m + standby latency; steady slack ≈ L-7 (23 s @30, 293 s @300). Discord can't fence. Mitigate: deadline check immediately before each send w/ per-effect budget; idempotency keys (term, seq).

FO-14 Low docs: LEASE_REFERENCES.md & FAILOVER_REVIEW.md say same-node re-acquire uses greater term — only after expiry; LeaseFencingTests.swift:75-90 advances clock first (live case untested). STORAGE.md "persistent before acknowledgement" fails on power loss; "renewals every 5 s" true for SwiftBot only (maintain ~L/3); "one live owner per service" is per nodeID.

FO-15 Low: ParticipantPresence.swift:97-102, WitnessHTTP.swift:285 use systemUptime (excludes sleep) -> pre-sleep presence fresh 45 s (owner-location still requires live lease). WitnessHTTP.swift:233-236 prev-token grace vs wall Date(). Fix ContinuousClock.

FO-16 Info accepted: phantom grant from delayed acquire / lost response + dead requester blocks up to L.

FO-17 Low documented: preferred primary & readiness advisory (WitnessHTTP.swift:343-355; apply never consults policy/presence/readiness; OperationalStatus.swift:4). Ruru never transfers; handback voluntary release; stale standby can acquire when free; crash-looping preferred node can flap. Recommend optional eligible-acquirers gate (409 not_eligible w/ fallback), alert > N changes/hour, client handback hysteresis (ready >=10 min, <=1 per window). Keep +100 cap.

## Lease duration table (SwiftBot renew 5 s; maintain L/3; standby poll 5 s±20%; m=2; R restart time)
| Metric | 30 | 60 | 120 | 300 (default WitnessConfiguration.swift:15-17) |
| Failover after owner host loss worst (L+6) | 36 | 66 | 126 | 306 |
| After graceful release | <=6 | <=6 | <=6 | <=6 |
| Same-host bot crash/relaunch today | relaunch | relaunch | relaunch | relaunch |
| with per-process-only instance ID | +L | +L | +L | +5 min |
| Ruru/network outage ridden (L-7) | 23 | 53 | 113 | 293 |
| with maintain (2L/3-2) | 18 | 38 | 78 | 198 |
| Bot outage per Ruru restart today | R+2-12 | same | same | same |
| with FO-06 fix max(0,R-(L-7)) | R-23 | R-53 | R-113 | 0 if R<293 |
| Restart quarantine | 30 | 60 | 120 | 300 all services |
| Pause tolerance | ~25 | ~55 | ~115 | ~295 |
| 2ρL@100ppm | 6 ms | 12 ms | 24 ms | 60 ms |
| Clone exposure | unbounded all |
Refs: Chubby 12 s + 45 s grace, conservative new-master lease approximation, lock-delay ≤1 min (Burrows OSDI 2006 §2.4, §2.8-2.9); k8s client-go 15/10/2 s, tolerant of skew not skew rate, no fencing; etcd TTL 5-60 s; ZooKeeper 2-20 ticks (4-40 s); Gray&Cheriton SOSP 1989 term trade-off. Principle: lease > authority p95 outage, <= acceptable failover. Recommendation: keep 300 s; FO-06 after FO-02; bind FO-01 instance to host; choose L from data minimizing f_host(L+6)+Σmax(0,D_i-(L-7))+f_restart·R; if p95 outage <~100 s and host losses >~4/yr, 120 s wins.

## Failure-mode matrix
1 owner app crash relaunch same host: same grant same term; resumes; OK only if old process dead (FO-01); relaunch time
2 owner host power loss/partition: expiry; standby acquires; OK; <=L+6
3 owner graceful stop: release; OK; <=6
4 owner suspended/asleep past deadline: successor granted; in-flight effects may land; residual (FO-13); <=L+6
5 duplicate nodeID (clone, 2nd launch, shared token): both renew, both act; VIOLATED (FO-01, FO-04)
6 Ruru crash/update: quarantine L, renew 503; owner stops at deadline; OK; gap ≈ R+2-12 (FO-06)
7 Ruru Mac reboot: as 6; outage ≈ R; ~0 with FO-06 at L=300
8 Ruru Mac sleeps S: leases expire; owners stop, race on wake; OK; ≈max(0,S-L+7), possible owner flip
9 Ruru-side internet/tunnel down D: owner rides L-7; OK; max(0,D-L+7)+poll; no failover during D
10 asymmetric partition: standby granted after expiry; owner stops m before; OK; ≈m+poll
11 disk full/I/O error: rollback 503 (db may be invalidated); stops at deadline; fails closed; fix disk+restart+L
12 DB corrupt/missing: fails closed (LeaseDatabaseSetup.swift:15-30; RuruBackup.swift:84-90); restore+300
13 power loss Ruru Mac: may lose WAL tail, reissue term, skip quarantine; VIOLATED (FO-02)
14 restore same Mac: +1e6, 300 s; OK; restore+300
15 cloned/second authority: split terms; VIOLATED (FO-05)
16 node revoked while owning: 401, row live; stops at deadline; OK; others wait <=L
17 service removed: as 16; row remains (FO-07)
18 lease length changed: next renew, never shortens (:125-130); OK
19 lost acquire response: committed; retry same grant; OK; others wait <=L if requester died
20 lost renew response: OK
21 duplicated renew: idempotent OK
22 delayed release after re-acquire: accepted; VIOLATED (FO-03)
23 stale term after newer: 409 OK
24 wall clock change: no lease effect; token grace/history shift (FO-15)
25 simultaneous acquires: serialized one wins, others 409 OK
26 router swap in flight: old router may grant (FO-08) <=5 s window
27 preferred handback: drain+release, target acquires; OK; <=6 s (<=L if release uncertain)

## SPOF
Mac mini no UPS residential broadband ≈ 99.5-99.9% (9-44 h/yr) estimate; bot impact per outage max(0,D-L+7); restarts add R (monthly macOS updates ≈ 50 min/yr, avoidable w/ FO-06); no failover while down.
A fix FO-01/02/05/06 + UPS + external health check FIRST. B hosted Mac (~99.95%, still SPOF). C Cloudflare Durable Object per service (strong consistency, output gating) + k8s pattern (standby takes over only after seeing same record version unchanged for L on own monotonic clock; owner stops at send+L-m; needs bounded clock rate only); non-Swift runtime; best HA candidate. D DynamoDB/cloud KV conditional writes, same pattern, new vendor. E etcd/Consul 3 nodes 3 sites, high ops burden. F home-grown Raft reject. G multiple independent authorities/fallback authority NEVER.

## Regression tests (temp DuckDB, TestClock, router; no Keychain/network)
1 same-node live re-acquire same term (characterize); instanceID cases. 2 shared token impersonation (characterize) / 403 when disabled. 3 late release stale leaseID rejected. 4 full-flush failure after COMMIT -> 503 row committed; next start quarantines. 5 released-only DB quarantines >= configured; durable startup bump. 6 quarantine renewal by stored owner+term; others 503; wrong term 409; restored rows refuse. 7 per-cluster quarantine; stale rows clear; crash during quarantine re-quarantines. 8 hook between auth & apply: revoke -> no grant; length change stores duration actually granted. 9 listener stop -> late apply -> restore: restored terms exceed late term; reply not delivered. 10 term regression distinct error; minimumTerm converges <= ceil(gap/100). 11 authority identity: mismatched hw UUID fails, restore rotates ID keeps lineage, client rejects unpinned authority. 12 restore w/ unreadable live DB uses high-water file. 13 presence ContinuousClock counts sleep. 14 client no re-acquire after uncertain release before old deadline. 15 401 during ownership -> standby (credential_revoked) else stop by deadline. 16 randomized interleaving property test (XCTest port of model.py) asserting S1', S2, S4, S5.
Manual drills: real power cut on mini; full-clone migration; authority sleep/wake.

## Sources
Burrows Chubby OSDI 2006 https://www.usenix.org/legacy/events/osdi06/tech/full_papers/burrows/burrows_html/ ; Gray & Cheriton Leases SOSP 1989 https://dl.acm.org/doi/10.1145/74850.74870 ; Kleppmann 2016 https://martin.kleppmann.com/2016/02/08/how-to-do-distributed-locking.html ; DDIA ch.8 ; Raft https://raft.github.io/raft.pdf ; etcd https://etcd.io/docs/v3.5/learning/api/ ; client-go leaderelection https://pkg.go.dev/k8s.io/client-go/tools/leaderelection ; ZooKeeper sessions https://zookeeper.apache.org/doc/current/zookeeperProgrammers.html#ch_zkSessions ; Apple fsync(2) https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man2/fsync.2.html ; ContinuousClock https://developer.apple.com/documentation/swift/continuousclock ; SuspendingClock https://developer.apple.com/documentation/swift/suspendingclock ; DuckDB 1.1.3 local_file_system.cpp:673-678, write_ahead_log.cpp:412-424, storage_manager.cpp:297-303 ; CF Durable Objects https://developers.cloudflare.com/durable-objects/concepts/what-are-durable-objects/
