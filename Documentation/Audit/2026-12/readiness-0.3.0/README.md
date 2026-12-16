# Ruru 0.3.0 and SwiftBot readiness audit

**16 December 2026 NZDT · Hold public release and unattended cutover.** Continue isolated rehearsals. The local pair transferred control and stopped correctly with a small checkpoint. A larger checkpoint missed SwiftBot’s wait window, the suspension drill reproduced late output, and the tested SwiftBot source cannot be reproduced from the published revisions alone.

This assessment treats 0.3.0 as Ruru’s proposed version. SwiftBot retains its own 2.1.0 version line. It covers the managed-service path, authority and client behaviour, administration, monitoring and distribution. It makes no claim about an installed production pair.

## Decision by gate

| Area | Result | Evidence needed to close |
| --- | --- | --- |
| Release inputs | Blocked | Clean checkouts resolve the tested pair, including the new managed-service files and every dependency. |
| Authority and failover | Partial | Complete the full fault campaign and resolve the renewal failures under load on the intended hardware. |
| Manual switch and Quit | Blocked for WAN use | Transfer a representative large checkpoint within the supported window or give a safe, actionable refusal. |
| Effects after ownership changes | Open release decision | Verify the outbound paths with a delayed receiver and explicitly settle the scope of the FO-13 exception. |
| Pair, import and recover | Unverified end to end | Two independent application processes must recover from interrupted enrolment and partial imports with their own stores. |
| Home administration and monitoring | Local checks passed | Rehearse two named administrators, delivery, recovery and accessibility over the intended route. |
| Packaging and deployment | Unverified | Validate the universal Ruru release, signed updates, upgrade, rollback and two-site behaviour. |

[Selected run evidence](evidence.txt) · [Fault records](faults.jsonl) · [Reproduction fixtures](fixtures/README.md) · [Existing acceptance plan](../../../RURU_SWIFTBOT_PLAN.md)

## 1. Freeze a reproducible pair first

- **Ruru** was clean at `6388513651afac1204f9c178607acaf9229ae906`, one commit ahead of the observed `origin/main` at `7a83d1d`. The [project](../../../../project.yml#L16) still declares 0.2.0 build 2026121314, identical to the [stable appcast](../../../../docs/appcast.xml#L8). The last local release tag was v0.2.0. A fresh clone of the observed upstream would miss the app work.
- **SwiftBot** was a snapshot of `f63b873da03b60275cd4cf2e764a807595165f1b` plus local changes. These included untracked `Sources/SwiftBot/AppModel+RuruSync.swift` and `Tests/SwiftBotTests/RuruManagedTests.swift`. The tested project used build 2026121522, libdave-swift 4.0.0 and the adjacent `../ruru` package. SwiftBot source references below are relative to that snapshot’s `Sources/SwiftBot`.
- SwiftBot’s observed upstream at `b43314f` was two commits ahead of the local base and pinned Ruru to `574cb55`. Applying an intermediate **tracked-only** diff to that upstream in a disposable Git index produced a conflict in `Documentation/ROADMAP.md`. Several source files merged automatically. This check excludes untracked files and gives no assurance that the combination builds.
- SwiftBot continued changing during the audit. A later project at build 2026121618 referenced libdave-swift 5.0.0 candidate `d2fff1ed`, then `250aae2c`. Both commit lookups returned HTTP 422 at the time of review. Recheck availability against the final pin. The test results below belong only to the earlier snapshot.

**Release action.** Reconcile upstream changes in SwiftBot, include new source and tests, publish the reviewed RuruClient revision and pin it in SwiftBot. Resolve all other candidate dependencies from a clean checkout without sibling paths or cached packages. Assign a fresh Ruru version and build, regenerate both projects from their specifications, verify resolved revisions and rerun on that exact pair. Leave ShipHook in charge of distribution signing and publishing.

## 2. The acknowledgement can arrive too late

The [two-coordinator test](fixtures/BridgeTests.swift) used one real loopback authority and two SwiftBot `ClusterCoordinator` instances in an isolated XCTest host. A acquired term 1. B decrypted and acknowledged 65,536 bytes. The requested handover advanced to term 2 on B. Stop left both passive and the authority without an owner. There was no simultaneous active state at the sampled checkpoints. The test supplied identities, readiness and ownership callbacks.

The [delayed receiver](fixtures/RelayCheck.swift) exercised the real public client and relay with a 60-second lease and 1 MiB of synthetic plaintext. Only the receiver incurred 50 ms of extra delay per request. After publishing, the sender mirrored the 20 one-second polls in SwiftBot’s `AppModel+RuruSync.swift` lines 234–244.

| Observation | Elapsed |
| --- | ---: |
| Upload on loopback | 0.65 s |
| Polling finished without a receipt, measured from upload completion | 21.16 s |
| Payload verified and receipt observed, same clock | 37.43 s |

The [client](../../../../Clients/RuruClient/Sources/RuruClient/ServiceRelay.swift#L106) reads [2,048-byte chunks](../../../../Sources/WitnessKit/ServiceRelay.swift#L51) serially. The extra 28 bytes of sealing overhead make 513 reads for 1 MiB. The injected delay alone costs at least 25.65 seconds, before decoding, disk writes or readiness checks. A device with a slow connection could therefore see a failed switch even though the standby ultimately receives intact data. This was a controlled transport reproduction. No physical WAN or full application switch was involved.

On manual failure SwiftBot can resume writes if it still holds valid permission (`AppModel+RuruSync.swift` lines 104–114). On failed Quit preparation it withholds early release and waits for expiry (`AppModel+MeshRecovery.swift` lines 32–43). These protections should remain. A final send also refuses a history page with more records pending.

**Exit test.** Measure transfer progress, import completion and receipt separately. Fit the transfer and bounded wait to the same valid term and operator request. Preserve renewal capacity and abort on lost permission, cancellation or a changed recipient. Give the operator a clear catch-up or retry message. Test 64 KiB, 1 MiB, the 2 MiB minus 28-byte limit, one byte over, multiple history pages, packet loss, reconnect and a superseded transfer. Cover Switch and Quit with and without a ready successor. Keep the receipt and readiness checks mandatory.

## 3. Ownership and outbound effects need separate verdicts

Six selected `RuruChaos` tests passed in 332 seconds, producing [ten scenario records](faults.jsonl). They covered primary crash, authority kill and restart, owner partition, process suspension, duplicate identity including a zombie restart, and credential rotation and revocation.

- Zero observed participant overlaps, definite authority overlaps, term violations or term reuse. One possible overlap remains in the 10-second crash scenario with one-second retries. The observer windows for terms 4 and 5 intersected by about 140 ms. This is inconclusive.
- Worst observed crash recovery was 10.46 seconds with one-second retries and 14.38 seconds with five-second retries, both using 10-second leases. These timings describe this run only.
- In `16-sigstop-owner`, the paused owner produced **three simulated effects after its deadline**, up to 3.72 seconds late. The receiver checking the term rejected all three. The receiver without that check accepted three stale effects and recorded 15 concurrent pairs. No Discord traffic was sent.

[Scenario 16](../../../../Tests/ChaosTests/ChaosScenarioTests.swift#L394) explicitly expects the hazard, so the test passed with `safetyHolds=false`. The [release checklist](../../../RELEASING.md#L83) accepts FO-13 for this scenario. The [WebUI audit history](../webui-local/README.md#fault-tests) keeps the no-late-output concern visible. Decide explicitly whether that exception applies to the managed SwiftBot release. A lease result alone cannot justify promising exactly-once external actions.

SwiftBot’s `Services/DiscordRESTTransport.swift` lines 16–53 and 170–186 check the write generation and handle cancellation. A request already accepted downstream may still take effect. Run a delayed synthetic destination across suspension, expiry and promotion. Trace request creation, dispatch, acceptance and cancellation by term for REST, gateway, voice and scheduled work. Check deduplication where supported. Document residual limitations for receivers that cannot enforce ownership and align release claims with the result.

## 4. Validate the actual pairing and recovery path

The 1,098 existing SwiftBot tests passed on the isolated snapshot. The four managed tests covered credential exclusion and revision consistency, selection and Stop, passive readiness, and a late grant after Stop. The additional two-coordinator test passed separately in 4.10 seconds. **The background sync loop exits under XCTest** in `AppModel+RuruSync.swift` lines 70–73. These results do not establish real app-to-app import, restart or Discord behaviour.

| Boundary reviewed | Risk to test | Required outcome |
| --- | --- | --- |
| Adopt service, lines 51–68 and `AppModel+MeshRecovery.swift` lines 486–511 | Write freeze, drain, stop or one of several saves fails. | Explain recovery, survive relaunch, and prevent an accidental standalone writer. Repeat with cancelled, expired and replaced pairing requests. |
| Import, lines 186–231 | Configuration, credentials, wiki and history save separately. Interrupt each stage and revoke the recipient during transfer. | Keep incomplete state passive. Require a trusted re-sync and verify the revision, key material and readiness before promotion. Check the receipt for each history page separately from final readiness. |
| Selection, handover and return | An old instance wakes, an admin presses Stop during a transfer, or a new owner loses contact. | Observe one authorised writer, increasing terms, no spontaneous handback and no reactivation after Stop. Display actual ownership separately from requested changes. |

These are recovery risks inferred from the save order. This audit did not observe data loss. Use separate, disposable application profiles with synthetic credentials and a controlled output destination before any live cutover.

## 5. Administration, monitoring and recovery for home users

A loopback Chrome rehearsal used a virtual CTAP2 authenticator. It enrolled an owner with host approval, signed in, detected a disconnected view, required another verification for Stop, decoded a backup and logged out. All 14 pages passed the horizontal overflow check at 320, 390, 768 and 1340 pixels. The fixture verified 35 transfers. Renewal p95 was 1,382 ms before the browser exercise (30 samples) and 229 ms during it (172 samples). Concurrent work changed through the run. These samples cannot establish browser overhead.

[Management tests](../../../../Tests/WitnessKitTests/ManagementTests.swift#L385) exercised distinct owner and administrator credentials, invitation, approval and revocation. Local checks also covered the bounded audit journal, ntfy request construction and old preferences, monitor permissions, outage and recovery rules, backup handling and service controls. The browser rehearsal used one owner. Real passkeys and notification delivery remain open.

| Rehearsal | Pass condition |
| --- | --- |
| Fresh setup, discovery and pairing | An unfamiliar user can identify the authority, approve only the intended installations, recognise the active and standby Macs and recover from a rejected code. Closing the native window leaves the service running. |
| Owner and second named admin | Use separate devices over the intended HTTPS origin. Verify host scope, concurrent sessions, stale edits, revocation and lost-key recovery. Compare the actor, operation, service and result in Mac and WebUI Activity. Check that recovery preserves owner access. |
| Monitoring and notifications | Trigger missed heartbeats, outage, acknowledgement and recovery with and without a guarded bot. Check a single intended delivery per subscription, retries and delivery failures. Verify ntfy on a private test topic and check that the topic and token stay out of exports and logs. |
| Accessibility and degraded operation | Use Safari, iPhone, keyboard and VoiceOver. Test large text, offline controls, pending handover, unknown ownership and recovery after reconnect. Confirm both interfaces describe the same safe next action. |

The 500-entry local audit log is a short operational history. Do not rely on it as a permanent or tamper-evident record. No fresh physical Mac UI walkthrough, Keychain enrolment, public proxy, live monitoring provider or notification publication was performed.

## 6. Renewal reliability is a release blocker

The first full run passed **379 of 381 WitnessKit tests** and **23 of 23 client tests**. The split retest passed **380 of 381** and **23 of 23**. I interrupted the Debug scheme when it stalled opening the status schema. I then ran the six remaining WitnessKit suites and the client bundle using `xcrun xctest` against the same Xcode products. All 56 cases in those six suites passed, including the file read. The combined count excludes two duplicate cases. The scheme still needs an uninterrupted pass.

The selected fault runs did not expose concurrent owners. The ordinary admission tests did expose a separate availability problem. The local authority did not consistently answer valid renewals while handling other connections.

| Run on this Apple silicon Mac | [Slow sockets](../../../../Tests/WitnessKitTests/AdmissionTests.swift#L92) | [Renewal under connection load](../../../../Tests/WitnessKitTests/AdmissionTests.swift#L178) |
| --- | --- | --- |
| Xcode-built tests while the universal build was compiling | 1.104 s exceeded the strict one-second target | 20 of 20 failed to return HTTP 200 |
| Xcode Debug scheme, no concurrent Ruru Release build | Passed | 18 of 20 failed to return HTTP 200 |
| Focused repeat on a quieter host, all six AdmissionTests passed | Passed | All 20 returned HTTP 200 |

Separate Swift compiler processes were active during the second run. For that case, the Xcode log contained nine connection failures, five lost connections and four timeouts on loopback renewal URLs. The [test helper](../../../../Tests/WitnessKitTests/AdmissionTests.swift#L68) counts transport errors and unsuccessful HTTP responses together. Do not interpret the assertion as twenty explicit authority rejections. The first missed deadline can affect later attempts. Neither run identifies a root cause or establishes how a production bot would recover.

**Exit test.** Run the existing AdmissionTests repeatedly at rest and under representative resource contention. Distinguish transport errors, listener admission, HTTP status, remaining lease time and expiry in redacted test telemetry. Include browser activity and relay traffic on the target Mini. Record p95, p99, maximum and misses, plus CPU, memory, disk and available space. Preserve the current assertions and require no unexpected loss of permission.

## 7. Packaging and rollout

The audit host was an Apple M1 running macOS 27.2.1 and Xcode 27.0 (27A266a). SwiftBot’s project targets macOS 26 and arm64. The Intel Sequoia deployment check belongs to Ruru. The isolated SwiftBot Debug test copy used ad-hoc signing, a separate test home, XCTest storage and no developer signing post-action. Its original lint configuration was restored after an initial incomplete copy. There was no SwiftBot distribution build.

Ruru’s bundled cloudflared checksum and Debug Sparkle preflight passed against one stable and zero beta feed items. The actual [project pin](../../../../project.yml#L30) and embedded Sparkle are 2.10.1. [Release documentation](../../../RELEASING.md#L11) and the repository instructions still say 2.9.5. Reconcile the documented pin with the intended dependency before packaging.

The universal Release build was stopped during compilation when free disk space fell to about 2.9 GiB. There is no fresh release validator result, Intel execution, signed archive, notarization or update installation from this audit. The [earlier local validation](../webui-local/README.md) is historical evidence for another build.

### Order for the next candidate

1. **Freeze the inputs.** Resolve the repositories and versioning in section 1. Keep a record of both revisions, Xcode, package resolutions and build IDs. Repeat the Xcode suites and [integration fixtures](fixtures/README.md) on that pair.
2. **Close the measured failures.** Rerun renewal and checkpoint tests after remediation. Exercise the real SwiftBot sync loop and output paths in isolated app processes. Include restart quarantine, a mid-import failure and a delayed downstream action.
3. **Run the [release checklist](../../../RELEASING.md#build-and-validate) on a machine with build space.** Changes since v0.2.0 include LeaseStore and the public client. Run the quick and full campaigns, archive all failures and reruns, and compare with earlier results. Validate both Ruru architectures, every bundled executable, the SwiftBot build, signatures and an actual test update.
4. **Rehearse the [two-site matrix](../managed-preview/README.md#two-site-acceptance-record)** with a separate authority database and a dedicated test bot. Exercise primary loss, return, network partition, authority death, restart, maintenance, Stop, expiry and credential rotation. Measure actual active outputs and recovery time on both sites. Complete the [WebUI acceptance checks](../../../WEB_UI_ACCEPTANCE.md) including two administrators, restore and alert delivery.
5. **Prove rollback before cutover.** Rehearse an upgrade from 0.2.0, including mixed client versions. If ownership or revision becomes uncertain, stop the service and let existing permissions expire. Preserve the locked database and high-water recovery records. Verify pairings, terms and the last trusted revision before resuming one writer. Follow the [recovery guide](../../../MANAGED_SERVICES.md#data-and-recovery-limits) and keep legacy election disabled while a managed instance could still write.

### Scope of the evidence

Two lower-priority compiler warnings surfaced in Ruru. [TunnelManager](../../../../Sources/WitnessKit/TunnelManager.swift#L332) uses a deprecated string initializer. A [monitoring test](../../../../Tests/WitnessKitTests/EnhancedMonitoringTests.swift#L203) captures a variable in concurrent code. SwiftBot also emitted lint warnings. The test results measure behaviour and do not establish warning-free builds.

The targeted fault tests were selected from the Xcode `RuruChaos` scheme. Their exact names and outputs are in [evidence.txt](evidence.txt). The Debug retest used `xcodebuild -project Ruru.xcodeproj -scheme Ruru -configuration Debug -parallel-testing-enabled NO -jobs 2 test`. The SwiftBot run used build-for-testing and test-without-building, excluding the separately run bridge. Four Python lease example tests passed. Some fixture-only tests return early without their environment settings. The browser results above came from a separate enabled rehearsal.

All reported actions were local tests or read-only inspections. No production credentials, bot messages, deployment, login settings, power settings, release keys or live authority data were used for the rehearsals.
