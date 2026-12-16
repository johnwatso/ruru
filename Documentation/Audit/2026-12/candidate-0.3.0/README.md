# Ruru 0.3.0 candidate and SwiftBot verification

16 December 2026 NZDT. This record follows the [initial audit](../readiness-0.3.0/README.md). The host was an Apple M1 running macOS 27.2.1 with Xcode 27.0. The measurements describe local fixtures. No live credentials, Discord sessions or production data were used.

## Focused checks

| Check | Result |
| --- | --- |
| Ruru Debug scheme | 383 WitnessKit and 23 RuruClient tests passed in one uninterrupted invocation. The monitoring test reads the bundled schema. |
| Connection load | Queue changes alone missed seven of twenty renewals on the third busy run. After bounded reuse was added, the seven admission tests passed. Six more runs of the previously failing case returned 120 successful renewals. A separate test confirmed that a bad credential on the same socket was refused. |
| 1 MiB relay | The initial audit took 37.43 seconds after upload. The new receiver verified and acknowledged the payload in 2.03 seconds after a 0.09 second upload. |
| Maximum plaintext | 2,097,124 bytes arrived intact. Confirmation took 4.09 seconds after a 0.19 second upload. The real-listener suite also exercised a one-byte oversize refusal and old/new clients in both directions. |
| WebUI | The virtual CTAP2 owner rehearsal passed enrolment, disconnect, Stop confirmation, backup, logout and overflow checks on 14 pages. During the exercise 183 renewals had a p95 of 48.3 ms, with 37 verified transfers. |
| SwiftBot | An isolated copy incorporating the two upstream commits ending at b43314f2 passed 1,133 tests including the native voice helper, expiry cancellation, timer replacement, final-page limits and release selection. It used the local voice candidate and adjacent RuruClient. |
| Application handover | A separate test installed a real configuration snapshot, forced credential readback failure and verified missing receipt, missing checkpoint stamp and blocked promotion. A complete retry imported the test token and history. The final receipt preceded demotion. Ownership advanced from term 1 to 2 and Stop left both passive. |

The original test proxy forwarded a keep-alive header even though it reads until EOF. Its first smoke run timed out. The proxy now requests close on its own upstream hop. The listener tests exercise direct connection reuse independently.

## Repeat the local integration checks

Follow the [fixture instructions](../readiness-0.3.0/fixtures/README.md) with these changes.

- Append [this extended SwiftBot fragment](BridgeTests.swift) in place of the earlier BridgeTests.swift. Use the revised SwiftBot source, a fresh test process, and only the isolated test credential store. The fragment calls the same single sync pass and final confirmation functions as the application. It does not start Discord.
- Run the existing RelayCheck.swift unchanged for the 1 MiB comparison. To check the maximum in a disposable copy, substitute 2097124 for 1048576 in the payload allocation. The fixture retains the earlier twenty-poll threshold so measurements can be compared. SwiftBot now bounds upload and confirmation together at 45 seconds and checks the current reservation and session before release.
- For admission, run the Ruru scheme with parallel testing disabled, then repeat the existing AdmissionTests against the same Xcode-built test bundle. Keep the result of every attempt and record host load. Do not change timing or success assertions to accommodate a busy host.

## Limits

The two coordinators use one hosted XCTest process and a separate loopback authority with provisioned paired identities. The sender and receiver models share a disposable application profile. The coordinator test supplies ownership callbacks and triggers the sync passes directly. The failed readback used a synthetic credential with no readable identifier. It does not reproduce every filesystem, hardware or Keychain failure.

This evidence cannot certify physical pairing, two independent machines, real WAN latency, Intel Sequoia execution, physical passkeys, real alerts, signed installation or rollback. An external service can accept work just before a lease expires and act on it later. Receiver support is required to reject such late effects. Use the [release checklist](../../../RELEASING.md), [WebUI checklist](../../../WEB_UI_ACCEPTANCE.md) and [two-site record](../managed-preview/README.md#two-site-acceptance-record) before deployment.
