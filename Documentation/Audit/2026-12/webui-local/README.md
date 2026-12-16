# Ruru Remote Access · local rehearsal

16 December 2026 · Apple silicon · macOS 27.2.1 · Xcode 27.0 · Chrome 159

[Sign-in card](Ruru-sign-in.png) · [Full page](Ruru-login.png) · [Desktop](Ruru-desktop.png) · [Phone](Ruru-phone.png) · [App icon](Ruru-icon.png)

These are captures of the running test console. The service names, AKL
and IVC locations and status reports are examples. Lease decisions use
a disposable database. No production passkeys, live services, tunnels or
real notifications were involved.

## What the browser did

1. Opened the private loopback fixture in a fresh profile, created a
   discoverable passkey using a virtual CTAP2 authenticator, compared the
   approval digits through the fixture and signed in separately.
2. Viewed the SwiftBot service in light and dark appearances. Disconnected
   the browser for at least 15 seconds. The protection badge disappeared
   and Stop became unavailable. Reconnecting and refreshing restored them.
3. Confirmed Stop with a fresh assertion. The view showed Stopping while
   the existing grant remained. The underlying store rejected renewal.
4. Inspected 14 screens at 320, 390, 768 and 1340 CSS pixels. Checked for
   horizontal document overflow. Downloaded and decoded a disposable
   snapshot archive and signed out. The browser returned to sign-in.

Chrome verified the SwiftBot fingerprint on the sign-in button and the
website’s purple full stop on the sign-in card, desktop sidebar and mobile
header. The mark keeps the console’s capital R. Only the dot uses the
website accent, with separate light and dark values.

The simulator uses the real management HTTP stack and browser bridge.
Only the test target accepts HTTP localhost. Native operations are limited
to Start and Stop on the sample service. The fixture builds its download
from an isolated lease snapshot and the normal backup encoder. The check
does not exercise production file access or disaster recovery.

## Authentication and control checks

The [management tests](../../../../Tests/WitnessKitTests/ManagementTests.swift)
exercise exact Host and Origin, cross-site requests, ignored proxy and
bearer identities, competing invitations, invalid user handles, missing
user verification, replay, cookie scope, limits, command-bound approval,
polling and session expiry. They cover a second key, revocation, last-key
protection, a damaged test credential store, explicit reset and cancellation
of a staged hostname change. The Keychain adapter uses isolated test storage.

A model test checks redaction, host-selected permissions and refusal of a
delayed browser Start after a newer native Stop. Archive tests cover session
ownership, validation, file digest changes and replay. The browser API is
internal to Ruru. The client's lease wire format is unchanged.

## Local results

The Xcode Debug build passed 379 WitnessKit tests and 23 RuruClient
tests. This includes the optional [browser rehearsal](../../../../Tests/WitnessKitTests/ConsoleRehearsal.swift)
with a second service sharing the isolated database. Two loopback
RuruClient instances transferred encrypted 8 KiB payloads and verified
their receipts. Client-side renewal times include local HTTP and persistence.

| Final rehearsal | Renewals | 95th percentile | Slowest | Verified transfers |
| --- | ---: | ---: | ---: | ---: |
| Before browser activity | 30 | 29.52 ms | 29.65 ms | 0 |
| Browser and encrypted relay active | 151 | 41.39 ms | 94.06 ms | 31 |

All renewals in this sample succeeded and the term stayed constant.
These short runs differ in both relay and browser activity. They cannot
isolate browser overhead or establish an Intel or WAN performance budget.
An independent authority fault suite ran concurrently.

The final ad-hoc Release build passed Scripts/validate_release.swift.
All ten packaged Mach-O files include arm64 and x86_64. Packaging,
deployment target, linked libraries, connector digest and Sparkle checks
passed. Distribution signing, notarisation and Intel execution remain open.

## Fault tests

[83 scenario summaries](faults.md) cover a total of 38 XCTest cases.
The original combined run failed and Xcode could not save its result
bundle. Each case passed across the initial run and targeted reruns.
The summary uses the latest run per scenario, from the test logs.

- 04, 05 and 06 were rerun after making the order of the quarantine check
  deterministic. If the original session renewed first, the standby saw
  ownership held. A standby probe now checks refusal before owner retries.
- 13 and 14 ran again after a simultaneous Debug rebuild changed the shared
  framework under an older helper. Rebuilding the helper resolved its crash.
  Keep long fault campaigns in a separate DerivedData directory.
- 21 passed after waiting for Foundation to collect the disk utility exit
  status. The test checks for a separate device and bounds filler writes.
  22 passed including recovery after backup restore.

No participant ownership overlaps, definite authority overlaps, decreasing
terms or reused terms were observed. Eleven grant pairs fell within the
proxy timing uncertainty. Drills 16 and 26a deliberately suspend workers.
Eight simulated external actions landed after expiry. Four stale writes
would have been rejected by a resource enforcing terms. These two summaries
flag unsafe effects even though the test assertions passed. This is the
known [FO-13 limitation](../../../REMEDIATION_REPORT_0.2.1.md). A current
grant cannot cancel work already in flight. Keep the no-late-output release
gate open until the actual SwiftBot path is verified.

## What remains

Run the [remote checklist](../../../WEB_UI_ACCEPTANCE.md) before rollout.
Use the real HTTPS route with independent recovery, real Keychain,
independent passkeys, Safari on both platforms, VoiceOver and the Intel
Sequoia host. Exercise discovery, external delivery, route failures,
backup restore, power loss and two-site SwiftBot operations with disposable
data. Restart and unattended installation still require independent proof
of relaunch. Operating system consent may require the logged-in Mac user.
