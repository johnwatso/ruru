# Ownership and storage

- `POST /v1/lease/acquire`, `/renew`, and `/release` use SwiftBot's existing JSON
  protocol and require `Authorization: Bearer …`.
- Only explicitly configured service clusters are admitted. Each has a separate
  bearer token, independent term, and one live owner. Cross-service credentials
  and unconfigured clusters are rejected.
- Only one live owner per service is granted. Each service has its own lease
  length (10–300 seconds, 30 by default), stored with every grant; SwiftBot
  renews every five seconds and applies an earlier local monotonic deadline.
  After a restart Ruru waits out the longest stored grant before granting again.
  Databases created before per-service lengths gain a `duration` column (30 s)
  on first open.
- Reducing a service's lease length never shortens permission already granted.
  Renewals retain the later of the outstanding deadline and the new deadline,
  including its persisted quarantine length. The shorter setting takes effect
  as earlier permission ages out, or after a clean release/new acquisition.
  This remains safe if the shortened renewal's response is lost.
- History keeps the last 256 events per service, so one busy service cannot
  evict another's.
- Ownership terms never decrease. Since 0.2.1 this rests on the **high-water
  record**, not on DuckDB (see below). Lost/corrupt storage fails closed; the
  app never silently resets an existing authority.
- After a process restart, a service whose last grant may still be outstanding
  is quarantined for that grant's longest possible remaining length; services
  with nothing outstanding are not. Repeated restarts do not skip that wait;
  earlier clock epochs are never treated as active leases. During quarantine
  only the recorded lease session may resume (see
  [Lease sessions](LEASE_REFERENCES.md#lease-sessions)). An instance lock
  prevents simultaneous authorities using the same database.

## High-water record (0.2.1)

DuckDB 1.1.3 does not `F_FULLFSYNC` on commit, so on macOS an acknowledged
commit can be lost on power failure (audit FO-02, measured). Ruru 0.2.1
therefore keeps `Authority/leases.highwater` beside the database: one small
file per authority, per service holding the highest term ever issued, whether a
grant may be outstanding, the longest such grant (`maxExpiresIn`) and the last
lease session (owner, instance, hash of its secret).

- It is written atomically (temporary file, `F_FULLFSYNC`, rename, directory
  sync) **before** any new term is acknowledged and before the DuckDB commit.
  If the write fails, nothing is granted and `/health` reports not ready.
  Renewals do not write it unless they lengthen the longest outstanding grant.
- The authority publishes in-memory expiry and session changes only after the
  DuckDB transaction commits. If a release rolls back, a successful write for
  another service still sees the original grant as outstanding until expiry.
- The file starts with a SHA-256 of its JSON body and carries a random
  lineage, also stamped into the database (`authority_meta`).
- Startup verifies the record **before opening the database** and refuses to
  start, leaving every file untouched, if the record is missing, damaged, from
  another authority (lineage mismatch), older than the database (a term in the
  database above the record's), or if the database was deleted while the
  record remained.
- First start of 0.2.1 on a 0.2.0 database writes a record with every term
  raised by 1,000,000 and every service treated as possibly owned for 300 s,
  because 0.2.0 could have lost acknowledged grants. Expect one quarantine of
  up to 5 minutes at that upgrade.
- Restore writes a new record with the restored, raised terms.
- Residual: rolling back **both** the database and the record together to an
  older consistent copy cannot be detected locally (audit R1). Never copy
  authority files back; use Restore.
- The last 256 ownership transitions are retained; renewals are not logged.
  Logs contain node IDs and terms, never bearer credentials or bot data.
- `GET /health` exposes only readiness, with 503 during recovery/storage failure.
  It is answered without the lease actor, from state that every durable write
  and a storage probe every 15 seconds keep current: files present, the last
  durable write succeeded, storage confirmed within 60 seconds, and no
  configured service still in quarantine.

Non-secret settings live in `~/Library/Application Support/Ruru/`; the live
`leases.duckdb`, its markers, locks and archives live in its `Authority/`
subfolder. The bearer token stays in Keychain. An initialization marker prevents
a missing database from silently becoming a fresh authority after restart.
Preserve it and the database's terms across updates. **Never copy an older
ownership database back into place**; it would reissue terms bots have seen.

## Backups

- `Authority/` is excluded from Time Machine, so a Time Machine or Migration
  Assistant restore cannot roll back terms. `authority-created`, beside the
  settings, is backed up: if it exists while `Authority/` has no initialized
  database, startup fails closed and points to Restore from Backup.
- While the authority is open, Ruru writes a daily secret-free lease snapshot
  (terms, last owners, history and reported names) to `Snapshots/`, keeping 14.
  Each snapshot includes the highest recorded term for every service in DuckDB
  or the high-water record. A service missing from the lease table gets an
  ownerless entry so its term and restore wait survive a move to another Mac.
  Snapshots are in Time Machine. Settings → Backup can also snapshot on demand.
- **Export** writes one JSON file: settings plus a fresh snapshot (or the newest
  file if the database is unavailable). It omits bearer tokens, Cloudflare
  credentials and the Cloudflare tunnel identity.
- **Restore** accepts an export or a bare snapshot. It stops the service, reads
  and checkpoints current terms through the live store, closes it, then takes
  both lifetime locks. It builds `leases.restoring.duckdb` beside the live file,
  moves the current database/WAL to `Authority/Restore Archives/<time>/` (copying
  the marker), and renames the rebuilt file into place. Every service's term is
  `max(backup, current) + 1,000,000`; leases are ownerless with a non-zero expiry,
  and the longest permitted length (300 s), because the previous authority's
  lengths are unknown, so the next open waits 5 minutes before granting. Ownership and
  deadlines are never restored. An interruption leaves the marker without a
  database, which fails closed; repeating the restore is safe. Settings import
  keeps this Mac's tunnel and listener. Existing Keychain tokens are reused;
  services without one get a new token and must be paired again.
- Restore requires that no other authority for those services is running. Ruru
  cannot verify that; the confirmation sheet asks for it explicitly.

The bundle identifier and Keychain service are `dev.ruruapp.ruru`; data lives in
`~/Library/Application Support/Ruru/`. Before any deployment these replaced
`com.swiftmesh.witness` and `SwiftMeshWitness` without migration. The repository folder is `ruru`, the Xcode project and scheme are `Ruru`,
and the application product is `Ruru.app`. The DuckDB retired-SQLite marker keeps its
original `SwiftMeshWitness` text, because it is compared byte-for-byte.

This version deliberately does **not** migrate SQLite leases, names or history.
If old SQLite storage or its initialization marker is present, startup refuses
to create an empty authority. Stop and unpair every participating client, then
choose **Set Up DuckDB**. The explicit flow archives SQLite files/sidecars/marker,
retains both lock paths, retires older binaries, checkpoints fresh cluster IDs
and tokens, and creates a new DuckDB authority. It stays stopped until you start
it and re-pair clients. Existing, damaged or interrupted DuckDB storage cannot
be overwritten by this flow. Do not run the old app
afterward. Fresh DuckDB installs also write a safety marker that prevents older
app binaries from initializing a competing SQLite authority. No live installation is reset by
the build or tests.

Removing a guarded service revokes grants and renewals without deleting durable
leases, terms or history. Existing permission expires within its lease length.
Re-adding its cluster uses a new token and retains fencing against the former
owner. Inactive Keychain items are retained but not admitted. SwiftBot removal
is persisted; an empty catalog rejects all lease requests and still serves
health. Catalog removal works during startup failure and never resets storage.

DuckDB Swift is pinned to **1.1.3**, the latest stable tag in the official Swift
repository at implementation time. Newer upstream Swift tags are development
versions. Xcode resolves and compiles this dependency; runtime operation requires
no package manager or downloaded extensions. The authority uses one connection,
two DuckDB worker threads and a 128 MB database memory budget (not a total process
memory limit). Target-Mac resource measurements remain outstanding.

The witness fences permission to act. Discord does not enforce its fencing
tokens; an already-sent request may complete. There is no exactly-once external
effect guarantee. If this one witness is unreachable, exclusivity takes precedence
over continued bot availability.
