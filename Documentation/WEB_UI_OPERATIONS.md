# Ruru browser console

31 December 2026 · Development build

See [Resilience and recovery](RESILIENCE.md) for the readiness inspector, alert timing, maintenance, notification controls and recovery evidence.

The WebUI runs in the Ruru Mac process. [Remote Access](REMOTE_ACCESS.md) covers setup, permissions and recovery. A signed-in tab requests one escaped HTML snapshot at a time from the existing private `/view` route. CSS, JavaScript and images ship with the app. There is no separate dashboard server, third-party runtime or additional polling loop.

## Navigation

- **Workspace** contains Overview, Services, Incidents, Monitors and Activity. Infrastructure lives under **Monitors**, with Locations and Internet there when needed. An installation with only checks gets the same access to observations, incident investigation and history.
- **Administration** contains Remote Access, Users and Settings. On narrow screens, **More** holds Activity and administration. Select your profile for Users. The owner with Full management can [rename an account](REMOTE_ACCESS.md#identify-people), including their own.
- **Overview** always describes the installation. Select a service for its own dashboard. Use its name to switch services, its breadcrumbs to go back, or its recovery link to examine individual requirements. Open the application report to inspect optional components, measurement units and receipt time. A missing field stays missing. [Operational status](OPERATIONAL_STATUS_API.md) describes which reports the server accepts.
- A link such as `#Services/<reference>` selects a service after authentication. Incidents and Monitors use the same fragment pattern with their own identifiers. These deterministic 128-bit prefixes of a page-scoped SHA-256 digest are locators visible in browser history. They carry no credentials, grant no permissions and cannot conceal a predictable identifier from guessing. A missing selection never silently falls back to another service.

## What the indicators mean

**Management connected** means the browser received the management response. Check **Ruru authority** for the authority listener, client tunnel, last explicit public test and fresh participant reports. A tunnel can be disabled when a deployment uses another route. An earlier successful test does not establish current public reachability. Report counts are scoped to service identities. The same physical computer can report in more than one service.

**Running** requires fresh authority evidence, a positive current grant, running policy and the holder's fresh active-role report. **Lease held** confirms ownership. Read the separate role label for participant confirmation. Neither label guarantees downstream application availability. Check the node's separate application report. An absent grant means awaiting ownership. It cannot establish that the application crashed. Stopping retains the prior grant until the authority observes its end.

**Protected** uses the same predicate as the native view. It requires a running, managed service with automatic failover enabled, current authority evidence, a live owner and a different eligible standby. The standby must be paired, ranked, outside the node exclusion list, ready in candidate status, reporting a fresh standby role and reporting operational readiness. Legacy guarding and unavailable authority evidence show **Unverified**. A protected service can still have application problems. Planned monitor maintenance affects notification delivery only.

**Service path** connects the authority, holder and any explicitly reported dependency. Standby candidates are listed separately with eligibility or missing evidence. Ruru never forwards application traffic. Select a node to see its service-scoped identity, selection order, power report when available, contact, application and lease evidence, and recent matching events. Ruru derives no site or software version from the node name.

A fresh report can include a phase such as reconnecting while application readiness remains unknown. After 45 seconds it becomes historical evidence. A banner can show the last phase and receipt time, with current state marked unknown. A matching verified incident supplies its own opening time. A short interruption alone does not open an incident. Self-reported metrics cannot change grants, notification rules or eligibility.

**Switch** and **Return** request a handover. The review names the holder and destination and shows their reported state. Losing connectivity, exceeding the evidence window or receiving an updated view that withdraws the reviewed form invalidates confirmation. An accepted request appears separately from any observed target grant. A repeat switch is withheld during the existing 60-second handover window. The result remains visible for up to three minutes. A target grant alone cannot establish application recovery. Only the authority and participating clients decide eligibility, ownership and safe output.

Lease seconds are the last observation. The configured duration can differ from the existing grant after an edit. The snapshot supplies no authoritative grant duration, absolute expiry or last renewal timestamp. The console omits percentage progress and never treats a local deadline as a transfer. Last heartbeat records a participant observation. It cannot establish a lease renewal.

## Reading the states

| Context and label | Required evidence | Presentation |
| --- | --- | --- |
| Service · Running | Current grant and fresh active role | Running badge. Amber when application evidence needs review |
| Service · Lease held / Awaiting owner | Grant without confirmed active role / running policy without a current holder | Amber badge. Inspect the grant and node reports |
| Recovery · Protected | Managed policy and live grant with automatic failover and another eligible node | Green badge. Independent of current application health |
| Recovery · Unprotected / Unverified | Known unmet requirement / insufficient authority evidence or legacy selection | Amber / neutral badge with explanation |
| Node · Ready standby | Paired, ranked, eligible, fresh standby role and application ready | Eligible label. Manual only when automatic failover is off |
| Node · Ineligible / Unpaired | Observed failed condition / no individual pairing | Amber or neutral label and reason. Stale contact cannot establish that a machine is offline |
| Monitor · Healthy / Down | Conclusive success with required enhanced evidence / confirmed down per failure policy | Green / red badge and check history |
| Monitor · Degraded | Unsuccessful check below threshold, impaired application report, likely cellular link or verified open latency incident | Amber badge with last observation |
| Monitor · Pending / Unknown / Stale | No sample / inconclusive or invalid evidence / overdue or future sample | Neutral or amber label. None counts as healthy |
| Monitor · Paused / Not configured | Disabled target / no configured targets | Neutral label or explicit empty state |
| Dashboard · Critical / Degraded / Limited redundancy | See precedence below | Red or amber headline, with links to supporting evidence |

The incident count includes acknowledged and unverified open incidents. Acknowledgement suppresses reminders, and the count clears only when no incident remains open. Activity uses recorded actions, including acquisitions, releases, resumptions, application reports and alert transitions. Open a row for its category, record ID, action and UTC timestamp. A lease acquisition by itself is never called a failover. The separate Audit Log retains authentication and administration history.

## Overview precedence

One presentation model uses the configured services, monitor results and existing incident snapshot. With no checks or services it guides setup, including what requires the Mac. Monitoring-only installations omit the service count and comparison. One service adds a server count and recovery explanation. Larger installations show five services and six checks, prioritising affected items with stable ties and links to the full lists. A phone stacks the labelled facts for each service.

The headline uses the first applicable rule.

1. Authority failure, host error, required storage replacement or a verified critical incident gives **Critical**.
2. A stopped, starting or recovering listener, verified warning, down or degraded check, expected owner missing, adverse current application report, client tunnel fault, snapshot error or delivery failure gives **Degraded**.
3. No services and no checks gives **Not configured**. Unavailable alert coverage gives **Limited coverage**. A missed standby target gives **Limited redundancy**.
4. Unverified authority or incidents, pending, stale or inconclusive checks, unavailable service evidence or a holder without verified application health gives **Unknown**.
5. A grant without verified automatic fallback gives **Limited redundancy**. A deliberately stopped service or paused check gives **Limited coverage**. Otherwise the headline reads **Operational** within the observed scope.

**Needs attention** puts verified critical issues first, then warnings and review items. The first three are visible immediately. Open the remainder for details. A confirmed monitor outage is independent of a latency warning. Three or more recorded owner changes for one service within an hour suggest reviewing its history. This is a presentation prompt only. No notification, election or incident rule changes.

A stale browser view supersedes the headline. The last observation remains available for diagnosis. A failed read, offline event or three missed five-second refresh periods suppresses current protection claims and blocks changes. Shorter observed grant and report windows can invalidate the presentation earlier. Only a successful server response can refresh it. A visible tab polls after the previous request settles, backing off to 60 seconds. Hidden tabs stop scheduling reads. A failed command is never replayed by refresh. Check Activity before repeating an interrupted operation.

Edits stay in the page during background reads. The browser compares the edited form with the server's current form, including target and revision. A changed form requires review. The server still checks every command. Back and Forward also retain filters, expanded records and scroll position in tab memory for up to 100 recent destinations. Signing out clears the map. Node selection stays in the tab. Only the appearance choice persists in local storage. Home-screen metadata and safe-area layout are supported. There is no service worker, cached dashboard, offline sign-in or offline command queue.

## Activity and recorded reliability

Recent activity combines the latest retained authority, participant, incident and monitor transitions. Routine renewals are omitted from the summary. Matching reports for the same source, subject and node can share one row for up to three minutes. A changed state, ownership record or range boundary keeps entries separate. Expand the row for underlying records. Activity also provides the full list within retention and the separate audit log.

The service timeline shows the latest six groups by default. Other filters select the last hour, overnight, last 24 hours or retained entries within the latest 60 groups. The clock uses 24-hour time on the Ruru Mac. Earlier days have a date label. Overnight starts at the most recent 18:00 on the Ruru Mac and ends at 06:00 or the current time, whichever comes first. The range selector does not fetch older records. See [recovery history](RESILIENCE.md#evidence-and-retention) for confirmation and elapsed time requirements.

When supported by the sample, **Recorded in the last 24 hours** counts distinct incident IDs with opening or recovery records separately. A recovery may have an earlier opening outside the sample. Only consecutive positive grant terms for the same cluster with different owners, increasing record IDs and nondecreasing timestamps count as changes. The newer grant dates the change. Gaps, restarts on the same node, future entries and reminders establish no additional changes. Up to 80 authority records and 60 alert entries are considered. These counts can understate the day. They cannot establish successful failovers, time protected or uptime.

## Monitoring and history

- The first result is **Pending**. Disabled checks show **Paused**. Beyond two configured intervals plus the check timeout, results are **Stale**. Impossible future times, missing evidence, inconclusive observations and configuration issues cannot count as healthy. An unsuccessful probe before its failure threshold, likely cellular uplink or impaired enhanced status is **Degraded**. A conclusive down state takes precedence over the uplink hint.
- Select a check to open its results. See [Monitor evidence](MONITOR_EVIDENCE.md) for explicit service links, maintenance markers and possible shared issues. Each strip shows up to 30 actual probes, oldest first. Tall green marks passed checks, short red marks failed attempts, intermediate grey indicates unknown and amber indicates a successful probe on a likely cellular link. A failed attempt alone does not establish a down incident. The latency trace requires at least three measurements and an adjacent pair. It leaves gaps for missing values. The axis is observation order, with first and last timestamps and the configured cadence shown. **Recent results** lists the observations in text.
- **Availability** reads existing hourly summaries for 24 hours, 7 days and 30 days on demand. The earliest bucket can overlap the window by up to an hour. The chart partitions recorded observations into passed, failed and unknown counts. Stored buckets include checks during maintenance and cannot identify them separately. Mean latency covers successful checks with a measurement. No probe is inserted for a missing interval. Old pauses, expected probe counts and time-weighted availability cannot be recovered from these totals. An empty window may also indicate unavailable history storage.
- Locations group configured check labels. Internet includes Internet checks and UniFi site observations. Neither inferred service geography nor fabricated ISP, packet loss or host-version data is shown.
- Incident history shows up to 60 recent recovery and archive records from the in-memory alert snapshot. Only matching incident IDs supply opening times and durations. Archiving does not establish recovery. Acknowledging suppresses reminders. Activity merges bounded ownership, participant and alert events. Audit Log retains its separate 500-entry administrative scope.

## Additive changes

The existing authenticated and CSRF-checked `history` command retains its text message and adds an optional `periods` array. Each entry contains `label`, `checks` (conclusive count), `ok`, `unknown` and optional `latency` in milliseconds. Only that command returns these aggregates. The separate `monitorLink` action requires Full management to update the local service-to-monitor map. Neither change adds a polling loop, database schema, raw sample export or RuruClient requirement. Retention stays at 90 days. No changes to grant handling, transfer validation, sessions or audit enforcement.

The private `adminRename` command takes a stable member ID, the previous display name as the revision and the proposed name. The server checks membership, scope, current revision and passkey approval before using the native account store. Roles, key handles, existing sessions and previous audit entries remain unchanged. Optional status metadata is separately [versioned](OPERATIONAL_STATUS_API.md#optional-application-diagnostics-v1). Lease JSON is unchanged.

## Component and token inventory

| Source in Sources/Ruru/Management | Shared responsibilities |
| --- | --- |
| Core/ConsolePage.swift | Route groups, parent selection, icon paths, shell, appearance, badges, section headers, empty states and filters |
| Core/ServiceScreen.swift | Escaped fields, selects, checkboxes, permission-aware forms, panels, disclosure rows, events, service cards and service topology |
| RecoveryReadiness.swift, RecoveryHistory.swift, NativeOperationalDetails.swift | Shared evidence, coordination checks, grant history and native disclosures |
| ServiceConsole.swift | Existing grant and eligibility evidence, observed node details, transfer status, pairing and service settings |
| ConsoleDashboard.swift | Destination routing, account, access, storage and host controls |
| ConsoleOverview.swift, AdaptiveOverview.swift | Summary, attention ordering, retained counts, activity and incidents |
| ServiceDashboard.swift, ApplicationEvidence.swift | Service switcher, independent indicators, advisory, reported components and service path |
| ActivityFeed.swift, MonitorEvidence.swift | Event groups, time ranges, explicit links and possible shared issues |
| MonitorConsole.swift | Check state presentation, result strip, latency trace, location summaries, monitor configuration and discovery |
| Core/ConsoleBridge.swift | Single-flight refresh, stale guard, draft checks, focus, filtering, confirmations, notifications, passkey and download bridge |
| Core/ConsoleStyle.swift | Light and dark palettes, system preference, responsive layouts, controls and keyboard focus |

Shared colour roles are `--bg`, `--paper`, `--in`, `--line`, `--edge`, `--ink`, `--muted`, `--brand`, `--accent`, `--wash`, `--good`, `--warn`, `--bad` and `--focus`. Components use `--tone` for semantic emphasis. Geometry uses `--radius`, `--small`, `--gap`, `--pad`, `--side`, `--icon`, `--header` and `--control`. The system font uses `--heavy` for emphasis. Surface elevation uses `--shadow`, and `--speed` becomes zero under reduced motion. The stylesheet groups breakpoints at 72rem for tighter spacing, 59rem for the tablet rail and 43rem for bottom navigation.

## Local verification

Start with [the 20 adaptive fixtures](WEB_UI_FIXTURES.md) for the responsive matrix, comparisons and performance samples. Use the [development instructions](DEVELOPMENT.md) with Xcode and a test-only Node environment containing playwright-core 1.66.0, its Chromium and WebKit binaries and axe-core 4.14.1. No browser tools ship with Ruru. Ensure Node resolves these tools from a development directory, for example through NODE_PATH.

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
