# Ruru design

Follow SwiftBot's current native console, as defined by SwiftBot's
`Documentation/DESIGN.md` and `ConsoleOverview` views. The earlier bare status
window is no longer the visual baseline. This app remains native SwiftUI and
must run on macOS 15 Sequoia, including the Intel Mac mini.

Native and browser views share service evidence, names, purple accents and
the owl wordmark. The [WebUI](REMOTE_ACCESS.md) is off by default.

## Layout and surfaces

- Use a native resizable NavigationSplitView sidebar with Overview,
  Services and Monitors, followed by Incidents and Activity, then Remote
  Access. Show the owl and Ruru with a purple full stop below the title bar.
  Use the standard Settings link and sidebar command. Monitors groups All,
  Locations and Internet. Count open incidents including acknowledged ones.
- Keep a native toolbar for service selection and Add Service. Use SwiftUI
  sheets for drafts and confirmations for consequential changes.
- Reuse the local adaptations in `WitnessConsoleStyle.swift`: `ConsolePageHeader`,
  `ConsoleSection`, inset row groups, icon tiles and status badges.
- Large system titles, 36pt horizontal page gutters, 32pt top and 40pt bottom
  insets, 24–32pt section gaps, and a 1120pt maximum content width match SwiftBot.
- Use quiet continuous rounded panels: 16pt outer panels, 14–16pt inner rows
  and cards, subtle semantic strokes and shadows. Keep sections full width.
- Use system typography and semantic colors. Materials and native sidebar chrome
  adapt to appearance and accessibility. Do not force dark mode, custom fonts,
  decorative glows or web-style layout abstractions.
- A main page header may stack its actions when narrow. Values and issue details
  wrap; stable numeric widths prevent the live countdown from moving controls.

## Content and controls

- Show actual ownership prominently. Empty ownership is a neutral waiting state;
  recovery is a warning, listener failure is an error, paused services are neutral.
- Use the bot's readable node name or saved nickname for Current Owner and
  Activity. Keep the internal node ID in Bot Details; never infer Primary or
  Failover from an ID or the order bots connect.
- Status colors always accompany text. Show complete error details.
- Separate public HTTPS from the local HTTP listener.
- Credentials are edited in modal drafts. Show Copy Token rather than revealing
  the witness token. Cloudflare tokens remain in Keychain.
- Settings preferences apply immediately, as macOS settings windows do. Console
  sheets (connection, credentials, policies) still commit on Save.
- Activity search and header remain visible above the scrolling event list.
- Stop/Pause explain their operational effect using native confirmation dialogs.
- Closing the window preserves the menu bar service and tunnel.
- Settings is a separate native preferences window, matching SwiftMiner’s compact
  top icon tabs: General, Notifications, Updates, Backup and WebUI. General groups startup
  controls and diagnostic export. Connection controls live under Remote Access → Connection Settings.
  Each tab is a native grouped `Form` (`.formStyle(.grouped)`, available on
  Sequoia) sized to its content in a 540pt-wide window: plain section headers,
  leading labels with secondary descriptions, trailing controls and footnotes
  as section footers. Do not use console cards, icon tiles or large titles here.
  There is no Save/Revert bar. A failed save shows an inline warning and restores
  the saved value. The app menu’s Settings command (⌘,), menu bar
  Settings and Overview actions open the same window without changing console
  navigation. Closing either window leaves the menu bar service running.
- Incidents leads with impact, next steps and acknowledgement. Keep
  per-destination delivery evidence behind a disclosure. Acknowledgement
  stops reminders. Only fresh checks can confirm recovery.
- Settings → Notifications leads with macOS, Discord, ntfy and Send Test.
  Keep quiet hours, reminders, recovery, scope and destinations with their
  rule. Store the ntfy server, topic and optional token together in Keychain.
  Offer a trusted self-hosted HTTPS origin only on the Mac.
- In the Lease Details disclosure, show the
  ownership term in large monospaced digits grouped in threes, rolling with a
  numeric transition when it changes, beside a countdown ring for the current
  grant sized to the service's lease length. The ring interpolates between
  one-second polls, refills on each renewal, and is green while renewals keep
  up, orange ("Renewal late") below a third, red in the last seconds. No
  progress bars for leases. Respect Reduce Motion. Countdown text updates at
  most once per second; animate the ring stroke between ticks without rebuilding
  labels at frame rate. Unowned and recovering leases have no countdown timer.
  After five minutes without input in Ruru, replace the ring with a status SF
  Symbol. Current renewals show a green
  `arrow.trianglehead.2.clockwise.rotate.90.circle.fill` and “Renewing” (lease
  renewals only, not application data synchronisation); late renewals retain
  orange/red warnings, recovery is orange and no owner remains neutral. Fade
  briefly on status changes, with no continuous pulse or rotation. Mouse/keyboard
  input, activation or reopening restores the ring using the current grant.
  Respect Reduce Motion for these fades too. One app-local input monitor and
  one monotonic inactivity deadline control presentation only; authority work,
  polling and alerts continue while idle or the window is closed.
- First run has three stages. Connect your Macs offers Cloudflare, manual
  HTTPS or local testing. Add a service offers SwiftBot invitations and
  Other App. Check protection uses the actual service status. Resume from
  Overview at the first missing requirement.
- WebUI setup opens a sheet from Remote Access or Settings. Follow SwiftBot's
  fixed progress column and action bar with a scrolling current step for
  Web address, Connection and Owner passkey. Keep the invitation behind
  Copy invitation. Guide the user directly from registration to sign-in.
  Users lists people, pending invitations and owner controls in the browser.
  Use More → Users on mobile. Edit display names on the Mac or as the
  owner with Full management under Users. Keep roles visible after a rename.
- Cloudflare setup (assistant and Remote Access) is token → choose one of the
  token's domains → subdomain (default "ruru") with a live address preview →
  Connect, showing a step checklist, then "Reachable from the internet".
  Failures name the step; a connector that doesn't register within 90 seconds
  shows its last output lines with secrets redacted.
- Pair a Mac or Pair a Server opens a one-time code, expiry and cancellation.
  Compare verification digits, check the full identity and permissions, then
  approve or reject. Replacement needs a separate warning. Connection Details
  holds manual tokens and rotation.
- Settings → Backup shows the last automatic snapshot (Show in Finder, Snapshot
  Now), Export… and Restore…. Restore opens a sheet summarising the file, an
  optional Restore settings switch, and two required acknowledgements (other
  authorities stopped; servers may need to re-acquire) before a Restore button.
  Footnotes explain the Time Machine exclusion, raised terms and that no
  credentials are exported.
- About is the standard About panel (icon, name, version/build and a Release
  Notes link), opened from the app menu and the menu bar menu, not a Settings tab.
- Keep Ruru in the Dock and the [owl](Images/menu-bar-owl.png) in the menu bar
  until quit. The template owl follows the system appearance. An exclamation
  mark indicates attention and a cross indicates an error.
- Use the native Ruru, File, Edit, View, Window and Help menus. File includes
  Open Ruru (⌘O), Close (⌘W) and Export Diagnostic Report. Leave Edit actions
  with the focused control. Help opens the setup guide.
- The Dock icon shows the open incident count, including acknowledged incidents.
  Clicking it reopens or restores the console even with Settings open.
  Its shortcut menu shares status, Open Ruru, Review Incidents, Settings and
  the listener action with the owl menu. Confirm pauses from either menu.
- Settings → Updates mirrors SwiftMiner's channel and update-check
  controls with Sequoia-native styling. Preferences apply immediately. Missing
  publishing configuration shows a plain unavailable message and disabled
  controls. No build-setting names appear in the product flow. Installing an
  update may interrupt authority service; explain that restart quarantine applies.

No macOS 26-only APIs, third-party UI libraries or dependencies on SwiftBot's
app target are permitted. Use the native Sequoia equivalent where SwiftBot uses
newer Liquid Glass controls.

## Signed-in WebUI

Use the [CodeXr UI](https://codexrui.com/) reference for softly rounded
controls, restrained translucency on the service switcher, selected states
and short transitions. Keep the Ruru owl, system typography, quiet lavender
selection and high-contrast status colours. A solid surface backs incident
text and observations. Pair colour with words, shapes and disclosure. Keep
keyboard focus visible and honour reduced motion.

The [adaptive Overview](WEB_UI_OPERATIONS.md) compares services, shows
infrastructure independently and puts active problems first. The detailed
reference layout belongs to one service. Its incident summary sits above
three independent indicators. A timeline shares space with the service path
and linked checks. On narrow screens keep the same reading order, label
the facts in each service row and allow all names to wrap.

## Overview composition

Show setup and unresolved issues first, then one line for each service,
configured monitor totals, recent activity and host status. The owl and
Dock menus offer Pause All Renewals. The Activity search stays above
the feed and its Audit Log tab shows the most recent 500 management records.

## Guarding

Services opens a single service directly. Show Active and Standby with
freshness, renewal and readiness evidence. Use the same protection predicate
as the WebUI. Pair stays visible. More holds Edit Service and Connection
Details. Removal lives in Edit. Keep failover priority, maintenance,
automatic takeover and return together in a draft. A switch requires
confirmation and stays unconfirmed until a new grant is observed.

Service icons are display-only. Add and Edit Service accept an `.app` (its Finder
icon, and its name when none is typed) or an image dropped anywhere on the sheet
or chosen with Choose…; “Use Default” returns to the template icon. Icons are
stored as 256 px PNGs in `Application Support/Ruru/ServiceIcons/<service id>.png`,
outside `configuration.json`, and never affect leases, wire protocol or RuruClient.

Distinguish current ownership from health. Label historical participants' contact
“Presence unknown”; do not call them connected, online or healthy without fresh evidence.
Empty service ownership remains a neutral state.

The participant list also includes authenticated presence reports from standbys. Show
Current owner independently of the reported role and Recent contact/Last seen.
At 45 seconds show Contact stale and stop displaying the role as current; old
clients with only ownership history show Presence unknown. Reports expire after
600 seconds; history remains. Do not describe contact as proof of failover readiness.
Server Details opens as a sheet, independent of where the clicked row or Activity
lies in the scroll view. Expose the animated lease code as one stable accessible
description containing its term and remaining grant time.

Preferred Primary is optional and secondary: show it as one compact row under
the participant list (star, name or "None", a borderless Change menu with Choose… and
Clear, explanation in its help tooltip), never in the Ownership panel.
Its sheet offers No preference, observed servers and manual node-ID entry for
unobserved standbys. Show the selected stable ID and a separate marker on known
server rows. Do not relabel the owner when a preference changes or imply the
target is online. Explain compatible-client handover and continued failover.

Edit Service includes Remove with a confirmation describing lost renewal,
normal lease expiry and retained terms/history. All services can be removed,
including SwiftBot; an empty list explains how to add another service. A SQLite
startup block exposes Set Up DuckDB in Overview, Services and Connection Settings. Its modal
requires explicit offline/unpaired acknowledgements, explains the local archive
and fresh pairing details, and leaves the authority stopped after setup.

Advanced opens resource sharing for the current service. The back button
returns to that service. Surface pending website requests on Overview and
the service page.
Removal copy refers to existing client deadlines, never a fixed 30-second expiry.
Backup/restore copy uses the actual maximum restore quarantine and distinguishes
settings-only restores. Preserve the warning about reconciling newer lost terms.

## Coordination

Keep the resource catalogue inside its service. Edit catalogue opt-in and
allowed HTTPS origins in a Save/Cancel draft. Show
a Website requests section above the catalogue in the service detail. Each row
shows the reported server name and exact HTTPS origin, with Reject and Approve
actions. Use Enable & Approve when reporting is off; show the existing origin
limit before allowing approval. Requests alone do not change permissions.
Show application-neutral resource names, namespaces, reporting servers, URLs and
fresh/stale report badges. Copy URL is explicit; reports do not prove reachability
or ownership. Search narrows the first 100 visible locations. Empty states explain
client reporting and service opt-in. Recordings and artifacts are examples, not
special cases in the shared UI. Keep credentials in the existing service sheet.

## Monitoring

Group checks under Monitors. Lead with the purpose and relevant address. Keep timing, thresholds and the optional icon under Options.
Rows show a status badge (Up, Down, Paused, Checking…), the last response time or
failure reason and a 30-check history strip; a detail sheet shows 60 checks, status
changes and settings. A target is reported down only after its configured number of
consecutive failures and recovers on the first success. Monitoring is observation
only: it never affects leases, ownership or failover, and the page says so. Confirmed
down targets appear in Overview's attention list and in the global
activity feed, and as alerts (Settings → Notifications → “A monitored target goes down”).
Targets take a custom icon exactly like services (drop an app or image on the sheet, or
Choose…); it is shown on rows and in the detail sheet and shares the service icon store.
New HTTP(S) targets without a chosen icon also make one bounded, same-origin request for
`/favicon.ico`; the result is optional and never affects the reachability check.
