# RuruClient

`RuruClient` is the supported Swift Package Manager client for applications
that use a [Ruru](https://github.com/johnwatso/ruru) authority. It provides
lease fencing, one-time-code pairing, service capability discovery and
participant-presence reporting. It has no SwiftUI, Cloudflare, DuckDB or
Ruru-app dependency.

## Add the package

Add the repository as a package dependency and link the RuruClient product
to the target that performs guarded work. Version 0.4.0 adds optional
application confirmation.

```swift
.package(url: "https://github.com/johnwatso/ruru.git", exact: "0.4.0")
```

For local development as an external consumer, use
the Ruru repository root as the package path. Ruru's own Xcode project uses a
small nested manifest in this directory to avoid resolving the project as its
own package; external consumers must use the root manifest.

## Pair and report presence without becoming an owner

This example accepts a
join code. Supply the verification callback from the host UI and put the
returned configuration in Keychain. Reporting a standby does not start it.

```swift
import Foundation
import RuruClient

func join(endpoint: URL, code: String, installation: String,
          saveToKeychain: (RuruConfiguration) throws -> Void,
          show: @escaping @Sendable (String) async -> Void) async throws -> RuruConfiguration {
    let configuration = try await RuruPairing.request(
        endpoint: endpoint, code: code, nodeID: installation, verification: show)
    try saveToKeychain(configuration)
    let client = RuruLeaseClient(configuration: configuration)
    let service = try await client.describe()
    if service.supports("participantPresence") {
        try await client.reportPresence(role: .standby)
    }
    return configuration
}
```

Keep the approved configuration if the first presence request fails, then
retry the report with the same identity. For check-in only use
`try await RuruHeartbeat.checkIn(endpoint: endpoint, token: monitorToken)`.
Check-in tokens are per monitor.

For a managed service, supply `proposedService` only with a creation code.
Use a Keychain-backed random seed for `RuruTransferIdentity(seed:)` and
supply its `publicKey` as `transferKey` to enable encrypted state sync.
Compare the verification string before approving access. Feature-detect
`serviceControl` and `encryptedRelay` v1. Require a fresh, Running decision
selecting this installation from `reportCandidate(ready:)` before acquiring.
A nil decision means legacy policy. The following lease example assumes the
host handles readiness and selection when managed. Follow the
[managed lifecycle](../../Documentation/INTEGRATIONS.md) for
`planDeparture`, `relayDirectory`, `publish`, `receive`, `acknowledge`
and `cancelTransfer`. Drain all writers before releasing permission.

The v1 directory may advertise `chunkBytes` of 32768. The client negotiates
each direction independently and defaults to 2048 when the value is missing
or unknown. A sender and recipient can upgrade separately. Each transfer has
one outstanding request at a time. The maximum plaintext is 2 MiB minus 28
bytes. If publication fails, fetch a fresh directory and check the current
session before retrying. A receipt never extends a lease.

## Use it safely

Store the service token in Keychain, provide a stable node ID, and stop work
whenever `maintain` reports standby or unavailable. Every protected side effect
must also be fenced using `RuruLease.term` and must respect
`RuruLease.deadline`. When an operation has a known duration, reserve that
duration and scheduling overhead before starting it. For example, check
`ContinuousClock.now + operationBudget < lease.deadline` after leaving a queue.
Cancel pending work on expiry and check again immediately before committing
local changes. A receiver that checks only the highest term can accept late
work until it observes a newer term. A sender cannot recall work that an
external provider has already accepted.

For a short synchronous mutation, use `captured.commitIfCurrent(current) { ... }`
under the same actor or lock that installs and retires the current grant.
Always read the latest installed lease at the commit boundary. A missing,
expired, unbound, cancelled or superseded grant returns false. Even a valid
renewal cannot extend the budget of the captured operation. The helper has
no network or persistence side effects. It cannot undo a dispatched write
or prevent suspension inside the closure. Keep the mutation synchronous and
use a conditional write at the actual resource if it can enforce expiry.
This additive Swift API requires no wire change.

```swift
import RuruClient

let client = RuruLeaseClient(configuration: .init(
    endpoint: URL(string: "https://ruru.example.com")!,
    clusterID: "my-service",
    nodeID: stableNodeID,
    nodeName: "Primary Mac",
    token: tokenFromKeychain
))

let ownershipTask = Task {
    await client.maintain { state in
        switch state {
        case .owner(let lease):
            await worker.start(fencedBy: lease.term, until: lease.deadline)
        case .standby, .unavailable:
            await worker.stop()
        }
    }
}
```

Cancellation waits for the standby callback to finish stopping/draining work,
then releases the lease when it is still valid. This does not make an unfenced
side effect safe; read the [integration guide](../../Documentation/INTEGRATIONS.md)
before adopting the package.

### Transport and lease sessions (0.2.1)

- The client refuses to send the bearer token anywhere but HTTPS, or HTTP to
  this Mac's loopback address (`RuruError.transport("insecure_endpoint")`).
  It never follows redirects (`transport("redirect_refused")`), and its default
  `URLSession` is ephemeral, with no cache, cookies or credential storage.
  `RuruConfiguration`'s description, debug description and mirror redact the token.
- Each lease is a **session**: the client sends a random per-process
  `instanceID` (`RuruInstance.current`) and a fresh secret `leaseID` for each
  logical acquire. A retry after a lost response reuses the secret, so it
  recovers the same grant; renewals and release carry it from the `RuruLease`
  value, so they also work from another `RuruLeaseClient` in the same process.
  A definite refusal (409, 401, 403, 400) retires the secret. Against Ruru
  0.2.1 or later `RuruLease.isSessionBound` is true. Then:
  - a second process using the same node ID is refused while this one owns;
  - delayed releases or renewals from an earlier session cannot affect a newer one;
  - once this client starts releasing a term, it rejects pending or later grants
    for that term, even if the release response is lost. Stop and drain work
    before releasing. Previously returned lease values cannot be revoked in
    place. On credential rotation, drain the old client before transferring a
    still-live lease to its replacement. Keep one application generation across
    clients so an obsolete callback cannot reinstall a retired lease.
  - this session can resume through an authority restart.
- Older authorities ignore the extra fields, so this client works against
  0.2.0 unchanged (`isSessionBound` is false). An operator can require sessions
  per service once every client is upgraded; older clients then get
  `RuruError.forbidden("lease_session_required")`.
- Calling `acquire()` on a *new* client while another client in this process
  holds a live session gets `ownershipHeld`. Keep one client per connection,
  or renew the lease you already hold.

If your application persists its own highest accepted fencing term, call
`acquire(minimumTerm:)` after recovery. A grant below that floor is released
before the method throws `RuruError.ownershipLost`; a release transport failure
is returned instead because the client cannot know whether Ruru received it.

## Operational status

Applications can report bounded readiness checks after feature-detecting
`operationalStatus` from `describe()`. This is diagnostic data only: it cannot
grant, renew, release, or extend a lease. Use stable component IDs and bounded
reason codes, not logs, hostnames, paths, tokens, or free text.

```swift
if (try await client.describe()).supports("operationalStatus") {
    try await client.reportOperationalStatus(state: .degraded, components: [
        .init(namespace: "example", id: "sync", state: .degraded,
              reasonCode: "peer_unreachable")
    ])
}
```

### Optional application diagnostics

A paired client can use the same report to label checks and include aggregate
metrics. Discover support at setup and use the current individual credential.

```swift
let service = try await client.describe()
let status = RuruStatusDocument(
    app: .init(id: "app.jobs", name: "Job Worker"), state: .degraded,
    components: [.init(id: "queue", name: "Job queue", state: .degraded,
                       reasonCode: "queue_backlog"),
                 .init(id: "storage", name: "Archive storage", state: .ready)],
    metrics: [.init(id: "queued", name: "Queued jobs", value: 42, unit: "count")])
if service.supports("operationalStatus") {
    if service.supports("applicationDiagnostics") {
        try await client.reportOperationalStatus(document: status, dependencies: ["storage"])
    } else {
        try await client.reportOperationalStatus(state: status.state, components: status.components.map {
            .init(namespace: status.app.id, id: $0.id, state: $0.state, reasonCode: $0.reasonCode)
        })
    }
}
```

Use only static display labels, machine codes and non-sensitive aggregates.
The SDK omits links, build, version and uptime. It rejects invalid labels,
unknown dependency IDs and reports over 4 KiB before sending. No HTTP status
endpoint is needed. [Review the limits](../../Documentation/OPERATIONAL_STATUS_API.md#optional-application-diagnostics-v1).

## Displaying standby evidence

Use the optional `standbyEvidence` on the result of `try await client.describe()`.
Check version 1 of the matching capability. Show `readyCount` alongside
`automaticFailover`. An absent field, an old server or a failed request means
unverified. Expire the display using a continuous clock measured from **before**
the request, after at most `validForSeconds` (maximum 30 seconds). Clear it when
switching services. This snapshot conveys no permission to start or write.
See [standby evidence](../../Documentation/INTEGRATIONS.md#standby-evidence-v1)
for checkpoint, policy and role requirements.

## Confirming application recovery

A paired active worker can acknowledge the first successful workload check for
each session-bound grant. Discover support during setup and keep using the
same client instance. After a successful check for the current term, call

```swift
if capabilities.supports("applicationConfirmation"), lease.isSessionBound, lease.isValid {
    try await client.confirmApplicationReady(for: lease)
}
```

Here `capabilities` is the result of `try await client.describe()`. Keep this
out of the `maintain` callback. Handle reporting errors independently from
your worker lifecycle. Retry only for the same valid term. Continue checking
your local deadline on every side effect. The authority records a historical
observation. It never prolongs a grant or starts a switch in response.

## Enhanced monitoring status

An app that Ruru only monitors can serve `RuruStatusDocument` at
`/.well-known/ruru` (no token, pairing or lease involved). Ruru discovers it
automatically when an operator adds an HTTP(S) monitor. `encoded()` validates
Ruru's limits; `response(exposure:requestHeaders:remoteAddress:)` also applies
an off / local-network / everywhere setting (`RuruStatusExposure`, which should
default to `.off`). See `Documentation/APP_STATUS.md` for other languages.

```swift
let body = try RuruStatusDocument(
    app: .init(id: "app.example", name: "Example", version: "1.2.0"),
    state: .ready,
    components: [.init(id: "database", name: "Database", state: .ready)],
    metrics: [.init(id: "queue", name: "Queued jobs", value: 4, unit: "count")]
).encoded() // serve with Content-Type: application/json and HTTP 200
```

## Credential rotation

`describe()` reports `credentialRotation` and `credentialRotationPending`.
`collectPendingCredential()` returns a new token only when Ruru reports the one
you used was replaced; `rotateCredential()` asks directly (a paired server
receives a freshly issued token, a shared-token holder can only collect what an
operator rotated). Save the returned token before using it, then build a new
client. The old token stays valid for the grace period in
`previousValidSeconds`, so a lost response can be retried. See
`Documentation/INTEGRATIONS.md`.

## Compatibility

The package follows semantic versioning. Patch releases preserve public API and
wire compatibility; minor releases may add source-compatible API; major
releases may break source compatibility. Ruru's lease routes and JSON contract
remain compatible as described in the integration guide and OpenAPI document.
`RuruServiceDescription.authorityVersion` and `.authorityBuild` identify the
serving Ruru app release for logs or support screens. They are optional so
clients remain compatible with older authorities, and they are not a substitute
for capability detection.

Every RuruClient change must keep its unit suite and Ruru's real-server client
conformance tests passing. A client release is tagged at the Ruru repository
root so consuming apps can use a normal SwiftPM version requirement.

### Owner location

Feature-detect `ownerLocation` v1 with `describe()`, then call `ownerLocation()`
to obtain a service-scoped, short-lived owner/location hint. Authenticate the
peer independently and check the monotonic `deadline` / `isUsable`;
a node-bound report only records which credential submitted it. Missing or
stale location never changes lease eligibility. See
[the wire contract](../../Documentation/OWNER_LOCATION_PROPOSAL.md).
