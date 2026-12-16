# Ruru security and failover audit

**Follow-up · 16 December 2026.** The original browser endpoint has been
removed. The replacement has a separate loopback listener, approved
enrolment and passkey-only login. The [local regression record](Audit/2026-12/webui-local/README.md)
tracks SEC-A-19 coverage and outstanding release tests. The historical
findings below describe the audited versions.

**Date:** 14 December 2026
**Scope:** Ruru v0.2.0 (release commit `cbf77aa`, build 2026121314; the remote `v0.2.0` tag points to it) and `main` at `1bf3304`. Also the SwiftBot integration: the working tree on `main` (`67fca99`, release 2.0.1) plus uncommitted local changes.
**Method:** independent source review by five parallel reviewers, then integrator verification of every High finding against source. The reviewers covered network security, application and supply-chain security, ownership and failover, SwiftBot integration, and fault injection. A fault-injection campaign ran against the real authority code, with real DuckDB files and real loopback HTTP. The released 0.2.0 archive was inspected read-only.
**Changes made:** none to application source, production services, credentials, tunnels or databases. This document is the only repository change.

Between `cbf77aa` and `1bf3304` there are five commits. They touch only release tooling, Pages, tests and a Sendable fix in `Sources/Ruru/RuruAlertDelivery.swift`. **Every Ruru finding below therefore applies equally to v0.2.0 and main.** Line numbers refer to main.

---

## 1. Executive summary

Ruru's core lease logic is carefully built and largely correct:

- The authority serializes every decision.
- It never revives an expired lease.
- It never lets a client's deadline outrun its own.
- It refuses damaged databases in most forms.
- It enforces restart quarantine across crashes.

The fault-injection campaign drove 100+ scenarios, including crashes, partitions, lost and duplicated responses, latency, 120 failover cycles and three randomized fault schedules. In none of them did the authority issue a grant while another was provably live.

That is not the same as "two participants can never both hold valid permission". The audit found four ways the fundamental invariant can be violated today, all confirmed:

1. **Duplicate node identity (High).**
   - Two processes using the same node ID both hold valid ownership at the same term.
   - The cause is that a live re-acquire by the same node ID returns the existing grant.
   - Fault injection measured **30 s of overlapping ownership with 97 overlapping side effects** that fencing cannot separate.
   - Running a second SwiftBot binary on the live host, or cloning or migrating a Mac, is enough. (`FO-01`)
2. **Storage damage silently regresses terms with no quarantine (High).**
   - After a SIGKILL, a deleted, truncated or bit-flipped DuckDB WAL is accepted without error.
   - The reopened authority **reissued terms below already-acknowledged terms with 0 s quarantine**.
   - Separately, DuckDB 1.1.3 uses plain `fsync` (not `F_FULLFSYNC`) on macOS, so a power cut can lose acknowledged grants in the same way. (`FO-02`)
3. **A delayed release can free a lease the same node has just re-acquired at the same term (Medium).** (`FO-03`)
4. **A shared service token can act as any node (High).** It can read the owner and term, release the owner's lease and acquire as anyone. Every service has such a token, and it cannot be disabled. (`SEC-N-01`)

Availability is weaker than safety:

- **An unauthenticated attacker who knows the public hostname can make the owner lose its lease.**
  - 64 parallel `/health` requests left renewals failing 100 % of the time during a loopback flood.
  - Just 32 idle TCP connections, at 1 % CPU, did the same.
  - Outcome: outage, not split-brain. (`SEC-N-03/04`)
- **Every Ruru restart or update ends current ownership, whatever the lease length.** (`FO-06`)
- **Ruru is a single point of failure for failover.** That is an accepted design trade-off, but it is not yet backed by a UPS and external monitoring requirement in code or alerts.

For SwiftBot, Ruru's decisions are mostly enforced, but there are exclusive-work gaps:

- **Uncommitted "Stay as Primary" policy (High; working tree only).** It removes the deadline check from Discord output, and creates split-brain by design if only the Primary loses Ruru. **Do not ship it.** (`SB-01`)
- **Discord sends are checked before rate-limit and network waits of up to minutes, not at send time (High).** (`SB-02`)
- **Demotion does not stop voice, TTS or recording (Medium).** (`SB-04`)

**Bottom line:** Ruru's core is trustworthy for its intended deployment only with the caveats in §15. Three findings — FO-01, FO-02 and the unauthenticated DoS — warrant a patch release. SB-01 must not ship.

---

## 2. Architecture assessment

| Component | Role | Assessment |
|---|---|---|
| `LeaseStore` actor (`Sources/WitnessKit/LeaseStore.swift`) | Single serialized authority over DuckDB | Sound. `apply` is synchronous between read and COMMIT (no reentrancy, `:70-146`). Expiry uses `ContinuousClock`, which counts sleep. A lease is live only in the current process epoch (`currentClusters`, `:84`, `:138`). Restart quarantine equals the longest stored duration (`:44-67`). Renewal never shortens a lease (`:125-130`). |
| `WitnessRouter` / `WitnessHTTPServer` | HTTP/1 admission, auth, routing | Parser is strict and safe. Admission is shared across all traffic, with no reserved capacity for leases. `/health` is expensive and unauthenticated. |
| `WitnessAuthorization` | HMAC-compared bearer tokens | Comparison is constant-time. Node tokens are bound to a node ID. **Shared service tokens are not bound to any node.** |
| `PairingDesk` | One-time codes, operator approval | Codes are strong. The throttle is global. Re-pairing silently replaces an existing node's credential. |
| `RuruClient` package | Reference client | Deadlines are measured from send time with a margin of min(2 s, 10 %). Renewal races the local deadline. It does not enforce HTTPS and it follows redirects. |
| Ruru.app | Menu-bar app, tunnel, alerts, backup | Unsandboxed, runs in the user session, cloudflared as a child process. No App Nap or sleep assertion. Login item is opt-in. |
| SwiftBot `ClusterCoordinator` / `DiscordService` | Participant | Uses `ContinuousClock` send-time deadlines. Gates output with `outputAllowed`. Handback is well designed. Gaps are listed in §7. |

**Design choice under review — a single unreplicated authority.**
- This is a legitimate, conservative choice: one strongly consistent decision point with fail-closed clients.
- Costs:
  - no failover while Ruru is down;
  - every Ruru restart is an outage (FO-06);
  - correctness depends entirely on local storage durability (FO-02) and on there never being two authorities (FO-05).
- Those dependencies are not yet defended in code: there is no authority identity, no full fsync, and no startup term bump.

---

## 3. Threat model and trust boundaries

**Assets:**
- the exclusive right to run a workload (Discord output, automations, voice);
- bearer tokens;
- fencing terms;
- the authority database;
- the update channel.

**Trust boundaries:**

1. **Internet → Cloudflare edge → cloudflared → `127.0.0.1:38990`.** Every tunnelled request arrives from loopback, so "loopback peer" is **not** a trust signal (`WitnessHTTP.swift:19-21`). Anyone who knows the hostname can reach `/health`, `/v1/pair*` and the 32-connection admission pool.
2. **Participant ↔ authority.**
   - Each paired node has a node-bound token.
   - The shared service token holder is effectively a super-participant (§5, SEC-N-01).
   - Participant reports (presence, origins, operational status) are self-asserted metadata. Ruru never fetches participant-supplied URLs (verified).
3. **Service ↔ service.** Cluster binding holds on every authenticated route, so a token for service A cannot change service B's ownership. It can still degrade B's availability through the shared actor and connection pool (SEC-N-05).
4. **Local user session.**
   - Ruru runs as the logged-in, typically admin, user. Any same-user code can edit the DuckDB file to lower terms, read Keychain items after a prompt, kill Ruru, and **bind the listener port to impersonate the authority** while an orphaned cloudflared keeps forwarding (SEC-A-03).
   - Other local users can bind the port too.
5. **Update channel.** The Sparkle EdDSA key is shared with three other apps (SEC-A-05). The feed is unsigned and served from GitHub Pages.
6. **Operator.** The console is Mac-only; the WebUI is excluded from the build (verified, `project.yml:58-63`). Pairing approval relies on the operator spotting a duplicate node ID (SEC-N-07).

**Attacker profiles considered:**
- an unauthenticated internet attacker;
- a holder of a leaked shared token;
- a compromised participant holding one node token;
- a cloned or migrated install;
- same-user local malware;
- a compromised build pipeline.

---

## 4. Safety invariants

Notation and assumptions:
- L = lease length; m = min(2 s, L/10) = client stopping margin; ρ = clock-rate error.
- A1: one authority process per database.
- A2: storage retains acknowledged commits.
- A3: |ρ|·L < m.
- A4: one process per node ID.
- A5: every side effect checks the deadline and completes within m.

| ID | Invariant | Verdict | Evidence |
|---|---|---|---|
| **S1** | At most one *process* holds a valid local deadline for a service at any real time | **Violated** | Duplicate identity (FO-01, measured), shared token (SEC-N-01), storage damage (FO-02, measured), delayed release (FO-03), second authority (FO-05) |
| S1′ | At most one *node ID* holds a valid deadline | Holds under A1–A3 and A5 | Actor serializes; other-node acquire only after stored expiry (`LeaseStore.swift:84-88`); client deadline ≤ send + L − m ≤ authority expiry; quarantine covers pre-restart grants |
| S2 | Terms strictly increase across ownership epochs, never regress across restart or restore | Holds under A1 and A2; **violated by WAL loss** (measured) | Restart keeps the stored term (`:96-107`); restore adds 1,000,000 (`LeaseBackup.swift:183-187`). Same-node live re-acquire reuses the term (`:88-94`). |
| S3 | A grant is durable before the reply | Holds for a process crash; **not for power loss** | Reply after COMMIT (`:136-139`); DuckDB `FileSync` = plain `fsync` (duckdb `local_file_system.cpp:673-678`) |
| S4 | No restart or restore re-validates or overlaps an earlier grant | Holds only if S3 holds | Quarantine = longest stored duration with expiry > 0 (`:44-67`) |
| S5 | Expired renewals never revive ownership | **Holds** | `:84`, `:115`; fault injection: no violation |
| S6 | Client deadline ≤ authority expiry | **Holds** | Send-time deadline (`RuruClient.swift:443-460`); 2ρL at 100 ppm over 300 s = 0.06 s ≪ m |
| S7 | No await between read and commit | **Holds** | `apply` is synchronous inside the actor |
| S8 | Revocation admits no new grant | Holds, with an in-flight window of ≤ 5 s | FO-08 |
| L1 | Standby acquires within remaining + poll after owner loss | Holds | Measured: L = 10 → mean 9.3 s; L = 30 → mean 29.5 s |
| L3 | Owner survives an authority outage shorter than the remaining lease | Holds for network outages; **fails for authority restarts** | FO-06; measured interruption ≈ L on every restart |
| L5 | A healthy standby is not starved indefinitely | **Violated under one-way response loss** | CH-01 |

---

## 5. Security findings

Severity: Critical, High, Medium, Low, Informational. Status: **Confirmed** (code path traced and/or reproduced), **Theoretical** (path traced, impact not reproduced), **Accepted** (design trade-off) or **Untested** (assumption). Unless stated, findings affect 0.2.0 and main.

### SEC-N-01 — Shared service token can impersonate any node and force-release the owner
**High · Confidence high · Confirmed**

- **Location:** `Sources/WitnessKit/WitnessHTTP.swift:138-149` (`permits` returns true when the identity has no node ID), `:186`, `:326-342`, `:360-373`; `WitnessServicePolicy.swift:106-108`; `LeaseStore.swift:114-123`; `Sources/Ruru/WitnessAppModel.swift:1050-1055` (every service gets a shared token, integrator-verified); `WitnessSettingsViews.swift:387,402` (Copy Token and Copy Connection Details).
- **Root cause:** the legacy shared token maps to an identity with no node ID, which `permits` treats as "may act as any node". There is no way to disable it, and `Documentation/OPERATIONS.md` still tells every client to use the same service token.
- **Exploit path:**
  1. `GET /v1/service` returns `ownerNodeID` and `term`.
  2. `POST /v1/lease/release` with those values succeeds.
  3. `POST /v1/lease/acquire` then succeeds as any node ID.
- **Further reach:**
  - The same token can overwrite node-bound presence reports. The reported origin becomes a clickable "Web UI" link in failover Discord alerts (`RuruAlerts.swift:915-918`) — a phishing vector (SEC-N-10).
  - It can also fill participant tables (32 fake nodes → real reports get 429).
- **Impact:** a leaked shared token gives full, indefinite ownership takeover. The real owner fails safe (409, then stop), so this is a takeover, not split-brain. Combined with a cloned node ID, it becomes split-brain.
- **Remediation:**
  - When a shared token names a node ID that has a node token in the service, return `403 forbidden_node` on the lease, presence, operational and catalogue routes.
  - Add a per-service "shared token disabled" switch, defaulting to disabled once every node has paired.
  - Alert when the shared token performs a lease action.
  - Relabel Copy Token.
  - Correct OPERATIONS.md.
- **Regression tests:**
  - A shared-token renew, release or acquire naming paired node B returns 403, and B's lease is untouched.
  - An unpaired legacy node still works.
  - With the switch off, both current and previous shared tokens get 401 on every route.

### SEC-N-03 / SEC-N-04 — Unauthenticated traffic starves lease renewals
**High (availability) · Confidence high · Confirmed by fault injection on loopback**

- **Location:**
  - `WitnessHTTP.swift:312-319`: `/health` runs the full `LeaseStore.snapshot()`, three DuckDB queries, two of them window queries (`LeaseStore.swift:148-182`), on the same actor that serializes renewals. Only `recoverySeconds` is used.
  - `WitnessHTTPServer.swift:163-181`: one pool of 32 connections, each with a 5 s timeout. Only coordination and web paths have sub-caps (4 each). At the cap the connection is cancelled without a response.
  - `:166-169`: the timeout does not cancel a routing task already waiting on the store.
- **Evidence:** 10 s lease, two participants, flood for 30 s, Apple M1.

  | Flood | Renewals failed during flood | Time any owner was valid | Authority CPU / RSS |
  |---|---|---|---|
  | 64 threads `GET /health` | **7/7 (100 %)** | **28.7 %** | 202 % mean / 161 MB |
  | **32 idle TCP connections (slowloris)** | **7/7 (100 %)** | 58 %, one ownership flip | **1.3 %** / 50 MB |
  | 64 idle connections, 30 s lease, 60 s flood | 45/47 | owner lost once | — |
  | 64 threads unauthenticated `POST /v1/lease/acquire` | 11/18 | 100 % (p50 renew 98 ms) | 107 % |
  | Mixed (health + unauth + web + coordination) | 20/22 (max successful 757 ms) | 88 % | 211 % |
  | 24 idle connections | 0 | 100 % | — |

  - With a 300 s lease, an attacker must sustain the flood for about 293 s, which is trivial.
  - Through Cloudflare, the slow-body variant is probably absorbed by request buffering (untested). Request floods do reach the origin: responses carry `Cache-Control: no-store`, and the edge opens origin connections for each request.
  - Three failed public health checks also restart cloudflared (`TunnelManager.swift:263-293`), which makes the outage longer.
- **Impact:** an anonymous internet attacker can stop the guarded service and prevent failover. Safety held throughout: no overlap.
- **Remediation:**
  - **Now, operationally:** a Cloudflare WAF rate-limiting rule on `/health` and `/v1/pair*`.
  - **In code:**
    1. Answer `/health` from the immutable `recoveringUntil` value without touching the actor or DuckDB.
    2. Reserve at least 20 of the 32 slots for authenticated `/v1/lease`, `/v1/service` and `/v1/credential` requests, and give unauthenticated or unknown paths a sub-cap of about 4.
    3. Lower the pre-header timeout to about 1 s.
    4. Cancel the routing task when its connection closes, and check for cancellation before `LeaseStore.apply`.
    5. Answer 503 with Retry-After instead of a silent drop at the cap.
- **Regression tests (CI):**
  - With 32 idle sockets open, a renew completes in under 1 s.
  - The fifth concurrent `/health` gets 429.
  - `/health` answers while the store actor is held busy.
  - A timed-out request never reaches `apply` (hook counter).

### SEC-N-05 — Any token holder can degrade every service's renewals
**Medium · Theoretical**

- **Location:** `LeaseStore.swift:70-146,328-345`.
- **Problem:** every renewal is a durable transaction that includes a full `node_names` scan-and-delete (`:344`). There is no per-token rate limit, and one actor, one connection and one admission pool serve all services. A participant of service A can delay service B's renewals.
- **Remediation:**
  - Rate-limit lease writes per (cluster, node), for example 2/s → 429.
  - Move the `node_names` cleanup out of the renew transaction.
- **Test:** a 50× burst from A is limited, and B renews within its deadline.

### SEC-N-02 — Rotation does not evict a leaked credential
**Medium · Confirmed**

- **Location:** `WitnessAppModel.swift:1966-2028`; grace choices 15 min / 1 h (default) / 24 h (`WitnessSettingsViews.swift:422`).
- **Problem:**
  - During the grace period, the old-token holder can call `/v1/credential/rotate` and *receive the new token*.
  - `/v1/service` even tells it a rotation is pending.
  - Only "End Now" or revoke-and-re-pair actually evicts.
- **Remediation:** a "Rotate and revoke now" action with no grace and no collection, plus UI copy that explains grace hands the new key to every old-key holder.
- **Test:** after a no-grace rotation, the old token gets 401 on `/rotate` and on lease routes.

### SEC-N-07 — Re-pairing an existing node ID silently replaces its credential
**Medium · Confirmed (needs an intercepted invite plus operator approval)**

- **Location:** `WitnessAppModel.swift:1935-1961` (replacement at `:1942`, integrator-verified); `WitnessGuardingViews.swift:893-915`.
- **Problem:**
  - An attacker who sees the invite line can claim it first with the owner's node ID and a matching display name.
  - If the operator approves, the real server's token is revoked and the attacker holds the owner's identity.
  - The approval UI leads with the attacker-chosen name.
- **Remediation:**
  - Refuse to approve an already-paired node ID without an explicit "replace" confirmation that shows "Replaces <name>, paired <date>".
  - Show the node ID as the primary label.
- **Test:** approving a duplicate fails without the flag, and the old token keeps working.

### SEC-N-06 — Global pairing throttle lets anyone block pairing
**Low (Medium during initial deployment) · Confirmed**

- **Location:** `Pairing.swift:13,122-134`.
- **Problem:** ten bad claims a minute from anywhere make every claim return 429, valid codes included.
- **Brute force is infeasible:** 30⁸ ≈ 6.6×10¹¹ combinations, at most 8 live codes, 600 s lifetime, 10 guesses a minute → about 1.2×10⁻⁹ per code lifetime.
- **Remediation:**
  - Throttle per source address, using `cf-connecting-ip` only when the peer is loopback and a tunnel is configured.
  - Don't count failures while no codes are live.
  - Surface throttling in the UI.

### SEC-N-08 — Previous shared token has no expiry check at the auth layer
**Low · Confirmed**

- **Location:** `WitnessHTTP.swift:228-231` (no expiry check, unlike previous node tokens at `:233-239`); `WitnessAppModel.swift:2056-2070`.
- **Problem:**
  - The app prunes expired tokens every second, but the prune's `try?` reconfigure (`:2069`) fails if another reconfigure is in progress (`WitnessHTTPServer.swift:66-77`), and it is not retried.
  - The grace period is measured on the wall clock, so a clock change shifts it.
- **Remediation:** carry `previousExpires` in `WitnessServiceCredential`, check it at auth time on a monotonic clock, and retry the reconfigure.

### SEC-N-09 — RuruClient does not enforce HTTPS and follows redirects
**Low · Confirmed (scheme); redirect header behaviour untested**

- **Location:** `Clients/RuruClient/Sources/RuruClient/RuruClient.swift:4-21,168-171,462-484`; `RuruPairing.swift:22-71`.
- **Problem:**
  - Only `RuruPairingInvite` checks for HTTPS.
  - `URLSession.shared` follows 307/308 redirects, which re-POST the bearer token and accept a grant from the new host.
  - SwiftBot's own endpoint check restricts to HTTPS or loopback HTTP, but SwiftBot also uses `URLSession.shared` (SB-07).
- **Remediation:**
  - Require HTTPS, or HTTP to loopback only, in `RuruLeaseClient.init` and `pair()`.
  - Default to a no-redirect session, reusing `Monitoring.swift:576-579`.
- **Test:** an `http://example.com` endpoint throws before any I/O; a cross-host 302 is not followed.

### SEC-A-01 — Bundled Sparkle 2.9.5 is affected by CVE-2026-137938
**Medium · Confirmed**

- **Location:** `project.yml:24-26` (`exactVersion: 2.9.5`). The integrator confirmed the released app bundles Sparkle 2.9.5, and confirmed the advisory list via `gh api repos/sparkle-project/Sparkle/security-advisories`.
- **Advisory:** GHSA-3x7w-j75x-ppq5 (High, fixed in 2.9.6). The installer validates the resolved path but moves the unresolved one, a local privilege escalation when the installer runs as root.
- **When it applies:** only when an update needs authorization, i.e. exactly the hardened standard-user deployment recommended in SEC-A-13.
- **Advisories that do not apply today:** GHSA-4v99, GHSA-gcjm (.pkg only) and GHSA-rw5q (sandboxed hosts only).
- **Remediation:** bump to 2.10.1 (at least 2.9.6) in step with SwiftMiner, SwiftBot and Squirrel.
- **Test:** `validate_sparkle.swift` fails below a minimum-safe embedded Sparkle version.

### SEC-A-02 — Keychain "ThisDeviceOnly" is not honoured
**Medium · Confirmed**

- **Location:** `Sources/Ruru/WitnessKeychain.swift:9-44`. Line 33 sets `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, but no query sets `kSecUseDataProtectionKeychain` (integrator-verified).
- **Root cause:** without that key, items go to the file-based login keychain, where the accessibility attribute is ignored (Apple `kSecAttrAccessible` documentation; TN3137).
- **Impact:**
  - Every service token, node token, the connector token and the webhook move with Migration Assistant, Time Machine or a disk clone.
  - This feeds FO-01 (cloned SwiftBot identity) and FO-05 (cloned authority).
  - Access-control lists bound to the code signature can prompt on an unattended host if the signature changes.
- **Remediation:**
  - Either the data-protection keychain plus a one-time migration (needs a provisioning profile from ShipHook),
  - or remove the misleading attribute and document "rotate all tokens after migrating".

### SEC-A-03 — Orphaned cloudflared plus loopback port squatting allows authority impersonation
**Medium · Theoretical**

- **Location:** `Sources/WitnessKit/TunnelManager.swift:94-125` (plain `Process`, no pid file, no reaping); `WitnessAppModel.swift:840-849,983-990` (stopped only on clean shutdown); `WitnessHTTPServer.swift:85-87` (unprivileged port 38990).
- **Attack path:**
  1. Ruru crashes or is killed.
  2. cloudflared keeps running with its token and keeps forwarding to `127.0.0.1:38990`.
  3. Any local process, from any local user, binds the port.
  4. It collects every client's bearer token and can **answer acquire and renew with forged grants and terms**, giving split-brain.
  5. Same-user malware needs no Keychain prompt.
- **Remediation:**
  - At launch, terminate any live process running the bundled helper path (pid file at 0600) before binding.
  - Alert if the port is already bound.
  - Longer term, use a Unix-socket origin inside a 0700 directory.
- **Test:** with a stub helper, SIGKILL the harness, relaunch, and assert the stale stub is gone before bind.

### SEC-A-13 — Admin-user deployment
**Medium in context · Accepted, with recommendations**

- **What same-user code execution gives an attacker:**
  - lower terms in DuckDB;
  - edit `configuration.json`;
  - the SEC-A-03 port squat;
  - Keychain reads once the login password is known;
  - `sudo` to root.
- Hardened runtime blocks injection, not data edits.
- **Proportionate measures, in order:**
  1. A dedicated **standard** account for Ruru, with a separate admin account for maintenance. Fix SEC-A-01 first.
  2. A deliberate auto-login versus FileVault decision. The 2012 mini has no T2 chip: FileVault blocks unattended reboot, while auto-login without FileVault stores a recoverable password.
  3. Firewall in stealth mode; SSH, Screen Sharing and File Sharing restricted or disabled.
  4. No other software in that account.
  5. Fix SEC-A-03.
- App Sandbox is feasible but not proportionate now; it would not stop same-user data edits.
- **Filesystem permissions are good:** directories 0700, database, markers and lock 0600 with `O_NOFOLLOW`, and Authority excluded from Time Machine.

### SEC-A-04 — OpenCore Legacy Patcher host protections
**Medium · Untested**

- OCLP root patches on the 2012 Mac mini commonly lower SIP or AMFI. That undermines hardened runtime, library validation and Keychain ACL code-identity checks.
- **Action:** on the mini, record `csrutil status`, `nvram boot-args`, `nvram csr-active-config` and `spctl --status`; keep them as strict as the patches allow; document the residual risk in OPERATIONS.md.

### Release integrity — verified sound for 0.2.0, with hardening gaps

**Integrator inspection of the released archive** (`Ruru-0.2.0.zip`, SHA-256 `7ab0c002…cf34ee`, length 75,901,697, matching the appcast):

| Check | Result |
|---|---|
| Signing | Developer ID Application, Team `FHXMYC956U`; hardened runtime flag |
| Entitlements | Empty |
| `codesign --verify --deep --strict` | Valid |
| `spctl` | Accepted, "Notarized Developer ID" |
| `stapler validate` | Succeeded |
| Bundled cloudflared | Re-signed with the same Developer ID and runtime flag |
| `SUPublicEDKey` / `SUFeedURL` | Intact |

**Gaps:**
- **SEC-A-05 (Low):** the same EdDSA key signs SwiftBot, SwiftMiner, Squirrel and Ruru. Sparkle 2.9.5 accepts any archive containing a `Ruru.app` (or any `.pkg`) signed by that key. ShipHook agent access has publishing rights on Ruru. Fix: per-product keys.
- **SEC-A-06 (Low, confirmed in the released Info.plist):** `SUVerifyUpdateBeforeExtraction` and `SURequireSignedFeed` are absent. Set the first now.
- **SEC-A-07 (Low):** `Scripts/validate_release.swift` does not check codesign, Team ID, entitlements, notarisation or stapling. Add them behind a `--distribution` flag, since the checks above passed by process rather than by enforcement.
- **SEC-A-08 (Low):**
  - `Scripts/vendor_cloudflared.py` discards Cloudflare's signature without verifying it.
  - Its digests come from the same API as the download.
  - The committed binary (`6583c9d9…a19d`, ad-hoc, 2026.10.7; upstream is 2026.12.0) has no recorded hash or CI check.
- **SEC-A-14 (Low):** GitHub Actions are pinned by tag, not SHA, and XcodeGen is unpinned in CI.

### Other Low and Informational security findings

| ID | Severity | Finding | Location |
|---|---|---|---|
| SEC-A-09 | Low | `URLSession.shared` (disk cache) used for the Cloudflare tunnel-token GET and Notify! validation (token in query) | `CloudflareTunnelClient.swift:92,236-245`; `RuruAlerts.swift:92-108` |
| SEC-A-10 | Low | Backup export written with umask mode (normally 0644). No secrets, but includes topology and monitor URLs, which may carry query secrets | `WitnessAppModel.swift:1218-1226` |
| SEC-A-11 | Low | Restore has no authenticity check. A crafted "include settings" file can set `0.0.0.0` bind or coordination origins; terms come only from the file if the live DB is lost | `RuruBackup.swift:38-68`; `LeaseBackup.swift:159-228` |
| SEC-A-12 | Low | cloudflared inherits the whole GUI environment (`TUNNEL_*`, `HTTPS_PROXY`); default localhost metrics server left on | `TunnelManager.swift:99-103` |
| SEC-N-10 | Low | Shared-token reports overwrite node-bound origins; origins appear as links in Discord alerts | `ParticipantPresence.swift:138-145`; `RuruAlerts.swift:915-918` |
| SEC-N-11 | Low (accepted) | `0.0.0.0` bind serves cleartext to the LAN; a tunnel forces `127.0.0.1` | `WitnessConfiguration.swift:184-190` |
| SEC-N-12 | Low | Whole buffer re-parsed per received chunk, so byte-trickled requests cost quadratic CPU | `WitnessHTTPServer.swift:191-224` |
| SEC-N-13 | Info | Request-line classification differs from the parser; method not validated; HTTP/1.1 Host header not required (RFC 9112 §3.2) | `WitnessHTTPServer.swift:202,213`; `WitnessHTTP.swift:64` |
| SEC-N-14 | Info | `unknown_cluster` vs `forbidden_cluster` reveals which cluster IDs exist to any authenticated caller | `WitnessHTTP.swift:351-352,368-369` |
| SEC-N-15 | Info | Revocation does not purge presence or catalogue entries (up to 600 s) | — |
| SEC-N-16 | Info | Lease routes skip `validNodeID` (control characters through the shared token) | `LeaseStore.swift:72-74` |
| SEC-N-17 | Info | Tokens copied to the general pasteboard without concealed or transient markers | `WitnessAppModel.swift:1600-1613` |
| SEC-A-16 | Info | `RuruConfiguration.token` appears in the default description, `dump` and Mirror | `RuruClient.swift:4-19` |
| SEC-A-18 | Info | `configuration.json` and snapshot files written with umask mode | `WitnessConfiguration.swift:219` |
| SEC-A-19 | Low (latent) | Shelved WebUI, excluded from builds. Before reactivation fix: the registration ceremony is not bound to its enrolment (race), the userHandle is not stored or checked, no `__Host-` cookie and no idle timeout, a global 64-ceremony pre-auth DoS, no Host check, and "loopback" treated as trust | `RuruWebUI.swift:302-415,465-531` |

### Security controls verified sound

- **HTTP parser:**
  - Transfer-Encoding rejected.
  - Content-Length must be digits only.
  - Duplicate headers, header folding and control characters rejected.
  - No pipelining (body must exactly match Content-Length); every response closes the connection.
  - Bounded sizes; exact-match routes.
- **Response headers** are sanitised.
- **Token comparison** is constant-time HMAC over every credential.
- **Cluster and node binding** for node tokens is enforced on every route.
- **Randomness:** tokens are 32 random bytes; pairing IDs 24 bytes; pairing codes use unbiased sampling.
- **Credentials are persisted before release**, and a lost rotation response can be recovered.
- **SQL:** all runtime values are bound; DuckDB external access is off.
- **No secrets** in logs, diagnostics, git history or the cloudflared command line.
- **The Cloudflare API token is deleted** after provisioning.
- **Tunnel:** forces a loopback bind; refuses to take over an existing DNS record.
- **No SSRF** from participant data.
- **Discord alerts:** `allowed_mentions` empty, webhook host allow-list.
- **WebUI is genuinely excluded** from the shipping build.

---

## 6. Distributed ownership and failover findings

### FO-01 — Concurrent valid grants for processes sharing a node ID
**High · Confidence high · Confirmed by source and fault injection**

- **Location:**
  - `Sources/WitnessKit/LeaseStore.swift:88-94`: a live lease whose owner equals the requesting node ID, with request term ≤ stored term, returns the existing grant.
  - `:115`: renew and release check only node ID and term.
  - `RuruClient.swift:166,174-176`: a new process starts at `highestTerm = 0`.
- **Root cause:**
  - Ownership is bound to a self-asserted, durable node ID.
  - The re-grant meant for crash-and-relaunch recovery cannot be told apart from a concurrent duplicate.
  - Equal terms mean fencing cannot separate the two processes.
- **Evidence:**
  - Scenario `17-duplicate-identity`: two participant processes, same node ID and token. **29.97 s of overlapping valid ownership, 18 same-term violations, 97 overlapping unfenced side effects**, and a fenced resource accepted writes from both at the same term.
  - `17b-zombie-restart-same-identity`: a frozen old process and a relaunched new one overlapped for 16.5 s.
  - Deterministic regression `testDuplicateIdentitySharesTheLiveGrantAndTerm` passes, characterising the defect.
- **Realistic triggers:**
  - a second SwiftBot process on one Mac: Debug plus Release, or executing the app binary, which is a known way to start a second live bot;
  - Migration Assistant, Time Machine restore or a disk clone, which copies the node ID, key and node token (SEC-A-02);
  - a shared token (SEC-N-01).
- **Impact:** silent split-brain that the Ruru UI does not show. If one clone releases, a third node acquires while the other clone still believes it owns.
- **Remediation (backward-compatible):**
  1. **SwiftBot, immediately:** hold a process-lifetime `flock` single-instance lock before any Ruru call.
  2. **Ruru:**
     - Accept an optional `instanceID` in `/v1/lease/*`: a SHA-256 of the hardware UUID plus an install nonce, generated per process launch or per host.
     - Store it in an additive `leases.owner_instance` column.
     - Live same-node acquire, renew and release with a different, non-empty instance → 409, plus a `DuplicateInstance` event and a Critical alert.
     - Legacy requests without `instanceID` behave as today.
     - Existing fields and error codes are unchanged, so SwiftBot's `/v1/lease/acquire|renew|release` JSON protocol is preserved.
     - Phase 1 detects and alerts; phase 2 adds a per-service "require instance" toggle.
  3. **Interim detection:** alert when one (node, term) renews from two different `cf-connecting-ip` addresses.
- **Regression tests:**
  - Different instance → 409 on acquire, renew and release.
  - Legacy client behaviour unchanged.
  - Same-instance relaunch re-acquires immediately.
  - Mismatches write an event and alert.
  - The chaos `17` scenario reports zero overlap.

### FO-02 — Storage damage or power loss regresses terms and skips quarantine
**High · Confidence high (reproduced for WAL damage; mechanism confirmed for power loss)**

- **Location:**
  - DuckDB 1.1.3 `src/common/local_file_system.cpp:673-678`: `FileSync` is plain `fsync(fd)`. There is no `F_FULLFSYNC` anywhere in the checkout (integrator-verified).
  - `LeaseStore.swift:44-53`: quarantine counts only rows with expiry > 0.
  - `:136-139`: the reply is sent after COMMIT.
  - `LeaseDatabaseSetup.swift:65-72`: marker files also use plain `fsync`.
- **Root causes:**
  1. Apple's `fsync(2)` does not force the drive cache to stable storage; only `fcntl(F_FULLFSYNC)` does. A power cut can drop the WAL tail after Ruru has acknowledged grants.
  2. DuckDB replays a deleted, short or damaged WAL as if it were complete. It stops at the bad record and opens the database **without error**.
  3. Ruru derives its quarantine solely from the surviving rows. If those rows say "released", the quarantine is zero, and the term continues from the older value.
- **Evidence:** `ChaosStorageTests.test20DatabaseCorruption`. Authority SIGKILLed after acknowledging term 8, then the file damaged before reopen:

  | Damage after SIGKILL | Opened? | Stored term | Quarantine | Next grant |
  |---|---|---|---|---|
  | none | yes | 8 | 10 s | term 9 ✅ |
  | WAL deleted | **yes** | 3 | **0 s** | **term 4** ❌ |
  | WAL truncated to half | **yes** | 5 | **0 s** | **term 6** ❌ |
  | WAL last 64 bytes truncated | **yes** | 7 | **0 s** | **term 8 (reissued)** ❌ |
  | WAL middle byte flipped | **yes** | 5 | **0 s** | **term 6** ❌ |
  | WAL tail flipped; DB header, middle or tail flipped; DB truncated or zero-length; DB deleted with marker kept; marker deleted | refused (fails closed) ✅ | — | — | — |

  Deterministic regression `testLostWALTailMustNotReissueAcknowledgedTerms` reproduces the WAL-tail case.
- **Impact:**
  - Immediate split-brain with equal or lower terms: S1, S2 and S4 are all violated.
  - Fenced resources would accept the stale owner.
  - Plausible on a household-powered Mac mini without a UPS. The lost window is the drive-cache tail, not an arbitrary amount of history.
- **Remediation:** cheap, and needed regardless of the fsync fix.
  1. On every authority start, before admitting any request, raise every stored term by a fixed K (for example 1,000) in one fully flushed transaction, so lost increments can never be reissued.
  2. Quarantine for at least the longest *configured* lease length of any service on every start, even when no live row survives.
  3. After COMMIT and before replying, `fcntl(F_FULLFSYNC)` on the WAL, or move to a DuckDB release that does this (unverified). Return 503 if it fails. Apply the same to markers and the restore rename. Expected cost is about 1–20 ms per commit; the measured baseline renew is already about 30–55 ms on loopback.
  4. Optionally keep an independently synced term high-water file, which also fixes FO-11.
- **Regression tests (CI):**
  - The WAL-truncation scenarios above must reopen with terms greater than every acknowledged term, and quarantine ≥ the configured length.
  - A released-only database still quarantines.
  - The startup bump is durable.
  - A flush failure returns 503 with the row committed.
- **Manual drill:** a real power cut on the target mini.

### FO-03 — A delayed release frees a same-term re-acquired lease
**Medium · Confirmed (model trace; follows from `LeaseStore.swift:88-94,114-123`)**

- **Trace:**
  1. Release R1 is delayed; the Cloudflare edge can hold an origin request for up to about 100 s.
  2. The same node re-acquires while the lease is still live and receives the *same* term.
  3. R1 arrives, matches node ID and term, and frees the lease.
  4. Another node acquires while the first still trusts its deadline.
- SwiftBot's release is `try?` (`AppModel+MeshRecovery.swift:100-107`).
- **Remediation:**
  - Mint a random `leaseID` on every acquire, including same-node re-grants. A release that carries a `leaseID` must match it; requests without one keep legacy semantics.
  - Client side: after an uncertain release, don't re-acquire until the old deadline has passed.
- **Test:** a late release with a stale `leaseID` is rejected.

### FO-05 — No authority identity; a cloned or second authority is undetectable
**Medium (high impact, low likelihood) · Theoretical**

- **Location:** `LeaseModels.swift:21-25` (the grant carries no authority identifier); `CloudflareTunnelClient.swift:97-108` (an existing tunnel with the same name is adopted).
- **Good existing defences:**
  - Export resets the tunnel identity (`RuruBackup.swift:30-35`).
  - A hostname that points at another tunnel is refused (`WitnessInternetAccess.swift:82-86`).
  - Authority storage is excluded from Time Machine and fails closed if missing.
- **Gaps:**
  - A full-disk clone (Migration Assistant direct transfer, CCC, VM copy) copies the database, tunnel ID and Keychain. Two cloudflared connectors then serve one tunnel, Cloudflare load-balances between two diverging authorities, and clients cannot tell.
  - A fresh second install starts at term 1.
- **Remediation:**
  - Persist an authority ID bound to the hardware UUID, with a lineage, and refuse to open on a different Mac.
  - Return the authority ID in grants and in `/v1/service`, and have clients pin it.
  - Alert when the tunnel shows a connector that isn't this Mac's.

### FO-06 — Every Ruru restart or update ends current ownership
**Medium (availability) · Confirmed by fault injection**

- **Location:** `LeaseStore.swift:77-78`: during quarantine every request gets 503, including the current owner's renewals.
- **Evidence:**
  - SIGKILL plus restart: interruption 10.5 s with L = 10, and **30.3 s with L = 30**, i.e. about L.
  - Two restarts in a row: 23 s at L = 10.
  - With L = 300, a Sparkle update or Mac reboot costs about R + 2–12 s, where R is the restart time, regardless of the 300 s lease that was meant to ride outages out.
- **Remediation (after FO-02's startup bump and full flush; modelled on Chubby §2.9):**
  - During quarantine, accept a *renewal* whose (node, term) equals the stored (owner, term) on a non-released row, and give it a fresh expiry in the new epoch.
  - Every other node keeps waiting.
  - Restored rows stay fully quarantined.
- **Tests:**
  - A renewal during quarantine succeeds.
  - Another node gets 503.
  - A wrong term gets 409.
  - Restored rows refuse renewal.

### CH-01 — One-way response loss lets a partitioned node starve a healthy standby
**Medium (availability) · Confirmed by fault injection**

- **Evidence:**
  - Scenario `09-owner-responses-lost-reset-retry250`: the owner's requests reach Ruru but responses never return. There was **no owner for 52.8 s** (the whole test), though the standby was healthy.
  - The partitioned node keeps renewing, then keeps re-acquiring whenever the lease lapses. It retries every 250 ms against the standby's 5 s poll, and wins every race while never learning that it owns.
  - Deterministic regression `testOneWayResponseLossCanStarveAHealthyStandby` passes.
- **Safety held:** the partitioned node never believed it owned.
- **Remediation:**
  - Server side: after a node has re-acquired N times without any request ever showing it received a grant (it keeps sending term 0 / its stale term), back that node off for L.
  - Client side: use exponential backoff with jitter on acquire, bounded below by the standby poll interval.
- **Test:** the chaos `09` scenario fails over within L + poll.

### Other ownership findings

| ID | Severity | Finding | Evidence and remediation |
|---|---|---|---|
| FO-07 | Low | Quarantine is global, and inflated by stale rows from removed services or restored rows never re-acquired, so every restart waits 300 s for all services | `LeaseStore.swift:44-53,67`. Use a per-cluster `recoveringUntil`; after a served quarantine, set stale old-epoch rows to expiry 0. |
| FO-08 | Low | A request authenticated before revocation can still be granted, because `router` is copied before `await store.apply` and the 5 s timeout doesn't cancel it | `WitnessHTTPServer.swift:231`; `WitnessHTTP.swift:360-372`. Fault injection: revocation → standby valid in 7.7 s at L = 10, with no grant after revocation. Re-check a router generation inside the store hop. |
| FO-09 | Info (accepted) | Revoking a credential does not end ownership; the holder keeps acting for up to L | Correct for safety. Show "still owns until <t>" in the UI, and optionally return `credential_revoked`. |
| FO-10 | Low | After a term regression, the +100 per-acquire cap and `minimumTerm` raise terms by 1 per attempt, so catching up can take hours | `LeaseStore.swift:99-102`. Add a distinct `authority_term_regressed` error and alert. |
| FO-11 | Low | The restore margin (1e6) can be exceeded when the live DB is unreadable and a node has pushed terms up by +100 per acquire | `LeaseBackup.swift:146,176`. Keep a high-water file. |
| FO-12 | Low | No App Nap or idle-sleep protection (`LSUIElement`; no `beginActivity` or `IOPMAssertion`) | Safety unaffected (ContinuousClock). Liveness: no failover while the authority Mac sleeps. Use `beginActivity([.idleSystemSleepDisabled, .latencyCritical])` while serving — an in-process assertion, not a power-settings change; needs owner approval. |
| FO-13 | Medium (accepted) | Process pauses: work that has already passed its check lands after the deadline | Chaos `16-sigstop-owner`: 3 effects landed up to **3.99 s** after the deadline, with 15 overlapping unfenced pairs. A fenced resource rejected all 3. Randomized `26a`: 9 late effects, up to 9.4 s. Discord cannot fence (see §7). |
| FO-14 | Low | Docs overstate guarantees: "same-node re-acquire gets a greater term" is true only after expiry; "persistent before acknowledgement" fails on power loss; "one live owner per service" is per node ID | `LEASE_REFERENCES.md`, `FAILOVER_REVIEW.md`, `STORAGE.md` |
| FO-15 | Low | Presence uses `systemUptime` (excludes sleep); previous-token grace uses the wall clock | `ParticipantPresence.swift:97-102`; `WitnessHTTP.swift:233-236`, `285` |
| FO-16 | Info (accepted) | A delayed acquire, or a lost acquire response whose requester died, blocks others for up to L | — |
| FO-17 | Low | Preferred Primary and readiness are advisory: `apply` never consults them, and there is no anti-flap guard | `WitnessHTTP.swift:343-355`. Add an optional eligibility gate and an alert on more than N ownership changes per hour. |
| DISK-01 | Low | After a disk-full write failure, the authority stays 503 even once space is freed, until restart. It fails closed (no grant beyond the acknowledged term) | Chaos `21-disk-full`. Detect the invalidated DuckDB state, alert, and offer a guided restart. |

### Lease duration (300 s SwiftBot default)

Assumptions: SwiftBot renews every 5 s, standby polls every 5 s ±20 %, m = 2 s, R = Ruru restart time.

| Metric | L = 30 | L = 60 | L = 120 | **L = 300** |
|---|---|---|---|---|
| Failover after owner host loss, worst case (L + 6) | 36 s (measured max 31.8) | 66 s | 126 s | **306 s** |
| Failover after graceful release (measured, 120 cycles) | ≤ 0.2 s | same | same | same |
| Ruru or network outage the owner rides through (L − 7) | 23 s | 53 s | 113 s | **293 s** |
| Owner outage per Ruru restart, today (FO-06) | ≈ R + 2–12 s | same | same | same |
| Same, with FO-06 fixed: max(0, R − (L − 7)) | R − 23 | R − 53 | R − 113 | **0 if R < 293 s** |
| Restart quarantine for standbys | 30 s | 60 s | 120 s | 300 s, all services (FO-07) |
| Pause tolerance in steady state | ~25 s | ~55 s | ~115 s | ~295 s |
| Clock-rate error 2ρL at 100 ppm (vs m = 2 s) | 6 ms | 12 ms | 24 ms | 60 ms |
| Duplicate-identity exposure (FO-01) | unbounded | unbounded | unbounded | unbounded |

**Comparison:**
- Chubby: 12 s leases with a 45 s grace period.
- Kubernetes leader election: 15 s / 10 s / 2 s.
- etcd and ZooKeeper sessions: about 4–60 s.

They use short leases because their authority is replicated and recovers in seconds. Ruru's single authority takes minutes to recover from a reboot.

**Recommendation: keep 300 s.**
- Its cost is paid only when the primary *host* is lost.
- It maximises tolerance of Ruru, tunnel and WAN outages.
- A same-host bot relaunch already resumes immediately.
- The lever that matters is FO-06, which is only safe after FO-02. Without it, 300 s gives no protection against Ruru restarts at all.
- Revisit with measured data once Ruru's monitor history exists, by minimising f_host·(L + 6) + Σ max(0, Dᵢ − (L − 7)) + f_restart·R. If p95 outages are under about 100 s and host losses exceed about 4 a year, 120 s becomes better.

**Do not shorten the lease arbitrarily:** a shorter lease converts brief Ruru or WAN blips into outages and failovers.

---

## 7. SwiftBot integration assessment

**How SwiftBot holds the lease:**
- Lease calls go through the vendored RuruClient (pinned `574cb55`, with lease code identical to Ruru HEAD).
- It runs its own renewal loop: every 5 s, or every 2 s after a missed attempt (`ClusterCoordinator.swift:288-290`).
- Each renewal is capped at the local deadline.
- Everything uses `ContinuousClock` with send-time deadlines.
- A 409 demotes immediately; other errors are retried until the deadline (`AppModel+MeshRecovery.swift:86-100`).
- The node ID is a UUID plus an Ed25519 key in the legacy login Keychain.
- Pairing issues node-bound tokens, but a manually entered shared token is still accepted.

### SB-01 — "Stay as Primary when Ruru is unreachable" removes the deadline gate
**High (Critical if "fixed") · Confirmed · Working tree only, not in 2.0.1**

- **Location:** `Sources/SwiftBot/DiscordService.swift:12-23`. `outputAllowed = outputEnabled && (allowsOutputPastLeaseDeadline || now < deadline)`. Integrator-verified.
- **Wiring:** `AppModel+MeshRecovery.swift:219-222` (`setAllowsOutputPastLeaseDeadline(policy == .stayPrimary)`); `ClusterCoordinator.swift:491-500`; `swiftmesh.js:257-266`.
- **Problem:**
  - The UI promises "Standby Macs still will not promote without Ruru". That is false when only the Primary loses Ruru: the Standby reaches Ruru, acquires after expiry, and both bots post.
  - Today RuruClient still throws `ownershipLost` at the deadline, so the node demotes within about 2–5 s. But in that window, and longer after wake or App Nap, output is no longer gated.
  - The new tests inject `.unreachable(stillValid:false)`, which the real renew loop never produces. A future "fix" that makes them match would create lasting split-brain.
- **Remediation:** remove the policy and the bypass. The only safe "stay primary" is a longer lease.

### SB-02 — Output is checked before rate-limit and network waits, not at send time
**High · Confirmed · In 2.0.1**

- **Where the check sits:** `outputAllowed` is read before `DiscordRESTTransport.perform`.
- **What can happen afterwards:**
  - the rate limiter can wait up to 60 s per hop (`DiscordRateLimiter.swift:47,84-114`);
  - a 429 is retried 3 times (`DiscordRESTTransport.swift:144-151`);
  - session timeouts are 60 s, or 90 s for multipart.
- **Only two paths re-check at send time:** sweep deletes and rank-emoji installs re-check via `canSend` (`DiscordService.swift:989-1042,1104-1107`).
- **In-flight work is not drained:** in-flight sends are not cancelled on demotion, and the handback freeze drains only automations (`AppModel+MeshRecovery.swift:407-420`).
- **Impact:** posts and moderation actions can land after the deadline, or after a handback commit while the new owner is already active. Automatic handback happens after a 60 s stability window, so this is not rare.
- **Remediation:**
  - Re-check `canSend` plus the output generation immediately before each mutating request and after every wait.
  - Give mutating requests timeouts of 5 s or less.
  - Stop output about 15 s before the lease deadline.
  - Cancel and drain in-flight sends before handback commit or release.

### SB-05 — Duplicate node identity on the SwiftBot side
**High · Confirmed (pairs with FO-01)**

- There is no single-instance lock.
- Mesh sync accepts equal terms (`ClusterCoordinator.swift:4157,4191`).
- The legacy Keychain copies with migration or clone (SEC-A-02).
- **Remediation:**
  - A process-lifetime `flock`.
  - Bind the enrollment to the hardware UUID, and re-enroll if it changes.
  - Use the data-protection Keychain.

### Other SwiftBot findings

| ID | Severity | Finding | Remediation |
|---|---|---|---|
| SB-04 | Medium | Demotion does not tear down voice: `meshDidDemote` only disconnects the gateway (`AppModel+MeshRecovery.swift:462-473`); only `stopBot` calls `disconnectVoice` (`AppModel.swift:1147-1150`). Queued TTS keeps playing and recording continues | Gate voice and announcer output on the lease, and disconnect voice on demotion |
| SB-03 | Medium | No will-sleep handler, so every Primary sleep is a 300 s or longer outage. Sends parked in the rate limiter resume after wake without a re-check. No App Nap opt-out | Will-sleep: close output, drain, release. Re-check after every wait (SB-02) |
| SB-06 | Medium (accepted, with concrete windows) | The Standby pulls state every 15 s (`AppModel+Cluster.swift:338-359`) and scheduled rules catch up anything due in the last 300 s (`AutomationService.swift:1319-1363`). A run in the old owner's last ~15 s fires again. Only rank posts use `nonce` + `enforce_nonce` | Deterministic nonce + `enforce_nonce` on every message create; push the journal and cursors as soon as they change |
| SB-07 | Low | The lease client uses `URLSession.shared`, which follows redirects (`AppModel+MeshRecovery.swift:59`) | Use the existing no-redirect ephemeral session |
| SB-08 | Low | 401/403 are treated as "unreachable", so a revoked token keeps output for up to ~298 s | Treat 401/403 as lost |
| SB-09 | Low | `hasActiveOwnership` and `acceptsClusterWrites` ignore the deadline (`ClusterCoordinator.swift:427-433`) | Read the deadline |
| SB-10 | Low | A renew reply that arrives after the old deadline makes the node demote but skip the release, so Ruru holds an unused lease for up to L | Release whenever a grant is known |
| SB-13 | Low | A new RuruClient instance (term 0) is created on every reconfigure. If the saved term is ahead of Ruru's, every takeover acquires and releases forever (FO-10) | Persist the term; get a distinct error from Ruru |
| SB-12 / SB-14 | Low / Info | Handback freeze drops gateway events. A shared token can act as any node | Require node tokens for SwiftMesh |

### Exclusive side-effect inventory (abridged)

| Path | Guard | Checked at send time? | Safe after expiry? |
|---|---|---|---|
| Message create, edit, delete, reactions, DMs, moderation (`DiscordService.swift:306-598,1385-1461`) | `outputAllowed` | **No** (SB-02) | Mostly |
| Sweep bulk delete, rank emoji | `outputAllowed` + `canSend` | Yes | Yes |
| Gateway events: commands, AI, wiki (`GatewayEventDispatcher.swift:234-281`) | Fresh deadline read at dispatch | At dispatch | Yes, but long AI calls then hit SB-02 |
| Automations, scheduled rules (`AutomationService.swift:355-487`) | Ownership + output, per step | Per step | Mostly; duplicates on failover (SB-06) |
| Voice, announcer, recording (`AppModel+Voice.swift:363-392`) | **None** | **No** | **No** (SB-04) |
| WebUI writes on a Standby (`AdminWebServer.swift:2816-2829`) | Router read-only when managed or expired | Yes | Yes |
| Mesh config mutation, job results | Ownership flag, no deadline | No | Small window (SB-09) |
| Main gateway | Standby never IDENTIFYs | — | Yes |

**Verified sound:**
- Send-time `ContinuousClock` deadlines, re-read on every check.
- On `.lost`, output is closed before release (`ClusterCoordinator.swift:3057-3076`).
- The Standby never opens the Discord gateway.
- The handback protocol: freeze → catch-up → idempotent commit → old owner demotes and releases → target acquires, with Ed25519 identity checks.
- The preferred primary only polls acquire and never steals.
- Mesh sync rejects lower terms.
- Ambiguous automation steps are held, not replayed.
- The WebUI is read-only on a Standby.
- The XCTest Keychain is in memory.

**Where Discord cannot fence:** Discord has no fencing token, and an HTTP request already on the wire cannot be recalled. The practical mitigations, in order:
1. Check the deadline immediately before each request, with a budget larger than the request timeout.
2. Use short timeouts for mutating requests.
3. Use idempotency through `nonce` + `enforce_nonce` on message creates (Discord's de-duplication window is a few minutes; `enforce_nonce` behaviour should be confirmed against current Discord documentation).
4. De-duplicate on interaction IDs; Discord accepts only one initial interaction response.
5. Sync automation cursors immediately.

**Boundary:** Ruru's core (WitnessKit, LeaseStore, RuruClient) contains nothing SwiftBot-specific. Two small leaks exist in Ruru's *app* layer: the 300 s SwiftBot template, and alert text that hardcodes "SwiftBot-reported" (`RuruAlerts.swift:230-234,291-294`). None of the remediations above requires SwiftBot-specific logic in Ruru.

---

## 8. Preliminary concerns: verdicts

| Hypothesis | Verdict | Finding |
|---|---|---|
| Legacy shared service tokens undermine node credential isolation | **Confirmed (High)** | SEC-N-01 |
| Duplicate node IDs let independent installations share one ownership identity | **Confirmed (High), measured** | FO-01, SB-05 |
| Public HTTP traffic shares connection capacity with critical lease operations | **Confirmed (High, availability), measured** | SEC-N-04 |
| Public health checks perform unnecessarily expensive database work | **Confirmed, measured** | SEC-N-03 |
| The Swift client library does not consistently enforce HTTPS | **Confirmed (Low)**: scheme not enforced, redirects followed | SEC-N-09, SB-07 |
| Credential replacement and rollback have concurrency or persistence issues | **Mostly dismissed.** Persist-before-release and rollback are correct. Residual issues: a failed prune isn't retried (SEC-N-08), overlapping reconfigures fail rather than queue, rotation grace hands the new token to the old holder (SEC-N-02), and re-pairing replaces silently (SEC-N-07) | — |
| WebAuthn enrollment state transitions have concurrency edge cases | **Confirmed in shelved code only** (registration not bound to its enrolment); not shipped | SEC-A-19 |
| The single-authority design causes unnecessary downtime during an isolated Ruru outage | **Confirmed for restarts** (FO-06). For network outages, the 300 s lease already rides through about 293 s. Failover during a Ruru outage is impossible by design | FO-06, §11 |

---

## 9. Fault-injection methodology and results

**Environment:**
- DevMini, Apple M1, 16 GB, macOS 27.2.1, Xcode 27.0.
- Ruru `main` `1bf3304`; its core is identical to v0.2.0.
- Run in a disposable copy with a private DerivedData. Loopback only, temporary databases, no Keychain.

**Harness** (sources kept outside the repository, in the session scratch area):
- **Authority:** a separate process running the real `LeaseStore` + `WitnessHTTPServer` on a real DuckDB 1.1.3 file. It can be SIGKILLed or reopened.
- **Participants:** separate processes running the **published RuruClient** `maintain()` unmodified. RuruClient accepts `http://127.0.0.1`, itself a symptom of SEC-N-09.
  - A worker performs a simulated side effect only while `now < lease.deadline`.
  - Effects are written to a shared log with term, begin and landing times on `CLOCK_MONOTONIC_RAW`.
- **Fault proxy:** one per participant. It can reset, blackhole or drop requests or responses (including "lost successful grant"), add delay or jitter, and duplicate or reorder.
- **Invariants were checked exactly over continuous time, not sampled:**
  - belief-interval overlap between distinct processes;
  - term monotonicity;
  - authority-side grant overlap, bracketed by proxy timestamps;
  - a fenced resource (rejects lower terms);
  - an unfenced resource standing in for Discord (stale landings, concurrent pairs, effects landing after their deadline).
- Most runs use a 10 s lease (the minimum), with some at 30 s. 300 s behaviour is extrapolated analytically (§6).

**Results:**

| Scenario | Safety | Key measurements |
|---|---|---|
| Baseline (10 s, 30 s) | ✅ | Renewal p50 30–55 ms, p99 ≤ 60 ms (loopback, including the DuckDB commit) |
| Primary crash (SIGKILL) | ✅ | Failover: L = 10, mean 9.3 s / max 10.5 s (1 s retry), mean 10.7 s / max 13.3 s (5 s retry); L = 30, mean 29.5 s / max 31.8 s |
| Standby crash | ✅ | No interruption |
| Authority SIGKILL and restart | ✅ | Interruption 10.5 s (L = 10), 30.3 s (L = 30) — FO-06 |
| Repeated authority restarts | ✅ | Interruption 23 s; quarantine re-applied each time |
| Ruru unreachable (blackhole or reset) | ✅ | Owner stops at its deadline; recovery 0.6–2.3 s after heal |
| Owner partitioned | ✅ | Failover 9.0–9.2 s |
| One-way response loss | ✅ safety / ❌ liveness | No owner for 52.8 s with a fast-retrying partitioned node (CH-01) |
| Intermittent loss | ✅ | 8/45 renewal failures, no ownership loss |
| Response latency 0.5–3 s; 2 s jittered both ways | ✅ | No loss |
| Response latency 8.5 s (L = 10) | ✅ | Owner correctly stopped; one transition |
| Lost successful responses (50 %, 90 %) | ✅ | No overlap; 3 same-term re-adoptions after restart (old process dead) |
| Duplicated and reordered requests | ✅ | — |
| Simultaneous participant restarts | ✅ | — |
| SIGSTOP of the owner (pause) | ⚠ expected | 3 effects landed up to 3.99 s after the deadline; 15 overlapping unfenced pairs; **fencing rejected all 3** (FO-13) |
| **Duplicate identity** | ❌ | **30.0 s overlap, 97 concurrent unfenced pairs, same term** (FO-01) |
| **Zombie and relaunch, same identity** | ❌ | **16.5 s overlap** (FO-01) |
| Credential rotation and revocation | ✅ | Standby valid 7.7 s after revocation; no post-revocation grant |
| Lease duration change | ✅ | Quarantine after lengthening = new length (30 s); never shortened early |
| **Database corruption (22 variants)** | ❌ for 4 WAL variants | See FO-02. All DB-file, marker and WAL-tail-flip variants fail closed |
| Disk full (24 MB image) | ✅ fails closed | No grant beyond the acknowledged term; stays 503 after space is freed, until reopen (DISK-01) |
| Backup restore after live-DB loss | ✅ | Quarantine 300.0 s; first owner at 302 s; terms raised above every acknowledged term (live 7 → restored > 7) |
| 400 concurrent acquires × 6 rounds | ✅ | Exactly one 200 per round; 31 × 409; the rest refused by the 32-connection cap; p50 120–147 ms |
| `/health`, unauthenticated, web, coordination, slowloris and mixed floods | ✅ safety / ❌ availability | See SEC-N-03/04 |
| 120 graceful failover cycles | ✅ | Max no-owner gap 0.2 s; no oscillation |
| 15 crash failover cycles | ✅ | Max gap 10.3 s |
| Randomized (seeds 101, 202, 303; 3–5 min each) | ✅ except pause effects in 101 | No authority overlap; 2 oscillations (A→B→A within 60 s) under faults |

**In every one of the 100+ runs, the authority itself never issued a grant to node Y while node X's grant was provably live.** One "possible" overlap in the revocation scenario fell within the 77 ms timestamp bracket uncertainty, and participants' belief intervals did not overlap.

**Resources:**
- Authority RSS 45 MB idle, 161 MB under request floods; CPU about 200 % under the `/health` flood.
- The slowloris attack costs the authority only 1.3 % CPU, which makes it cheap for an attacker.
- Weeks-long soak testing was not performed.

**Not tested** (and why):
- A real power cut: needs the hardware. WAL truncation stands in for it.
- Real macOS sleep and wake on either side: needs the hardware. `ContinuousClock` semantics were reviewed instead.
- Cloudflare tunnel behaviour under flood: production tunnel excluded by the ground rules.
- Migration Assistant or clone copying Keychain items.
- App Nap.
- 300 s leases end-to-end: runtime.
- SwiftBot itself: running its tests kills the live bot.
- Weeks-long memory growth.

---

## 10. Operational resilience assessment

| Area | Current state | Risk and recommendation |
|---|---|---|
| Startup after reboot | User-session app; the `SMAppService` login item is opt-in; no pre-login daemon | Requires auto-login; see SEC-A-13 for the FileVault trade-off. Document the chosen arrangement; consider a LaunchAgent with `KeepAlive` for crash restart |
| Crash recovery | No supervisor; an orphaned cloudflared survives (SEC-A-03) | Reap cloudflared at launch. An external watchdog is needed, because a crashed Ruru cannot alert |
| Sleep and power | No sleep assertion (FO-12); UPS recommended in docs only | A UPS for the Mac **and** the router/ONT. Idle-sleep assertion while serving. Every restart costs an outage until FO-06 is fixed |
| Power loss | Can lose acknowledged grants (FO-02) | P0 startup term bump and minimum quarantine |
| Tunnel failure | Health-check driven cloudflared restart after 3 failed public checks (`TunnelManager.swift:263-293`) | A flood can trigger needless restarts (SEC-N-03) |
| Internet failure | The owner rides out about 293 s at L = 300; no failover during the outage | By design |
| Database recovery | Fails closed on most damage; restore raises terms by 1e6 and quarantines 300 s | WAL damage fails *open* (FO-02) |
| Disk exhaustion | Fails closed, then stays 503 until restart (DISK-01) | Alert on disk space; guided restart |
| Watchdog and monitoring | SwiftBot observes Ruru only from its own Mac | Add an independent external HTTPS check of `/health` (after making it cheap) through a provider that alerts by a separate path, e.g. push or SMS, not only Discord |
| Alert delivery under partial failure | Alerts leave from the Ruru Mac | If the Ruru Mac or its WAN is down, nothing alerts — hence the external check |
| Long-running stability | 8 GB growth reported once (OPERATIONS.md); diagnostics now include RSS | Not soak-tested here; schedule a multi-week RSS trend check |
| Updates | Sparkle restart = Ruru restart, so ownership ends (FO-06) | Fix FO-06, or schedule updates in quiet windows |

---

## 11. Is Ruru an unacceptable single point of failure?

**For safety, no.** Clients fail closed, so a Ruru outage never by itself produces split-brain.

**For availability, it is a real single point of failure.**
- The bot outage per Ruru outage of length D is max(0, D − (L − 7)).
- Every Ruru restart is an outage today.
- Failover is impossible while Ruru is down.
- Estimated availability for a Mac mini on residential power and broadband without a UPS is roughly 99.5–99.9 %, i.e. 9–44 h a year. That is an estimate; measure it from monitor history.

**Options, in recommended order:**

1. **Harden the existing single authority:** FO-01, FO-02, FO-05, FO-06, UPS, external monitoring. Highest value, lowest complexity. **Do this first.**
2. A hosted Mac (about 99.95 %, still a single point of failure).
3. If more is needed: **a single strongly consistent hosted object**, such as a Cloudflare Durable Object per service, or a conditional-write store.
   - Use the Kubernetes pattern: a standby takes over only after observing the same record version unchanged for L on its own monotonic clock, and the owner stops at send + L − m.
   - This needs a non-Swift runtime and is an architecture decision.
4. A three-node etcd or Consul cluster only with three genuinely independent sites.
5. **Reject:** a home-grown Raft implementation.
6. **Never:** multiple independent Ruru authorities, or clients that fall back to another authority.

---

## 12. Failure-mode and recovery matrix

| # | Scenario | Ruru | Client | Safety | Availability / recovery |
|---|---|---|---|---|---|
| 1 | Owner app crash, relaunch on same host | Same grant, same term | Resumes | OK only if the old process is dead (FO-01) | Relaunch time |
| 2 | Owner host power loss or partition | Lease runs to expiry | Standby acquires | OK | ≤ L + 6 s (measured 31.8 s at L = 30) |
| 3 | Owner graceful stop | Release | Standby acquires | OK | ≤ 6 s (measured 0.2 s) |
| 4 | Owner paused (SIGSTOP, sleep, App Nap) | Successor granted | Effects already past their check may land | Residual (FO-13) | ≤ L + 6 s |
| 5 | Duplicate node ID | Both renew | Both act | **Violated** (FO-01) | — |
| 6 | Ruru crash, update or reboot | Quarantine L; renewals 503 | Owner stops at its deadline | OK | Gap ≈ R + L today (FO-06) |
| 7 | Ruru Mac sleeps for S | Leases expire | Owners stop; race on wake | OK | max(0, S − L + 7) |
| 8 | Ruru WAN or tunnel down for D | — | Owner rides L − 7 | OK | max(0, D − L + 7) + poll |
| 9 | Asymmetric partition, owner's responses lost | Keeps extending or re-granting the owner | Owner stops | OK | **Standby starved** (CH-01) |
| 10 | Unauthenticated flood or slowloris | Renewals rejected | Owner stops at its deadline | OK | Outage for the flood duration (SEC-N-03/04) |
| 11 | Disk full | Rollback, 503 | Stops at deadline | OK, fails closed | Free space + restart + L (DISK-01) |
| 12 | DB file, header or marker corrupt | Refuses to open | Unavailable | OK | Restore + 300 s |
| 13 | **WAL lost, truncated or damaged; power loss** | **Opens with older terms, 0 s quarantine** | Old owner still valid | **Violated** (FO-02) | — |
| 14 | Restore on the same Mac | Terms + 1e6, 300 s quarantine | — | OK | Restore + 300 s |
| 15 | Cloned or second authority | Diverging terms | Cannot tell | **Violated** (FO-05) | — |
| 16 | Node revoked while owning | 401; row stays live | Stops at deadline | OK | Others wait ≤ L |
| 17 | Lease length changed | Applies at next renewal; never shortens | — | OK | — |
| 18 | Lost acquire or renew response | Committed | Retry gets the same grant | OK | Others wait ≤ L if the requester died |
| 19 | Delayed release after same-node re-acquire | Release accepted | Unaware | **Violated** (FO-03) | — |
| 20 | Shared-token holder releases the owner | Accepted | Owner gets 409, stops | Takeover (SEC-N-01) | — |
| 21 | Orphaned cloudflared plus port squat | Impostor answers | Trusts forged grants | **Violated** (SEC-A-03) | — |
| 22 | Preferred-primary handback | Owner drains and releases | Target acquires | OK, except in-flight sends (SB-02) | ≤ 6 s |
| 23 | Wall-clock change | No lease effect | No lease effect | OK | Token grace shifts (SEC-N-08) |

---

## 13. Performance findings

- **Renewal latency** on loopback, M1: p50 30–55 ms, p99 ≤ 60 ms. This is dominated by the DuckDB commit and WAL fsync. A 2012 Intel mini, and F_FULLFSYNC, will add more; measure on the target before choosing timeouts.
- **Under floods:** p50 98 ms with an unauthenticated lease flood; 757 ms with a mixed flood; **total failure** with a `/health` flood or 32 idle connections.
- **400 concurrent acquires:** p50 120–147 ms for the 32 admitted; correct single winner each time.
- **Memory:** authority RSS 45 MB idle, 161 MB peak under floods. DuckDB budgets of 128 MB (leases) and 32 MB (alerts) do not cap the process.
- **`/health` costs** a full snapshot: three queries including two window functions over up to 32 × 256 events.
- **Every renewal is a durable write.** That includes a `node_names` scan-and-delete, which could move out of the hot path.

---

## 14. Architectural limitations

These are accepted or inherent:

1. **No fencing for external services.** Discord and voice cannot reject stale terms. Lease expiry plus send-time checks reduce the overlap window but cannot eliminate it under process pauses (FO-13, measured 4–9 s).
2. **No failover while the authority is unavailable.** This is the price of fail-closed single-authority safety.
3. **Safety depends on monotonic clock *rates*, not clock agreement.** This is sound for macOS `ContinuousClock`, provided the margin exceeds drift, which it does by a wide margin.
4. **One authority per database** is enforced only by file locks on one Mac. Nothing prevents a second authority elsewhere (FO-05).
5. **Identity is self-asserted.** Node identity is a durable secret plus a node ID; without host binding it can be cloned (FO-01, SEC-A-02).
6. **Single-tenant admission.** All services share one actor, one DuckDB connection and one connection pool, so isolation between services holds for ownership, not for availability.

---

## 15. Recommended regression tests

**Permanent CI (deterministic, fast).** These use temporary DuckDB files, a test clock and the router; no Keychain or network.

1. Duplicate identity:
   - characterise the shared grant today;
   - with `instanceID`: 409 for a different instance, legacy clients unchanged, relaunch with the same instance immediate.
2. WAL deleted, truncated or tail-damaged after SIGKILL → reopen grants a term greater than every acknowledged term, and quarantine ≥ the configured length. **This blocks release.**
3. A released-only database still quarantines; the startup term bump is durable; a flush failure returns 503.
4. Shared token naming a paired node → 403 on every route; switch off → 401.
5. Admission: a renew succeeds with 32 idle sockets; `/health` answers while the actor is busy; the fifth `/health` → 429; a timed-out request never reaches `apply`.
6. Late release with a stale `leaseID` rejected.
7. During quarantine, the stored owner renews; others get 503; restored rows refuse renewal.
8. Revocation hook between auth and `apply` → no grant.
9. One-way response loss → standby acquires within L + poll.
10. Per-cluster quarantine and stale-row clearing.
11. RuruClient: an `http://non-loopback` endpoint throws; cross-host redirects are not followed; the token is redacted in descriptions.
12. Pairing: a duplicate node ID can't be approved without the flag; throttling is per source.
13. Rotation without grace: the old token gets 401 everywhere.
14. `validate_release`: Sparkle ≥ minimum safe version; `SUVerifyUpdateBeforeExtraction` present; distribution signature, Team ID, entitlements and stapling checked; cloudflared hash matches.
15. A randomized interleaving property test: a port of the failover reviewer's model with seeded loss, duplication, delay and restarts, asserting S1′, S2, S4 and S5.

**Nightly or pre-release chaos** (the harness from §9, minutes per run):
- primary, standby and authority crash;
- partitions;
- latency;
- floods;
- 120 failover cycles;
- randomized seeds;
- disk full;
- backup restore.

**SwiftBot** (outside the live-bot host):
- a send parked in the rate limiter past the deadline must not post;
- demotion stops voice and TTS;
- a second process fails the single-instance lock;
- the "Stay as Primary" tests must not exist.

**Manual drills** on the real deployment, recorded in OPERATIONS.md:
- a power cut on the Ruru mini;
- sleep and wake of each Mac;
- a tunnel outage;
- a full-clone migration;
- `csrutil` and boot-args review.

---

## 16. Prioritised remediation roadmap

### P0 — Immediate ownership safety and critical security

| # | Item | Findings |
|---|---|---|
| 1 | **Do not ship SwiftBot's "Stay as Primary" policy**; remove the output bypass | SB-01 |
| 2 | Ruru: on every start, raise all terms by a fixed K and quarantine for ≥ the longest *configured* lease, in one fully flushed transaction; add the WAL-damage regression test | FO-02 |
| 3 | SwiftBot: process-lifetime single-instance lock before any Ruru call | FO-01, SB-05 |
| 4 | Operational: Cloudflare WAF rate-limit rule on `/health` and `/v1/pair*` | SEC-N-03/04 |
| 5 | Operational: a UPS for the Ruru Mac and its network path; never run the SwiftBot binary on the live host | FO-02, FO-01 |

### P1 — Next patch release (Ruru 0.2.1 / SwiftBot 2.0.2)

| # | Item | Findings |
|---|---|---|
| 6 | `F_FULLFSYNC` after COMMIT, before replying (or a DuckDB upgrade that does it) | FO-02 |
| 7 | Cheap `/health`; reserve lease capacity; cancel timed-out routing; 503 at the cap | SEC-N-03/04 |
| 8 | Ruru `instanceID` (detect and alert) | FO-01 |
| 9 | Shared token cannot act as a paired node; per-service disable switch; correct OPERATIONS.md | SEC-N-01, SEC-N-10 |
| 10 | Reap an orphaned cloudflared at launch; alert if the port is already bound | SEC-A-03 |
| 11 | Sparkle ≥ 2.9.6 (prefer 2.10.1); `SUVerifyUpdateBeforeExtraction` YES | SEC-A-01, SEC-A-06 |
| 12 | SwiftBot: re-check `canSend` immediately before each mutating Discord request and after waits; short timeouts; drain before handback commit or release; gate and tear down voice on demotion | SB-02, SB-04 |
| 13 | `leaseID` on release | FO-03 |
| 14 | "Rotate and revoke now"; refuse silent re-pair replacement | SEC-N-02, SEC-N-07 |
| 15 | RuruClient: enforce HTTPS and no redirects; SwiftBot: no-redirect session; 401/403 treated as lost | SEC-N-09, SB-07, SB-08 |

### P2 — Short-term hardening

- Let the current owner renew during quarantine. Only after item 6. (FO-06)
- Authority ID bound to the hardware UUID, pinned by clients. (FO-05)
- Acquire backoff for partitioned nodes. (CH-01)
- Per-cluster quarantine and stale-row clearing. (FO-07)
- Per-source pairing throttle (SEC-N-06); auth-layer expiry for the previous shared token (SEC-N-08).
- Per-token lease write rate limit. (SEC-N-05)
- Data-protection Keychain, or documented token rotation after migration. (SEC-A-02, SB-05)
- `beginActivity` idle-sleep and latency assertion while serving. Needs owner approval. (FO-12)
- SwiftBot: deterministic nonces on all message creates; immediate journal sync; will-sleep handler. (SB-06, SB-03)
- Distribution checks in `validate_release`; cloudflared signature verification and hash; actions pinned by SHA; pinned XcodeGen. (SEC-A-07/08/14)
- Ephemeral sessions for secret-bearing requests; 0600 exports; cloudflared environment allow-list and metrics off. (SEC-A-09/10/12)
- Doc corrections. (FO-14)
- Disk-full recovery. (DISK-01)

### P3 — Longer-term architecture

- Per-product Sparkle EdDSA keys and a signed feed. (SEC-A-05/06)
- Dedicated standard-user deployment account. (SEC-A-13)
- External monitoring with an independent alert path.
- Optional eligibility gate and anti-flap alerting. (FO-17)
- Only if measured availability falls short: a single strongly consistent hosted authority (§11).
- Before any WebUI revival, fix SEC-A-19.

---

## 17. Outstanding questions and residual risks

1. **Real power-loss behaviour** of the target Mac mini's storage under plain `fsync`. Reproduced here only by WAL truncation.
2. **Whether Migration Assistant, Time Machine and CCC copy** the SwiftBot node identity and Ruru tokens in practice. Strongly suggested by TN3137; not exercised.
3. **OCLP SIP and AMFI state** on the deployed mini (SEC-A-04).
4. **Cloudflare behaviour under flood:** origin connection reuse, request buffering, and whether a free-plan WAF rule is enough.
5. **`Task.sleep(nanoseconds:)` clock in SwiftBot's rate limiter** across sleep, and Discord's `enforce_nonce` semantics. Both are from documentation memory; verify against current docs.
6. **Weeks-long memory and CPU** behaviour; the 8 GB incident remains unexplained.
7. **The released 0.2.0 SwiftBot / Ruru pairing** was not exercised end-to-end, because running SwiftBot tests kills the live bot.

**Residual risks after the full roadmap:**
- the process-pause window for unfenceable Discord side effects;
- no failover while the single authority is down;
- trust in the ShipHook signing pipeline;
- same-user compromise of the Ruru Mac.

---

## 18. Conclusions

**Is Ruru secure enough for its intended deployment?**
- **Conditionally.**
- No authentication bypass, injection, SSRF or secret disclosure was found. The release is Developer ID signed, notarised and stapled.
- But an anonymous attacker who knows the hostname can deny service and prevent failover. The always-on shared token is a single credential with full takeover power. A local process can impersonate the authority after a crash.
- With the P0 WAF rule, and the P1 admission and shared-token fixes, it would be adequate for a home-lab, two-node deployment.

**Is exclusive ownership reliably enforced?**
- **Between distinct, correctly identified participants on intact storage: yes.** This is reproduced across 100+ fault-injection runs with no authority-issued overlap.
- **Not in general.** Duplicate identity (measured 30 s overlap), WAL loss or power loss (measured term reissue with no quarantine), a delayed release, a shared token or a port squat can each break it.
- The first two are realistic in this deployment.

**Are failover and failback dependable?**
- **Mostly.**
- Crash failover takes L plus a poll, as designed. Graceful handback takes under 1 s and did not oscillate over 120 cycles.
- Weak points:
  - every Ruru restart drops the owner;
  - one-way response loss can starve the standby;
  - SwiftBot can still emit in-flight sends after its deadline or after handback commit.

**Is Ruru suitable for unattended production operation?**
- **Not yet without operator-side measures:** a UPS, auto-start, external monitoring with an independent alert path, and a WAF rate limit.
- It also needs the P0/P1 fixes for storage regression and admission starvation. Today a power cut or a determined anonymous client can respectively break safety or availability while nobody is watching.

**Do any findings warrant an immediate patch release?**
- **Yes:**
  - **Ruru 0.2.1:** startup term bump + minimum quarantine (FO-02), cheap `/health` + admission reservation (SEC-N-03/04), Sparkle ≥ 2.9.6.
  - **SwiftBot:** a single-instance lock (FO-01/SB-05), and SB-01 kept out of any release.
- The remaining P1 items can follow in the same or the next patch.
- None of these fixes requires a rewrite or a new dependency.

---

*Supporting material (not committed):*
- *per-reviewer findings;*
- *the fault-injection harness sources and logs;*
- *the failover model `model.py`.*

*All are in this session's scratch area. The harness can be added under `Tests/` if you want it as a permanent nightly suite.*
