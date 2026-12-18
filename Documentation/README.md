# Ruru documentation

Ruru is an independent native macOS ownership authority for SwiftBot and other participating services.

- [0.3.0 validation and remaining release checks](Audit/2026-12/validation/README.md)
- [Passkey-only WebUI plan](WEB_UI.md) and [remote management checklist](WEB_UI_ACCEPTANCE.md) — [setup and recovery for the opt-in development build](REMOTE_ACCESS.md)
- [Managed services guide](MANAGED_SERVICES.md) — create or join a service, transfer ownership, diagnose sync and monitor across sites
- [Ruru and SwiftBot implementation plan](RURU_SWIFTBOT_PLAN.md) — phased service management, WAN sync, monitoring, migration and validation
- [Getting started](SETUP.md) — installation, bot pairing, Cloudflare, and service behaviour
- [Ownership and storage](STORAGE.md) — lease guarantees, database safety, and replacing an old authority
- [Operations and recovery](OPERATIONS.md) — unreachable Ruru, failure drills and backup restore
- [Lease references and fencing validation](LEASE_REFERENCES.md) — upstream inspiration, licensing and stale-owner scenarios
- [Other app integrations](INTEGRATIONS.md) — independent service groups and the lease protocol
- [Development](DEVELOPMENT.md) — Xcode builds, tests, and isolated preview
- [Releases](RELEASING.md) — universal binaries, signing, packaging, and release notes
- [Architecture](ARCHITECTURE.md) — app and authority responsibilities
- [Coordination direction](COORDINATION.md) — shared capabilities and extension boundaries
- [Long-term coordination plan](FUTURE_COORDINATION.md) — six phases, private networking research, workload safety and SwiftBot Rewind
- [Resource catalogue API](COORDINATION_API.md) — opt-in reporting, location reads and client limits
- [Individual server credentials](SERVER_IDENTITY.md) — original design for fresh pairing on each Mac. See [managed services](MANAGED_SERVICES.md) for current behaviour.
- [SwiftBot recordings review](SWIFTBOT_RECORDINGS_REVIEW.md) — current multi-node blockers and a staged Ruru integration
- [Design](DESIGN.md) — SwiftBot console patterns and macOS 15 requirements
- [Roadmap and development log](ROADMAP.md) — future priorities, completed work and validation limits
