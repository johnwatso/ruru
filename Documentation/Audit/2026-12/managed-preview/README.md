# Managed services rehearsal

16 December 2026 · Development checkouts · [Operator guide](../../../MANAGED_SERVICES.md)

## Application tests

The final Ruru scheme passed 369 WitnessKit and 23 RuruClient tests on arm64.
The real loopback listener handled an encrypted 32 KiB transfer concurrently
with renewal, temporary withdrawal of readiness, a fresh confirmation,
release, promotion and service-wide Stop. A receipt alone could not authorise
takeover. Notification tests exercised overlapping subscriptions and two
same-name devices with distinct identities.

The SwiftBot selection passed 131 tests in a separate ad-hoc host with a
different bundle ID and temporary home. It covered managed selection, delayed
grants, pairing, witness behaviour, transport, handback, settings, job
reliability, snapshots, sync and legacy compatibility. The full SwiftBot
suite and a two-application WAN rehearsal remain outstanding.

## Local lease evidence

[Selected measurements](lease-results.json) come from the RuruChaos subprocess
harness with isolated storage and loopback participants. RuruChaos exercises
the lease authority and simulated work. It does not connect to Discord or
execute the SwiftBot application lifecycle. The two crash cases used 10-second
grants. Revoking a credential intentionally causes renewal failures.

```sh
xcodegen
TEST_RUNNER_CHAOS_ROOT="$(mktemp -d)" xcodebuild -project Ruru.xcodeproj \
  -scheme RuruChaos -destination 'platform=macOS,arch=arm64' test \
  -only-testing:ChaosTests/ChaosScenarioTests/test00Smoke \
  -only-testing:ChaosTests/ChaosScenarioTests/test02PrimaryCrash10s \
  -only-testing:ChaosTests/ChaosScenarioTests/test04AuthoritySIGKILL \
  -only-testing:ChaosTests/ChaosScenarioTests/test17DuplicateIdentity \
  -only-testing:ChaosTests/ChaosScenarioTests/test18CredentialRotationAndRevocation
```

There were no possible or definite authority overlaps, term violations or effects
after deadline in the eight scenario summaries. Latency sample counts are small.
Run the [full release campaign](../../../RELEASING.md#build-and-validate)
before distributing a build.

## Release packaging

A local ad-hoc build passed the project validator, including ten universal
binaries, their linked libraries and minimum OS versions, the connector
digest and Sparkle configuration. Reproduce the check with a clean directory.

```sh
build_dir="$(mktemp -d)"
xcodebuild -project Ruru.xcodeproj -scheme Ruru -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$build_dir" \
  ONLY_ACTIVE_ARCH=NO ARCHS='arm64 x86_64' CODE_SIGN_IDENTITY=- build
swift Scripts/validate_release.swift "$build_dir/Build/Products/Release/Ruru.app"
```

No distribution credentials were used. This check does not run the Intel binary
on a physical Mac or test installation of an update.

## Native review

Rendered Overview, Services, Monitors, Locations, Internet, Incidents and Activity
with sample data at 900 × 640 and 1305 × 850, in light and dark appearances.
An initial pass found inconsistent margins on Incidents, stacked controls on
Monitors and an ambiguous authority stop button. The updated renders include
these corrections. The lease example uses a short illustrative grant.
The four screenshots below are a subset. Native window chrome, assistive
technology and the pairing approval dialogs need interactive review.

[Services](Services-900-light.png) · [Monitors](Monitors-900-light.png) ·
[Incidents](Incidents-900-dark.png) · [Activity](Activity-1305-dark.png)

## Two-site acceptance record

Use a separate test bot and a separate authority database. Record build IDs,
OS, architecture, lease length, policy revision and test times. Collect terms,
active output counts, last confirmed revision, interruption, renewal latency,
missed renewals, peak memory, CPU, disk and WAN usage. Never capture codes,
tokens or secret-bearing snapshots in the record.

| Scenario | Acceptance check | Result |
| --- | --- | --- |
| Fresh join on IVC | AKL alone connects to Discord. IVC verifies the shared revision, approved credentials and history while remaining passive. | Pending |
| Switch during a busy sync | AKL drains and receives a final acknowledgement before release. Exactly one Mac resumes. Activity shows success and no default notification fires. | Pending |
| Cancel sync or reject a credential save | The standby cannot claim readiness. The authorised owner can resume. One actionable incident explains the failure. | Pending |
| Quit AKL and then Quit without a successor | Verify planned takeover, then the visible warning and safe grant expiry when no destination is ready. | Pending |
| Kill AKL or isolate its WAN | The old owner stops by its deadline. IVC takes over only after release or expiry. Count automatic failover notices. | Pending |
| Return AKL with automatic return off, then on | Verify passive catch-up, sustained readiness and cooldown. Keep IVC active while return is disabled. | Pending |
| Stop during acquisition, then restart both apps and Ruru | No writer until Start. A delayed reply or previous session cannot revive a stopped grant. | Pending |
| Disconnect Ruru while AKL is active | No self-election. Both bots stay passive after the grant expires. Recover without two writers. | Pending |
| Disable monitors, lose WAN, then restore WAN with one target still down | Discovery does not enrol devices. Missing evidence stays unknown. The remaining failure surfaces after rechecks. | Pending |

Stop the rehearsal on any conflicting output, term regression, failed durable
write, missing checkpoint or renewal starvation. Preserve the logs and wait for
all outstanding permission to expire before recovery.
