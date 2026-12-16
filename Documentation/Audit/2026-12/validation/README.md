# Ruru 0.3.0 validation on 17 December 2026

**Release and unattended cutover remain on hold.** The Intel recovery and two-Mac lease drills passed. The seven-day endurance run has started. A complete SwiftBot trial on two Apple silicon sites and a signed 0.3.0 installation are still outstanding.

Ruru was based on `f321df5` and SwiftBot on `6bd508b4`, both with local changes. The test host was an Apple M1 on macOS 27.2.1. The target was an Intel Macmini6,1 on macOS 15.8. All test databases, lease identities and credentials were disposable. The drills left the installed apps, production data, login settings, power settings and external routes unchanged.

The Ruru Xcode scheme passed all 387 WitnessKit and 23 client tests. The universal Release build passed the ten-binary validator, connector digest and Sparkle 2.10.1 preflight. The local build has no distribution signing team. The preview used a copy with development entitlements.

## What the checks establish

1. **Late writes.** SwiftBot now reserves one second before its local lease deadline for cancellation. A REST mutation checks permission again after queueing, limits its URL request timeout and schedules an absolute cancellation for that attempt. A renewal cannot extend a request already in flight. The one-second reserve is an engineering margin on top of the client's existing margin. It can reject a write close to expiry and can interrupt a long upload. Standalone calls keep their existing timeout.

   [SuspendedWrite.swift](SuspendedWrite.swift) compiled the actual SwiftBot transport and rate limiter into a disposable process. The loopback receiver read one POST. The harness suspended only that child, confirmed a standby was refused, waited for expiry, acquired term 2 and returned HTTP 200 for the term 1 request. The resumed sender discarded the result and drained its writes. There was no second POST. **An external service can still act on the first POST.** Treat its outcome as unknown and do not blindly replay it. No Discord account was used.
2. **Grant timing.** A Debug-only observer records the instant used to decide a grant and the expiry committed by the store. The helper uses a shared monotonic timebase. No secrets or protocol fields were added. The analyser requires a unique match in both directions by cluster, node, action, term, lifetime and time window. Missing or duplicated evidence leaves the conservative proxy result intact. A one-nanosecond overlap fails the regression test. Exact expiry followed by a new grant at that instant is allowed. Replaying all 83 [earlier records](../app-model-chaos/README.md) preserved the two historical ambiguities and zero definite conflicts.
3. **Failover.** A disposable SwiftBot checkout used a distinct test bundle ID and home. The full hosted run passed 1,184 tests and skipped four speech and voice tests. A separate [coordinator rehearsal](../candidate-0.3.0/BridgeTests.swift) transferred 65,536 bytes, advanced from term 1 to term 2 and stopped both coordinators. Those two coordinators shared one test process. In a separate [two-Mac drill](RemoteHandover.swift), the Apple silicon host sent lease operations over SSH standard input to an isolated LeaseStore on the Intel mini. Renewal took 62.42 ms. The standby was refused before expiry, took over after 10.124 seconds from renewal start and the old renewal was refused. This covers an actual network path to the store. It does not establish separate WAN sites, end-to-end HTTPS pairing, real SwiftBot output or the [two-site acceptance matrix](../managed-preview/README.md#two-site-acceptance-record).
4. **Intel execution.** The final preview on Sequoia had no listening socket at the eight-second check and sampled RSS of 45,172 KiB. The Apple silicon preview also had no listening socket. A separate Release WitnessKit process used an ephemeral loopback HTTP listener, a fresh DuckDB database and two synthetic clients. The ten-second smoke run completed five renewals, five standby denials, one handover and a clean release. The slowest of five renewals was 14.16 ms on Intel and 5.28 ms on Apple silicon. The real authority remained running separately.
5. **Endurance.** The Intel [seven-day test](../../../../Scripts/Audit/RuruEndurance.swift) started at 09:32:14 NZDT on 17 December. Expected end is 09:32:14 on 24 December if uninterrupted. The tested universal WitnessKit binary matched the final local build by SHA-256 (`22e5ea07817ea71cc486ec14c079146ac2c06f4e613b7d103c68346ed44dee0d`).

   At 09:37 NZDT the final run had recorded 150 cycles, 22.05 ms maximum renewal latency and 40,636,416 bytes peak RSS. The separate recovery process had completed.

   A preliminary run from 09:00 on a different local build was stopped after the final build started. Its last sample recorded 900 cycles, three transfers, 28.26 CPU seconds, 45,166,592 bytes peak RSS, 1,762,811 bytes of top-level fixture files and a maximum renewal time of 22.96 ms. These preliminary measurements include the local clients and are excluded from the seven-day verdict. They exclude SwiftUI, real traffic, alert delivery and the connector. The fixture exits on a failed invariant and has no relaunch registration. A passing run requires the final release, checkpoint and `complete` records with no `FAIL`.
6. **Recovery and distribution.** The real-clock recovery drill passed on both architectures. A restart blocked acquisition for ten seconds. After term 2 the drill restored a snapshot taken at term 1. The previous database was archived. The new ownerless term was 1,000,002. A competing acquire failed during the 300-second quarantine and succeeded afterward at 1,000,003.

   The hosted stable appcast matched the repository. The [0.2.0 archive](https://github.com/johnwatso/ruru/releases/tag/v0.2.0) matched build 2026121314, length 75,901,697 and SHA-256 `7ab0c0026bb8ba704f9762e616c51081292031d9a52d285c62bb326562cf34ee`. [Ed25519 verification](../../../../Scripts/Audit/VerifyUpdate.swift) succeeded and rejected both a one-byte change and an incorrect expected build. Strict code signing, Gatekeeper and the stapled ticket passed. A scratch directory swap from 0.2.0 to a development 0.3.0 bundle and back restored the signed 0.2.0 app. Neither app opened production storage. Never start an old binary against upgraded state as a rollback shortcut. ShipHook Developer offered publication from `origin/main` (0.2.0) and restricted private signed builds to main. The working changes were on a separate branch. No 0.3.0 archive was signed, installed through Sparkle or published.
7. **Documentation.** The setup and operations guides now separate the public build from preview functionality and describe per-service quarantine, authenticated session resumption and the service limit. Archive checks and repeatable fixtures are linked from the development and release guides.

## Targeted fault runs

The first targeted run passed seven tests. Two were regressions without subprocesses. The other five produced seven scenario rows and 274 matching authority decisions. There were no confirmed or possible ownership overlaps, term violations or reused terms. None of these live pairs needed the new tie-break. A synthetic regression exercised both sides of the expiry boundary and the missing and duplicate evidence cases. An additional regression covers overlapping HTTP requests.

| Scenario | Matched grants | Observation |
| --- | ---: | --- |
| 00 smoke | 2 | Authority tracing present |
| 09 lost replies, reset at 1 s | 31 | One takeover |
| 09 lost replies, blackhole at 1 s | 28 | One takeover |
| 09 lost replies, reset at 250 ms | 60 | One takeover |
| 16 suspension | 11 | Three stale actions rejected by term, up to 3.94 s late |
| 25b crash cycles | 22 | 15 takeovers, median 9.78 s, maximum 10.83 s |
| 26a randomized faults | 120 | Eight failed renewals out of 114 during faults, no late actions |

After fixing concurrent access to duplicate request logs and checking concurrent grant windows, the second run passed four tests. The timing regression and smoke test ran again, followed by duplicate and reordered requests (39 grants) and 120 graceful handovers (121 grants). Across both runs all 436 observed grants matched unique authority decisions. [Aggregate results](results.csv) include both smoke runs. The latest analyser also replayed the first run with the same verdicts. See the [earlier full campaign](../app-model-chaos/README.md) for scenarios outside these reruns.

Scenario 16 deliberately suspends a worker after dispatch. Its strict `safetyHolds` result remains false even though the negative control passed. The term-only receiver needs to have observed a newer term to reject old work. The expiry regression still treats an expired effect accepted before a higher term arrives as unsafe.

## Reproduction

Use a private temporary directory and Xcode-built products. From the repository root in zsh, set `products` to the Release products directory after the [universal build](../../../RELEASING.md#build-and-validate). Build the Intel helper with the following commands. For Apple silicon substitute `arm64` for `x86_64`.

```zsh
work=$(mktemp -d /private/tmp/RuruValidation.XXXXXXXX)
mkdir "$work/Frameworks"
for framework in "$products/Ruru.app/Contents/Frameworks/"{WitnessKit,DuckDB*}.framework; do
  ditto "$framework" "$work/Frameworks/${framework:t}"
done
xcrun --sdk macosx swiftc -target x86_64-apple-macosx15.0 -parse-as-library -O \
  -I "$products" -F "$products" -F "$products/PackageFrameworks" -framework WitnessKit \
  -Xlinker -rpath -Xlinker '@executable_path/Frameworks' \
  Scripts/Audit/RuruEndurance.swift -o "$work/endurance-x86_64"
```

Run the executable from the scratch directory on its target architecture. Use `10` for the smoke test, `0` for recovery, or `604800` for a week. Each invocation creates a unique database subdirectory. Long runs log approximately once per minute. They attempt renewal and a competing acquisition every two seconds, verify the owner and term by snapshot, and alternate owners every ten minutes. Preserve the log. Do not reuse an interrupted database as successful evidence.

To repeat the network drill, compile [RemoteHandover.swift](RemoteHandover.swift) with the same flags for both architectures, naming the binaries `handover-x86_64` and `handover-arm64`. Put the Intel helper and Frameworks in its own private directory created with the same template on the target. Run `"$work/handover-arm64" host "$remoteDirectory"` from the Apple silicon host. It requires an existing trusted SSH connection and uses standard I/O only.

For the suspension test, set `debug` to the Debug products of the [RuruChaos build](../../../../Scripts/Chaos/run_chaos.sh). With SwiftBot checked out beside Ruru, run

```zsh
xcrun swiftc -parse-as-library -I "$debug" -F "$debug" -framework WitnessKit \
  -Xlinker -rpath -Xlinker "$debug" "$debug/RuruClient.o" \
  Tests/Chaos/Common/ChaosCommon.swift Tests/ChaosTests/ChaosProxy.swift \
  ../SwiftBot/Sources/SwiftBot/Services/{DiscordRESTTransport,DiscordRateLimiter}.swift \
  Documentation/Audit/2026-12/validation/SuspendedWrite.swift -o "$work/SuspendedWrite"
"$work/SuspendedWrite"
```

Use the [coordinator instructions](../candidate-0.3.0/README.md#repeat-the-local-integration-checks) in a disposable SwiftBot checkout. Keep all hosted XCTest runs off a machine running a live bot. Never publish raw proxy logs or synthetic credentials.
