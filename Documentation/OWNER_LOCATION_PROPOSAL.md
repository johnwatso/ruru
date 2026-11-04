# Owner location lookup proposal

Status: implementation in progress; not released or validated for deployment.
The first consumer is SwiftBot across separate WANs. Ruru coordinates location;
applications own their data, transfers and access decisions. No router port
forwarding should be required by the intended deployment.

## Existing behavior

`GET /v1/service` returns the current lease and its owner node ID. Participant
presence reports can include a credential-free HTTPS Web UI origin, expire after
45 seconds, and disappear on authority restart. There is no client-facing read
for presence. A catalogue location is not proof of current lease ownership.
Pairing can issue node-bound tokens, but the legacy service token is also still
accepted and can act as any node in its service.

## Proposed capability

Advertise an optional `ownerLocation` version 1 in service discovery. An
authenticated, service-scoped read returns the current lease owner node ID and
term, together with that node's fresh reported HTTPS origin and report age when
available. It returns an explicit no-owner state during an unowned lease or
authority recovery, and an owner-without-location state when its observation is
missing, stale, or has no origin. Never return a stale origin as a usable route.
Do not reveal other services' nodes or return credentials, paths, or application
data. Older servers remain usable; clients must detect the capability and show
location unavailable instead of falling back to a guessed LAN hostname.

The lease and presence stores are independently observed, so the response is a
time-limited hint, not an atomic lease or a grant. Recheck the owner/term before
returning when feasible, bound the location's freshness by both the remaining
report freshness and remaining lease lifetime, and document that ownership can
change immediately after any response. A new owner or changed term invalidates
cached location. The caller authenticates the endpoint and peer under its own
protocol before sending secrets or taking action; Ruru's reported URL and
self-reported role are not proof of reachability, peer identity, readiness or
permission. Authority or lookup failure must never enable promotion or extend a
lease. Keep lookup independent of the lease commit path and resource bounded.

## Adoption and verification

- Add the server capability, typed `RuruClient` API, wire documentation and
  real-server conformance tests together, preserving existing clients.
- Test owner/no owner, recovery, missing/stale/withdrawn report, changed owner
  or term during lookup, restart, cross-service access, node-bound and legacy
  credential behavior, malformed origins, and lease latency under lookup load.
- SwiftBot must independently enroll each Mac, verify the peer, and distinguish
  replication freshness, lease eligibility and return-path reachability.
- An HTTPS origin only works if a usable outbound tunnel or other route is
  provisioned. A future relay or overlay can satisfy the same connectivity
  requirement; lookup alone does not cross NAT or synchronize data.
- Validate real initial sync, failover and return on two separate WANs, including
  tunnel loss, stale location, changed ownership and lost handback acknowledgments.

## Wire contract (v1)

`GET /v1/participants/owner-location` uses the caller's service bearer token.
Response JSON contains `version`, `clusterID`, and `state`: `located`,
`ownerWithoutLocation`, `noOwner`, or `recovering`. Owner states include
`ownerNodeID` and `term`. Located responses include `origin`, `ageSeconds`,
`validForSeconds`, and `nodeBoundReport`. Missing locations include
`unavailableReason`: `noReport`, `stale`, or `noOrigin`; the latter two include
report age and token provenance. `nodeBoundReport` only describes the credential
used for the report, not independent peer authentication. A fresh no-origin
report does not prove the node or its tunnel is currently reachable.

Read lease, read the matching presence report, then re-read the lease; retry
once if the owner or term changes, and return 409 `owner_changed` if it remains
unstable. The reported validity is conservatively bounded by report freshness
and lease remaining time. The typed client supplies a monotonic deadline computed from request start;
other callers must subtract request transit time and discard expired results. Unsupported capabilities or 404 mean no
lookup support; 401 means invalid credentials; 429 `coordination_busy` means
retry later; 409 means retry after an owner change (typed client: `RuruOwnerLocationError.ownerChanged`); 503 means authority
unavailable. None changes the caller's lease decision.

A shared service token can overwrite a fresh node-bound report. The flag records
report-time provenance only; every returned peer still requires independent
authentication, and revocation or a newer report can change this observation.
