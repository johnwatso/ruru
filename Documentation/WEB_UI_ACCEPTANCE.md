# Ruru remote management checklist

Use with the [passkey-only WebUI plan](WEB_UI.md). Remote checks are **pending**.
Mark a row complete only after performing the task remotely and confirming
the outcome independently. Test on a phone and desktop with Ruru's native
window closed and no VNC session. Use disposable credentials, services and
backups. Record the build pair, host OS, browser, result and evidence.

## Local development evidence · 16 December 2026

[Browser captures and test record](Audit/2026-12/webui-local/README.md) ·
[Operation and recovery guide](REMOTE_ACCESS.md)

| Phase | In the development build | Still to verify |
| --- | --- | --- |
| 0 | Swift service views, command IDs and revisions, native model operations, bounded activity history and stale Start refusal | Intel resource baseline, interrupted operations and reconciliation across restart |
| 1 | Dedicated loopback server, strict routing, trusted host commands and staged hostname change | Independent HTTPS route, live rollback and client-route interruption |
| 2 | Single-use ten-minute invitations, Users, separate owner and admin passkeys, scoped sessions, revocation, Audit Log and host reset | Two browsers with physical keys, simultaneous edits, Keychain, Safari, recovery and revocation during a pending operation |
| 3 | Pairing, service configuration, priority, handover, failback, Stop and Start | Real SwiftBot sync, handover and restart across AKL and IVC |
| 4 | Monitoring, selected discovery, incidents, destinations, optional links and history | Local Network consent, UniFi, delivery and private-site observations |
| 5 | Listener and client route controls, startup, update checks, diagnostics, snapshots, bounded backup and restore | Real macOS approvals, interrupted backup and restore, independent relaunch before unattended updates |
| 6 | Read-only, one-service, monitoring and full host rollout settings. Local tests with disposable credentials | Physical devices, accessibility, combined load and the complete remote drill below |

## Can I operate everything I need?

| Phase | Browser task | Evidence required |
| --- | --- | --- |
| 1 | Enable, inspect and disable management from an existing trusted host session | Client listener, lease terms, pairing and renewals remain unchanged. A disabled console serves no private content. |
| 2 | Register the owner, verify a backup passkey and sign in from another network | No password, account lookup, proxy identity or bot token opens a session. Restart cancels incomplete enrolment. |
| 2 | Rename and revoke a passkey, review active sessions and sign out everywhere | Revocation closes associated sessions. Idle expiry works with a dashboard open. A replacement key works before the old one is removed. |
| 2 | Review Overview, host health, incident count, ownership, readiness, deadlines, node contact and updates | Browser and native evidence agree. Stale, unknown, recovering, waiting, stopped and healthy are distinguishable. |
| 3 | Create a custom service, edit name, icon and duration, then remove it | No cross-service changes. Compatibility checks and removal warnings match native behaviour. Reusing a name never restores old access. |
| 3 | Invite SwiftBot to create a service, approve AKL and join IVC | Compare verification digits on both screens. Observe one owner and a verified passive standby. Expired, cancelled or reused invitations fail safely. |
| 3 | Reject, replace or revoke an installation, rename or hide a known server | A hidden device can report again. A revoked one cannot. A failed replacement keeps the prior approved identity intact. |
| 3 | Inspect connection details, require sessions, retire shared access, rotate service and installation keys, end grace | No stored token appears in page data. Use individual pairing or a one-time replacement. Existing clients have a migration path. |
| 3 | Reorder priority, choose automatic takeover and automatic return, enter and leave maintenance | Ineligible instances cannot acquire. An ordinary priority edit keeps the healthy owner. Confirm return timing with the feature on and off. |
| 3 | Switch owner, then interrupt a second switch | One grant at a time. A failed transfer has an actionable outcome. A cancelled browser tab never cancels lease enforcement. |
| 3 | Stop a service, restart Ruru, then start it explicitly | No new grants or renewals while stopped. Display any remaining permission. Other services continue. |
| 3 | Approve or reject resource sharing, configure allowed origins and inspect catalogue locations | Service scope is enforced. Reviewed links go only to allowed destinations. Ruru never exposes recording media or bot secrets. |
| 4 | Create, test, edit, check now, pause, resume and remove monitors | Cover website, application, certificate, TCP, DNS, Internet and heartbeat checks. Verify history, response trends, thresholds, availability and locations. |
| 4 | Discover local services and UniFi clients, replace integration access and issue a heartbeat key | Save selected devices only. Distinguish client presence, private-service reachability and missing evidence. Replaced heartbeat keys stop working. |
| 4 | Acknowledge a problem, review remediation and verify recovery | Reminders stop. Acknowledgement alone never marks a check healthy. Activity remains searchable by service, instance and action. |
| 4 | Configure notifications, quiet hours, overrides, reminders and recoveries | Test macOS, Discord and ntfy. Automatic failover alerts once. A successful manual handover stays in Activity. A failed one needs attention. |
| 5 | Pause and restart the client listener, change port or binding, test and repair the client route | The management address remains accessible. Show affected clients and renewal impact before committing. |
| 5 | Set up, test, pause, resume and replace HTTPS routes and credentials | Demonstrate connection testing, staged migration, rollback and sign-in at a new management hostname. Explain last-route shutdown explicitly. |
| 5 | Run setup, inspect version, change startup behaviour and request login registration | Show actual macOS state and pending OS approval. Never report an unapproved change as active. Exclude Debug-only controls from Release. |
| 5 | Snapshot now, export, validate and restore with or without settings, rehearse legacy storage replacement | Restore preserves management access, current credentials and term safety. Confirm required repairs, archive and quarantine in the browser. |
| 5 | Download a redacted diagnostic report and inspect delivery and transport errors | No secrets, request bodies, unfiltered paths or raw errors in the export. No Finder or host file picker required. |
| 5 | Change channel and update preferences, check, install if supported and reconnect | Only verified app updates. Prove relaunch before offering unattended installation. Record when macOS requires local approval. |

## What if access fails?

| Failure | Expected recovery without VNC |
| --- | --- |
| One device lost | Sign in with an independent passkey, end sessions, revoke the affected credential and test the replacement. |
| All passkeys lost or the credential store damaged | Use trusted host access for an explicit reset. A fresh browser passkey remains compulsory. No network request can trigger first-owner mode. |
| Management route change fails | Retain or roll back to the previous working route. If both routes are lost, repair using existing host access. |
| Client listener stopped or lease database unavailable | Management stays available in a restricted recovery view. No silent database replacement or permission to start a competing authority. |
| Ruru process is gone | Use the tested host relaunch path. Verify one process and one database lock. A brand-new process respects restart quarantine. |
| Mac is offline, locked before user login or awaiting an OS-only approval | Explain which independent host, network or physical action is needed. A browser cannot operate a host it cannot reach. |

## Release evidence

- [ ] All SEC-A-19 regression cases, session expiry, passkey recovery, command
  replay, stale revisions, unsafe monitoring destinations, scoped uploads and
  redaction checks pass with isolated storage.
- [ ] Safari on iPhone and macOS, Chromium desktop and an independent backup
  authenticator complete the required journeys. Include 390-pixel phone width,
  tablet, desktop, dark appearance, text enlargement, keyboard and VoiceOver.
- [ ] Compare idle and loaded results with management disabled and enabled.
  Record renewal latency percentiles, renewal failures, CPU, peak memory,
  disk, sockets and network use. Verify the phase 0 budgets on Intel.
- [ ] Xcode Debug tests, RuruClient conformance, full fault drills and universal
  Release validation pass. Complete the [two-site managed service rehearsal](Audit/2026-12/managed-preview/README.md#two-site-acceptance-record)
  through the WebUI. Rehearse independent management rollback.
- [ ] Update the operating runbook, security remediation record, release notes
  and roadmap with evidence, unresolved limitations and any host-only actions.
