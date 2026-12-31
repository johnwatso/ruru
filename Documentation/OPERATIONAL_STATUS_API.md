# Operational status API (v1)

Operational status is an application-neutral, observational capability. It
reports whether a node considers its local work ready, synchronising, outdated,
degraded, or unknown. It is separate from leases, participant presence,
Preferred Primary, and authority readiness: a report cannot grant ownership,
change a term, or cause a promotion.

Discover `operationalStatus` through authenticated `GET /v1/service` before
using it. Older Ruru instances return no such capability and must be left
compatible.

`POST /v1/operational-status/report` requires the service bearer token:

```json
{"version":1,"clusterID":"example-service","nodeID":"stable-node-id","state":"degraded","components":[{"namespace":"example","id":"sync","state":"degraded","reasonCode":"peer_unreachable"}]}
```

States are `ready`, `synchronizing`, `outdated`, `degraded`, and `unknown`. A
report has at most 16 components; a service has at most 32 reported nodes.
Component namespace, ID, and reason code are bounded ASCII machine codes, so
applications must not send free-form logs, paths, URLs, credentials, or user
data. Fresh reports last 45 seconds and observations are discarded after 10
minutes, on authority restart, or when the service credential changes.

A fresh `unknown` state explicitly reports uncertainty. Ruru attributes that
state to the application. Once the report expires, any unavailability finding
comes from Ruru's freshness check. Neither observation grants permission.

A node token may report only for its own `nodeID`. Since 0.2.1 the shared
service token may not report for a node that has its own node token. Both get
`403 {"error":"forbidden_node"}`; earlier versions answered `400
invalid_request` for a node token naming another node.

## Optional application diagnostics v1

A paired app can enrich its existing readiness report after discovering
`applicationDiagnostics` and `operationalStatus` through authenticated
`GET /v1/service`. Older authorities and shared-token clients keep using the
original report. No additional request, public endpoint or website is needed.

```json
{
  "version": 1, "clusterID": "jobs", "nodeID": "worker-2",
  "state": "degraded",
  "components": [
    {"namespace":"app.jobs", "id":"queue", "state":"degraded", "reasonCode":"queue_backlog"},
    {"namespace":"app.jobs", "id":"storage", "state":"ready"}
  ],
  "diagnostics": {
    "version": 1, "app": {"id":"app.jobs", "name":"Job Worker"},
    "labels": [
      {"id":"queue", "name":"Job queue", "dependency":false},
      {"id":"storage", "name":"Archive storage", "dependency":true}
    ],
    "metrics": [{"id":"queued", "name":"Queued jobs", "value":42, "unit":"count"}]
  }
}
```

- The **entire request** must fit 4,096 UTF-8 bytes. The response remains the
  v1 acknowledgement of the base report. Oversize bodies are refused.
- The optional object needs version 1, an app ID and name, a label for each
  component, and a metrics list. Lists may be empty. The optional app
  `reasonCode` belongs inside `diagnostics`. The existing report is the only
  source of state. Ruru formats concise summaries locally from safe machine
  codes and falls back to the reported state.
- App, component and metric IDs and reason codes use 1–48 lower-case ASCII
  letters, digits, dots, underscores or hyphens. Each component namespace
  equals the app ID. Labels match component IDs exactly and include a
  `dependency` boolean. Each list has unique IDs. A reported dependency
  describes the app's view of that component. It cannot link a monitor,
  identify another service or establish a cause.
- Use short static names of 1–48 characters and at most 96 UTF-8 bytes.
  Use up to six words separated by single spaces or hyphens, each up to
  24 letters or digits. An ASCII label without spaces must be under 32
  bytes even if hyphenated. Avoid credential terms and opaque identifiers.
  Only codes under 32 bytes consisting of short words with ASCII letters,
  hyphens and underscores are considered for display.
  Use up to eight finite metrics of magnitude at most one trillion. Omit
  units or use `count`, `ms`, `s`, `%`, `bytes`, `MiB` or `requests/s`.
- Only the current matching individual credential may supply this metadata.
  An unsupported, invalid or absent diagnostics object clears previous
  metadata on a valid report. Ordinary authentication, node scope and base
  validation still apply. Replacing or revoking the individual credential
  clears its diagnostic metadata. The acknowledgement does not promise that
  every optional field was accepted.
- Ruru records receipt time and uses the same 45-second freshness and
  10-minute retention as readiness. A stale observation describes the past.
  Current status is unknown until a fresh report arrives. A fresh explicit
  `unknown` is distinct from missing evidence.
- These fields are for the selected service's signed-in detail view.
  They are held in memory, excluded from lease selection, incident policy,
  history and exports, and never sent back to other clients. Use only
  non-sensitive labels, reason codes and aggregate values. Never include
  credentials, user data, network addresses, file paths, logs, URLs or markup.
  No validator can identify all secrets intentionally encoded as label text
  or numbers.
