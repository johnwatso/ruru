# Hosted lease authority: scoping, not an implementation

Research date: 2026-11-04. John wants a two-WAN setup in which A remains online
when B (which hosts the Ruru app) loses power. A separate authority is a candidate,
not a deployed feature or a guarantee of availability during all outages.

## Candidate and scope

A Cloudflare Worker routes each service to exactly one SQLite-backed Durable
Object (DO). The object serializes and durably commits ownership, fencing term,
grant duration and authorization state. A separate Ruru app can manage setup;
it must not silently remain a second active authority. The hosted component
stores minimal service/node identifiers, credential verifiers and lease state;
no Discord tokens, backup contents, media or SwiftBot configuration. HTTPS
clients continue to own replication and guarded work. Cloudflare and the account
operator can observe service metadata, network metadata and operation timing.
Define log retention, account access, revocation and billing limits explicitly.

Cloudflare documents unique object routing and strongly consistent transactional
storage, and output gates that withhold responses on failed writes: [Durable
Objects](https://developers.cloudflare.com/durable-objects/concepts/what-are-durable-objects/),
[storage transactions](https://developers.cloudflare.com/durable-objects/api/sqlite-storage-api/),
[output gates](https://developers.cloudflare.com/durable-objects/reference/glossary/).
Use one stable, non-reassignable authority/service identity, atomic operations,
no non-storage await between decision and commit, persisted terms, node-bound
credentials, bounded input and request admission. Confirm all guarantees under
object replacement and deployment; [known issues](https://developers.cloudflare.com/durable-objects/platform/known-issues/)
require care about stale events that do not access storage. The Worker/DO would
be a separate runtime; the Ruru repository currently requires application-owned
code in Swift. Language, ownership, deployment and maintenance need an explicit
architecture decision before implementation.

## Critical unresolved safety issue: time

Ruru currently uses a monotonic process epoch, persisted grant state, and a full
lease quarantine after restart. A DO may be evicted, restarted or relocated.
Cloudflare says [Workers timers](https://developers.cloudflare.com/workers/runtime-apis/performance/)
including `Date.now()` and `performance.now()` advance only after I/O; its
web-standards documentation describes the performance clock as epoch-based.
The cited material does not establish the monotonicity, cross-instance clock
bounds or failure behavior needed to safely expire a persisted lease. Do not
infer lease-grade timing from transactional storage alone.

Before recommending deployment, specify and review a timing model with explicit
clock assumptions, persisted outstanding grant and a restart/replacement
quarantine that cannot be shortened by repeated restarts, delayed responses or
clock changes. Determine how to handle routine object eviction without perpetual
quarantine; if a safe bounded model cannot be justified, do not use this design.
Clients still use conservative monotonic deadlines and must stop all guarded
outputs on expiry; the relevant downstream side effects must be fenced where
possible. Test crashes, clock steps, delayed or lost replies, retries, actor
replacement, deployment changes and concurrent acquire/renew/release.

## Compatibility and recovery

Preserve the existing `/v1/lease/acquire`, `/renew`, `/release` JSON and error
semantics, plus service discovery and authentication as needed for the actual
SwiftBot flow. Wire compatibility is a goal, not a statement of parity: pairing,
presence, preferred-primary policy, location discovery, node credentials,
revocation and UI administration require explicit capability-by-capability scope.
Feature-detect unsupported capabilities and do not represent a lease-only Worker
as a full Ruru replacement. Never run the Mac and hosted authorities concurrently
for one service, even if their URLs or cluster IDs match.

On hosted outage, an owner continues only through its last confirmed local
lease deadline, then stops; standby cannot acquire. If service and connectivity
recover, normal acquisition resumes after safety recovery. Thus B losing power
alone need not stop A, but losing the hosted authority or A's route still does.
Cloudflare account, deployment, quota and DNS failures are additional failure
modes. Stale backup restoration may regress fencing terms: never restore a DO
snapshot or recreate its database as an active authority while clients may hold
old leases. Cloudflare PITR is not automatically safe for a lease authority.

Migration needs an operator-controlled cutover: freeze configuration; stop and
verify all clients and guarded output; retire and prevent restart of the old
Mac authority; wait at least the maximum outstanding lease plus safety margin;
securely seed the hosted authority with a term at least as high as every old
client and authority term, preserving/exhaustion-checking fencing state; verify
identity and independently re-pair nodes; activate only the new authority, then
resume clients. Define a crash-safe journal and fail-closed restart at each step,
and a separate reverse migration. Unknown old terms, inaccessible clients or
uncertain retirement block safe cutover. This is a design sketch, not a validated
runbook; the same concern applies to re-creating an accidentally deleted object.

## Cost and operational bounds

Cloudflare's [pricing](https://developers.cloudflare.com/durable-objects/platform/pricing/)
currently lists SQLite DOs on Free and Paid plans. Free allowances include
100,000 DO requests/day, 13,000 GB-seconds/day, 5 million rows read/day,
100,000 rows written/day and 5 GB storage per account; operations can fail
once a free limit is exceeded. Workers also have their own 100,000 inbound
requests/day free allowance. Paid Workers pricing starts at $5/month; DO paid
includes 1 million requests and 400,000 GB-seconds/month, with usage-based
charges beyond included allocations. See [Workers pricing](https://developers.cloudflare.com/workers/platform/pricing/).
Prices are USD and may change; taxes and other Cloudflare services are not
included. Free quotas are shared with other use; do not promise free operation.

Illustration, not a bill: one renewal every 5 seconds is 17,280 requests/day;
one standby acquisition attempt every 5 seconds adds up to another 17,280;
two presence reports every 15 seconds add 11,520 if implemented there. Total
46,080/day before health, discovery, retries and monitoring. Presence may use
another component; each layer, row/index write and object duration must be
measured rather than assumed. Five-second traffic may prevent hibernation and
consume duration even at low request counts. Free-tier exhaustion must fail
closed and alert. Test realistic and fault-heavy traffic, account sharing,
DDOS/cost controls and 10ms free Worker CPU budget.

## Next steps

1. Review the clock/quarantine proof and feasible hosted runtime architecture.
2. Define the minimum full SwiftBot capability inventory and deployment ownership.
3. Build an isolated prototype only after the architecture is acceptable; run
   the existing lease conformance suite plus fault injection and independent
   two-WAN drills. No production cutover or service deployment is authorized by
   this note.

## Alternative: client-observed version and conditional takeover

A reviewed alternative is to use a durable version that changes on every
successful grant or renewal. A prospective owner reads the current version and
lease duration, waits at least the entire observed duration plus a justified
clock-rate/suspension margin on its own monotonic clock, then requests an atomic
compare-and-swap from the observed version to a new owner, version and higher
fencing term. Every renewal and competing takeover must atomically compare and
change the same version. A changed version invalidates the observation and
restarts the wait; observation state lost to restart or cancellation also
restarts the wait. This removes the proposed protocol's dependency on a server
wall clock for expiry, subject to the assumptions below.

This is an established family of techniques: the [AWS Labs DynamoDB lock
client](https://github.com/awslabs/amazon-dynamodb-lock-client/blob/master/README.md)
uses record version changes and a relative client-side waiting interval. That is
precedent, not a proof of this design or a guarantee about Discord side effects.
Its protocol must not be silently substituted for the existing lease API.

Safety questions before any implementation:

- A client starts its observation wait no earlier than receiving a linearizable
  snapshot, covers the maximum applicable lease duration, and must account for
  differences in clock *rate* and sleep behavior, not just clock offsets. Bound
  these assumptions or fail closed.
- Every operation that could give an owner more locally valid time, including
  same-owner acquire, delayed retry and renewal, must atomically change the
  version; stale-term requests cannot re-grant after takeover. Persist owner,
  version, duration and term together before acknowledgement. Retries and lost
  replies must never create an untracked extension.
- Owner local deadline is calculated conservatively from request send time and
  is not extended on a late response after expiry. The claimant must not trust a
  cached or stale read; CAS must include identity, term/version and duration
  changes to avoid ABA and renewal-duration changes. Lock release must be
  conditional and only after guarded work drains.
- A malicious or buggy authorized client could skip its wait because the service
  cannot verify elapsed time from a client claim alone. This changes the trust
  boundary from server-enforced expiry to cooperating, independently authenticated
  clients. Protocols must explicitly address hostile or defective participants.
- Suspended owners and in-flight operations remain hazardous: a local timer or
  preflight check alone cannot fence a side effect already sent, and Discord may
  not enforce terms. Specify actual side-effect fencing and concurrency limits;
  never promise no duplicates merely because ownership storage is atomic.
- Stored terms and versions must survive eviction and recovery; lost or restored
  old state must fail closed, not create an empty lock. Atomic durability alone
  does not establish safe rollback or migration. A strong identity/epoch scheme
  and operational retirement procedure remain necessary.
- This requires a capability-negotiated client protocol with persistent local
  observation rules and new endpoints or a deliberately versioned lease contract;
  today's `acquire` wire semantics are insufficient. Mixed old/new clients must
  not share an authority without an explicit safe compatibility design.

The existing traffic estimate models today's SwiftBot 5-second renew and
standby recovery cadence, not an intrinsic Cloudflare minimum. Slower renewals
can reduce request cost (RuruClient's maintenance loop uses a fraction of the
lease), but change failure detection and need end-to-end tests. A server-side
Swift implementation hosted on Linux is another comparison point; the current
WitnessKit uses Apple frameworks and would need porting and managed hosting.

A server-side elapsed-time check could reject an obviously early CAS as a
best-effort diagnostic, but an allowed CAS would still depend entirely on the
client's verified wait. Server-clock rollback, jumps, missing timestamps and
actor replacement must never be used to shorten that wait or establish safety;
a conservative check can also reject a legitimate takeover and reduce
availability. Assess this only after the core protocol and trust model are
specified, rather than claiming it enforces a lease.
