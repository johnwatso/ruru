# App model refactor validation

16–17 December 2026 NZDT · Apple M1 · macOS 27.2.1 · Xcode 27.0

Ran `Scripts/Chaos/run_chaos.sh --full` against the working tree based on `f321df5`. All 39 tests passed in one run with no retries. The 21 scenario, 3 storage, 10 load and 3 randomized tests produced the 83 scenario records below. The two additional authority campaign tests covered real-clock takeover and 1,200 simulated ticks with 1,367 exclusivity checks.

RuruChaos runs WitnessKit and RuruClient on loopback with temporary databases. It does not load the SwiftUI app model. The refactor left those components and the chaos harness unchanged.

After the campaign, the Ruru scheme passed 387 WitnessKit tests and 23 RuruClient tests. A [new app-model test](../../../../Tests/WitnessKitTests/WitnessAppModelTests.swift) used an isolated preview model and a real temporary lease store. It forced the durable stop to fail during service removal. The model preserved the service, paired node, control revision and lease, then cleared its busy flag. Retrying stopped the service at the existing term and removed the pairing without changing the lease. The preview bypasses live Keychain and listener operations.

## Findings

- No simultaneous participant ownership, definite conflicting grants, decreasing or reused terms, or late work accepted by the simulated receiver checking terms.
- Two handovers had ambiguous grant timing. In 09 (lost replies), the proxy forwarded the next acquire 7.18 ms before the latest possible prior expiry. In 25b (crash, terms 12 to 13), that window was 38.40 ms. The corresponding replies arrived 43.66 ms and 40.29 ms after the latest possible expiry. The proxy cannot establish the exact grant times. The old owner's last simulated action finished 9.17 s and 9.34 s before the new owner's first action, respectively.
- Scenario 16 deliberately suspended an owner during work. All three late actions were rejected when the receiver checked terms. Without that check the actions would have landed up to 4.09 s late. This expected result explains the scenario's stricter `safetyHolds=false` flag despite a passing test.
- The [previous 0.3.0 run](../candidate-0.3.0/README.md#fault-campaign) also saw a late action in 26a and a timing ambiguity in 26b. Neither recurred in those scenarios. The longest gap in 26c was 43.78 s, previously 181.84 s. Process scheduling varies across runs. These results do not resolve the earlier release hold.
- All 104 renewals during the nine traffic floods succeeded. Each original owner stayed valid throughout. The highest per-run client p95 was 124.4 ms. All 120 graceful handovers and 15 crash failovers completed. Disk exhaustion and corruption checks passed. Restore waited out the 300 s quarantine and granted term 2,000,008 after 301.04 s, above the prior high of 7.

## Scenario results

The gap is the longest interval without a participant reporting valid ownership. Failed renewals include deliberate outages. Flood-window counts above cover only the injected traffic interval. The table counts every renewal in each scenario.

| Scenario | Duration (s) | Possible grant overlaps | Late actions | Rejected by term | Longest gap (s) | Failed renewals / attempts |
|---|---:|---:|---:|---:|---:|---:|
| 00-smoke | 4.5 | 0 | 0 | 0 | 0.00 | 0 / 1 |
| 01-baseline-10s | 40.4 | 0 | 0 | 0 | 0.00 | 0 / 16 |
| 01-baseline-30s | 60.4 | 0 | 0 | 0 | 0.00 | 0 / 7 |
| 02-primary-crash-10s-retry1s | 61.7 | 0 | 0 | 0 | 10.23 | 0 / 3 |
| 02-primary-crash-10s-retry5s | 48.3 | 0 | 0 | 0 | 11.64 | 0 / 1 |
| 02-primary-crash-30s-retry5s | 116.9 | 0 | 0 | 0 | 34.34 | 0 / 2 |
| 03-standby-crash | 30.0 | 0 | 0 | 0 | 0.00 | 0 / 12 |
| 04-authority-sigkill | 7.0 | 0 | 0 | 0 | 0.00 | 0 / 2 |
| 04-authority-sigkill-30s | 7.0 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 05-authority-reopen-inprocess | 7.0 | 0 | 0 | 0 | 0.00 | 0 / 2 |
| 06-repeated-authority-reopen | 20.2 | 0 | 0 | 0 | 0.00 | 1 / 8 |
| 06-repeated-authority-sigkill | 20.6 | 0 | 0 | 0 | 0.00 | 2 / 9 |
| 07-ruru-unreachable-blackhole | 29.8 | 0 | 0 | 0 | 15.09 | 1 / 3 |
| 07-ruru-unreachable-reset | 27.9 | 0 | 0 | 0 | 13.16 | 7 / 9 |
| 08-owner-partition-blackhole | 31.1 | 0 | 0 | 0 | 1.16 | 1 / 9 |
| 08-owner-partition-reset | 30.9 | 0 | 0 | 0 | 1.17 | 7 / 15 |
| 09-owner-responses-lost-blackhole-retry1000 | 74.4 | 0 | 0 | 0 | 3.99 | 0 / 26 |
| 09-owner-responses-lost-reset-retry1000 | 74.5 | 1 | 0 | 0 | 9.05 | 0 / 29 |
| 09-owner-responses-lost-reset-retry250 | 74.5 | 0 | 0 | 0 | 19.86 | 0 / 24 |
| 11-intermittent-loss | 90.3 | 0 | 0 | 0 | 0.00 | 10 / 46 |
| 12-latency-request-and-response-2s-jitter | 45.4 | 0 | 0 | 0 | 0.00 | 0 / 17 |
| 12-latency-response-0.5s | 37.4 | 0 | 0 | 0 | 0.00 | 0 / 15 |
| 12-latency-response-0.95s | 37.5 | 0 | 0 | 0 | 0.00 | 0 / 15 |
| 12-latency-response-1.5s | 37.4 | 0 | 0 | 0 | 0.00 | 0 / 15 |
| 12-latency-response-3.0s | 37.5 | 0 | 0 | 0 | 0.00 | 0 / 11 |
| 12-latency-response-8.5s | 37.4 | 0 | 0 | 0 | 15.28 | 0 / 2 |
| 13-lost-success-responses-0.5 | 55.5 | 0 | 0 | 0 | 10.20 | 0 / 13 |
| 13-lost-success-responses-0.9 | 55.6 | 0 | 0 | 0 | 25.13 | 0 / 4 |
| 14-duplicate-reorder | 76.2 | 0 | 0 | 0 | 2.54 | 2 / 29 |
| 15-simultaneous-restarts | 41.5 | 0 | 0 | 0 | 9.96 | 0 / 4 |
| 16-sigstop-owner | 50.9 | 0 | 3 | 3 | 2.05 | 0 / 7 |
| 17-duplicate-identity | 30.4 | 0 | 0 | 0 | 0.00 | 0 / 12 |
| 17b-zombie-restart-same-identity | 20.5 | 0 | 0 | 0 | 0.00 | 0 / 8 |
| 18-credential-rotation-revocation | 28.1 | 0 | 0 | 0 | 1.73 | 7 / 14 |
| 19-lease-duration-change | 43.9 | 0 | 0 | 0 | 15.69 | 0 / 4 |
| 20-corruption-base-clean | 16.3 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-base-sigkill | 59.9 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-db-and-wal-deleted-markers-kept | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-db-deleted-marker-kept | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-db-header-flip | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-db-middle-flip | 0.2 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-db-tail-flip | 0.2 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-db-truncated-half | 0.2 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-db-zero-length | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-highwater-deleted | 0.2 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-highwater-flip | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-highwater-rolled-back | 0.2 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-intact | 10.6 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-clean-marker-deleted | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-db-and-wal-deleted-markers-kept | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-db-deleted-marker-kept | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-db-header-flip | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-db-middle-flip | 10.6 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-db-tail-flip | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-db-truncated-half | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-db-zero-length | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-highwater-deleted | 0.2 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-highwater-flip | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-highwater-rolled-back | 0.2 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-intact | 10.6 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-marker-deleted | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-wal-deleted | 10.6 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-wal-middle-flip | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-wal-tail-flip | 0.1 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-wal-truncated-half | 10.6 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 20-corruption-sigkill-wal-truncated-last-64B | 10.6 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 21-disk-full | 32.0 | 0 | 0 | 0 | 15.40 | 7 / 10 |
| 22-backup-restore | 307.9 | 0 | 0 | 0 | 301.49 | 0 / 1 |
| 23-concurrent-acquires | 2.7 | 0 | 0 | 0 | 0.00 | 0 / 0 |
| 24a-flood-health | 45.8 | 0 | 0 | 0 | 0.00 | 0 / 18 |
| 24b-flood-unauth-renew | 45.7 | 0 | 0 | 0 | 0.00 | 0 / 18 |
| 24c-flood-web | 45.7 | 0 | 0 | 0 | 0.00 | 0 / 18 |
| 24d-flood-coordination | 45.8 | 0 | 0 | 0 | 0.00 | 0 / 18 |
| 24e-slowloris-24 | 45.8 | 0 | 0 | 0 | 0.00 | 0 / 18 |
| 24e-slowloris-32 | 45.8 | 0 | 0 | 0 | 0.00 | 0 / 19 |
| 24e-slowloris-64 | 45.8 | 0 | 0 | 0 | 0.00 | 0 / 19 |
| 24f-slowloris-64-lease30 | 75.8 | 0 | 0 | 0 | 0.00 | 0 / 9 |
| 24g-flood-mixed | 46.7 | 0 | 0 | 0 | 0.00 | 0 / 19 |
| 25-failover-cycles-graceful | 57.2 | 0 | 0 | 0 | 0.25 | 0 / 0 |
| 25b-failover-cycles-crash | 170.1 | 1 | 0 | 0 | 10.68 | 0 / 5 |
| 26a-random-seed101-lease10 | 303.4 | 0 | 0 | 0 | 24.24 | 8 / 88 |
| 26b-random-seed202-lease10-nosuspend | 184.3 | 0 | 0 | 0 | 17.25 | 5 / 64 |
| 26c-random-seed303-lease30 | 243.3 | 0 | 0 | 0 | 43.78 | 3 / 16 |
