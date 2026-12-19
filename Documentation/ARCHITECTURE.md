# Ruru architecture

This repository is independent from SwiftBot. It has nine Xcode targets,
including three isolated fault-testing targets.

| Target | Responsibility |
| --- | --- |
| `Ruru` | Sequoia-compatible SwiftUI app with a menu bar status item, native sidebar console, host settings, Keychain credentials, login control, and Internet Access setup. |
| `WitnessKit` | Actor-isolated lease authority, durable DuckDB store through the official Swift API, HTTP parser/router, bounded Network listener, Cloudflare API setup and connector supervision. No SwiftUI dependency. |
| `RuruAlerting` | UI-free alert rules, incidents, bounded delivery queues and a separate DuckDB history store. No WitnessKit dependency. |
| `WitnessKitTests` | Unhosted XCTest tests; isolated temporary databases and loopback sockets, no real Keychain or login items. |
| `RuruClientTests` | Isolated tests for the public Swift client package. |
| `WitnessStorageProbe` | Test-only native process used to verify recovery after SIGKILL; never shipped inside the app. |
| `ChaosAuthority` | Loopback authority process with a disposable database and Debug grant tracing. |
| `ChaosParticipant` | Separate RuruClient process that records ownership and simulated effects. |
| `ChaosTests` | Fault injection, storage tests, load generation and analysis in the RuruChaos scheme. |

The application owns the lease store for its whole lifetime, independently of
the status window. Listener pause/restart preserves the same authority epoch and
leases. Process restart creates a new monotonic epoch. Each service with
an outstanding grant waits for its full recorded duration before another
session can acquire it. During this wait only the exact session identified by
the high-water record can renew or release its existing term. Legacy clients
cannot resume. See [ownership and storage](STORAGE.md).

Every service is an equal entry in the settings' `services` list, with its own
cluster ID, Keychain token (`service-<id>`), lease length and display names.
There is no built-in service; `kind` (SwiftBot or Other app) is only a template
for the icon and pairing instructions, and SwiftBot keeps its own app icon.
`GET /v1/service` lets a client discover its service's capabilities, lease
length and current lease with its own token. It includes the serving Ruru app's
marketing version and build as optional diagnostic metadata; clients negotiate
compatibility from versioned capabilities, not the app release. `Clients/RuruClient` is the
reference Swift client; its conformance tests run against the real server.
Alerts (`RuruAlerts.swift`) watch each poll for services whose owner stops
renewing, failovers and authority problems, and deliver them to macOS
notifications, Discord and ntfy. Keychain holds the webhook and the full ntfy destination.
Failover/recovery embeds can link to the current owner's self-reported HTTPS
Web UI origin from a fresh participant report. Matching uses service and stable
node ID; display names never determine alert ownership. Addresses are ephemeral,
credential-free and unprobed, independently of resource catalogue opt-in.
Fresh UPS, battery and planned-session transitions are also edge-triggered;
their alert category is opt-in. A bounded DuckDB participant activity history
is separate from ownership history and is never an authority input.
The opt-in applicationConfirmation v1 report binds a workload acknowledgement
to a live paired lease session. The store reuses its existing owner validation
and writes one bounded participant event. This evidence is used exclusively
by history and activity. See [integration requirements](INTEGRATIONS.md#application-confirmation-v1).

The versioned operational-status capability is an additional bounded,
in-memory diagnostic channel. It uses authenticated node reports with stable
component codes, expires after restart, and is never an authority input.
Ruru records only readiness-state edges in its separate bounded activity
history: SwiftBot-reported ready/synchronising/outdated/degraded states are
labelled separately from Ruru-observed stale reports and failover-protection
changes. A previously ready standby becoming degraded or stale can alert the
operator even while the current owner remains healthy. Ruru confirms protection
only for managed running policy with automatic failover, current authority
evidence, a current lease owner and a different paired, ranked, non-excluded
candidate with fresh positive eligibility, standby role and application readiness.
The native and browser consoles and the existing poll detector use the same
sampled predicate. See [resilience](RESILIENCE.md) for check definitions,
monitor-only maintenance and recovery measurements. A promoted
standby cannot count itself. Losing the owner or starting without evidence
leaves protection unverified and any open incident unresolved.
Stale/unavailable readiness reports must remain unavailable
for a further 60 seconds of monotonic time before readiness or related failover-
protection notifications open. Fresh reports cancel this notification grace;
application-reported faults remain immediate. Raw freshness and node activity
history still record staleness immediately. These observations and delivery failures never affect
the lease route, term, output permission, or promotion decision.

## Monitoring and alerts

Ruru's capabilities are Guarding, Coordination, Monitoring, Alerts, Activity and
Internet Access. Monitoring and Alerts work with no guarded service configured and
are never a dependency of Guarding: they start independently of the lease
authority, use their own storage, and are never awaited by lease code.

Optional UniFi site checks use read-only Site Manager requests at fixed
HTTPS endpoints. They share one snapshot per API key for 45 seconds, cap
site discovery at five pages of 100 sites and limit each response to 512 KiB.
Each monitor selects a host and site pair. Only the selected IDs, location
and optional ISP names enter the configuration. Keys stay in Keychain.
Gateway availability, WAN latency and likely cellular use feed separate
conditions. See [site monitoring](MANAGED_SERVICES.md#unifi-site-health-and-cellular-alerts).

Producers (the monitor engine, ownership, readiness, participant and authority
detectors) publish application-neutral `AlertSignal`s: an *event* at a point in time, or the current
*condition* (active, clear, or inconclusive) with the kind of evidence behind it — an authoritative lease
record, Ruru's own observation, or an application's report. The `RuruAlerting`
framework decides what deserves a notification: rules choose a trigger, target,
threshold, destinations, recovery behaviour, cooldown, quiet hours and severity.
Conditions open one incident that is deduplicated, persisted, recovered by fresh
observations only, and announced on recovery only if it was announced when it opened.
After a restart, open incidents return *unverified* and stay open until fresh
evidence verifies or recovers them. Incidents closed without evidence (rule disabled or
removed, target removed or paused) are archived, which is not recovery.
Delivery uses a bounded per-destination dispatcher over the existing macOS, Discord and
ntfy senders. Rules are `alert-rules.json`; incidents, history and monitoring
rollups are `Alerts/alerts.duckdb`, a separate bounded DuckDB file that is set aside, never
deleted, if damaged. A failure in any of this cannot touch leases, terms, fencing or quarantine.

## Coordinator direction

Ruru's intended direction is a general service coordinator, with lease guarding
as its first implemented capability. Future development should preserve room
for application-neutral discovery, resource catalogues, routing, policy and work
coordination. SwiftBot recordings are an initial use case for this direction.
The extension boundaries and adoption stages are recorded in
[Coordination](COORDINATION.md). The first opt-in resource catalogue is implemented
in a separate in-memory Swift actor; authenticated discovery, reports and paged
reads are documented in [the v1 contract](COORDINATION_API.md). Operator policy
persists by stable service metadata ID. Observations expire monotonically and
start empty after process restart. No lease database schema or commit path is
changed. SwiftBot now has an opt-in client that reports recording-library endpoints
and combines their contents in its own Recordings view, independently of bot
leadership. All media stays on SwiftBot hosts; Ruru carries only the directory.
Paired clients can propose their own HTTPS origin through the generic enrollment
route. Bounded ephemeral requests appear under their service; only local operator
approval checkpoints and publishes an enabled allowlist. SwiftBot offers this
sharing choice during failover pairing using the existing Ruru credentials.
The catalogue does not replicate media or choose an owner. Managed services use
[separate selection and transfer mechanisms](MANAGED_SERVICES.md).

## v1 scope and feature gate

Ruru v1 is a safe, independent authority for a configured service and the
operator visibility needed to run that authority. Its product promise is that
Ruru decides which participant may perform guarded work; it does not perform
that work, host application data, or become a general automation platform.

The existing Monitoring and Alerts capabilities are retained as optional,
strictly non-authoritative operational visibility for a Ruru deployment. They
may observe configured targets and report conditions, but must remain
independently bounded and must never influence ownership, fencing, promotion,
routing, client output permission, or the lease store's availability. Their
current isolation is a reason to retain them, not a reason to grow a separate
operations product. Ruru does not offer a monitor-only setup path.

Until v1 deployment validation is complete, new runtime work is in scope only
when it does at least one of the following:

1. Strengthens lease safety, durability, recovery, service isolation or client
   compatibility.
2. Makes an already configured guarded service safer or more operable.
3. Is required by a concrete application integration and fits an existing,
   versioned capability boundary.
4. Closes a documented release-validation gap on the target Intel/Sequoia
   deployment.

The following remain out of scope for v1: additional monitor/probe types,
additional alert destinations, generic webhooks, email, scripts or automated
actions; workflow execution; routing or replication; managed work assignment;
authority replication; application data transfer; and automatic application or
server discovery. A proposed exception needs an explicit user need, resource
and failure bounds, a statement of why it cannot live in the participating app,
and safety validation before implementation.

The near-term priority is proof rather than feature expansion: a Release
universal build, execution on the Intel Mac mini, real notification and tunnel
failure behaviour, sleep/wake, a two-server failover drill, backup/restore,
and a bounded long-running resource check. Features already implemented are not
removed merely to make the source tree smaller; removal is justified only by a
demonstrated safety, maintenance, or operator-cost problem.

## Browser management

[Remote Access](REMOTE_ACCESS.md) is an opt-in feature of the menu bar
process. A separate Network.framework listener binds to 127.0.0.1 and
requires a dedicated HTTPS origin. Pausing client renewals leaves this
listener running. Management has no dispatch on the client port.

ConsoleAuthority owns passkey ceremonies, browser sessions, step-up
verification and upload staging. Only ConsoleHost can open first-owner
enrolment or reset credentials. Owner and admin invitations are single-use.
The server consumes the code when it creates a challenge. The challenge
expires after two minutes or at the invitation's ten-minute deadline,
whichever comes first. A verified registration persists the passkey before
returning success. A separate assertion opens a session. Address trials
still require confirmation on the old origin. One owner and up to seven administrators
can use independent WebAuthn handles on the same origin. Version 1 owner
credentials retain their handle, counters and key references. A successful
credential write upgrades the Keychain record to version 2. Each key must
then reference exactly one known account. Invalid records lock access.
Membership and address trials require the owner. The host sets a shared
control ceiling. A new hostname has an independent enrolment and Keychain entry.
The host can edit account display names without changing member IDs, handles
or privileges. An enabled listener resumes on launch, including before first
enrolment. Invitations and sessions stay in memory. A previously recorded
account with missing credentials still requires explicit host recovery.

The bounded ConsoleAudit journal shares 500 entries between the host and
management listeners. It records account and operation references, selected
local changes and observed ownership transfers. It lives in local preferences
outside the lease transaction path. See [Remote Access](REMOTE_ACCESS.md)
for enrolment, audit limits and notification migration.

The server renders escaped HTML from native observations. A bundled
browser bridge handles WebAuthn, form submission, download and refresh.
The app model validates and invokes the same authority, pairing and
monitoring operations used by SwiftUI. Browser requests never open DuckDB.
Browser assets and commands are private to Ruru. Reported participant
origins, RuruClient, and the lease and coordination protocols are unchanged.

## Wire compatibility

Routes are `/v1/lease/acquire`, `/v1/lease/renew`, `/v1/lease/release`.
The request has `clusterID`, `nodeID`, and an integer `term`. Updated SwiftBots
also include an optional `nodeName` for display. Older requests remain valid.
Success returns `ownerNodeID`, `term`, `expiresInSeconds`; release returns
`{"released":true}`. Errors return a machine-readable `error` with
400/401/403/409/503 status. JSON field names match SwiftBot's `MeshWitnessClient`.

`GET /v1/service` has its own stable discovery contract. Its optional
`authorityVersion` and `authorityBuild` fields track the serving Ruru app
release, while its `version` and individual capability versions govern wire
compatibility. A patch-level Ruru release therefore does not falsely advertise
a protocol break.

`POST /v1/service/policy` is a separate, read-only authenticated route for the
configured service's Preferred Primary and preference revision. It never
changes ownership and returns no credential/display-name data. Legacy lease
request/reply JSON is unchanged. See [the client contract](PRIMARY_PREFERENCE.md).

Bearer authorization uses a constant-time CryptoKit HMAC check. The listener admits only explicitly configured service clusters. Each service
has a separate Keychain bearer token, scoped to that cluster. It never accepts
arbitrary new clusters from requests. Participants within a service are trusted; this token is separate from mesh transport and
notification credentials. TLS is supplied by Cloudflare Tunnel when Internet Access is configured. An
existing external HTTPS route can also be used.

The TCP listener caps open connections at 72 and starts evicting untrusted
connections at 24. There are 16 trusted processing slots, at most six for
non-lease work. Coordination and relay each have a four-request limit.
Headers are bounded at 8 KiB. The default body limit is 4 KiB. Only a current
node credential on the encrypted relay route can use a 48 KiB JSON envelope.
The parser rejects duplicate headers, ambiguous lengths, chunked requests and
pipelining. The initial read deadline is two seconds and processing gets five.

Successful lease acquire and renewal requests with explicit HTTP keep-alive
can reserve one idle connection per identity, up to eight overall, for at most
15 seconds and 32 requests per socket. Reuse begins after the response finishes.
Each new request starts with an empty buffer and must authenticate against the
current router. Idle connections use no trusted processing slots. Unauthenticated
requests, errors, release and other routes close after one response.

## Durability and fencing

The DuckDB schema retains the original `leases` fields, with explicit BIGINT
terms and DOUBLE expiry values. Before granting a new term, the authority
durably records its upper bound and outstanding session in the
[high-water record](STORAGE.md). DuckDB commits the grant and its audit
event together. The write-ahead log supports crash recovery. Lost database
rows cannot lower the term floor. Current-epoch membership changes only
after commit so a failed write cannot make an old lease live.
The file lock is held even when the HTTP listener is stopped.
An initialization marker prevents recreating a missing database on later process
startup. Preserve it with the database; it is not a user-reset control.

No SQLite data migration is included. Existing SQLite files, sidecars or the old
initialization marker prevent creating fresh DuckDB terms. Replacing an old
authority requires the explicit **Set Up DuckDB** flow and client re-pairing.
The user confirms every client is stopped/unpaired and the old witness is retired.
Under both lifetime locks, replacement checkpoints new cluster IDs and tokens,
archives SQLite files, retires old binaries before moving data, then initializes
a new DuckDB authority. Existing/damaged DuckDB storage is never replaced.
Interrupted replacement fails closed. Fresh setup
persists both initialization intent and an older-app retirement marker before
database creation; interrupted setup fails closed. Existing startup validates
the complete schema and never creates missing tables. Both the old SQLite lock
path and the new DuckDB lock are held for the authority's lifetime.

The official `duckdb-swift` package is pinned to stable 1.1.3, rather than a
development tag. All application-owned code is Swift; dependency internals may
use other languages through Swift APIs. One persistent connection, two worker
threads, a 128 MB DuckDB memory budget, and disabled external access keep this
authority bounded. The budget is not a cap on total process memory. No SQLite
library or runtime extension is linked by the app.

The durable expiry marker remains intact during restart quarantine. Clearing it
before the wait completes would let a second restart skip the wait. Persisted
expiry values are never compared against the new process's clock as active leases.
Wall time is used only for human-readable audit timestamps.

Grant failure preserves the former term and owner. Term exhaustion, damaged or
missing storage, and witness recovery all fail closed. The database cannot be
safely reset or restored to an older snapshot under active clients.

## Bot display names

Ownership and fencing always use `nodeID` and `term`. A name cannot acquire a
lease, identify a preferred Primary, or authorize a different node. Accepted
requests may update their own name in a separate `node_names` table keyed by
cluster and node ID; the original lease schema is preserved. Names commit with
the accepted transaction, survive restarts, and are retained only while a lease
or one of the bounded audit events references that node. Failed requests cannot
change names; blank, oversized or multiline hints are ignored.

The app can override a bot's reported name with a local nickname in non-secret
settings. This works with existing SwiftBot versions that send only an ID.
Saving a nickname never stops the listener, connector or lease. Overview and
Activity use the same label; the full node ID is available in Bot Details.

## Operation on the older Mac

Deployment target 15.0 applies to the app, framework, and test target. Release is
universal (Intel and Apple silicon). All UI uses APIs available on Sequoia; no
macOS 26-only materials, AI, video processing, or bundled web framework is used.
The UI refreshes once per second; lease requests use small DuckDB transactions.
Resource reporting uses bounded batches and a separate actor with no I/O. Resource usage has not been benchmarked on the Mac mini.

The initial app uses a logged-in user session and optional `SMAppService.mainApp`
login registration. Ruru launches as a regular macOS application and keeps its
Dock icon and owl status item until quit. The menu bar scene observes open
incidents independently of the console. The app delegate restores the console
and handles shared menu actions. Closing the window leaves the service running.
The UI-free WitnessKit boundary leaves room for a standalone pre-login daemon
or crash-restarting helper without changing lease semantics.

The visible application name and product are Ruru. Bundle identifiers, Keychain
accounts, storage directory, HTTP protocol and tunnel naming identity remain
stable across the rebrand. The project, application target and scheme are named
`Ruru`; the repository folder and Icon Composer source are `ruru` and `ruru.icon`.

## Internet Access

The Cloudflare clients and connector supervision are adapted from SwiftBot's
implementation, with no source/project dependency on the bot repository. The
app creates a dedicated `ruru-<installation UUID>` tunnel.
Retries reuse only that identity; DNS conflicts fail before management writes.
The flow checks the API token, lists scoped zones (including pagination), checks
the hostname, creates/reuses the dedicated tunnel, checkpoints its ID and token,
sets the loopback ingress plus catch-all 404, and creates a proxied CNAME.

The app checkpoints tokens in Keychain and non-secret settings before publishing
DNS. Failed disk/Keychain writes prevent ingress publication. A failed later API
step leaves the saved setup paused and retryable; it does not delete or overwrite
other routes. API `success:false` is failure even with HTTP 200. The API token is
used only for provisioning; connector startup uses its own stored tunnel token.
It is passed through `TUNNEL_TOKEN`, never argv, configuration JSON or logs.

The supervisor bounds exit retries to five, handles network changes, buffers
fragmented registration lines, and tags process callbacks/retries by generation
so stopped connectors cannot reappear. Every 60 seconds it requests `/health`
with a random query and no-cache policy. Readiness JSON with 200/503 proves the
route works; three failures trigger a connector restart. A recovery 503 must not
restart the lease authority. Stop/quit cancels retries and terminates the helper.

The helper is a pinned universal resource with both upstream archive digests
verified. Application builds require no Homebrew, connector download, external
proxy, root access, or connector installation. Xcode resolves the pinned DuckDB
Swift package when it is not cached. Setup remains user initiated and the
listener stays on IPv4 loopback for managed access. No live tunnel, login item,
power setting or remote Mac was changed during development.

## Software updates

Ruru embeds Sparkle **2.9.5**, matching SwiftMiner, through its native Swift API.
The app owns one updater for its lifetime. Settings drafts expose Stable/Beta,
background prompts and automatic downloads, with Check for Updates also in the
application and menu bar menus. Background checks default on; automatic downloads
default off. Sparkle owns its scheduler and persisted update preferences; there
is no second polling timer. A separate Ruru preference selects the channel.

ShipHook owns release signing, publication and appcast items. The stable feed is
`https://johnwatso.github.io/ruru/appcast.xml`; beta uses `/ruru/beta/appcast.xml`.
`Website/` holds the public website and source feeds for publishing. The ShipHook
Ed25519 public key is configured in `SPARKLE_PUBLIC_ED_KEY`, using the same
publisher-supplied shared key as SwiftMiner and Squirrel. No private release
key or local signing pipeline is part of this repository.

Downloaded updates follow Sparkle's normal install-on-quit behavior. Ruru does
not copy SwiftMiner's mining-specific forced/scheduled restart policy. A requested
update relaunch waits for listener/connector shutdown, and ordinary termination
also awaits shutdown. Durable terms, lifetime locking and restart quarantine
remain owned by WitnessKit. Update checks do not restart the authority. Preview
mode never starts Sparkle, checks feeds or writes updater preferences.

## Native console

The native and browser consoles share one main-actor `WitnessAppModel`.
[`WitnessAppModel.swift`](../Sources/Ruru/WitnessAppModel.swift) owns the
listener, lease store, polling tasks and shutdown and recovery order.
The [AppModel directory](../Sources/Ruru/AppModel) groups operations by
feature. The app and the isolated WitnessKitTests target compile this same
directory. The credentials extension prepares listener and catalogue updates
without passing raw shared tokens to service editors. The alert extension
keeps delivery destinations and detector state local to each model.
Preview fixtures build display data separately and skip live startup.

NavigationSplitView provides a native resizable sidebar and toolbar.
Overview prioritises issues and service coverage. Services uses the same
ConsoleService evidence as the WebUI and keeps pairing, failover, lease
detail, resource sharing and activity scoped to the selected service.
Monitors includes location and Internet filters. Incidents and Activity
separate intervention from history. Remote Access separates client and
WebUI connections. Settings has General, Notifications, Updates, Backup
and WebUI panes. Preferences share the lifetime
app model/updater and apply each change immediately; saves are serialised and
failures restore the saved value. Each window saves only its own fields, preserving concurrent preference/connection edits. Settings → Backup
owns snapshots, export and the explicit restore described in STORAGE.md. Ruru follows the
system appearance. Ruru ignores the former `appearance` and `showInDock` keys
and drops them on the next save. The app menu (⌘,) and menu bar open the same
preferences window without changing console navigation. About Ruru (app menu
and menu bar) opens the standard About panel. Connection and API
credentials stay in sheets. Navigation identity follows the selected
page, while service lifetime remains owned by the app model.

All UI uses macOS 15 APIs; macOS 26-only glass effects/buttons are not used. The
console preserves lease fencing, Keychain accounts and Cloudflare provisioning.
Display metadata is isolated from lease identity as described above.
SwiftBot service rows and detail headers use locally bundled light/dark app
logos; other application kinds retain a generic icon.

Launch with `--preview-screenshots` for stable screenshot fixtures, including
Home Mac/Backup Mac ownership history and `https://guard.ruruapp.dev`. This flag
enables preview isolation for both the model and updater. Running/connected
status is simulated without opening storage, loading credentials, starting a
listener/connector, provisioning Cloudflare or registering login items.
Copied UI-test bundles can also set `RuruScreenshotPreview=true` in their plist
to preserve this isolation when UI tools relaunch without arguments. This key
is absent from normal generated app/Release configuration.

## Deployment preference

The intended SwiftBot deployment uses one Ruru authority on one server. The
operator prefers this simpler arrangement for a basic Discord bot; additional
Ruru servers or replicated authority infrastructure are outside the current
scope. The selected SwiftBot service lease length is five minutes (300 seconds),
configured through Guarding on the deployed authority, rather than changing the
default for every service.

The current Primary can continue within its last confirmed lease while Ruru is
unreachable. It stops guarded work when that permission expires; a Standby
cannot acquire ownership while Ruru is unavailable. A longer lease also delays
takeover after a Primary failure. After Ruru restarts, quarantine can delay a
different owner for a full lease. A client that cannot confirm a renewal must
still stop at its own deadline.

## Guarded services

SwiftBot is the initial service, preserving its existing cluster ID, bearer
Keychain account, saved server names and durable database. Additional SwiftBot
groups or other applications can be added in Guarding. A service has a stable
metadata ID, display name, application kind and unique protocol cluster ID. The
app admits up to 32 configured services on the same listener/database and tunnel;
there is no two-participant limit within a service. Each cluster has its own term
and owner. Credentials are stored only in Keychain, never in service metadata.

Adding a service persists its token and metadata before updating listener
admission. It does not restart the listener, tunnel, store or clock epoch, nor
change existing leases. Renaming a service/server is cosmetic. Settings drafts
preserve catalog updates. Additional service cluster IDs are fixed after setup;
removal revokes admission while retaining durable leases, terms and history.
Any service can be removed, and that state survives relaunch. An empty catalog serves health but admits no leases. Already granted
permission expires normally within the service's lease length. Re-adding the same cluster uses
a new token and the existing lease/term, preserving fencing. Inactive Keychain
items are retained but are not loaded/admitted. Removal works during a database
startup failure and never resets storage. Other services and the authority epoch
remain intact. Settings drafts cannot resurrect a removed service.

Activity snapshots include the existing database cluster column and all 256
retained transitions. Known servers combine successful ownership history with
authenticated presence reports in a separate bounded in-memory actor. Updated
clients report every 15 seconds even in standby. Contact is fresh for 45 seconds,
stale until 600 seconds, then discarded; restart clears it. Current ownership is
always derived from the lease, while reported roles remain self-reported. Old
clients without reports show unknown presence. The capability shares the four
metadata-request slots and preserves the lease schema, commit path and deadlines.
See [participant presence](INTEGRATIONS.md#participant-presence-v1). Configured
monitor checks operate independently of participant reports.
Other apps must implement the lease protocol and stop output before their local
monotonic permission expires; see [integrations](INTEGRATIONS.md).

Per-service Primary preferences are non-secret settings keyed by stable service
metadata ID. Selection/clearing checkpoints and synchronizes configuration
before updating the live router. The router publishes a validated immutable
policy alongside each admitted service credential; updating it preserves the
store, epoch, terms and live leases. Service removal deletes its preference and
revokes reads. New clusters from SQLite replacement start without preferences;
changing the initial service's cluster clears its preference. Settings drafts
preserve concurrent preference edits. Node IDs remain independent from names,
observed history and current ownership. Compatible clients implement failover
and coordinated return; the authority never forces a transfer.
