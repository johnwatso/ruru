# Ruru 0.3.0 candidate and SwiftBot verification

16 December 2026 NZDT. This record follows the [initial audit](../readiness-0.3.0/README.md). The host was an Apple M1 running macOS 27.2.1 with Xcode 27.0. The measurements describe local fixtures. No live credentials, Discord sessions or production data were used.

**Candidate for review only. Hold public release and unattended cutover.**
The original relay and admission failures did not recur with the fixes.
One randomized suspension produced a late external effect outside the
documented exception. Distribution and independent site acceptance remain open.

## Focused checks

| Check | Result |
| --- | --- |
| Ruru Debug scheme | 383 WitnessKit and 23 RuruClient tests passed in one uninterrupted invocation. The monitoring test reads the bundled schema. |
| Connection load | Queue changes alone missed seven of twenty renewals on the third busy run. After bounded reuse was added, the seven admission tests passed. Six more runs of the previously failing case returned 120 successful renewals. A separate test confirmed that a bad credential on the same socket was refused. |
| 1 MiB relay | The initial audit took 37.43 seconds after upload. The new receiver verified and acknowledged the payload in 2.03 seconds after a 0.09 second upload. |
| Maximum plaintext | 2,097,124 bytes arrived intact. Confirmation took 4.09 seconds after a 0.19 second upload. The real-listener suite also exercised a one-byte oversize refusal and old/new clients in both directions. |
| WebUI | The virtual CTAP2 owner rehearsal passed enrolment, disconnect, Stop confirmation, backup, logout and overflow checks on 14 pages. During the exercise 183 renewals had a p95 of 48.3 ms, with 37 verified transfers. |
| SwiftBot | The merged snapshot passed 1,133 tests, first with adjacent RuruClient and then with the exact revision pin. A subsequent snapshot passed 1,134 tests including the native voice helper, expiry cancellation, timer replacement, final-page limits and release selection. All 18 WebUI unit tests passed. |
| Application handover | A separate test installed a real configuration snapshot, forced credential readback failure and verified missing receipt, missing checkpoint stamp and blocked promotion. A complete retry imported the test token and history. The final receipt preceded demotion. Ownership advanced from term 1 to 2 and Stop left both passive. |

The original test proxy forwarded a keep-alive header even though it reads until EOF. Its first smoke run timed out. The proxy now requests close on its own upstream hop. The listener tests exercise direct connection reuse independently.

## Build inputs and distribution

- Ruru 0.3.0 build 2026121618 uses code revision `01ebe5547ef6d065861514c10e73bd9f9950fe80`. The later verification changes affect test helpers, validation scripts and documentation. Four lease example tests passed.
- SwiftBot 2.1.0 build 2026121619 includes the upstream changes through `b43314f2` plus the local managed and voice changes. Its generated project, package resolution and notices pin that Ruru revision and libdave-swift `941970ae084ff8116e75057a6f00a7eb484a2550`. Isolated tests resolved the revisions from local Git using process-scoped mappings. A fresh remote-only build still needs the voice owner's published revision and a committed SwiftBot snapshot.
- The 1,134-test run included the stereo padding regression. The first invocation passed every test but Xcode exhausted disk space saving its diagnostics. After clearing temporary build products, the same test bundle passed in one invocation with diagnostic collection disabled. The same snapshot built unsigned arm64 Release. SwiftBot's notice check and Sparkle preflight passed. Voice work continued independently. The results apply to the tested snapshot.
- Ruru Release passed strict local signature consistency, cloudflared digest, Sparkle 2.10.1 and bundle checks. All ten Mach-O files contained arm64 and x86_64 slices with deployment targets compatible with macOS 15. The icon fallback was present. Release builds omitted debug symbols to fit the development disk.
- The ad-hoc Ruru Release signature has no Team ID. Library validation prevented launch with the distribution entitlements. The [temporary preview copy](../../../RELEASING.md#isolated-local-preview) launched with the development entitlements and no listening socket. The updated validator warns about this configuration and rejected the original under `--distribution`. ShipHook must sign all embedded code and verify launch, notarisation, installation and rollback on the actual artifact.

- A later Debug run at 19:59 NZDT passed **1,145 tests** including the additional voice cases, with swiftbot-opus 0.2.1 and the same Ruru and libdave revisions. The resolved file SHA-256 was `ee022efd95be5cf9e45bcb06db8ccd5689619b8f880ad01103e253f5f012a939`. The unsigned SwiftBot Release result above predates these additional voice changes.

## Fault campaign

[Summary by scenario](SUMMARY.md) · [All attempts](all-summaries.jsonl) · [Load measurements](load.jsonl)

The five groups in the full RuruChaos tier ran with Xcode build-for-testing
and test-without-building, using isolated storage and loopback only. All
38 existing tests passed. The additional deadline regression and targeted
reruns passed. All quick-tier cases are included. Compilation overlapped
parts of the campaign, so repeat it on an idle deployment-class host.

- **Ownership.** The latest results for 83 scenarios showed zero participant overlaps, definite authority overlaps, term violations or reused terms. The [earlier archive](../fixed-chaos-0.2.1/SUMMARY.md) had 33 possible overlaps. This run had one. In 26b, C's acquire was forwarded about 4.36 ms before the latest possible expiry of B's last renewal. The proxy cannot determine the precise order of those operations. The 120 graceful handovers and 15 crash cycles had no confirmed overlap.
- **Availability.** All 104 renewal attempts during the nine floods succeeded. The original owner remained valid throughout each flood. The highest per-run client p95 was 341 ms and the maximum was 1,048 ms. In 26c the longest interval without an owner reached 181.84 seconds during repeated authority restarts and network faults, up from 48.93 seconds in the previous archive. A new owner was present by the end. Check this recovery time against actual site requirements before adoption.
- **Storage.** Corruption, disk exhaustion and backup restore tests passed. The restored authority observed the 300-second quarantine. It issued term 2,000,008 after 302.64 seconds, above the pre-restore high of 7.
- **Expiry regression.** In the original 07 reset run, a five-millisecond synthetic operation began with 3.90 ms left. A receiver checking only terms accepted it 2.39 ms late. The old assertion missed this. The simulated worker now reserves the known operation duration and one scheduling interval. The checker flags work accepted at or after the deadline, even without a newer term. Both variants of 07 passed on repeat. This change concerns the simulated worker. It cannot bound Discord delivery time.
- **Late actions.** In 16 the simulated term check rejected all three late effects on both attempts. In 26a it rejected one effect arriving 8.54 seconds late. The receiver without that check accepted it. The latter case falls outside the scenario 16 exception. Keep the hold until the managed service's handling of already dispatched external work is demonstrated and reviewed. Local cancellation cannot recall a request already accepted downstream.

The test bundle was rebuilt after the load group. Scenarios 07 and 16 were
repeated before running the randomized and authority groups. For earlier
records the expiry count was recomputed from the recorded effects in order,
retaining the original verdict as `originalSafetyHolds`. The archive contains
86 records including three repeat records at the end. The summary uses the
last attempt per scenario. The raw logs contain request payloads and are
excluded.

## Repeat the local integration checks

Follow the [fixture instructions](../readiness-0.3.0/fixtures/README.md) with these changes.

- Append [this extended SwiftBot fragment](BridgeTests.swift) in place of the earlier BridgeTests.swift. Use the revised SwiftBot source, a fresh test process, and only the isolated test credential store. The fragment calls the same single sync pass and final confirmation functions as the application. It does not start Discord.
- Run the existing RelayCheck.swift unchanged for the 1 MiB comparison. To check the maximum in a disposable copy, substitute 2097124 for 1048576 in the payload allocation. The fixture retains the earlier twenty-poll threshold so measurements can be compared. SwiftBot now bounds upload and confirmation together at 45 seconds and checks the current reservation and session before release.
- For admission, run the Ruru scheme with parallel testing disabled, then repeat the existing AdmissionTests against the same Xcode-built test bundle. Keep the result of every attempt and record host load. Do not change timing or success assertions to accommodate a busy host.

## Limits

The two coordinators use one hosted XCTest process and a separate loopback authority with provisioned paired identities. The sender and receiver models share a disposable application profile. The coordinator test supplies ownership callbacks and triggers the sync passes directly. The failed readback used a synthetic credential with no readable identifier. It does not reproduce every filesystem, hardware or Keychain failure.

This evidence cannot certify physical pairing, two independent machines, real WAN latency, Intel Sequoia execution, physical passkeys, real alerts, signed installation or rollback. An external service can accept work just before a lease expires and act on it later. Receiver support is required to reject such late effects. Use the [release checklist](../../../RELEASING.md), [WebUI checklist](../../../WEB_UI_ACCEPTANCE.md) and [two-site record](../managed-preview/README.md#two-site-acceptance-record) before deployment.
