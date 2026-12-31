# Adaptive console verification

Use the [development setup](DEVELOPMENT.md) and test-only browser dependencies in [WebUI operations](WEB_UI_OPERATIONS.md). Install the full Playwright Chromium distribution and WebKit. The scripts use the Chromium channel in headless mode. Run from the checkout with a private scratch directory and keep all exports outside the repository.

## Export and inspect

The two test classes share an export directory. `ConsoleViewTests` supplies the shipping shell, CSS, JavaScript and 30 existing regression fixtures. `ConsoleAdaptiveTests` adds 20 preview configurations, their rendered views and a manifest named `adaptive.json`. Each configuration must pass the real configuration validator. The normal tests run without writing these files unless the export variable is set.

```sh
views=$(mktemp -d)
shots=$(mktemp -d)
TEST_RUNNER_RURU_VIEWS="$views" xcodebuild -project Ruru.xcodeproj -scheme Ruru \
  -parallel-testing-enabled NO \
  -only-testing:WitnessKitTests/ConsoleViewTests/testViews \
  -only-testing:WitnessKitTests/ConsoleAdaptiveTests/testAdaptiveViews test
FULL=1 node Scripts/Audit/console-adaptive.cjs "$views" "$shots/chromium"
WEBKIT=1 CHECK=1 node Scripts/Audit/console-adaptive.cjs "$views" "$shots/webkit"
QUICK=1 AXE=1 CHECK=1 node Scripts/Audit/console-adaptive.cjs "$views" "$shots/accessibility"
CHECK=1 node Scripts/Audit/console-browser.cjs "$views"
```

The browser harness intercepts requests for the synthetic origin and rejects external requests. It exercises the console’s HTML and JavaScript with Swift-rendered responses. All participants, credentials, incidents, measurements and permissions are synthetic. No authority, monitor scheduler or login is needed. Use the separate disposable [passkey rehearsal](WEB_UI_OPERATIONS.md#local-verification) for real local authentication and command handling.

## Cases

| Manifest scenario | Evidence to check |
| --- | --- |
| fresh | No services or monitors. Setup guidance and permission boundaries. |
| healthy | One healthy SwiftBot owner and one eligible standby. |
| swiftBot | Reconnecting Discord gateway, impaired standby coverage, open incident and linked device check. |
| generic | LabKit Worker process, queue dependency and queued jobs without SwiftBot terminology. |
| fleet | Three healthy services including Archive Sync with object storage, file scanner and pending files. |
| degraded | Two services reporting faults, one healthy. The critical incident should lead. |
| unprotected | Healthy active application without a confirmed takeover candidate. |
| protectedFault | Degraded active application with an eligible standby. |
| ownerless | No current grant or confirmed active role. |
| stale | Expired heartbeats and application observations despite an unexpired grant. |
| monitoring | Device, website and heartbeat checks only. |
| primaryDown | UniFi reports no uptime on either configured WAN. |
| cellular | Primary down, mapped cellular ISP reporting activity. |
| correlated | Three linked services lose reports within 12 seconds of one another as the mapped WAN changes. Two recover. Timing alone cannot establish cause. |
| recovered | Closed application incident retained in history. |
| maintenance | Planned router replacement with a failed check in the maintenance window. |
| unavailable | Failed authority despite a retained lease snapshot. |
| readOnly | An administrator with read-only scope viewing an incident. |
| maximum | 32 services and 32 monitors, each with a distinct ID. |
| longNames | Long unbroken names, one legacy report without diagnostics and one missing report. |

## Review the captures

The default run checks light and dark at 1920×1080, 1440×900, 1280×800, 1024×768, 820×1180, 1180×820, 430×932 and 375×812. File names contain the scenario, page, dimensions and appearance. `FULL=1` adds whole-page captures at 1440 and 375 when the document extends below the viewport. Inspect the images for hierarchy, legibility, spacing, overlapping elements and stale claims. Automated overflow checks and axe results cannot establish visual quality or screen reader usability.

- `SCENARIO=swiftBot,fleet` focuses on a comma-separated list. Include `degraded` to exercise keyboard navigation, back, forward and reload for service, monitor and incident links.
- `CHECK=1` skips PNG output. `QUICK=1` uses 1440 and 375. `AXE=1` runs selected WCAG A and AA rule tags at these widths. Review inconclusive checks in the JSON report.
- `BASELINE=1` runs only seven comparable views from the older regression export. Run this against an unmodified earlier export in its own output directory. Those same seven views are included in the default run.

The JSON report records browser version, asset and HTML bytes, layout measurements and warm refresh timings. Each timing series drops one warm-up and includes ten forced refreshes with a local intercepted response and synchronous layout. The adaptive manifest separately records ten warm Swift Overview renders per case, with elapsed time and main thread CPU time in milliseconds. Compare repeated runs on the same host and engine. These measurements exclude deployment network conditions, end-to-end authority workload and real polling overhead. Synthetic reports remain fixed across refreshes. Test actual evidence expiry and reconnect behaviour with the isolated listener.
