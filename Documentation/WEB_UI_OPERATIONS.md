# Ruru browser console 2.2

18 December 2026 · Development build

See [Resilience and recovery](RESILIENCE.md) for the readiness inspector, alert timing, maintenance, notification controls and recovery evidence.

The WebUI runs in the Ruru Mac process. [Remote Access](REMOTE_ACCESS.md) covers setup, permissions and recovery. The public sign-in page reveals no infrastructure. The management listener serves a document, two image resources and the Swift-embedded CSS and script. A signed-in tab requests one escaped HTML snapshot at a time through the existing private `/view` route. The existing authenticated command route accepts two maintenance actions and optional alert settings. The client lease protocol is unchanged.

## What the indicators mean

**Management connected** means the browser received the management response. Check **Infrastructure** for the authority listener, client tunnel, last explicit public test and fresh participant reports. A tunnel can be disabled when a deployment uses another route. An earlier successful test does not establish current public reachability. Report counts are scoped to service identities. The same physical computer can report in more than one service.

**Running** requires fresh authority evidence, a positive current grant, running policy and the holder's fresh active-role report. **Lease held** means the active role is unconfirmed. Neither label guarantees downstream application availability. Check the node's separate application report. An absent grant means awaiting ownership. It cannot establish that the application crashed. Stopping retains the prior grant until the authority observes its end.

**Protected** uses the same predicate as the native view. It requires a running, managed service with automatic failover enabled, current authority evidence, a live owner and a different eligible standby. The standby must be paired, ranked, outside the node exclusion list, ready in candidate status, reporting a fresh standby role and reporting operational readiness. Legacy guarding and unavailable authority evidence show **Unverified**. A protected service can still have application problems. Planned monitor maintenance affects notification delivery only.

The topology shows lease relationships. A solid branch marks a current grant. A green dashed branch means a standby is eligible. A muted dashed branch means a relationship is unconfirmed or unavailable. The branches all originate at Ruru. It does not forward application traffic. Select a node to see its service-scoped identity, selection order, power report when available, contact, application and lease evidence, and up to six matching ownership or participant events. No site or software version is inferred from the node's name.

**Switch** and **Return** request a handover. The review names the holder and destination and shows their reported state. Losing connectivity, exceeding the evidence window or receiving an updated view that withdraws the reviewed form invalidates confirmation. An accepted request appears separately from any observed target grant. A repeat switch is withheld during the existing 60-second handover window. The result remains visible for up to three minutes. A target grant alone cannot establish application recovery. Only the authority and participating clients decide eligibility, ownership and safe output.

Lease seconds are the last observation. The configured duration can differ from the existing grant after an edit. The snapshot supplies no authoritative grant duration, absolute expiry or last renewal timestamp. The console omits percentage progress and never treats a local deadline as a transfer. Last heartbeat records a participant observation. It cannot establish a lease renewal.

## Reading the states

| Context and label | Required evidence | Presentation |
| --- | --- | --- |
| Service · Running | Current grant and fresh active role | Running badge. Amber when application evidence needs review |
| Service · Lease held / Awaiting owner | Grant without confirmed active role / running policy without a current holder | Amber badge. Inspect the grant and node reports |
| Recovery · Protected | Managed policy and live grant with automatic failover and another eligible node | Green badge. Independent of current application health |
| Recovery · Unprotected / Unverified | Known unmet requirement / insufficient authority evidence or legacy selection | Amber / neutral badge with explanation |
| Node · Ready standby | Paired, ranked, eligible, fresh standby role and application ready | Green server icon and dashed branch. Manual only when automatic failover is off |
| Node · Ineligible / Unpaired | Observed failed condition / no individual pairing | Muted branch, amber or neutral badge and reason. Stale contact cannot establish that a machine is offline |
| Monitor · Healthy / Down | Conclusive success with required enhanced evidence / confirmed down per failure policy | Green / red badge and check history |
| Monitor · Degraded | Unsuccessful check below threshold, impaired application report, likely cellular link or verified open latency incident | Amber badge with last observation |
| Monitor · Pending / Unknown / Stale | No sample / inconclusive or invalid evidence / overdue or future sample | Neutral or amber label. None counts as healthy |
| Monitor · Paused / Not configured | Disabled target / no configured targets | Neutral label or explicit empty state |
| Dashboard · Critical / Degraded / Limited redundancy | See precedence below | Warning icon and red or amber headline with a review link |

The incident count includes acknowledged and unverified open incidents. Acknowledgement suppresses reminders, and the count clears only when no incident remains open. Activity uses recorded actions, including acquisitions, releases, resumptions, application reports and alert transitions. Open a row for its category, record ID, action and UTC timestamp. A lease acquisition by itself is never called a failover. The separate Audit Log retains authentication and administration history.

## Overview precedence

Evaluate the following in order. The first applicable condition determines the headline. Service, incident and monitor details remain available independently.

1. A failed authority, host error, required storage replacement or verified critical incident is **Critical**.
2. A stopped, starting or recovering listener is **Degraded**. Missing authority evidence or overdue monitoring makes the summary **Unknown**.
3. A client tunnel fault, snapshot failure, open incident, failing check, missing requested owner or adverse owner readiness makes it **Degraded**. Unverified incidents remain open.
4. No services and no checks means **Not configured**. Problems with alert coverage or delivery are **Degraded**.
5. An unconfirmed active role or missing application report is **Unknown**. A reported running service without verified automatic fallback has **Limited redundancy**.
6. Pending or inconclusive checks are **Unknown**. A stopped service limits coverage. A deployment with only paused checks and no services has no active coverage.
7. **Operational** means no issue in the observed scope. Zero monitors always reads **Not configured** on the monitor metric.

A stale browser view supersedes the headline. The last observation remains available for diagnosis. A failed read, offline event or three missed five-second refresh periods suppresses current protection claims and blocks changes. Shorter observed grant and report windows can invalidate the presentation earlier. Only a successful server response can refresh it. A visible tab polls after the previous request settles, backing off to 60 seconds. Hidden tabs stop scheduling reads. A failed command is never replayed by refresh. Check Activity before repeating an interrupted operation.

Edits stay in the page during background reads. The browser compares the edited form with the server's current form, including target and revision. A changed form requires review. The server still checks every command. Back and Forward use opaque random keys with at most 100 destinations in tab memory, cleared on sign-out. URLs and browser history contain no node or service references. Only the appearance choice persists in local storage. Home-screen metadata and safe-area layout are supported. There is no service worker, cached dashboard, offline sign-in or offline command queue.

## Monitoring and history

- The first result is **Pending**. Disabled checks show **Paused**. Beyond two configured intervals plus the check timeout, results are **Stale**. Impossible future times, missing evidence, inconclusive observations and configuration issues cannot count as healthy. An unsuccessful probe before its failure threshold, likely cellular uplink or impaired enhanced status is **Degraded**. A conclusive down state takes precedence over the uplink hint.
- Overview shows up to five services and six checks ordered by status. Select one to open its results. Each strip shows up to 30 actual probes, oldest first. Tall green marks passed checks, short red marks failed attempts, intermediate grey indicates unknown and amber indicates a successful probe on a likely cellular link. A failed attempt alone does not establish a down incident. The latency trace requires at least three measurements and an adjacent pair. It leaves gaps for missing values. The axis is observation order, with first and last timestamps and the configured cadence shown. **Recent results** lists the observations in text.
- **Availability** reads existing hourly summaries for 24 hours, 7 days and 30 days on demand. The earliest bucket can overlap the window by up to an hour. The percentage is passes divided by conclusive checks. The chart partitions all recorded observations into passed, failed and unknown. No conclusive observations means no percentage. Mean latency covers successful checks with a measurement. No probe is inserted for a missing interval. Old pauses, expected probe counts and time-weighted availability cannot be recovered from these totals. An empty window may also indicate unavailable history storage.
- Locations group configured check labels. Internet includes Internet checks and UniFi site observations. Neither inferred service geography nor fabricated ISP, packet loss or host-version data is shown.
- Incident history shows up to 60 recent recovery and archive records from the in-memory alert snapshot. Only matching incident IDs supply opening times and durations. Archiving does not establish recovery. Acknowledging suppresses reminders. Activity merges bounded ownership, participant and alert events. Audit Log retains its separate 500-entry administrative scope.

## Additive response change

The existing authenticated and CSRF-checked `history` command retains its text message and adds an optional `periods` array. Each entry contains `label`, `checks` (conclusive count), `ok`, `unknown` and optional `latency` in milliseconds. Only that command returns these aggregates. No additional query, polling loop, schema change, raw sample export, new privilege or RuruClient change is involved. Retention stays at 90 days. No changes to grant handling, transfer validation, sessions or audit enforcement.

## Component and token inventory

| Source in Sources/Ruru/Management | Shared responsibilities |
| --- | --- |
| Core/ConsolePage.swift | Route groups, parent selection, icon paths, shell, appearance, badges, section headers, empty states and filters |
| Core/ServiceScreen.swift | Escaped fields, selects, checkboxes, permission-aware forms, panels, disclosure rows, events, service cards and service topology |
| RecoveryReadiness.swift, RecoveryHistory.swift, NativeOperationalDetails.swift | Shared evidence, coordination checks, grant history and native disclosures |
| ServiceConsole.swift | Existing grant and eligibility evidence, observed node details, transfer status, pairing and service settings |
| ConsoleDashboard.swift | Destination routing, account, access, storage and host controls |
| ConsoleOverview.swift | Presentation precedence, drill-down metrics, incident history and chronological activity |
| MonitorConsole.swift | Check state presentation, result strip, latency trace, location summaries, monitor configuration and discovery |
| Core/ConsoleBridge.swift | Single-flight refresh, stale guard, draft checks, focus, filtering, confirmations, notifications, passkey and download bridge |
| Core/ConsoleStyle.swift | Light and dark palettes, system preference, responsive layouts, controls and keyboard focus |

Shared colour roles are `--bg`, `--paper`, `--in`, `--line`, `--edge`, `--ink`, `--muted`, `--brand`, `--accent`, `--wash`, `--good`, `--warn`, `--bad` and `--focus`. Components use `--tone` for semantic emphasis. Geometry uses `--radius`, `--small`, `--gap`, `--pad`, `--side`, `--icon`, `--header` and `--control`. The system font uses `--heavy` for emphasis. Surface elevation uses `--shadow`, and `--speed` becomes zero under reduced motion. The stylesheet groups breakpoints at 72rem for tighter spacing, 59rem for the tablet rail and 43rem for bottom navigation.

## Local verification

Use the [development instructions](DEVELOPMENT.md) with Xcode and a test-only Node environment containing playwright-core 1.66.0, its Chromium and WebKit binaries and axe-core 4.14.1. No browser tools ship with Ruru. Ensure Node resolves these tools from a development directory, for example through NODE_PATH.

```sh
views=$(mktemp -d)
TEST_RUNNER_RURU_VIEWS="$views" xcodebuild -project Ruru.xcodeproj -scheme Ruru \
  -parallel-testing-enabled NO -only-testing:WitnessKitTests/ConsoleViewTests test
REVIEW=1 AXE=1 node Scripts/Audit/console-browser.cjs "$views"
WEBKIT=1 CHECK=1 node Scripts/Audit/console-browser.cjs "$views"
```

The test target exports only synthetic views. The script intercepts every request, rejects external origins and simulates refused writes. The separate passkey rehearsal uses the real test listener. Run these commands together from the checkout.

```sh
scratch=$(mktemp -d)
TEST_RUNNER_RURU_FIXTURE="$scratch" xcodebuild -project Ruru.xcodeproj -scheme Ruru \
  -parallel-testing-enabled NO -only-testing:WitnessKitTests/ManagementTests/testBrowserFixture test &
runner=$!
node Scripts/Audit/console-passkey.cjs "$scratch"
wait "$runner"
```

Remove the private scratch directory after the run. Never use a live hostname, user credential or production database in either test.
