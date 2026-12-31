# Monitor evidence in the WebUI

Every check is available in **Monitors**. Use **Locations** to group checks by
their configured labels or **Internet** to inspect Internet and UniFi site
checks. A location label, matching hostname or similar service name never
establishes a relationship.

## Linking a check

In a service, open **Manage linked monitors**. Choose a check and **Link
monitor**, or choose a linked check and **Unlink monitor**. This requires
Full management and uses the existing authenticated, audited command path
with verification and a configuration revision check. Linking a check does
not run it, change notifications or enable any failover action.

The local configuration stores an optional `serviceMonitorLinks` map from
service ID to monitor ID to the date the link began. Existing configurations
start empty. Only existing IDs are valid, with up to 32 services and 32
checks. One check can support several services. Removing either resource
removes its links. Relinking starts a new observation window. The map is
part of the existing settings backup. Clients and the authority protocol
are unchanged.

## Possible shared connectivity issues

This is an advisory grouping of observations. The links are configured
facts. The shared cause is a possibility. Inspect each group for the source
check, observation times, affected services, individual node transitions
and any subsequent reports of readiness. The underlying incidents remain
independent and keep their existing notification and acknowledgement rules.

- Ruru looks at the past hour of retained evidence. An explicitly linked
  Internet or UniFi check must cross its configured failure threshold or
  change from its mapped primary ISP to likely cellular. Each transition
  counts once. A repeated cached UniFi reading contributes no second sample.
- At least two different linked services must have a paired node whose
  report changed from ready to unavailable. Detection times must be within
  60 seconds of one another and within two minutes of the check transition.
  Ruru uses its own observation times. A provider's five-minute WAN period
  is separate. Periods older than ten minutes at detection and primary
  sightings more than ten minutes before likely cellular are ineligible.
  Detection times cannot establish the actual order of failures.
- Only running services with current authority evidence and nodes outside
  policy maintenance qualify. Ruru skips paused, stale, unknown and
  maintenance checks and observations from before the link. Missing
  history can prevent grouping. No association is guessed.
- A later ready observation for the same node is evidence that readiness
  returned. A successful check after a down transition or a mapped primary
  ISP after likely cellular is recorded separately. None establishes
  application uptime, user impact or which WAN carried traffic.
- For each monitor, an interruption contributes to its nearest eligible
  transition. Ties go to the earlier transition. A group uses the largest
  set of distinct services in a qualifying minute, with the earliest tie.
  The three most recent groups appear in the WebUI. This display limit
  leaves the source events and independent incident history intact.

Grouping uses the existing in-memory snapshots. It never creates an
incident, changes delivery, acknowledges an alert, requests an extra
check, queries a database or affects a lease.

## Reading the history

Observation strips use sample order. Inspect a mark by tapping it or using
the arrow keys. A failed sample can precede the configured threshold.
Strips retain the typed application state for enhanced checks and the
mapped cellular indication for UniFi checks. Degraded and unknown
application readings can accompany a successful HTTP response. A
gap label appears when adjacent samples are more than two check intervals
plus the timeout apart, allowing five minutes per UniFi WAN sample.
Unknown observations and missing intervals both leave availability
unconfirmed. A maintenance marker preserves the observed result because
checks continue during planned work. Recent maintenance markers last only
as long as their in-memory observations. Provider paths are labelled
only from explicit mappings. Multiple positive WANs leave routing uncertain.

**Availability** reads the existing hourly summaries on demand for about
24 hours, 7 days and 30 days. The first hour can partly precede the window.
The counts show passed, failed and inconclusive observations. The hourly
store does not distinguish old maintenance checks or contain missed
intervals. Ruru cannot derive elapsed uptime, downtime or protection
coverage from these totals. An empty period can also mean the history
store is unavailable.
