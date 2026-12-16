# Operating Ruru safely

Ruru is a single, durable lease authority. It is deliberately not a clustered
database: when it is unavailable, a guarded client may finish only the work
allowed by its last confirmed local lease deadline. A standby must not promote
itself while Ruru cannot be reached.

Use this runbook for the initial two-SwiftBot deployment and after changes to
the Ruru Mac, its network path, or Internet Access.

Deployment testing is underway; the operator reported it working well on
15 October 2026. Record exact builds, machines and completed scenarios in the
acceptance record below before treating that report as coverage of every drill.

The public service address serves client APIs and health checks. The 0.3.0
development build also has an opt-in [WebUI](REMOTE_ACCESS.md) with passkey
enrolment and recovery through the native console. It requires a separate
HTTPS address. Keep it disabled on the live authority during rehearsals.

## When SwiftBot reports Ruru unreachable

SwiftBot checks Ruru from its own Mac. Its Overview and SwiftMesh views flag an
unreachable authority, and Activity records outage/recovery transitions. The
WebUI Overview and backup-node status page also show this condition. These are
local observations: a failed check can mean a failed Mac, tunnel, WAN path or
just that SwiftBot's own network is unavailable. A reachable recovering Ruru is
shown separately from an unreachable one.

Check the Ruru Mac, its network and Internet Access first. A current owner may
continue only until its local lease deadline; a standby cannot acquire while
Ruru is unavailable. A green health check never grants ownership. These flags
do not send Discord messages or bypass standby output restrictions. They need
SwiftBot to be running and reachable; independent external monitoring is still
needed to detect loss of both applications or their shared network path.

## Unexpected memory growth

An 8 GB Ruru process is an investigation trigger on the 16 GB test Mac. The
DuckDB budgets (128 MB for leases and 32 MB for alerts) do not cap total process
memory. The diagnostic reports from build `2026101617` contain no memory or
process-age measurements, so they cannot identify an allocation leak.

Before restarting a large process, select **Ruru** in Activity Monitor and
record its Memory and Compressed Memory, then use **Sample Process** and save
the sample. Record the app build, approximate time since launch, selected page,
and whether memory continues to rise with the console window closed. Distinguish
Ruru from the separate Cloudflare helper. Samples help identify active work;
allocation profiling may still be needed to locate retained memory.

Export a Ruru diagnostic report while memory is high. Updated builds include
resident bytes, physical footprint (including compressed memory charged to the
process) and process age. Take a second report later to compare growth. Review
Activity Monitor samples separately before sharing them: they are system
reports and do not use Ruru's redaction rules. If a restart is needed to relieve
pressure, quit normally and allow restart quarantine before expecting new grants.
Never delete the authority database or its safety markers to reduce RAM use.

## Recovering from a backup

1. Stop the previous authority and affected servers. Preserve the damaged or
   current database, safety markers and available diagnostic reports.
2. In Settings → Backup, choose Restore and review the file's date, included
   ownership data and settings. Credentials, alert incidents and alert history
   are not portable; alert rules are included with settings.
3. If newer authority data was lost, reconcile the participants' latest durable
   terms and any protected resource's fence before restarting. A fixed term
   margin cannot reconstruct an arbitrarily newer lost authority.
4. Restore explicitly. Ruru archives current storage and opens the restored
   authority without restoring any owner. A restored ownership snapshot starts
   a 300-second quarantine when its database is reopened; waiting in the stopped
   state counts toward it. A settings-only restore does not create that new
   quarantine.
5. Review services, Internet Access and alert destinations. On a new Mac, set
   up credentials and pair servers again. Start Ruru and allow any remaining
   quarantine to finish before expecting acquisitions.

An unverified incident after restart is unresolved, not healthy. Use its Review
action to inspect the target or service. Fresh evidence must verify or recover
it; deleting a rule archives it without establishing recovery.

## Steady-state checklist

- Run one independent Ruru Mac, not a second unreplicated Ruru instance.
- Every participating client uses the exact same public HTTPS authority
  endpoint and cluster ID. Do not use `localhost` on one client and the public
  hostname on another: their Ruru fingerprints would differ.
- Pair every server so it has its own node token, and give each server its
  own node ID. Never copy a server's configuration, Keychain or disk image to
  another Mac without changing its node ID and re-pairing it.
- The shared service token can act as any server that is **not** paired
  (since 0.2.1 it is refused, `403 forbidden_node`, for paired node IDs).
  Once every server is paired, turn off **Accept the shared service token** in
  Edit Service. If the shared token may have leaked, rotate it with **No grace
  (key leaked)**: a grace period would let the leaked copy collect the new key.
- Once every server runs a session-capable client (RuruClient 0.2.1 or
  SwiftBot with the matching release), turn on **Require lease sessions** in
  Edit Service. Edit Service lists servers still seen using the older
  protocol. See [Lease references](LEASE_REFERENCES.md#lease-sessions).
- Keep Ruru's local listener on loopback. Cloudflare Tunnel supplies public
  HTTPS; do not add router port forwarding.
- Put the Ruru Mac **and its internet path** (router/ONT/switch as applicable)
  on UPS power. A UPS avoids a process restart and therefore avoids restart
  quarantine; it is not a replacement for an outage drill.
- Use Ruru's Backup controls to create and verify backups. Never copy an older
  authority database back over a live or newer one. Do not remove the
  initialization marker, database locks, or authority archives to "fix" an
  outage.
- Keep bearer tokens in Keychain and out of terminal history, screenshots,
  exported diagnostics and runbook notes.

## Before the drill

Run the drill against a non-production Discord channel or another harmless
guarded side effect. Arrange a visible marker that only the active SwiftBot can
produce, and record timestamps from both clients and Ruru. Do not use the drill
to change service tokens, terms, database files, Cloudflare DNS, or pairing.

Confirm first:

1. Ruru reports **Running** and its public `GET /health` returns HTTP 200 with
   `{"ready":true}`.
2. Both SwiftBots use the same Ruru address and each can authenticate to the
   configured service.
3. Exactly one SwiftBot is emitting the guarded marker; the other is passive.
4. The configured lease duration is known. The intended SwiftBot deployment
   uses five minutes (300 seconds).

## Failure drill

### 1. Tunnel or WAN loss and return

Temporarily pause Internet Access in Ruru or interrupt the Ruru Mac's WAN path.
Do not stop the authority process.

- The local authority remains running; Internet Access becomes unavailable or
  reconnecting. This is a transport condition, not proof that a lease changed.
- The current owner may continue only until its **own local monotonic lease
  deadline**. It retries renewal; it must stop guarded work if it cannot renew
  in time.
- The standby remains passive. It does not self-promote merely because Ruru is
  unreachable.
- Restore the path or resume Internet Access. Verify Cloudflare reconnects and
  public `/health` is reachable again. Verify normal renewal/acquisition
  resumes without changing database files or re-pairing clients.

### 2. Ruru restart and recovery quarantine

Restart Ruru deliberately from its normal app lifecycle. Do not kill or remove
the database to shorten the wait.

- During recovery, public `/health` returns HTTP 503 with `{"ready":false}`.
- On a quarantined service, otherwise eligible new acquisitions and legacy
  renewals return `authority_recovering`. Only the recorded session can
  prove its identity and renew or release the outstanding term. A successful resume can end
  that service's quarantine early without advancing the term.
- Otherwise each affected service waits the full recorded duration of its
  longest outstanding grant. An owner without a confirmed renewal stops
  at its own deadline, even if Ruru is still recovering.
- Verify that only one client emits the guarded marker. A new acquisition
  must advance the term. Record same-session resumes separately.

### 3. Owner loss and takeover

With Ruru reachable, stop the active SwiftBot's guarded work using its normal
shutdown path. Observe that the standby waits for release or expiry, then
acquires through Ruru. Verify one marker producer throughout; a handover gap is
acceptable, two simultaneous producers are not.

## Acceptance record

Record the Ruru version, client versions, configured lease length, the event
timestamps, and whether each expected result occurred. Record only non-secret
identifiers. Treat any duplicate guarded output, term regression, renewal by a
different or expired session, or automatic promotion while Ruru is unreachable
as a safety failure. Stop the drill and preserve logs and storage for diagnosis.

## What not to automate

Ruru does not manage router power, UPS settings, Cloudflare account recovery,
or a second authority. Do not build automatic database restoration, forced
promotion, or authority restart into a health check. Those actions can defeat
the fencing and restart-quarantine guarantees that make failover safe.
