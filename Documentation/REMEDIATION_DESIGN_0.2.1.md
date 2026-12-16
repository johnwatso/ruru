# Ruru 0.2.1 remediation design

**Status:** design review, written before implementation. Supersedes the remediation sketches in `SECURITY_AND_FAILOVER_AUDIT.md` where they differ.
**Constraints:**
- Single authority.
- SwiftBot keeps its 300 s lease.
- No mandatory dedicated account, sandbox, cloud dependency or consensus layer.
- Application-neutral.
- Safety is never traded for availability.

This document re-examines each remediation the audit proposed. Several of them were wrong or incomplete, and the corrected design is different.

---

## 1. Why the audit's storage fix was insufficient

The audit proposed two things for FO-02:
- "Raise every term by K on startup and quarantine for the longest *configured* lease."

Both parts are flawed.

1. **A fixed K is a heuristic, not a bound.**
   - Each acquire may raise the term by up to 101: the request term is capped at the previous term + 100, then incremented.
   - The number of acquires lost from a damaged WAL is unbounded.
   - The number lost from a restored or copied database file is unbounded too.
   - A DuckDB checkpoint can also move history out of the WAL, so what a rollback loses has no fixed size.
   - Any constant K is therefore defeated by a large enough rollback.
2. **The configured lease is not the outstanding lease.**
   - When an operator shortens a service's lease, a lease already granted at the old length is still valid, possibly for up to 300 s.
   - Renewal deliberately preserves that remaining time (`max(duration, remaining)`).
   - A rolled-back database also loses the row that recorded the longer grant.
   - Quarantine must therefore cover the longest lease that *may* still be outstanding, which the database cannot be trusted to know.
3. **Releases shortened the quarantine.** 0.2.0 waits only for rows whose expiry is greater than zero. A rolled-back release row, or a lost later acquire, makes a live lease look released. That is the measured zero-quarantine failure.

### Corrected design: a durable ownership high-water record

A small file beside the database, `leases.highwater`, becomes the **safety kernel**. The DuckDB database is demoted to state and history that matter for display but not for safety.

**What the record holds, per cluster:**
- `term`: the highest term ever granted.
- `outstanding`: whether any grant may still be valid.
- `maxExpiresIn`: the longest expiry granted to any session that may still be outstanding.
- The current session's identity: owner, instance, and the hash of its session secret.

**Record as a whole:**
- `lineage`: a random identifier shared with the database.
- `sequence`: increments on every write.
- `format`: the record format version.
- `checksum`: SHA-256 of the canonical encoding.

**Write rule.** A grant is written to the record before it is acknowledged:
1. Encode the record.
2. Write it to a temporary file in the same directory.
3. Call `fcntl(F_FULLFSYNC)` on the temporary file.
4. Rename it into place atomically.
5. `fsync` the directory.
6. Call `F_FULLFSYNC` on the record again.

On macOS only `F_FULLFSYNC` forces the drive's write cache to stable media (`fsync(2)` and `fcntl(2)` man pages). A rename within one APFS volume is atomic, so a crash leaves either the old or the new record, never a torn one.

**When the record is written:**

| Event | Write | Ordering |
|---|---|---|
| Acquire creating a new session (new term) | `term`, `outstanding = true`, `maxExpiresIn`, session hash | **Record before DB commit, before reply.** If the record write fails, no grant is made (503). |
| Renew whose expiry would exceed `maxExpiresIn` (operator lengthened the lease) | raise `maxExpiresIn` | Record before reply |
| Ordinary renew, or a retried acquire for the same session | none | — |
| Release by the session holder | `outstanding = false` | After DB commit. If the write fails, the record still says outstanding, which is the conservative state. |
| First start on a 0.2.0 database (migration) | every term + 1,000,000, `maxExpiresIn = 300`, outstanding | Before serving |
| Restore from backup | terms raised by the restore margin, `maxExpiresIn = 300`, outstanding, new lineage | Part of the offline restore |

Renewals, which happen every 5 s per service, never write the record or call `F_FULLFSYNC`. The cost falls only on acquires and releases, which are rare.

**Startup rules:**

| State found | Action |
|---|---|
| Fresh database created now, no record | Create an empty record (new lineage) |
| Fresh database, **record present** | **Fail closed.** The database was deleted while the authority's history survives. |
| Existing database, no record, database never had a record (0.2.0) | Migrate once (row above) and stamp the lineage into the database |
| Existing database, no record, **database stamped with a lineage** | **Fail closed.** The record is missing. |
| Record checksum, format or lineage invalid or mismatched | **Fail closed** |
| Any database term > record term for that cluster | **Fail closed.** The record was rolled back. |
| A database cluster missing from the record (non-zero term) | **Fail closed** |
| Otherwise | Serve. Every cluster's term floor is the record's `term`. Quarantine each cluster with `outstanding = true` for its `maxExpiresIn`, measured on `ContinuousClock` from process start. |

**Next term after startup:** `max(DB term, record term, request term) + 1`. No constant is involved. Terms strictly increase across any restart, crash, power loss or *database* rollback, as long as the record is intact.

**What a fail-closed start needs:** an explicit operator restore, which already exists. The restore now also builds a fresh record from the maximum of every known source plus the margin, quarantines for 300 s, and creates a new lineage.

### What this guarantees, and what it cannot

**Guaranteed** (assuming the record file is not rolled back; the drive honours `F_FULLFSYNC`; one process per database, which the existing lock enforces):
- **T1.** Every term granted is greater than every term previously granted, across any number of restarts and any database rollback, truncation or loss of the DuckDB WAL.
- **Q1.** After a restart, no cluster grants or resumes until every grant that may still be outstanding has expired, including grants longer than the current configuration. Released clusters are not quarantined, because the release was recorded durably.

**Detected and fails closed:**
- The record is missing or corrupt.
- The record is older than the database (a database term exceeds the record term).
- The database was deleted while the record remains.
- The record belongs to another database (lineage mismatch).

**Cannot be guaranteed by any single-machine design:**
- A simultaneous, mutually consistent rollback of *both* files, such as an operator copying back an old Authority folder or a full-disk image restore.
- That needs an external monotonic witness. The only other holders of a term high-water are participants and fenced resources:
  - RuruClient rejects grants below the highest term it has seen in the process.
  - Applications that persist their own highest term can call `acquire(minimumTerm:)`, which already releases and refuses older grants.
- This is documented as residual risk R1. It is mitigated by the Authority folder's Time Machine exclusion and by the restore path's margin.

**DuckDB durability is no longer a safety dependency.** No safety decision reads a database row written in a previous process:
- Ownership from earlier processes is never live (the epoch set).
- Terms come from the record.
- Quarantine comes from the record.

So DuckDB's plain `fsync` and silent WAL truncation can lose display history, but no longer ownership safety. That is why the design does not need `F_FULLFSYNC` on every DuckDB commit, which would have added a drive-cache flush to every 5-second renewal on the 2012 Mac mini.

---

## 2. Instance identity and lease sessions

The audit proposed an optional `instanceID` and, separately, a server-minted `leaseID` on release. Challenged:

1. **An instance ID alone does not fix FO-03.** A delayed release from instance I session 1 still matches when the same instance re-acquires live and receives the same session back.
2. **A server-minted lease ID cannot survive a lost acquire response.** The client never learns the ID, so its retry cannot identify the session, and the lease is wasted until expiry. In practice, lost responses are the commonest fault.
3. **A per-client-object instance ID would break SwiftBot.** SwiftBot recreates its client on every reconfigure, and would then lock itself out of its own lease.
4. **A host-scoped instance ID** (hardware UUID plus install) **cannot tell apart two processes on the same Mac,** which is the most likely duplicate.

### Corrected design: process instance plus client-generated session secret

- **`instanceID`.** A random 128-bit value generated once per *process* (RuruClient's `RuruInstance.current`). Applications may supply their own.
  - It differs for every concurrently running process: two processes on one Mac, clones on two Macs, a zombie and its relaunch.
  - Its purpose is detection, attribution and policy.
- **`leaseID`** (the session secret). 128 random bits, generated by the client for each *logical* acquire.
  - Retries of an acquire that has not yet returned a grant reuse it. That gives exact recovery from a lost response with no wasted lease.
  - Once the client has received a grant for it, or has sent a release, the value is never used for a new acquire again.
  - The authority stores only `SHA-256(leaseID)`, in DuckDB and in the high-water record.
  - It is never returned by `/v1/service`, never logged, never placed in events or backups, so other token holders cannot learn it.

**Authority rules for a session-protocol request** (one with `leaseID` and `instanceID`):

| Request | Live lease state | Result |
|---|---|---|
| acquire | none, or expired, or released | New term, new session bound to (node, instance, hash(leaseID)) |
| acquire | live, same node, instance and leaseID | Same session returned, same term (lost-response retry) |
| acquire | live, anything else | `409 ownership_held`. If it is the same node from a different instance, a `DuplicateInstance` event is recorded. |
| renew / release | live, (node, instance, hash, term) all match | Normal |
| renew / release | anything else | `409 ownership_expired_or_changed` |
| acquire | session already ended (released, expired or replaced) | `409 lease_session_ended`: **one grant per session** (as built, see below) |

**As built: one grant per session (part of CH-01).** In the first implementation, a client whose responses were lost kept retrying the same leaseID. After its grant expired, each retry created a *new* term for that already-used secret. So a node that never heard its answers could hold the lease indefinitely and starve a healthy standby: chaos scenario 09, the 0.2.0 behaviour. The authority now remembers, in memory, the hashes of the last 128 ended sessions per service, and refuses a new grant for any of them.
- A client that genuinely lost its grant learns `lease_session_ended`, which RuruClient maps to `ownershipLost`, and starts a fresh session on its next acquire.
- Because the record is in memory, an authority restart forgets it. That allows at most one more phantom grant per restart. Quarantine still applies before that grant.

**Why the delayed-release race is closed:** after sending a release, the client never reuses that leaseID. Any later acquire carries a new leaseID, which cannot match a live session. Either it is refused (409) while the old session lives, or it creates a new session at a higher term. A delayed release of the old session carries the old term and hash, and cannot match the new session.

**Why duplicate processes are separated:** two processes never hold the same random leaseID. The second one's acquire is refused, and it cannot renew or release the first one's session.

**Legacy requests** (no `leaseID`) keep 0.2.0 semantics, but only against *legacy* sessions:
- A legacy acquire, renew or release can never match, renew, release or share a session created with a leaseID.
- So a 0.2.0 SwiftBot running beside a 0.2.1 SwiftBot cannot ride the newer one's session.

**Requiring the session protocol:**
- A per-service setting, `requireLeaseSessions`.
- When on, every lease request without `leaseID` and `instanceID` is refused with `403 lease_session_required`, before any lease state is read. That includes acquire, so a legacy client cannot create a legacy session to share.
- Because the check happens before the store is consulted, no legacy request can observe, extend or release any session.
- 0.2.0 clients map 403 to `forbidden` and stay standby, which fails safe.

**Staged upgrade (never unsafe at any step):**
1. **Ruru 0.2.1 first.**
   - It accepts both protocols. Existing SwiftBot 2.0.1 keeps working under legacy rules.
   - A one-time 300 s quarantine applies on first start (migration).
   - Ruru shows which nodes still use the legacy protocol.
2. **SwiftBot 2.0.2.**
   - It sends `instanceID` and `leaseID`.
   - Against Ruru 0.2.0 it degrades to legacy behaviour: the server ignores unknown fields, and grants without `leaseSessions: true` are recognised.
3. **Operator turns on "Require session protocol"** for the service, once every node reports the session protocol. Ruru does not flip it automatically.

### Crash-relaunch trade-off

Under the session protocol, a relaunched process (new instance) cannot inherit the crashed process's live session. It waits for expiry, up to L, unless the old process released it.
- 0.2.0 resumed immediately, but in doing so it could not tell a crashed process from a frozen one that would wake (scenario 17b, 16.5 s overlap).
- This availability cost is accepted: safety first.
- With a standby, failover after a primary crash already takes about L.

A future opt-in, *host-locked session persistence*, can restore immediate relaunch safely: the session is persisted under an `flock` held for the process lifetime and bound to the hardware UUID, so only a provably dead predecessor's session is resumed. It is not part of 0.2.1.

---

## 3. Renewal during restart quarantine (FO-06), reconciled with the high-water

The audit proposed both a startup term bump and allowing the current owner to renew during quarantine. With a bump, the owner's term is "older" than the authority's floor, so allowing it to renew would contradict the bump.

**Resolution:** there is no bump of existing sessions. The record keeps two quantities:
- the **floor for new sessions**, which is `term`; and
- the **identity of the one session that may be outstanding**, which is the last granted session.

These do not conflict. A new session always gets a term above the floor. The single outstanding session keeps its own term, and that term *is* the floor: the highest ever granted, because it was the last grant.

**Resume rule.** During quarantine, a **session-protocol renew** is accepted for cluster *c* only if all of the following hold:
- the record says *c* is outstanding;
- (node, instance, hash(leaseID), term) equals the record's last session for *c*;
- the term equals the record's `term` for *c*.

The resumed grant:
- lasts `max(configured duration, record.maxExpiresIn)`, so the authority's new expiry is never earlier than any permission that session might already hold;
- becomes live in the new epoch;
- ends *c*'s quarantine, because the only possibly-outstanding grant is now the live one.

A session-protocol release that matches the same way also ends *c*'s quarantine.

**Why resume is safe:**
1. Every older session for *c* ended at the authority (expired or released) before a newer acquire succeeded. So only the last session can be outstanding.
2. The record identifies that session exactly, and its secret is known only to its holder.
3. Terms never decrease, and no new session is created while the old one may be live.
4. Legacy requests never resume, because they cannot be authenticated as the session holder. They wait out the quarantine as in 0.2.0. Safety is unchanged.

**Effect:** with the session protocol, a Ruru restart, update or reboot shorter than about L − 7 s (293 s for SwiftBot) no longer interrupts the owner. Standbys still wait, because the owner resumes.

---

## 4. Shared-token force-release creates a real overlap (audit correction)

The audit classed SEC-N-01 as "takeover, not split-brain". **That is wrong.**

1. The shared-token holder releases the owner's lease.
2. A standby polling every 5 s (±20 %) can acquire within about 6 s.
3. Meanwhile the former owner believes it holds the lease until its next renewal is refused.
   - SwiftBot renews every 5 s, so typically up to 5 s of overlap.
   - If the owner's renewals are failing for any other reason (Ruru slow, tunnel blip), it keeps working until its local deadline, up to L − m: **298 s for SwiftBot.**

Two distinct node IDs both hold valid permission (S1′ is violated). The same applies to *any* release not made by the session holder.

**Fix layers:**
1. **Session protocol:** a release must present the session secret, which a shared-token holder cannot know. Fully closed once a service requires sessions.
2. **Shared-token isolation:** the shared token cannot act as a node that has its own node token: `403 forbidden_node` on lease, presence and operational routes.
3. **Per-service "Allow shared service token":** when off, both the current and previous shared tokens get 401 everywhere.
4. Ruru 0.2.0 has no operator "force release" (verified). None is added: revoking a credential never shortens a lease.

---

## 5. Lightweight but truthful `/health`

The audit proposed answering `/health` from the immutable `recoveringUntil`. That would report "ready" while storage is failing, for example after disk-full (DISK-01).

**Corrected design.** `LeaseStore` publishes a lock-protected health snapshot, readable without the actor or DuckDB. It contains:
- the per-cluster quarantine deadlines (immutable after start, cleared on resume or release);
- **storage state:** the last durable write's outcome, cleared only by a later successful commit;
- the high-water write outcome;
- the result of a background read probe (`SELECT count(*) FROM leases` every 15 s on the actor; one bounded query regardless of request volume).

On each request `/health` also `stat`s the database and the record, which costs microseconds.

**Response:**
- `200 {"ready":true}` only when storage is healthy, the probe is fresh and successful, and no *configured* service is in quarantine.
- Otherwise `503 {"ready":false}`.
- Body and statuses are unchanged, so tunnel supervision still treats 503 + `ready` as "tunnel healthy".

The cost is a dictionary read and two `stat` calls. The actor and DuckDB are never touched by a request.

---

## 6. Admission that genuinely reserves lease capacity

The audit proposed sub-capping unauthenticated paths. That does not work, because **path and credential are unknown until headers arrive**. Slowloris holds connections *before* the headers, which is exactly where 0.2.0's single pool was exhausted.

**Corrected design: two pools.**

| Pool | Who enters | Cap | Deadline | Under pressure |
|---|---|---|---|---|
| Untrusted | Every new connection, until its headers are complete and its bearer token verifies | 24 | 2 s from accept | A new connection **evicts the oldest untrusted connection** rather than being refused. Unauthenticated work (health, pairing, rejects) completes here. |
| Trusted | Only after the request headers parse and the bearer token authenticates (HMAC, inline) | 16 | 5 s | Never evicted by untrusted traffic. Per-identity concurrency cap 4. Non-lease authenticated routes (coordination, presence, operational) limited to 6 of the 16. Full → `503` + `Retry-After: 1`. |

**Why untrusted traffic cannot starve lease renewals:**
- **Trusted slots** need a valid token, so unauthenticated traffic cannot hold them.
- **Untrusted slots** cannot be monopolised, because each new arrival evicts the oldest holder.
  - A legitimate request sends its headers in its first packet; cloudflared forwards complete headers.
  - So a legitimate connection only needs to survive about 24 arrivals before it is promoted.
  - Beating that requires a sustained connection rate high enough to be a volumetric attack, which Cloudflare rate limiting handles.
- The 2 s untrusted deadline bounds slow-header and slow-body clients.

**As built:**
- The per-identity key is (cluster, node, class). For a node token, node is its own node. For the shared token, node is the `nodeID` named in the body. Class is `lease` or `other`.
- So coordination or presence traffic from a node cannot use up that node's renewal slots.
- And one shared-token participant cannot use up another's.
- Lease requests refused for capacity get `503` + `Retry-After: 1`; other routes get `429`.

**Bounded resources:** at most 40 connections plus one being accepted, 4 KiB body and 8 KiB headers each.

**In-flight work:**
- Every request's routing task is cancelled when its connection closes or times out.
- `LeaseStore.apply` returns without reading or writing if its task was cancelled. This also narrows FO-08, the revocation race.

**Not claimed:** protection against a volumetric flood larger than the Mac's accept rate. That belongs to the edge (Cloudflare WAF rule, operational P0).

---

## 7. Client transport

- `RuruLeaseClient` refuses to send any request to a non-HTTPS endpoint unless the host is a loopback literal (`127.0.0.1`, `::1`) or `localhost`. It throws `RuruError.transport("insecure_endpoint")` before any I/O. No new enum case is added, so source compatibility is preserved.
- Every request uses a per-task delegate that **refuses redirects**, so a 30x can never re-send the bearer token. This works with the default session and with any session a caller supplies.
- The default session becomes a private ephemeral session (no cache, no cookies) rather than `URLSession.shared`.
- `RuruConfiguration` redacts the token from `description`, `debugDescription` and reflection.

---

## 8. Release and dependency security

- Sparkle upgrade to a release fixing CVE-2026-137938 (≥ 2.9.6), in step with the other apps' integration.
- Set `SUVerifyUpdateBeforeExtraction` YES in Info.plist.
- `validate_release.swift`:
  - require the embedded Sparkle to meet the minimum safe version;
  - require `SUVerifyUpdateBeforeExtraction`;
  - `--distribution` adds Developer ID, Team ID, hardened runtime, empty entitlements, notarisation and staple checks.
- Record the bundled `cloudflared` SHA-256 in the repository and have the validator check it.
- **Orphaned cloudflared (SEC-A-03):**
  - Ruru records its helper's process ID in a 0600 file.
  - At launch, before binding, it terminates a still-running process with that ID, but only if its executable path is Ruru's bundled helper.
  - If the port is already bound, it refuses to start the listener and shows why.
  - As built: the record also holds the process start time and executable path, read from the kernel. The process is signalled only if all of these hold:
    - the process ID, start time and path match exactly;
    - the name is `cloudflared`;
    - its parent is launchd (pid 1), so it is an orphan.

    The signal is SIGTERM, then SIGKILL after 2 s. A reused process ID or a forged record is reported as stale and left alone.

---

## 9. Out of 0.2.1 (unchanged priorities)

- **P2:**
  - the rest of CH-01: client acquire backoff and jitter (the authority side, one grant per session, shipped in 0.2.1);
  - FO-05, authority identity bound to the hardware UUID;
  - per-token write rate limits;
  - data-protection Keychain;
  - App Nap and idle-sleep assertion;
  - per-source pairing throttle.
- **P3:**
  - per-product Sparkle keys;
  - hosted authority.

SwiftBot work is in `SWIFTBOT_REMEDIATION_PLAN.md`.
