| scenario | dur s | overlaps | term viol | auth definite/possible | fenced rej | unfenced conc/stale | trans | losses | max gap s | no-owner s | renew server p50/95/99/max ms | renew fail/total |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 00-smoke | 3 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 65/65/65/65(n=1) | 0/1 |
| 01-baseline-10s | 40 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 45/73/99/99(n=16) | 0/16 |
| 01-baseline-30s | 60 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 45/71/71/71(n=7) | 0/7 |
| 02-primary-crash-10s-retry1s | 61 | 0 | 0 | 0/0 | 0 | 0/0 | 5 | 0 | 10.22 | 46.1 | 69/73/73/73(n=3) | 0/3 |
|   ↳ {"failoverMax": 10.255125749999998, "failoverMean": 9.2594163748, "failoverSeconds": [10.255125749999998, 10.008918665999998, 9.904165957999998, 8.208990917000001, 7.919880582999999]} |||||||||||||
| 02-primary-crash-10s-retry5s | 55 | 0 | 0 | 0/0 | 0 | 0/0 | 4 | 0 | 13.46 | 44.7 | 37/37/37/37(n=2) | 0/2 |
|   ↳ {"failoverMax": 13.48926675, "failoverMean": 11.2163018335, "failoverSeconds": [13.48926675, 13.03023375, 8.859173209, 9.486533625]} |||||||||||||
| 02-primary-crash-30s-retry5s | 119 | 0 | 0 | 0/0 | 0 | 0/0 | 3 | 0 | 34.93 | 92.9 | 79/79/79/79(n=2) | 0/2 |
|   ↳ {"failoverMax": 34.95503258299999, "failoverMean": 31.003467375, "failoverSeconds": [34.95503258299999, 32.46314933400001, 25.592220208]} |||||||||||||
| 03-standby-crash | 30 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 35/72/76/76(n=12) | 0/12 |
| 04-authority-sigkill | 7 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 81/81/81/81(n=2) | 0/2 |
|   ↳ {"interruptionFromFirstCrashS": 0.276623292, "recoveryAfterLastRestartS": 0.00015725} |||||||||||||
| 04-authority-sigkill-30s | 7 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
|   ↳ {"interruptionFromFirstCrashS": 0.261747, "recoveryAfterLastRestartS": 0.000412583} |||||||||||||
| 05-authority-reopen-inprocess | 7 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 84/84/84/84(n=2) | 0/2 |
|   ↳ {"interruptionFromFirstCrashS": 0.218105959, "recoveryAfterLastRestartS": 0.00010925} |||||||||||||
| 06-repeated-authority-reopen | 20 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 75/86/86/86(n=7) | 1/8 |
|   ↳ {"interruptionFromFirstCrashS": 13.075558917, "recoveryAfterLastRestartS": 0.000347875} |||||||||||||
| 06-repeated-authority-sigkill | 20 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 69/85/85/85(n=8) | 0/8 |
|   ↳ {"interruptionFromFirstCrashS": 13.584159667, "recoveryAfterLastRestartS": 0.000295125} |||||||||||||
| 07-ruru-unreachable-blackhole | 30 | 0 | 0 | 0/0 | 0 | 0/0 | 1 | 1 | 15.18 | 15.2 | 67/67/67/67(n=2) | 1/3 |
|   ↳ {"recoveryAfterHealS": 2.341534791} |||||||||||||
| 07-ruru-unreachable-reset | 28 | 0 | 0 | 0/0 | 0 | 0/0 | 1 | 1 | 12.86 | 12.9 | 98/98/98/98(n=2) | 7/9 |
|   ↳ {"recoveryAfterHealS": 0.188385291} |||||||||||||
| 08-owner-partition-blackhole | 31 | 0 | 0 | 0/0 | 0 | 0/0 | 1 | 1 | 1.68 | 1.7 | 39/69/69/69(n=8) | 1/9 |
|   ↳ {"failoverS": 8.854835791} |||||||||||||
| 08-owner-partition-reset | 31 | 0 | 0 | 0/0 | 0 | 0/0 | 1 | 1 | 1.36 | 1.4 | 96/104/104/104(n=8) | 7/15 |
|   ↳ {"failoverS": 8.7148675} |||||||||||||
| 09-owner-responses-lost-blackhole-retry1000 | 75 | 0 | 0 | 0/0 | 0 | 0/0 | 1 | 1 | 4.45 | 4.4 | 60/104/110/110(n=26) | 0/26 |
| 09-owner-responses-lost-reset-retry1000 | 75 | 0 | 0 | 0/0 | 0 | 0/0 | 1 | 1 | 9.53 | 9.5 | 56/109/113/113(n=29) | 0/29 |
| 09-owner-responses-lost-reset-retry250 | 75 | 0 | 0 | 0/33 | 0 | 0/0 | 1 | 1 | 19.11 | 19.1 | 55/105/111/111(n=25) | 0/25 |
| 11-intermittent-loss | 90 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 51/82/99/99(n=38) | 8/46 |
| 12-latency-request-and-response-2s-jitter | 45 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/17 |
| 12-latency-response-0.5s | 37 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/15 |
| 12-latency-response-0.95s | 38 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/15 |
| 12-latency-response-1.5s | 37 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/15 |
| 12-latency-response-3.0s | 38 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/11 |
| 12-latency-response-8.5s | 37 | 0 | 0 | 0/0 | 0 | 0/0 | 1 | 2 | 15.50 | 26.8 | - | 0/2 |
| 13-lost-success-responses-0.5 | 55 | 0 | 0 | 0/0 | 0 | 0/0 | 2 | 0 | 10.07 | 29.7 | 63/98/106/106(n=12) | 0/12 |
| 13-lost-success-responses-0.9 | 55 | 0 | 0 | 0/0 | 0 | 0/0 | 2 | 1 | 17.24 | 34.2 | 47/94/99/99(n=17) | 0/17 |
| 14-duplicate-reorder | 74 | 0 | 0 | 0/0 | 0 | 0/0 | 5 | 5 | 1.31 | 4.1 | - | 1/29 |
| 15-simultaneous-restarts | 42 | 0 | 0 | 0/0 | 0 | 0/0 | 3 | 0 | 10.07 | 29.8 | 61/61/61/61(n=4) | 0/4 |
|   ↳ {"ownerlessAfterRestartS": [10.084399167, 10.088181875, 9.702584875]} |||||||||||||
| 16-sigstop-owner | 49 | 0 | 0 | 0/0 | 3 | 15/3 | 3 | 3 | 1.77 | 4.4 | 97/110/110/110(n=7) | 0/7 |
| 17-duplicate-identity | 30 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 57/94/99/99(n=12) | 0/12 |
| 17b-zombie-restart-same-identity | 21 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 49/110/110/110(n=8) | 0/8 |
| 18-credential-rotation-revocation | 26 | 0 | 0 | 0/0 | 0 | 0/0 | 1 | 1 | 1.54 | 1.5 | 46/70/70/70(n=6) | 7/13 |
| 19-lease-duration-change | 44 | 0 | 0 | 0/0 | 0 | 0/0 | 1 | 0 | 15.36 | 15.4 | 75/86/86/86(n=4) | 0/4 |
| 20-corruption-base-clean | 17 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-base-sigkill | 60 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-and-wal-deleted-markers-kept | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-deleted-marker-kept | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-header-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-middle-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-tail-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-truncated-half | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-zero-length | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-highwater-deleted | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-highwater-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-highwater-rolled-back | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-intact | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-marker-deleted | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-and-wal-deleted-markers-kept | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-deleted-marker-kept | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-header-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-middle-flip | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-tail-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-truncated-half | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-zero-length | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-highwater-deleted | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-highwater-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-highwater-rolled-back | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-intact | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-marker-deleted | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-wal-deleted | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-wal-middle-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-wal-tail-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-wal-truncated-half | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-wal-truncated-last-64B | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 21-disk-full | 32 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 1 | 15.38 | 15.4 | 97/100/100/100(n=3) | 6/9 |
| 22-backup-restore | 310 | 0 | 0 | 0/0 | 0 | 0/0 | 7 | 6 | 303.04 | 303.9 | 31/31/31/31(n=1) | 0/1 |
| 23-concurrent-acquires | 3 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 24a-flood-health | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 92/135/136/136(n=19) | 0/19 |
| 24b-flood-unauth-renew | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 91/119/167/167(n=19) | 0/19 |
| 24c-flood-web | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 99/167/170/170(n=19) | 0/19 |
| 24d-flood-coordination | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 86/131/166/166(n=19) | 0/19 |
| 24e-slowloris-24 | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 60/100/101/101(n=18) | 0/18 |
| 24e-slowloris-32 | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 54/70/97/97(n=19) | 0/19 |
| 24e-slowloris-64 | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 62/113/113/113(n=19) | 0/19 |
| 24f-slowloris-64-lease30 | 76 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 87/148/148/148(n=9) | 0/9 |
| 24g-flood-mixed | 47 | 0 | 0 | 0/0 | 0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 109/150/199/199(n=19) | 0/19 |
| 25-failover-cycles-graceful | 58 | 0 | 0 | 0/0 | 0 | 0/0 | 120 | 120 | 0.27 | 18.7 | - | 0/0 |
| 25b-failover-cycles-crash | 172 | 0 | 0 | 0/0 | 0 | 0/0 | 15 | 0 | 10.25 | 142.1 | 100/105/105/105(n=5) | 0/5 |
|   ↳ {"failoverS": {"max": 10.284941708, "min": 8.394741875, "p50": 9.682786875, "p95": 10.133026959}} |||||||||||||
| 26a-random-seed101-lease10 | 303 | 0 | 0 | 0/0 | 0 | 0/0 | 9 | 8 | 28.57 | 69.1 | 52/141/346/517(n=82) | 10/97 |
| 26b-random-seed202-lease10-nosuspend | 183 | 0 | 0 | 0/0 | 0 | 0/0 | 4 | 4 | 17.32 | 36.0 | 47/90/92/92(n=47) | 2/60 |
| 26c-random-seed303-lease30 | 243 | 0 | 0 | 0/0 | 0 | 0/0 | 6 | 5 | 48.93 | 52.0 | 88/314/436/436(n=13) | 3/18 |
