# Operating one Ruru with two SwiftBots

Development build · 16 December 2026 · [Implementation and acceptance plan](RURU_SWIFTBOT_PLAN.md)

**Use a disposable service for rehearsal.** Leave a single SwiftBot in Standalone if
it runs on only one Mac. A managed service has one durable Running or Stopped
setting and one authority. Ruru may run separately from both instances.
A service invitation allows an installation to receive sensitive bot data.
Approve only a Mac you trust to run that bot.

## Before connecting the Macs

- Keep Ruru and SwiftBot in sibling directories named `ruru` and `SwiftBot`.
  SwiftBot currently builds against the local RuruClient changes. Before shipping,
  publish a tested immutable revision, replace the local development dependency
  in SwiftBot's project.yml, regenerate and test a clean checkout.
- Use a compatible Ruru host at IVC and **two Apple silicon Macs running macOS
  26 or later** for the current SwiftBot target. The audited Intel Mini on
  macOS 15.8 cannot run the current SwiftBot target. A compatible IVC Mac could
  host both applications, but losing that Mac would lose the standby and Ruru.
- Both bots need outbound access to the same reachable HTTPS Ruru address.
  An IVC LAN IP alone will not work from AKL. Use a trusted certificate and
  pass through the client API including pairing, status, lease and relay calls.
  There is no requirement to expose either bot or route between the two LANs.
  No public route, VPN or tunnel is provisioned by these changes.
- For migration, save an authority backup and independent bot backups. Record
  service IDs, terms, installation IDs, versions, permissions and current owner.
  Stop and drain legacy writers before letting a managed instance start. Keep
  old workers paused until you have decided their role. Never run both election
  mechanisms for the same bot.

## Set up AKL first

1. Configure and verify the bot on AKL. In Ruru open **Services → Invite SwiftBot**.
   If a single service opened directly, use **All Services** first.
2. Open **Manage with Ruru** or Ruru preferences on AKL. Choose **Create Service**,
   enter a name, paste the address and one-time code, and request pairing.
3. Match the eight verification digits on both screens, including the Mac's
   identity and the permission to sync credentials. Choose **Create & Pair**.
   AKL becomes the initial data source. Confirm it acquires a grant before
   proceeding. Use a fresh invitation if approval expires.
4. In that service choose **Pair Another Server** and create a new code. On IVC
   choose **Join Service**. Confirm replacement of shared settings and credentials.
   Verify and approve that Mac individually. Keep it passive until its verified
   revision and readiness appear. Check the active Mac if sync is waiting.
5. Put AKL first in the service's priority list. Automatic failover defaults on
   and automatic return defaults off. Test **Switch here** with a ready Mac.
   A missing owner, unverified import or absent ready alternative needs investigation.

## What happens during an interruption

| Action | Result |
| --- | --- |
| Stop Service | Ruru persists Stopped and refuses new grants and renewals. A disconnected owner can keep running until its current local deadline. Wait for Stopping to clear. Only Start Service reverses this. |
| Stop Ruru | All services lose renewal access. Desired settings remain intact. There is no second authority or election among bots. |
| Quit the active SwiftBot | It asks Ruru for a successor, drains writes and tries a final encrypted checkpoint. A failed confirmation leaves the old grant to expire. The service remains Running. |
| Unexpected loss of AKL | IVC must have a verified checkpoint for the relevant term. It must wait for release or expiry, selection and its own grant. Changes made since the last verified checkpoint can be lost. |
| AKL returns | It rejoins passively. Automatic return requires 60 seconds of sustained readiness and a 10-minute hold after a grant. A failed transfer delays automatic retry. |
| Ruru or the WAN goes offline | No replacement can be authorised. The active bot pauses at its local deadline. Ruru cannot send alerts during a full outage. On restart allow for lease quarantine. |
| Manual switch fails | Check Incidents, the destination's sync state and Activity. The previous owner can resume only while still authorised. Never start an independent copy as a workaround. |

The SwiftBot template still defaults to a **300-second grant**. A crash shortly
after renewal can cost about five minutes plus selection and startup. Selection
uses a 45-second readiness window and a 20-second opportunity to acquire. A
transfer reservation lasts 60 seconds. None of these timers measures Discord
reconnection time. Shorten grants only after measuring renewals over the actual WAN.

## Data and recovery limits

The active bot publishes a validated configuration snapshot with automation
files, cooldowns and execution state, plus paged conversation history, recent
command and voice entries and wiki data. Discord, game provider and automation
webhook credentials travel encrypted for the approved recipient. Ruru stores
public transfer keys and holds ciphertext in memory. Ruru credentials, private
installation keys, browser authentication secrets, host routes and recording
media remain local. Revoke a lost installation and rotate any bot secrets it
already received. Revocation cannot erase another Mac's local data.

The relay currently shares the HTTP listener with separate admission limits
and an in-memory queue. Each sealed checkpoint is limited to 2 MiB, sent in
32 KiB chunks when negotiated and 2 KiB chunks with older peers. The queue allows up to 128 recipient slots and 8 MiB of pending
data. Slots expire after three minutes of inactivity and may disappear on
restart or reconfiguration. Interrupted transfers can require a fresh snapshot.
A managed switch or Quit allows up to 45 seconds for the final send and
confirmation. An earlier loss of permission still stops work. Confirm the
standby has caught up before switching. If confirmation fails, check the
connection and current owner before retrying. History is paged in groups of 100. Large configuration or wiki data can block
sync. A verified marker follows import. Configuration files, Keychain and
history do not commit as one transaction. Check for partial imports after a
failure. Keep affected instances passive and re-sync from the trusted owner.

If ownership is uncertain, stop the service, wait out outstanding grants, save
diagnostics without credentials and check the high-water record before restore.
Preserve the database, lock and recovery metadata. Reconcile service settings,
pairings, term and latest verified revision separately. Never enable an older
peer election while any managed writer could still run.

## Monitoring and alerts

- **Monitors** works without a guarded service. Choose the check and location.
  Test reachable addresses from the Ruru Mac. A heartbeat uses a separate
  per-monitor check-in credential. Two missed intervals make it overdue.
- **Discover → Find Devices** offers local Bonjour suggestions for web, SSH and SMB services.
  Only explicitly selected checks are saved. A location label never changes
  where a check runs.
- For AKL without a VPN, use public checks, outbound SwiftBot reports or a
  heartbeat. Optional UniFi discovery uses a console ID and a read-only key
  stored in Keychain. Select a site and individual clients. The connector
  uses the [site listing](https://developer.ui.com/network/v10.6.102/getsiteoverviewpage)
  and [connected clients](https://developer.ui.com/network/v10.6.106/getconnectedclientoverviewpage).
  Client presence cannot verify a private application. Incomplete or failed
  reads are inconclusive. Live connector compatibility is unverified.
- Review **Settings → Notifications** for destinations, quiet hours, reminders
  and legacy subscriptions. Defaults cover automatic failover and attention
  items. Successful manual transfers belong in Activity. Existing custom
  subscriptions that match the same event in one batch share delivery per destination. Different triggers or later reminder cycles can still generate extra messages. Acknowledge an incident to
  silence reminders. A fresh healthy observation resolves it.

### UniFi site health and cellular alerts

[Internet view](Audit/2026-12/unifi/sites.png) and [site settings](Audit/2026-12/unifi/edit.png) show sample data from offscreen SwiftUI previews.

1. In the Mac app, choose **Monitors → Discover → UniFi Site**. The Internet
   view also has a **UniFi Site** button. Use a [Site Manager API key](https://unifi.ui.com/settings/api-keys)
   with read access to the intended sites. Choose **List Sites** and select
   one site. The menu shows short host and site ID suffixes for duplicate names.
2. Set a location such as Auckland. If you know the two ISP names that UniFi
   reports, turn on **Report likely cellular use and return to primary**.
   Check the suggested primary ISP, especially if you're already on backup.
   Enter the cellular ISP exactly as UniFi reports it. Matching ignores case.
   Leave this option off if both connections have the same provider name.
3. Choose **Monitor Site**. Repeat for other sites. Open a site and choose
   **Edit** to change the provider mapping or replace its key. Each site
   monitor has a separate Keychain item. After moving a backup to a different
   Mac, reconnect each site here. The WebUI shows results and history.
   Enable **Show site problems on Overview** to include outages and open
   incidents for this site in the Overview attention list.

Ruru reads [Site Manager sites](https://developer.ui.com/site-manager/v1.0.0/listsites)
and [five-minute ISP metrics](https://developer.ui.com/site-manager/v1.0.0/getispmetrics)
once a minute by default. A check may reuse a snapshot for 45 seconds. The
time next to the ISP is UniFi’s sample time. Latency, loss and WAN uptime are
provider reports when available. Ruru’s success rate counts conclusive checks.
Three failed checks normally confirm a gateway or WAN outage. A missing site,
loss of API access or missing WAN data leaves the result unknown unless UniFi
explicitly reports all gateways offline.

The **Cellular backup** rule follows the monitoring notification preference
when first provisioned. A matching ISP produces a warning and orange history
bars while the site stays up. A fresh match for the primary ISP clears it.
Multiple WANs with uptime in the same interval, conflicting ISP names, unknown
providers and samples older than 15 minutes cannot confirm either transition.
The cloud API can lag, omit a backup link or miss a short switch. Check the
active WAN in UniFi before relying on the label. Neither a provider change nor
a site outage changes service ownership.

[Record the two-site rehearsal](Audit/2026-12/managed-preview/README.md#two-site-acceptance-record) before moving a live service.

## Native preview

These are offscreen SwiftUI renders with sample data. Values are illustrative.
The review covered visual layout. Keyboard, VoiceOver, modal flow and live
delivery still require interactive checks.

[Service controls](Audit/2026-12/managed-preview/Services-900-light.png) ·
[Incidents](Audit/2026-12/managed-preview/Incidents-900-dark.png) ·
[Monitors](Audit/2026-12/managed-preview/Monitors-900-light.png) ·
[Activity](Audit/2026-12/managed-preview/Activity-1305-dark.png)
