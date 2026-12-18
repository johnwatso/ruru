# Signed application recovery rehearsal

18 December 2026 · local development only · [Measured results](application-confirmed.summary.json)

## What ran

A development certificate signed disposable copies of the authority, participant
executable, test bundle and WitnessKit frameworks. Strict signature verification
passed for each. Two independent RuruClient processes ran on one Mac, using
different node credentials and process sessions. All HTTP connections were on
loopback. The authority used a new DuckDB database and high-water file. The
test runner used a private temporary home and took no credentials from the
installed app. No production process, tunnel, service, lease or policy was used.

The fixture used the existing managed selection defaults, primary followed
by standby, a 10-second grant and one-second retry interval with jitter. Both
clients submitted positive candidate and generic readiness reports. Only the
primary had confirmed term 1 before the test sent SIGKILL to that process.
The standby completed a simulated worker operation after receiving term 2.
Only then did it send the explicit application confirmation. The authority
journal contained both distinct confirmations. The standby released its grant
during shutdown.

| Measured from the test's crash command using the shared monotonic clock | Elapsed |
| --- | ---: |
| Standby received its grant | 30.85 s |
| Standby completed its first simulated operation | 30.89 s |
| Standby received the application acknowledgement | 31.05 s |

These are observations from one run. The authority's existing selection
policy can offer a still-eligible preferred node 20 seconds before rotating
to another candidate. Lease duration alone does not predict takeover time.
The timing includes retry scheduling. Neither the outcome nor the timings
establish real application uptime, cross-site recovery or an SLA.

Both grants matched authority decisions. The analyser found zero overlapping
authority grants, overlapping client permissions, term violations, concurrent
unfenced operations and late effects across eight simulated operations. Both
confirmations received HTTP 200. The test removed its disposable database on
exit. Only the aggregate summary is included here.

## SwiftBot integration rerun

[SwiftBot measurement](swiftbot-application-confirmed.summary.json) · 18 December 2026

The signed participants used SwiftBot's actual `DiscordGatewayConnection`,
payload decoder and `SwiftBotRecovery` observer with the local RuruClient.
Each disposable worker completed a local effect and processed HELLO and
READY on an in-memory socket. The socket answered the parser's outbound
heartbeat. With output blocked the observer declined confirmation. With
output allowed it reported the grant once and suppressed a duplicate.
The proxies recorded one successful application-ready POST from each node.
The authority recorded primary term 1 and standby term 2. Both grants matched,
with no permission overlap, term violation, concurrent work or late effect
across 11 operations.

After the crash signal, the standby observed term 2 at **30.44 s** and the
participant logged confirmation at **30.65 s**. The latter includes local
checks and Gateway teardown in the harness. These are test timings. Checkpoint,
output permission and application readiness inputs were simulated. No live
Discord session, production bot, remote machine or external message was used.
A real Gateway can take longer to supply its next acknowledgement.

A [clean-build repeat](swiftbot-application-confirmed-repeat.summary.json)
also passed. The grant arrived after 31.09 s and confirmation was logged
after 31.16 s. Both nodes reported once, with six effects and no safety
violations. The repeat used the same code apart from argument alignment
in the test socket fixture.

SwiftBot passed 86 focused Debug tests with the development client and again
with its former pin, `01ebe55`, which predated the confirmation method.
Reproduce from a fully materialised SwiftBot checkout with
`Tools/RecoveryRehearsal/rehearse.sh ../ruru "SwiftBot Local Development"`.
The test runner copies the observer and Gateway into a private build of
ChaosParticipant. There is no SwiftBot dependency in the Ruru product.

## Published RuruClient 0.4.0

[Signed rehearsal results](swiftbot-ruruclient-0.4.0.summary.json) · 18 December 2026

SwiftBot and a separate SwiftPM consumer using the exact version both resolved
[commit 4fba998](https://github.com/johnwatso/ruru/commit/4fba99833d804216a1fbaf280040d9faa3945fd2).
The client-only tag contains the API, its tests and the package guide. The
authority came from the development checkout. The rehearsal fetched SwiftBot's
pinned revision independently and used its client sources. A mismatched
XcodeGen revision was rejected before starting the drill.

The local development identity signed the disposable test products. After the
primary was killed, the standby acquired term 2 at **30.34 s** and logged
confirmation at **30.49 s**. This includes the in-memory Gateway exchange and
test cleanup. Each participant's proxy recorded exactly one accepted report,
for primary term 1 and standby term 2 respectively. Both grants matched.
Across seven simulated operations there was no overlap, term violation,
concurrent unfenced work or work after expiry.

The Xcode suites passed 411 WitnessKit, 25 client and 86 focused SwiftBot
tests against the updated code. The independent
SwiftPM consumer also compiled the confirmation call. Neither application
was deployed. Live Discord and two physical machines remain untested.

## Reproduce

Use a local development signing identity. The script signs test copies only.
Run from a checkout with all project inputs available.

```sh
work=$(mktemp -d)
xcodebuild -project Ruru.xcodeproj -scheme RuruChaos -derivedDataPath "$work" build-for-testing
Scripts/Chaos/rehearse_recovery.sh "$work/Build/Products/Debug" "SwiftBot Local Development"
```

The script prints the private rehearsal directory. The participant and
authority logs there are test data. See [client integration](../../INTEGRATIONS.md#application-confirmation-v1)
and [evidence limits](../../RESILIENCE.md#application-confirmed-recovery).

## Regression checks

The Debug build and Xcode suite passed with 411 WitnessKit and 23 RuruClient
tests, zero failures and zero skips. The signed rehearsal ran separately.
New coverage checks credential scope and rotation, process and session
identity, term mismatch, expiry, restart quarantine, duplicate delivery after
restart, backup validation, typed client behaviour and history correlation.

iCloud had offloaded project resources and parts of the local Git database.
Validation used a private copy with all 162 Swift files compared byte for byte
against the working tree. Five missing build inputs were recovered from local
Git objects and verified against the index. The change check used a temporary
object directory with missing baseline files verified against the same index.
The original Git object store was left untouched.
