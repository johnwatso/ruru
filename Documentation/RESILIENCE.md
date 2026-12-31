# Ruru 2.2 operational guide

The [console guide](WEB_UI_OPERATIONS.md) covers the shell and dashboard. This guide describes the evidence available to a signed-in operator.

## Verify recovery readiness

Select the protection badge on Overview, a service, its topology or a node. On the Mac expand Recovery readiness in Services. The inspector reads a snapshot. It sends no probe, service command, grant request or synthetic failure. Select the service name to review the actual failover controls separately.

| Check | Evidence and response |
| --- | --- |
| Authority evidence | The local listener is running with a recent snapshot outside the service restart quarantine. Inspect the client route separately. |
| Managed selection | A running service policy exists. Legacy clients own their selection. Pair and migrate them before relying on managed recovery. |
| Current grant | A nonempty owner has remaining permission. Check the term and the observed remainder. The configured duration can change during a grant. |
| Active application | A fresh active role and a fresh, ready application report support this check. A failure here is independent of the standby's capabilities. |
| Application confirmation | The most recent retained workload confirmation must name the current service, owner and term. Its time records historical evidence only. A fresh readiness report is still required. |
| Standby target | Compares the number of verified automatic standbys with the operator’s configured minimum. The target changes monitoring only. |
| Automatic failover | The stored policy allows automatic selection. A ready standby can still be a manual destination when automatic failover is disabled. |
| Standby eligibility | A different, individually paired node is ranked, outside the policy exclusion list, has a positive authority candidate report, a fresh standby heartbeat and fresh ready application report. One such node suffices. |
| Candidate and application evidence | A fresh negative candidate is distinct from no current candidate. Missing evidence is unknown. A retained out-of-date heartbeat or application report is stale. Check client connectivity and the application's status. |

The native and browser views and the protection detector consume the same Mac-side service snapshot. The readiness assessment explains the existing conservative protection predicate. The authority still makes the selection and rechecks its own command preconditions. Readiness cannot verify a future checkpoint, execution safety, version agreement or application recovery. No separate compatibility or identity test is asserted. A stale management view hides the live assessment.

## Configure standby coverage

In Edit Service on the Mac or Manage in the browser, set **Minimum ready standbys** for a managed service. Zero is the default and disables this warning. Values from 1 to 31 require that many eligible automatic standbys. Automatic failover must be enabled. A service can have one usable standby and still miss a higher target.

The **Standby target unmet** rule warns after 105 seconds of continuous shortfall, including when the app starts with no previous standby. A polling gap over 30 seconds, a change of target, a pause, restart quarantine or loss of the current grant restarts the grace period. These interruptions cannot clear an existing incident. A current managed grant and enough fresh automatic standby evidence clear it. Disabling the target archives its incident. The rule is independent of the existing alert for loss of previously verified protection.

After revoking a server, review **Edit Priority**. Both editors preview the installations and exclusions that saving will remove. Revocation alone leaves the saved order intact. Reopen the editor after a change to the roster or policy. When no paired installations remain, pair one before saving a new order.

## Inspect client transport

Use **Test Connection** on the Mac or **Test route** in the authenticated console. Compare the timestamps for local storage, the listener and the public route. HTTP 200 with `ready: true` means the authority reported ready. HTTP 503 with `ready: false` proves the route responds. The local authority check distinguishes a missing file, failed write, storage confirmation at least 60 seconds old and pending restart quarantine. Storage faults take precedence over quarantine. A reachable management console does not test client access.

A helper has 90 seconds to register. After registration, Ruru checks public health every 60 seconds. Three consecutive route failures recycle the helper. A valid 503 keeps it running. Launch failures, registration timeouts, persistent route failures and early exits share five attempts with 2, 4, 8 and 16 seconds of backoff. Two consecutive successful route checks restore the retry budget. After exhaustion, review the last 32 supervisor transitions, correct the cause, then pause and resume Internet Access. The history is local to this run and excludes raw helper output.

Ruru records the helper’s executable path, process ID and start time in a private file. The next launch checks for an exact match and orphan status before signalling it. Unresolved ownership blocks another helper. Inspect the prior process and record before retrying. Never stop unrelated tunnels by process name. Connector retries do not restart the lease store.

## Protection changes and delivery

The existing approximately one-second Mac poll supplies the latest policy, owner, candidate and participant data. No new timer, network request or lease write is involved. Without a verified baseline, starting up with no standby does not generate a loss. The dashboard still identifies the missing coverage. A missing owner, unavailable authority or legacy selection cannot clear a protection incident. A fresh protected observation clears the condition. Losing one candidate while another qualifies preserves service protection.

After a verified baseline, explicitly turning off automatic selection, excluding a candidate or receiving a negative readiness report can cause immediate loss. Missing contact has 60 seconds of continuous monotonic grace. A fresh positive report cancels that timer. The optional protection rule delay adds 5 seconds to 24 hours after confirmation, or zero for immediate delivery. Grace affects notifications only. The existing bounded participant history records protection loss and restoration edges. Startup and periods without a current owner have no invented protection baseline.

Existing rules choose destinations, scopes, cooldowns, quiet hours, reminders and recovery notices. Use Settings on the Mac for per-service targeting. The optional escalation sends a single critical reminder to the same destinations after 60–86400 seconds from incident opening or reopening. It requires current active evidence, a prior notice, no acknowledgement, no flapping, elapsed cooldown, permission under the original severity's quiet hours and at least a minute since the last notification. It does not reclassify the incident. A stale or inconclusive report cannot trigger escalation. The normal rule reminder cadence resumes from the last notice. Delivery remains best effort. A crash between transmission and persistence cannot guarantee exactly-once external delivery.

## Inspect monitoring evidence

Overview lists at most five services and six checks, with higher priority given to issues and stable configuration order among ties. Select a service or monitor name for details. Hover or tap a strip, or focus it and use the arrow, Home and End keys. Each bar represents one observation. The text list remains available under Recent results.

A passed probe may still accompany a likely cellular connection, a verified open latency incident or an enhanced application status warning. Latency alerts use each rule's limit and confirmation threshold. Check history records the probe result separately. A failed attempt below the down threshold is degraded. The first conclusive success clears the down counter. Inconclusive checks confirm neither recovery nor failure. Paused targets keep past results. No observations means no coverage. Probe diagnostics exposed to the browser are limited to fixed failure categories and HTTP status codes. There is no interpolation or retrospective application status inferred for an old probe.

## Plan maintenance

Use Plan maintenance on a monitor or in the native monitor detail. The browser requires the Mac's Full management scope, confirmation and passkey verification. Choose a reason, a duration and an optional start. The browser accepts UTC. The Mac date picker uses its local zone. Dates persist as absolute instants and summaries identify the Mac zone. The start is inclusive and the end exclusive. A start may be up to 90 days away. The longest duration is seven days. Cancel early to resume the normal notification policy. The audit log identifies the operator and target. Reasons are selected from a fixed list.

Maintenance applies only to new notification decisions for that monitor, including reminders, recoveries and escalations. Already queued deliveries may still arrive. Checks, state changes, incident recording, service protection, lease timers, transfers and other targets continue. A muted opening can be announced after expiry with current evidence. A recovery without an opening notice generates no recovery message. An existing node exclusion in Edit priority changes failover eligibility and is a separate, disruptive operation.

## Application-confirmed recovery

In Services, expand Recovery history. An application can explicitly report the
first successful workload check for its current grant. The authority verifies
the current individual credential, service, owner, term, process instance and
session secret. A generic readiness report, standby role or new grant alone
cannot produce this event. Existing clients keep working without reporting it.

The Mac and browser display the confirmation as a historical event. They show
a transfer only when adjacent acquired terms identify different nodes in the
same service. Initial starts stay distinct. Grant-to-confirmation time measures
the difference between the authority's recorded acquisition and receipt of the
application report. It includes transport and scheduling. It omits missing,
negative or day-long intervals. Wall-clock changes can distort this estimate.
The report cannot establish user-visible uptime, downtime or what triggered a
handover. Applications define and perform their workload checks.

The existing per-service participant journal retains up to 256 entries and
stores only the node, service, display name, receipt time, event kind and term
for this event. Retries deduplicate in memory and against retained records after
restart. The authority never consults this history when making lease decisions.
Older builds with strict event allowlists may reject a portable backup containing
the new event kind. Restore with a build supporting applicationConfirmation.

## Evidence and retention

The operational detector skips paused and quarantined services. On resume it records at most one new baseline per participant. Alongside current reports it retains up to 32 recently missing nodes per service. The connection inspector shows current and peak tracked nodes and activity write failures during this run. A fresh `unknown` report is application evidence. Ruru records expired or missing evidence separately. Older builds with strict backup allowlists may reject a snapshot containing `operationalUnknown`.

- Recovery history merges up to 30 recent ownership and participant records with a local journal of up to 64 accepted handover requests across services. The journal is in memory. Restart discards it. The existing audit log, bounded authority events and incident store remain independent.
- The observed request interval runs from the local operator command to the first observed higher term held by the requested node within 60 seconds. The authority can separately report a failed target. A missed window is indeterminate. A request does not establish what caused a subsequent grant.
- A release-to-grant interval requires adjacent recorded ownership events in the same service, consecutive terms, increasing record IDs and a nonnegative wall-clock gap under one day. Clock changes can distort that observation. Neither metric measures restoration of application availability. Historical automatic versus manual causality, recovery success rate and application downtime need stable attempt IDs, a confirmed start of impairment and participating applications.
- The private management command route accepts planWindow and cancelWindow. Both use the existing session, CSRF, scope, replay and revision checks. No endpoint, client package change or background fetch was added.
- The atomic alert rules file has optional local monitor windows, one per monitor with a defensive cap of 128. Expired windows are pruned at startup and by the alert tick. Removed monitors are pruned during reconciliation. Windows are omitted from portable rule backups. The window is checked at decision time even on a failed prune. Wall-clock changes affect schedules, so keep the Mac clock synchronised.
- Rule escalation delay and incident escalation and held-notice markers use optional Codable fields. Older data decodes without migration. The alert database retains its existing schema, 2,000 history entries, 1,000 incident retention target, 180-day incident horizon and 90-day hourly rollups. No new per-check database writes.

## Related failures and future work

Incidents can point to other affected monitors at the same explicit location. The WebUI also flags [possible shared connectivity issues](MONITOR_EVIDENCE.md#possible-shared-connectivity-issues) when two or more explicitly linked services lose reports close to a qualifying Internet or UniFi transition. Review the contributing observations and recovery times separately. The grouping makes no causal claim. Every incident and notification remains independent. For future dependency-aware routing, add optional stable upstream monitor IDs with cycle, size and deletion validation. Require fresh verified upstream failures and explicit notification policy before combining notices. Keep all underlying checks and incident transitions visible. Any automatic suppression or service failover change needs a separate operational review.

## Independent route and workload observation

Run the one-shot Swift observer on a machine outside the two applications'
network and power domains. Supply the same HTTPS origins clients use. A third
optional origin checks the management listener independently. It is useful
to monitor the observer's own schedule through a separate notification route.

    swift Scripts/watch_service.swift https://authority.example https://bot.example https://console.example

The observer requests only the public health, liveness and optional management
landing pages. It has no bearer token, access to lease operations, follow-up
redirects or control actions. Use a local loopback HTTP origin for tests only.
A 200, 401 or 403 response from the console means only that a listener responded.
A login redirect is unverified. The authority can report not ready during
recovery or a storage interruption. SwiftBot must report a connected online
runtime and a recent observation, with no negative lease indication. A passive
response requires investigation if this is meant to be the active route.

Each invocation prints a small JSON result without addresses or page contents.
Exit 0 means the selected checks passed, 1 indicates unavailable or uncertain
evidence, and 2 indicates invalid arguments. A 30-second schedule with an
independent missing-heartbeat alarm after three missed samples is a reasonable
starting point. Treat a missing observer and correlated network loss as
unknown until confirmed from another location. Track alert acceptance
separately. Do not trigger a handover from this result. The check cannot
establish that a particular Discord command was handled.

## Reading an interruption

Start with the first failing service on Overview. In the Activity timeline
expand the authority decision, participant observation and linked alert.
The service filter links new alert history using stable service identifiers.
Older entries lacking a link remain on the unfiltered timeline. Match term,
node and UTC time against SwiftBot's local events. Clock offsets between
machines can affect apparent ordering. Use each system's elapsed durations
for intervals. A release followed by the same Mac acquiring a higher term
does not prove that another node served work or that Discord was unavailable.
A provider acceptance records a handoff to that provider. It cannot establish
that the operator received or read the notification.
