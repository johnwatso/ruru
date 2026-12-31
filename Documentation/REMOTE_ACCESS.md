# Remote Access

Development build, 17 December 2026. Management is off by default. Use
disposable data and an isolated HTTPS route for rehearsals until the
[release checks](WEB_UI_ACCEPTANCE.md) are complete.

## Before enabling

Keep one Ruru process on the authority Mac. Supply a stable DNS name that
you control, a trusted HTTPS certificate and a **separate** HTTPS proxy on
that Mac. Keep the existing SwiftBot endpoint and its connector unchanged.
The proxy must terminate HTTPS on port 443, preserve the exact Host and
Origin, and forward HTTP/1.1 directly to 127.0.0.1 on a dedicated port
(default 38991). Reject other hosts, disable caching, script injection and
body logging, and buffer request bodies with a known Content-Length.
Avoid logging cookies, response bodies or invitation values. Never expose
the plaintext origin on a LAN or WAN. Use the same HTTPS name at both sites.

The Mac, its owner account, DNS and the HTTPS terminator are trusted.
A proxy identity, network location, bearer token or invitation cannot sign
a browser in. Do not put the management route on the connector that pauses
with the client listener. Ruru does not provision the management proxy.
No SSH, tunnel, login registration or power change happens during installation.

## Enrol the owner

1. Open **Remote Access → Manage WebUI** or **Settings → WebUI → Set Up WebUI**.
   In **Web address**, choose **Cloudflare** and pick a domain.
   Ruru reuses domains found during setup. If the list is empty, supply
   a Cloudflare token with Zone Read access and choose **Find My Domains**.
   Ruru does not save the supplied token. The suggested subdomain is
   `manage`. Use **Manual** for a different DNS provider.
2. Choose **Continue**. In **Connection**, check the hostname and loopback
   port against your dedicated proxy, then choose **Enable WebUI**. Wait
   for **Listening** and open the HTTPS link to verify the DNS, TLS
   and proxy route. If the name fails to resolve, check the spelling and
   the DNS record for the dedicated management hostname.
3. Choose **Copy invitation** on the Mac. In the browser, visit the exact
   HTTPS address, select **Set up with an invitation**, paste the single-use
   invitation and create a passkey. This option only appears while an unused
   invitation exists. An open sign-in page checks for changes every ten seconds.
   Keep invitations out of URLs, shell history and messages.
   Anyone with the code can register the owner passkey. It is consumed when
   registration starts. Finish within ten minutes of issue and within two
   minutes of starting the passkey prompt. If interrupted, cancel pairing
   and request a new invitation on the Mac.
4. Choose **Sign in with passkey**. Add a backup in Settings → Passkeys.
   Verify the existing key, register the second one, then sign in with it
   in a separate browser. Two devices can share the same synced credential.
   Prefer an independent provider or a user-verifying security key.

## Invite another administrator

The owner can administer Ruru alongside up to seven named admins. Each
person registers their own passkeys and signs in separately. Everyone gets
the same server controls allowed by the host, including access to service
configuration, pairing and backups under **Full management**. Only invite
people you trust with these capabilities.

1. On the Mac open **Remote Access → Manage WebUI** or **Settings → WebUI**.
   Select **Full management** when ready. This applies to everyone.
2. As owner, open **Users → Invite User** in the WebUI. On a small screen,
   open **More → Users**. Confirm the invitation with your existing passkey.
3. Choose **Copy invitation** and privately give the recipient the code
   and WebUI address. Only one invitation can be open at a time. Anyone
   who obtains it can register an admin passkey without further approval.
4. The recipient chooses **Set up with an invitation**, pastes the code,
   creates a passkey and signs in. The same ten-minute deadline and
   single-use rule apply. **Users → Revoke invitation** also cancels
   an in-progress registration. After registration, use **Remove access**.
5. Lower the host control level if appropriate. This cancels pending invitations.
   Each person can manage up to ten of their own passkeys and end their own
   sessions in **Settings → Passkeys**. Only Owner can invite or remove people,
   sign out another admin or move the WebUI address.

Removing access ends that person's WebUI sessions and revokes all their
passkeys for this address. It cannot undo previous commands or retrieve
exported data. Review service credentials separately. To recover a lost
admin account, remove it and issue a new invitation.

## Identify people

In the WebUI, sign in as the owner with Full management. Open **Users** or
**More → Users** on a phone. Choose **Rename** next to **Owner** or an admin,
enter a distinct display name, choose **Save name** and verify with your
passkey. **Cancel** discards the draft. An account changed elsewhere needs
a refresh before another edit. Names can have up to 40 characters. The role
label Owner is reserved. You can also rename people on the Mac under
**Settings → WebUI → Administrators** without enabling browser changes.

Names appear in the WebUI and new audit entries. Each change records the
previous and new name. Earlier entries keep their original wording. Roles,
passkeys and active sessions stay with the same person.

## Audit Log

Open **Activity → Audit Log** on the Mac or in the WebUI. Search the last
500 entries for an administrator, operation or reference. Older Owner entries
keep their original attribution. The journal includes authenticated actions,
selected Mac changes, and observed ownership transfers. A requested switch
can remain unconfirmed. Check Services for the current grant.

Targets use short references to avoid storing raw IDs, invitation values,
addresses or form contents. The local preferences journal survives listener
restarts and resets. It is separate from the lease database and backup
exports. Anyone who controls the Mac can alter or delete it.

## ntfy

In **Settings → Notifications**, choose **Set Up** next to **ntfy**.
Subscribe to a private topic on your phone and enter the same topic in Ruru.
Use an access token for authenticated publishing. Public topics can be read
by anyone who knows the topic name. The WebUI uses ntfy.sh. On the Mac you
can also enter a trusted HTTPS server origin. Use **Send Test** to check
delivery. Ruru stores the server, topic and optional token together in Keychain.
Review any custom rule marked with a retired destination and explicitly
select its new destinations. Legacy Notify! tokens are left unused in Keychain.

## Trusted host commands

From an existing SSH session as the same logged-in macOS owner, use the
following commands from the checkout. The helper needs Swift. It uses a
private owner-only directory and talks to the running app. It cannot open
the database, run a shell in the app or create a browser session.

```sh
swift Scripts/ruructl.swift status
swift Scripts/ruructl.swift enable manage.example.net 38991
swift Scripts/ruructl.swift status
```

Replace the example hostname. Repeat status after enabling to verify
the bind succeeded. Use `invite` for a new first-owner invitation,
`cancel` to abort registration, or `disable` to close management, cancel
pending work and revoke sessions. Disabling retains passkeys. When Ruru
relaunches, it resumes an enabled listener at the saved address and port.
Sessions, invitations and pending registrations expire on exit. If the first
registration was interrupted, choose **Continue Setup → New invitation**
in **Settings → WebUI** on the Mac.
A missing previously enrolled store still requires explicit host recovery.

## Roll out controls

New installations, host passkey resets and direct changes to another
management hostname start in **Read only**. Owner passkey and session management
remain available. The Mac’s WebUI pane controls which Ruru operations
a signed-in browser can perform. Choose **Only** the test service first, then
**Services and monitoring**, then **Full management**. To create the first
service, use Services and monitoring. Full management is needed to manage
routes and host settings. SSH equivalents are shown below. Substitute an
existing cluster identifier for swiftbot. Select the level you need.

```sh
swift Scripts/ruructl.swift scope read
swift Scripts/ruructl.swift scope service swiftbot
swift Scripts/ruructl.swift scope monitoring
swift Scripts/ruructl.swift scope full
```

## Operations

The [browser console guide](WEB_UI_OPERATIONS.md) explains the health summary,
grant and readiness labels, freshness limits and recent history. When browser
controls are limited, the header shows the Mac's access setting. Select it
to review permissions in Remote Access. Full management has no header badge.
Choose System, Light or Dark on sign-in or in Settings.

- **Services** opens a single service directly or lists the available services.
  Select the service name to switch services or add another. Invite SwiftBot for Create & Pair, or use Pair a Mac to join an
  existing service. Review the proposed installation, transfer verification
  digits and scope before approval. New or rotated secrets appear once.
- **Recovery readiness** opens from each protection badge. Review standby
  eligibility and the separate active application report. Recovery history
  distinguishes manual requests and ownership from application recovery.
- **Edit priority** manages eligible installations, failover exclusions, lease
  sessions, migration from shared access and resource sharing. Selection
  requires individual pairing, session leases and compatible reports.
  Automatic return is independent per service.
- **Stop Service** persists the stopped policy across installations. An
  outstanding grant can last five minutes. Start is explicit. A switch
  requests a handover. Check the observed grant and readiness before
  assuming a transfer succeeded. The browser cannot force expiry.
- **Remote Access** distinguishes management from client Internet Access.
  Pausing the client listener interrupts renewals and the client connector.
  It does not stop the management listener. Leave the menu bar app running.
- **Monitors** supports permitted numeric public IPv4 targets and inbound
  heartbeats. Use Bonjour for selected private IPv4 TCP services. Checks run
  from the Ruru Mac. UniFi presence uses the vendor API and cannot establish
  reachability of a private application at another site. Hostnames, custom
  paths, arbitrary ports and other local checks require native review.
- **Plan maintenance** in Monitors mutes new notifications for one check
  under Full management with a fresh passkey. Use UTC for scheduled starts.
  Failover eligibility and lease state are unaffected. See the
  [resilience guide](RESILIENCE.md) for limits and delivery timing.
- **Incidents** acknowledges a problem without declaring recovery. **Activity**
  separates administrator commands, service events and alert history. Refresh after a
  lost response and inspect the actual state before retrying. A recorded
  request without an outcome is uncertain, including after a process exit.
- **Notifications** can include a link to Incidents in Discord and ntfy
  messages. This is off by default. Enabling it discloses the management
  hostname to the provider and every recipient. The link carries no incident
  details or authentication material. Following it requires a signed-in
  session. Review this choice when moving to a new hostname.
- **Storage** can download diagnostics, snapshot and export a backup. Protect
  backup files as sensitive operational metadata. The browser refuses exports
  with potentially sensitive monitor paths or queries. Validate the exact
  archive in the restoring session, pause the listener and stop competing
  authorities. Select the same file within five minutes and verify again.
  Browser uploads are bounded to 8 MB. Review network settings locally when
  the archive is incompatible. Restore keeps owner credentials outside the
  archive and leaves the listener stopped. Check credentials and quarantine
  before explicitly resuming. Never delete damaged storage to force startup.
- macOS may require local approval for Login Items, notifications, Local
  Network, Keychain or Sparkle. Browser update checks use the existing
  updater. Unattended installation, arbitrary command execution and remote
  permanent Quit are unavailable.

## Recovery and rollback

**Lost device.** Sign in with the tested backup, end affected sessions and
remove the lost credential. Removal revokes access for every copy of that
synced credential. Add and test another backup.

**All keys lost or unreadable.** Check the owner account and unlock Keychain
first. For intentional recovery use Reset Passkeys on the host or
`swift Scripts/ruructl.swift reset manage.example.net 38991` and confirm.
This resets all administrator accounts and passkeys for that hostname and ends console sessions.
Enrol again. Service identities and leases are separate.

**Move to a new hostname.** Stage an unused name and port in Remote Access.
Keep the existing route, configure a second HTTPS proxy mapping and enter the
new invitation there. Approve matching digits from the old authenticated
address. Sign in at the new origin and explicitly confirm the switch there.
Without confirmation, the trial expires after ten minutes and the original
listener remains active. After a move, enrol a new backup, reinvite admins, retire the old
proxy mapping and protect the previous hostname. Old host-specific Keychain
entries are retained for explicit host rollback. If the route is broken,
restore its proxy configuration and use the host command to re-enable the
known hostname and port.

**App or Mac offline.** From a trusted session check `pgrep -x Ruru`. If
the app is absent and the correct GUI user is logged in with Keychain
available, use `open -a Ruru` once, verify one process, then check status
and the browser. Never start a competing authority. A locked login session,
unavailable network, loss of power or OS approval may require independent
host access. No browser can recover an unreachable host.
