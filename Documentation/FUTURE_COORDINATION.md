# Long-term coordination plan

**Planning only.** Phase 1 continues existing deployment work. Phases 2–6
are proposals for evaluation, with no release commitment. The
[v1 scope gate](ARCHITECTURE.md#v1-scope-and-feature-gate) still applies.
The [roadmap](ROADMAP.md) summarises priority. The existing
[managed services plan](RURU_SWIFTBOT_PLAN.md) owns the detailed failover work.

Ruru decides who may run a service. It monitors availability and could later
coordinate spare capacity across Macs. Applications keep their data, execute
work and enforce access at the point of use. SwiftBot is the first candidate.
A deployment with all optional features off must still recover safely.

## Phase 1 — Reliability and foundations

**Priority and objective.** Highest. Demonstrate that one authorised installation
can resume service after a failure, with no overlap, even when sync or the WAN fails.

**Existing foundations.** [Storage](STORAGE.md) protects durable term floors,
exclusive database access and restart quarantine. [RuruClient](../Clients/RuruClient/README.md)
supports session-bound leases, rotation and operational reports. Managed
services add individually approved installations, ranked selection, automatic
failover and encrypted checkpoints. SwiftBot's `AppModel+RuruSync.swift`
keeps adoption passive during incomplete setup and checks imported revisions.
A checkpoint can lag, and a partial import can span files and Keychain.

**Dependencies and next work.** Use two Apple silicon Macs running macOS 26
or later for the current SwiftBot target and the separate 16 GB Intel Mac mini
running Sequoia as authority. Exercise secure
adoption, credential rotation, revocation, interrupted sync, catch-up and
controlled return. Compare [standby evidence](RESILIENCE.md), time to grant
and [application confirmation](Audit/2026-12/APPLICATION_RECOVERY.md)
separately. Local rehearsals used simulated effects or in-memory Gateway frames.

**Safety throughout all phases.** Keep one authority, the lifetime locks,
commit before grant, nondecreasing terms, monotonic deadlines, no revival of
expired sessions and full restart quarantine. Fail closed on damaged storage.
Preserve the acquire, renew and release routes under `/v1/lease/` and their JSON. Require
the correct verified checkpoint and managed selection before takeover.
Fence each exclusive effect by live session, term and remaining time. Only the
authorised service owner may perform exclusive Discord actions. Neither a
monitor signal nor an application acknowledgement can grant permission.

**Open question and validation.** What checkpoint loss and recovery delay are
acceptable on the actual links? Measure both before adjusting timers. Run signed
universal Release builds on both architectures, then rehearse WAN partitions,
sleep/wake, authority restart, tunnel loss, restore, real alerts and two-site
failover. Verify rejected cross-service and revoked credentials, no overlapping
effects and safe expiry of disconnected owners. Record renewal tail latency,
misses, CPU, memory and disk growth over a sustained run as a baseline for every
later phase. Keep [remaining deployment checks](Audit/2026-12/validation/README.md)
open until demonstrated.

## Phase 2 — Optional managed Tailscale

**Priority and objective.** Research after reliability work. Explore a Rex-style
private connection embedded in each participating app, without a separate
Tailscale installation, system VPN, exit node, subnet routing or changes to
unrelated traffic. Preserve LAN, HTTPS and Cloudflare paths. Later phases can
use existing connectivity even if this investigation stops.

### Feasibility and distribution

Research snapshot from 18 December 2026. Recheck the pinned sources, terms,
plans and permissions before selecting a dependency.

| Evidence | Consequence for Ruru |
| --- | --- |
| [tsnet](https://tailscale.com/docs/features/tsnet) provides a Go userspace stack with separate service identities. [libtailscale](https://github.com/tailscale/libtailscale) exposes a native C library under BSD-3-Clause. | Evaluate an embedded node per installation and service. Measure the cost of multiple nodes and limit their number. |
| The official [TailscaleKit bindings](https://github.com/tailscale/libtailscale/blob/main/swift/README.md) include Swift connections, a loopback proxy for URLSession and experimental LocalAPI observation. | Compare direct connections with an authenticated, app-private proxy. Check cancellation, TLS verification, DNS leakage, proxy exposure and diagnostic stability. |
| The [native build](https://github.com/tailscale/libtailscale/blob/main/Makefile) defaults to macOS 15.0. The [Swift build and tests](https://github.com/tailscale/libtailscale/blob/main/swift/Makefile) select macOS arm64. The MIT-licensed [tunnelless example](https://github.com/indiagrams/tunnelless) ships [arm64 only for macOS](https://github.com/indiagrams/tunnelless/blob/main/tailscale/build-tailscalekit.sh). Its x86_64 slice is for the iOS simulator. | **Intel support is unproven.** Neither the deployment target nor the example establishes a universal Mac build. Determine whether the pinned Go runtime, C archive and Swift binding can support Darwin amd64 on the actual 2012 CPU. |

**SwiftTail** is a provisional SwiftPM distribution. Follow the local
`libdave-swift/Package.swift` pattern of a prebuilt XCFramework, C interface
where needed and Swift wrapper. That package targets macOS 26. SwiftTail
would need a genuine 15.0 floor throughout. Build both Mac architectures in
maintainer CI, pin Go, Xcode and transitive revisions, and record checksums,
provenance and licence notices. Compare a bundled binary target with an immutable
checksummed download. Verify redistribution terms for the full dependency tree
and hosted service separately. Assign responsibility for security advisories,
rebuilds, regression tests and rollback before adoption.

Require clean Xcode and ShipHook consumption without Go, generators or custom
tool installation. Inspect both slices, minimum OS and linked libraries in the
framework and final Release app. Test ShipHook signing of embedded code,
hardened runtime, notarisation, Gatekeeper launch and real traffic on Intel
Sequoia and Apple silicon. No local release keys. Defer embedding if either
architecture, licensing, resource isolation or update support fails.

### Administrator setup and trust

**Dependencies.** Require individual Ruru pairing, an independently reachable
HTTPS endpoint and a tailnet administrator with the relevant permissions.
Ordinary Tailscale sign-in supplies no administrative API grant.

1. Guide the administrator to Access controls, Trust credentials and Machines
   in the Tailscale console. Review the whole policy first. [Grants are additive](https://tailscale.com/docs/features/access-control/grants/grants-explained)
   and a [default allow-all rule](https://tailscale.com/docs/reference/examples/acls)
   can defeat a narrow grant. Offer reviewed, copyable, per-service examples
   with explicit tag owners and negative policy tests. Never silently rewrite
   a shared tailnet.
2. Guide creation of a restricted [OAuth client](https://tailscale.com/docs/features/oauth-clients).
   Owner, Admin, Network admin and IT admin can create clients subject to their
   scope and tag permissions. Request only `auth_keys` write for the specific
   participant tag. Keep authority tags outside its ownership chain. The
   [scope table](https://tailscale.com/docs/reference/trust-credentials) separates
   this from `devices:core`, which can authorise, retag or remove devices.
   Leave device management with the administrator by default.
3. Store the client secret in the Ruru host's Keychain. Use short-lived access
   tokens in memory. Verify the expected tailnet, allowed tag, ability to issue
   and revoke a disposable key, and authenticated connectivity before enabling
   automation. Require operator policy review where the client lacks read
   access. Never give the participant OAuth credentials or log key material.

Illustrative [grant syntax](https://tailscale.com/docs/reference/syntax/grants)
for an isolated test tailnet with predeclared tags and a dedicated client-only
HTTPS endpoint on TCP 443. This fragment is untested and incomplete.

```json
{
  "grants": [
    { "src": ["tag:service-a-client"], "dst": ["tag:service-a-authority"], "ip": ["tcp:443"] }
  ]
}
```

A grant cannot isolate URL paths on a shared listener. Test denial of personal
devices, peer installations, management interfaces, other ports and services
in both policy and live connection tests. Retain application checks for every
request. If broad rules cannot be safely removed, use an isolated tailnet or
leave private networking disabled.

### Invitation to first connection

1. A friend opens SwiftBot, selects **Join Service**, enters or opens a Ruru
   invitation and confirms the installation and permissions. Use existing HTTPS
   (including Cloudflare) for bootstrap. Retain the [verification digits and
   administrator approval](MANAGED_SERVICES.md#set-up-akl-first) on both Macs.
   Disclose sensitive bot sync separately from network access and background work.
2. Only after approval, Ruru would call `POST /api/v2/tailnet/{tailnet}/keys`
   with the permitted service tag for a single-use, non-ephemeral enrolment.
   Request a short lifetime. The [console documents 1–90 days](https://tailscale.com/docs/features/access-control/auth-keys).
   Verify the API minimum and returned expiry before relying on a shorter
   lifetime. Seal delivery to the approved
   installation over the authenticated pairing channel. Keep the key out of
   invitations and URLs. Expire the handoff, revoke unused keys and reconcile
   uncertain issuance before retrying. A stolen bearer key could be redeemed first.
3. The app consumes the key, generates its own persistent node identity and
   discards the key. Prove Keychain protection of private state, including any
   library state files, and prevent backup cloning. Bind the resulting node to
   the paired installation and check the private name/address, expected TLS
   identity and authenticated service response before switching paths.
   Reject a mismatched node and have the administrator remove it. Keep
   the working HTTPS configuration until private verification succeeds.

The target requires no friend account, manual key handling, port forwarding or
routine tailnet administration. Validate this with a fresh installation.
[Device approval](https://tailscale.com/docs/features/access-control/device-management/device-approval)
may still require a tailnet administrator. A pre-approved key can bypass that
step only by explicit policy choice. Never bypass Ruru approval.

### Operations and acceptance

- [Personal pricing](https://tailscale.com/pricing) currently covers non-commercial
  use with up to six users and 50 included tagged resources. The
  [API](https://tailscale.com/docs/reference/tailscale-api) and device approval
  are available across plans. Verify actual OAuth issuance, resource accounting,
  tag and group limits, and eligibility for this deployment on a free tailnet.
  Do not promise a free commercial service.
- [Auth key expiry](https://tailscale.com/docs/features/access-control/auth-keys)
  does not evict an enrolled device. Node keys normally expire after 180 days.
  Tagged nodes default to expiry disabled on authentication. Check actual state
  after tag changes. Weigh unattended recovery against persistent access.
  On loss, revoke Ruru admission and unused keys, remove the tailnet device,
  rotate exposed credentials and require fresh pairing. Test OAuth rotation,
  offline removal and reinstallation. Revocation cannot recall imported data.
- Test startup, shutdown, sleep, network changes and automatic reconnection
  with bounded backoff. Compare [direct WireGuard and encrypted relay paths](https://tailscale.com/docs/reference/connection-types)
  including DERP. Show path, latency, failures and freshness where observable,
  otherwise unknown. Interrupt the control plane, relay and private link
  independently. Keep an HTTPS recovery path outside the embedded stack.
  Preserve TLS, redirect refusal, the same authority and lease session across
  retries. Never extend a deadline because a path changed.
- **Open questions.** Can embedded state and logs meet Keychain and redaction
  requirements? Can a crash or runaway Go runtime be isolated from renewals,
  or would the node need a separate process? Reject the design if losing
  networking can take down the authority or if independent recovery fails.

## Phase 3 — Instance capabilities and resource awareness

**Priority and objective.** Next foundation after phase 1. Let an installation
volunteer a limited share of idle hardware. Reuse authenticated discovery and
the [catalogue's reporting pattern](COORDINATION_API.md#report-a-bounded-batch).
The catalogue currently describes resource locations. Add a separately
negotiated capability only when a consumer needs it.

**Proposed reports.** Require service approval and local opt-in. Let the
participant choose workload types, concurrency, CPU, memory, disk, network and
time limits, pause immediately or withdraw. Enforce the stricter of local and
service limits on the participant even when disconnected.

| Optional information | Minimum useful representation |
| --- | --- |
| Hardware and load | Architecture, available memory and storage bands, CPU utilisation, GPU and inference features where observable |
| Execution options | Supported workload versions, permitted providers and local model identifiers, applicable limits |
| Availability | Active and spare slots, busy or paused state, network quality and age of the observation |

**Security and boundaries.** Bind each report to a paired installation and service.
Omit serial numbers, paths, prompts, keys and detailed inventories. Allow unknown
fields and unavailable metrics. Cap encoded size, list lengths, nodes, frequency,
retention and concurrent requests. Coalesce changes, back off under pressure,
expire monotonically and start empty on restart. Stale evidence stops new
assignments. Capacity never establishes ownership, takeover eligibility or
standby readiness.

**Open questions and validation.** Which coarse metrics improve placement
enough to justify collection? Measure sampling overhead and choose bounds on
the mini. Test opt-out, spoofed identities, missing sensors, stale and oversized
reports, floods and mixed client versions. Verify that disabling reporting
leaves sync, monitoring and lease latency within the phase 1 baseline.

## Phase 4 — Distributed workload coordination

**Priority and objective.** Conditional on phases 1 and 3. Investigate a small
pull-based scheduler for interruptible computation. Start with disposable
synthetic work. A standby must remain immediately available for takeover.

### What SwiftBot already has

Source references below are relative to the neighbouring SwiftBot checkout's
`Sources/SwiftBot/`. These are design inputs, not a managed worker contract.

| Existing code | Reusable idea | Required change for managed operation |
| --- | --- | --- |
| `MeshJobs.swift` | Stable job UUID across retries, kind and input hash, attempt, deadlines, bounded worker ledger, conflict detection and replay of completed results | Keep payloads, cached results and app-specific job kinds in the app. A hash checks consistency only. Authenticate the sender and validate results independently. |
| `MeshOutboundJobQueue.swift` | Outbound poll by supported kind and count, bounded pending and retained records, redelivery, busy responses and matched submissions | Replace name-based assignments and mesh leader terms with paired identity, service scope and an expiring attempt. Do not copy wall-clock deadlines as authority evidence. |
| `AppModel+MeshRecovery.swift` and `AppModel+RuruSync.swift` | Managed setup excludes worker mode and starts passive while establishing ownership and sync | Keep the legacy worker and peer election paths disabled. Review cancellation, persistence, trust and effect fencing before reusing any execution code. |

### Proposed job lifecycle

1. **Admit.** A permitted app submits a versioned kind, opaque input reference,
   revision and digest, priority, resource estimate, deadline and idempotency
   key. Scope these to a service. Reject conflicting reuse, malformed requests
   and over-budget work. Never accept arbitrary scripts or fetch arbitrary URLs.
2. **Claim.** An authenticated volunteer pulls within its limits. Match fresh
   capabilities, permissions, data locality and spare capacity. Use bounded
   priority queues with per-service fairness and backpressure. Issue a separate
   workload lease for one job, worker and attempt with a monotonic expiry.
   It cannot acquire, renew or release a service lease or elect a leader.
3. **Execute in the app.** Validate input provenance, schema, size and digest.
   Keep data transfer, checkpoint storage and computation off Ruru. Reserve
   resources for sync and promotion. Cancel locally on promotion, consent loss,
   pressure or expiry. Preempt immediately without waiting for a remote reply
   or final checkpoint. Exclude work that cannot yield within the tested
   takeover budget.
4. **Retry or resume.** On loss, timeout or cancellation invalidate the attempt.
   Reassign retryable work only within its deadline and retry cap, with backoff
   and a fresh attempt. Resume only a compatible, verified checkpoint. After
   scheduler restart invalidate outstanding attempts and reconcile durable
   intent before redispatch. Expect duplicate execution.
5. **Accept once in the app.** Recheck service, worker, current attempt,
   deadline, cancellation, permissions, input revision, result type, size and
   integrity. Reject late, conflicting, duplicate and superseded results.
   Atomically record the idempotency key with the accepted local change.
   Recheck the live service lease at any exclusive effect, including after an
   owner change. Never infer exactly-once external delivery from a timeout.

**Isolation.** Bound queue bytes, active attempts, request slots, retries and
redacted history by service and globally. Retain only identifiers, timings,
outcomes and reasons for a limited period. Give the scheduler independent
storage, resource limits and cancellation. No scheduler calls, locks or writes
on the lease commit or renewal path. Shed work first.

**Open questions and validation.** Compare a separate process with an isolated
module and a minimal app-owned queue. Which intent must survive restart?
Inject disk full, CPU and memory exhaustion, stalled workers, partitions,
reordered submissions, corrupt checkpoints, replay, delayed results and
scheduler crashes during failover. Require no stale commits or unauthorised
Discord effects, no starvation of another service, and no regression beyond
agreed renewal and takeover budgets. If isolation fails, keep scheduling local.

## Phase 5 — SwiftBot Rewind intelligence

**Priority and objective.** First proposed workload. Establish a local baseline
before considering remote execution under phase 4. Make historical questions
cheaper to answer while preserving evidence and access controls.

**Existing inputs in SwiftBot.** `Services/RewindStore.swift` stores per-guild
monthly message shards and daily aggregates. Phrase queries scan shards.
`AppModel+Rewind.swift` excludes DMs, applies channel, member and bot filters
and permits counters without retaining message text. Reuse retention and
purge handling. `Services/RewindActivityStore.swift` and
`Models/RewindActivityModels.swift` capture presence segments while in voice
and a server journal. `AppModel+AIActivityFacts.swift` already resolves members
and calculates voice facts and overlap. `AppModel+Replay.swift` builds server
and personal recaps from multiple stores. Keep recap preparation separate
from posting, DM permissions and opt-outs.

**Proposed retrieval.** Within SwiftBot, incrementally index changed authorised
shards by guild, channel, time and revision. Track late arrivals, edits and
deletions. Start with deterministic session intersections, counts, durations
and structured facts for Rewind and Replay. Compare daily, weekly and monthly
rollups with direct calculations. Only after policy review, evaluate conversation
grouping, topic extraction, event correlation, summaries and semantic embeddings.
For retrieval-augmented generation, filter by current permissions before search,
retrieve a small relevant set and pass only permitted evidence to an approved
provider for interpretation, summarisation or natural-language presentation.

| Example question | Evidence and limits |
| --- | --- |
| When did all six of us last play THE FINALS together? | Intersect six observed game intervals. Report gaps and whether party evidence exists. Simultaneous presence alone cannot prove a shared match. |
| What did Max recommend months ago? Where did an inside joke start? | Resolve the member, retrieve permitted messages and cite timestamps and source references. The earliest retained mention may be later than the origin. |
| How has gaming changed over a year? Which games do we play together most? | Define shared sessions, deduplicate overlaps and compare equal windows with coverage and voice participation caveats. |

Record source references, observation time, index freshness, calculation or
model version and confidence limits. Abstain when evidence is missing.
Measure scans avoided, context size, inference cost and answer fidelity
against a local full scan on approved fixtures.

**Privacy and policy gate.** SwiftBot owns Rewind. Ruru must never store Discord
messages, embeddings, prompts or summaries. A verified failover checkpoint
does not establish archive completeness. A friend's permission to run the bot
does not authorise processing its history. Prefer execution at the data source.
Require separate authorisation for the dataset, recipient, purpose and provider.
Transfer only minimal encrypted inputs directly between trusted apps. Recheck
access at retrieval and delivery. Invalidate affected jobs and hide derived
data immediately on deletion, retention expiry, purge or access change.
Remove or rebuild indexes, summaries, vectors, checkpoints and remote caches
before reuse. Require deletion acknowledgement or keep the work local.

The [Discord Developer Policy](https://support-dev.discord.com/hc/en-us/articles/8563934450327-Discord-Developer-Policy)
limits use to necessary functionality, prohibits profiling users or relationships
and requires express Discord permission for model training on API message
content. Exclude training and profiling. Review member patterns and shared
gaming queries for these restrictions before pursuing even local analysis.
Check the [Developer Terms](https://support-dev.discord.com/hc/en-us/articles/8562894815383-Discord-Developer-Terms-of-Service)
on sharing, service providers and deletion. Treat remote inference, embeddings
and processing on a friend's Mac as separate unresolved uses. Operator consent
alone cannot clear those restrictions.

**Open questions and validation.** Which questions are permissible, and can
every derivative be traced and removed? Test channel and guild separation,
role loss, opt-outs, counters-only collection, partial archives, purges during
processing, offline recipients and attempts to restore deleted evidence.
Reject remote processing if trust, policy or deletion cannot be demonstrated.

## Phase 6 — Distributed AI and future workloads

**Priority and objective.** Exploratory. After phase 4 and a measured first
use case, evaluate other app-defined work. Apply phase 5's data checks wherever
Rewind or Discord material is involved.

**Candidates.** Participating apps could offer Apple Foundation Models on
supported Macs, local Ollama inference, embeddings, summarisation, recording
transcription, metadata and thumbnail extraction, media analysis, video
transcoding and search indexing. Ruru stays independent of Apple Intelligence,
provider SDKs, models, codecs and application workflows.

**Placement and safety.** Filter first by data permissions, provider policy,
local preferences and interruptibility. Prefer the installation holding the
data. Compare estimated transfer cost and network quality with local queue
time, hardware fit, current utilisation and reserved failover capacity.
Skip or defer work when moving a recording or archive would outweigh the
benefit. Keep model access credentials and media in the participating apps.

**Open questions and validation.** Which tasks save time or energy after
transfer, model warm-up and preemption? Benchmark local and remote runs,
including bytes moved, power, output quality, cancellation time and recovery
under contention. Simulate provider loss, thermal pressure and missing models.
Never silently switch to a less trusted provider.

## Native interface direction

Follow the [macOS 15 console design](DESIGN.md). Consider an optional
**Private Network** setup under networking settings. Within each existing
service card show connected installations, capabilities, permissions and
resource limits. A **Workloads** detail could show active and queued jobs,
utilisation, pause controls and bounded processing history with rejection or
preemption reasons. Keep local consent on the participating Mac. Hide unused
features and keep ownership, readiness and transport status separately labelled.
