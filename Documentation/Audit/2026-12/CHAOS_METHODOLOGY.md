## Methodology

### What runs (all real code, all loopback)

```
 participant subprocess (ChaosParticipant)         test process (ChaosTests.xctest)            authority subprocess (ChaosAuthority)
 ┌──────────────────────────────────────┐        ┌──────────────────────────────┐          ┌──────────────────────────────────────┐
 │ RuruClient.RuruLeaseClient.maintain() │ HTTP  │ FaultProxy (one per          │  HTTP    │ WitnessKit.WitnessHTTPServer          │
 │  (published client, unmodified)       ├──────►│  participant, BSD sockets)   ├─────────►│  (NWListener, 32-conn cap, 5 s)       │
 │ worker: if now < lease.deadline →     │       │  drop/reset/blackhole req or │          │ WitnessRouter → LeaseStore actor      │
 │   side effect (effectMs) → append     │       │  resp, delay, jitter, dup,   │          │ real DuckDB 1.1.3 file in a temp dir  │
 │   {term, begin, land} to effects.jsonl│       │  reorder, per-request log    │          │ stdin commands: configure, snapshot,  │
 │ logs owner/standby/unavailable with   │       │ invariant analyzer, floods,  │          │  terms(CHECKPOINT), status, reopen    │
 │   local deadline (shared clock)       │       │ orchestration, ps sampling   │          │ SIGKILL-able; restarts on same DB     │
 └──────────────────────────────────────┘        └──────────────────────────────┘          └──────────────────────────────────────┘
```

* **Authority** = `Tests/Chaos/Authority/main.swift`: `LeaseStore(databaseURL:)` with the real monotonic clock +
  `WitnessHTTPServer(store:services:)` bound to `127.0.0.1:0`. Database lives under
  `.../chaos/work/<scenario>-<id>/db/` (or on a mounted 24 MB HFS+ image for disk-full) and is deleted afterwards.
  "Ruru crash" is either a true `SIGKILL` of this process, or the in-process `reopen` command
  (`server.stop()`, drop `LeaseStore`, re-open the same database, new listener).
* **Participants** = `Tests/Chaos/Participant/main.swift`: the published `RuruClient` package's
  `RuruLeaseClient.maintain(retryInterval:)` used as-is (RuruClient does not enforce https, so it talks to
  `http://127.0.0.1:<proxy>`; no re-implementation was needed). Each owner report is logged with
  `lease.deadline` (= request send time + grant − min(2 s, grant/10)). A worker thread polls every 50 ms
  (20–30 ms in suspension runs) and, iff `ContinuousClock.now < lease.deadline`, performs a side effect lasting
  `effectMs` (5 ms normally, 120–400 ms in suspension runs) and appends `{inst,node,term,begin,land,deadline}`
  to a shared `effects.jsonl` with one atomic `O_APPEND` write (file order = landing order).
  `SIGTERM` = graceful (maintain drains + releases); `SIGKILL` = crash; `SIGSTOP/SIGCONT` = suspension.
* **Clock**: every process stamps `CLOCK_MONOTONIC_RAW` nanoseconds (system-wide); `ContinuousClock`
  deadlines are converted onto that timeline, so cross-process intervals are directly comparable.
* **Fault proxy** (`ChaosProxy.swift`): one loopback proxy per participant; reads a full HTTP request, then
  per a seeded `SplitMix64` policy: request reset/blackhole/drop-with-probability, request delay, duplicate
  (second copy after a random delay → also reorders), forward, then response reset/blackhole/drop
  (optionally only for 200s = "lost successful grant"), response delay. Every request is logged with
  `tAccept, tForward, tUpstreamDone, tDelivered`, status and bodies — including responses the participant
  never received.

### Invariants (checked offline, exactly, over continuous time — not sampled)

1. **Belief exclusivity**: per instance, a validity interval opens at an `owner` report and extends to the
   latest `lease.deadline`; it closes at standby/unavailable, process death (SIGKILL), or the deadline.
   Any non-empty intersection between intervals of *distinct instances* is a violation (`overlaps`).
2. **Terms**: across all owner reports ordered by time, no later report may carry a lower term than one
   already reported, nor the same term under another instance (`termViolations`).
3. **Authority**: from proxy logs, for grants g1 (node X) and g2 (node Y≠X) — server time bracketed by
   `[tForward, tUpstreamDone]` — a *definite* violation is g2 issued (upper bound) before g1's earliest possible
   expiry (`g1.tForward + expiresIn`) without an intervening release; *possible* = inside the bracket
   uncertainty. Also no term reuse across distinct owners.
4. **Fenced resource**: replay `effects.jsonl` in landing order, accept iff `term ≥ highest`; `fencedRejected`
   counts stale writes a fenced resource would reject. `fencedSameTermOtherInstance` counts accepted writes
   at the current highest term from a different instance (fencing cannot help there).
5. **Unfenced resource** (what Discord would see): `unfencedStaleLandings` = landings with a term lower than
   one already landed; `unfencedConcurrentPairs` = pairs of effects from distinct instances whose
   `[begin, land]` windows overlap; `effectsAfterDeadline` = landings after the effect's own deadline.

Metrics: renewal latency (proxy forward→upstream done = server-side; accept→delivered = client-side, fault-
injected requests excluded), failover (SIGKILL/cut → first owner report of another instance), no-owner gaps,
ownership transitions, oscillations (A→B→A within 60 s), quarantine (authority `opened.recoverySeconds` and
first post-restart grant), authority/test-process RSS and CPU via `ps` every 0.2–0.5 s.
