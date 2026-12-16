# Remote Access development build · fault tests

16 December 2026 · Local loopback, disposable data. [Rehearsal and rerun record](README.md#fault-tests).
See the [measurement method](../CHAOS_METHODOLOGY.md) for timing uncertainty
and the distinction between valid ownership and a simulated external action.
Use the latest completed run of each scenario. Renewals include deliberate
network and storage failures. The browser workload was measured separately.

| Scenario | Seconds | Participant overlaps | Term violations | Definite / possible authority overlaps | Late actions | Stale actions rejected by fencing | Unfenced concurrent / stale | Failed / attempted renewals |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 00-smoke | 3.4 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 1 |
| 01-baseline-10s | 40.4 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 16 |
| 01-baseline-30s | 60.9 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 7 |
| 02-primary-crash-10s-retry1s | 64.8 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 4 |
| 02-primary-crash-10s-retry5s | 53.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 1 |
| 02-primary-crash-30s-retry5s | 113.9 | 0 | 0 | 0 / 1 | 0 | 0 | 0 / 0 | 0 / 2 |
| 03-standby-crash | 30.3 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 12 |
| 04-authority-sigkill | 7.7 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 2 |
| 04-authority-sigkill-30s | 7.0 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 05-authority-reopen-inprocess | 7.0 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 2 |
| 06-repeated-authority-reopen | 19.7 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 7 |
| 06-repeated-authority-sigkill | 20.4 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 8 |
| 07-ruru-unreachable-blackhole | 30.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 1 / 3 |
| 07-ruru-unreachable-reset | 28.0 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 7 / 9 |
| 08-owner-partition-blackhole | 32.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 1 / 9 |
| 08-owner-partition-reset | 31.2 | 0 | 0 | 0 / 1 | 0 | 0 | 0 / 0 | 7 / 15 |
| 09-owner-responses-lost-blackhole-retry1000 | 74.5 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 25 |
| 09-owner-responses-lost-reset-retry1000 | 74.8 | 0 | 0 | 0 / 6 | 0 | 0 | 0 / 0 | 0 / 24 |
| 09-owner-responses-lost-reset-retry250 | 74.5 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 25 |
| 11-intermittent-loss | 90.5 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 13 / 48 |
| 12-latency-request-and-response-2s-jitter | 45.3 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 17 |
| 12-latency-response-0.5s | 37.4 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 15 |
| 12-latency-response-0.95s | 37.4 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 15 |
| 12-latency-response-1.5s | 37.4 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 15 |
| 12-latency-response-3.0s | 37.5 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 11 |
| 12-latency-response-8.5s | 37.5 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 2 |
| 13-lost-success-responses-0.5 | 56.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 11 |
| 13-lost-success-responses-0.9 | 55.5 | 0 | 0 | 0 / 1 | 0 | 0 | 0 / 0 | 0 / 9 |
| 14-duplicate-reorder | 74.8 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 2 / 29 |
| 15-simultaneous-restarts | 42.0 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 4 |
| 16-sigstop-owner | 50.3 | 0 | 0 | 0 / 0 | 3 | 3 | 15 / 3 | 0 / 7 |
| 17-duplicate-identity | 30.8 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 12 |
| 17b-zombie-restart-same-identity | 21.0 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 8 |
| 18-credential-rotation-revocation | 28.9 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 7 / 14 |
| 19-lease-duration-change | 44.6 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 4 |
| 20-corruption-base-clean | 19.4 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-base-sigkill | 64.6 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-db-and-wal-deleted-markers-kept | 0.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-db-deleted-marker-kept | 0.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-db-header-flip | 0.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-db-middle-flip | 0.3 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-db-tail-flip | 0.3 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-db-truncated-half | 0.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-db-zero-length | 0.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-highwater-deleted | 0.3 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-highwater-flip | 0.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-highwater-rolled-back | 0.3 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-intact | 10.8 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-clean-marker-deleted | 0.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-db-and-wal-deleted-markers-kept | 0.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-db-deleted-marker-kept | 0.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-db-header-flip | 0.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-db-middle-flip | 11.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-db-tail-flip | 0.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-db-truncated-half | 0.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-db-zero-length | 0.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-highwater-deleted | 0.3 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-highwater-flip | 0.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-highwater-rolled-back | 0.3 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-intact | 11.0 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-marker-deleted | 0.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-wal-deleted | 10.9 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-wal-middle-flip | 0.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-wal-tail-flip | 0.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-wal-truncated-half | 10.8 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 20-corruption-sigkill-wal-truncated-last-64B | 10.8 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 21-disk-full | 32.5 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 7 / 10 |
| 22-backup-restore | 312.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 1 |
| 23-concurrent-acquires | 3.2 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 24a-flood-health | 46.1 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 19 |
| 24b-flood-unauth-renew | 45.9 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 19 |
| 24c-flood-web | 46.0 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 1 / 19 |
| 24d-flood-coordination | 46.8 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 1 / 19 |
| 24e-slowloris-24 | 46.9 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 19 |
| 24e-slowloris-32 | 45.8 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 18 |
| 24e-slowloris-64 | 46.0 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 19 |
| 24f-slowloris-64-lease30 | 75.7 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 9 |
| 24g-flood-mixed | 46.7 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 19 |
| 25-failover-cycles-graceful | 57.9 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 0 |
| 25b-failover-cycles-crash | 169.5 | 0 | 0 | 0 / 2 | 0 | 0 | 0 / 0 | 0 / 5 |
| 26a-random-seed101-lease10 | 303.3 | 0 | 0 | 0 / 0 | 5 | 1 | 22 / 1 | 12 / 107 |
| 26b-random-seed202-lease10-nosuspend | 188.3 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 2 / 63 |
| 26c-random-seed303-lease30 | 243.4 | 0 | 0 | 0 / 0 | 0 | 0 | 0 / 0 | 0 / 8 |
