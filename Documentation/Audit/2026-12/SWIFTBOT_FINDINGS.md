# SwiftBot integration findings (subagent report, saved by integrator)

Scope: SwiftBot working tree vs HEAD 67fca99 (2.0.1). Vendored RuruClient pinned 574cb55 (lease code identical to Ruru HEAD 1bf3304). SwiftBot uses own renew loop (not maintain()); MeshWitnessClient hand-rolls /v1/service, presence, policy, /health.

Lease mechanics: ContinuousClock everywhere; send-time deadline minus min(2s,10%); renew every 5 s (2 s after miss) ClusterCoordinator.swift:288-290; renew capped at local deadline RuruClient:160-175; timeout 10 s. 409 -> demote; 401/403/503/transport -> "unreachable", retry until deadline (AppModel+MeshRecovery.swift:86-100). 300 s from Ruru template (ruru Sources/Ruru/WitnessConfiguration.swift:15-17). Node ID = UUID + Ed25519 in legacy login Keychain (Persistence.swift:897-901, KeychainHelper.swift:58-70). Pairing gives node-bound token; manual shared token accepted. HTTPS enforced (http loopback only) but lease client uses URLSession.shared -> follows redirects (MeshRecovery.swift:59).

SB-01 High (Critical if "fixed"), WORKING TREE ONLY: "Stay as Primary" Ruru-unreachable policy. applyRuruUnreachablePolicy -> setAllowsOutputPastLeaseDeadline(true) removes deadline from DiscordService.outputAllowed (DiscordService.swift:12-23; AppModel+MeshRecovery.swift:219-240; ClusterCoordinator.swift:491-500; swiftmesh.js:257-266). UI text "Standby Macs still will not promote without Ruru" is false for primary-only partition: standby reaches Ruru and acquires after expiry -> split brain by design. Today RuruClient throws ownershipLost at deadline so node demotes in ~2-5 s, but in that window (longer after wake/App Nap) nothing stops output at deadline; automations still run. New tests inject .unreachable(stillValid:false) which real renew never produces. Fix: remove policy & bypass. (Integrator verified DiscordService.swift:12-23 and call sites.)

SB-02 High: outputAllowed checked before DiscordRESTTransport.perform; rate limiter may wait up to 60 s per hop (DiscordRateLimiter.swift:47,84-114), 429 retried 3x (DiscordRESTTransport.swift:144-151), session timeout 60 s / 90 s multipart. canSend re-check only for sweep deletes & rank-emoji installs (DiscordService.swift:989-1042,1104-1107). In-flight sends not cancelled on demotion; handback freeze drains only automations (MeshRecovery.swift:407-420). Posts/moderation can land after deadline or after handback commit (auto handback after 60 s stability). Fix: canSend+generation on every mutating request, re-check after every wait, mutating timeouts <=5 s, stop output ~15 s before deadline, cancel+drain before commit/release.

SB-03 Medium: send parked in rate limiter/429 backoff resumes after wake without re-check (Task.sleep(nanoseconds:) clock assumption untested). No will-sleep handler to close output & release -> every primary sleep = >=300 s outage. No App Nap opt-out.

SB-04 Medium: demotion doesn't tear down voice. meshDidDemote only disconnects main gateway (MeshRecovery.swift:462-473); only stopBot calls disconnectVoice (AppModel.swift:1147-1150). Voice audio/announcer queue have no output gate; TTS keeps playing, recording continues on demoted Mac.

SB-05 High: duplicate node identity. No single-instance lock; Ruru re-grants live lease to same nodeID (ruru LeaseStore.swift:86-94); mesh sync accepts equal terms (ClusterCoordinator.swift:4157,4191). Two processes on one Mac (Debug+Release, running binary) both own. Migration Assistant/restore/clone probably copies legacy Keychain (untested) -> nodeID+key+token. Fix: process-lifetime file lock, bind enrolment to hardware UUID, data-protection keychain ThisDeviceOnly.

SB-06 Medium (accepted trade-off w/ windows): standby pulls state every 15 s (AppModel+Cluster.swift:338-359); scheduled rules catch up anything due in last 300 s (AutomationService.swift:1319-1363) -> run in old owner's last ~15 s fires again. Only rank posts use nonce+enforce_nonce (GameTrackingModels.swift:926-948). Fix: deterministic nonces on all creates; push journal/cursors on change.

SB-07 Low: lease client follows redirects; 307/308 resends POST+bearer to new host; grant from it trusted. Fix: no-redirect ephemeral session (exists).
SB-08 Low: 401/403 treated as unreachable -> revoked token keeps output up to ~298 s (comment at MeshWitnessClient.swift:154-158 says rejection = lost).
SB-09 Low: hasActiveOwnership / acceptsClusterWrites ignore deadline (ClusterCoordinator.swift:427-433); expired owner accepts config edits/worker results; resumeMeshWrites can re-enable output until loop notices.
SB-10 Low (availability): renew reply after old deadline -> demote but skip release (currentRuruLease nil) -> Ruru holds unused lease up to 300 s.
SB-11 Info: crash/sleep recovery >=5 min; each Ruru restart refuses grants 300 s; 2 s margin < SwiftBot request latency.
SB-12 Low accepted: handback freeze drops gateway events; target fresh IDENTIFY.
SB-13 Low: acquire term held per client instance, new instance (term 0) on each reconfigure; min-term only client-side -> if saved term ahead of Ruru's, takeover acquires+releases forever. Needs RuruClient change.
SB-14 Info: shared service token can act as any node; require node-bound tokens for SwiftMesh.

Inventory:
| Path | Where | Guard | At send? | Safe after expiry? |
| Message create/edit/delete, reactions, pins, threads, DMs, images | DiscordService.swift:306-598,817-856 | outputAllowed | No (SB-02) | Mostly |
| Moderation, webhook step | DiscordService.swift:1385-1461 | outputAllowed | No | Mostly |
| Interaction responses | DiscordService.swift:350-416; AppModel+Gateway.swift:460,563,807 | role+output | No | initial ACK single-use; edits no |
| Sweep bulk delete, rank emoji | DiscordService.swift:985-1042,1103-1107 | output+canSend | Yes | Yes |
| Gateway events (commands, AI, wiki) | GatewayEventDispatcher.swift:234-281; AppModel.swift:1233 | fresh deadline read | at dispatch | Yes |
| Automations/scheduled | AutomationService.swift:355-487,1319 | per-step ownership+output | per step | mostly; SB-06 |
| Patchy, game tracking, AI, operator, SwiftMiner DMs | AppModel+Patchy.swift:328,364; AppModel+FinalsID.swift; AppModel+AI.swift | role+output (+nonce rank) | No | Mostly |
| Voice audio/websocket/recording | AppModel+Voice.swift:363-392; VoicePlaybackService | NONE | No | No (SB-04) |
| Main gateway | AppModel+BotLifecycle.swift:79-97,227 | ownership at connect; standby never connects | reconnects not gated | events gated |
| WebUI writes on standby | AdminWebServer.swift:2816-2829 | router managed/expired check | at request start | Yes |
| Mesh config mutate, job results | ClusterCoordinator.swift:1432,2474-2483 | ownership flag no deadline | No | small window SB-09 |
| Manual/preferred promote | ClusterCoordinator.swift:531-553,2800-2895 | Ruru acquire (409 if held) | Yes | Yes |

Verified sound: ContinuousClock send-time deadline re-read per check; renew capped; expired never revive; same owner+term to renew; on .lost deadline closed immediately and output shut before release (ClusterCoordinator.swift:3057-3076); standby never opens gateway, IDENTIFY only after grant+readiness; handback freeze->catch-up->idempotent commit->old demotes+releases->target acquires, Ed25519 identity checks; preferred primary only polls acquire (no steal); fingerprint mismatch blocked; WebUI read-only on standby/expired; ambiguous automation steps held for review, deterministic execution IDs; mesh sync rejects lower terms, higher term demotes; Ruru token only in Keychain; XCTest in-memory keychain.

Coupling: Ruru core generic. Ruru app layer: 300 s SwiftBot template; alert text hardcodes "SwiftBot-reported" (ruru RuruAlerts.swift:230-234,291-294). SwiftBot: MeshWitnessClient reimplements endpoints RuruClient provides; SB-01 reinterprets lease semantics client-side.

Not verified: Discord docs (enforce_nonce from memory), interactions w/ two sessions, voice after main gateway closes; Keychain migration; Task.sleep clock; "* 2.swift" duplicates excluded.
