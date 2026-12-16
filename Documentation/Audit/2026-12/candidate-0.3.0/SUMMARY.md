| scenario | dur s | overlaps | term viol | auth definite/possible | fenced rej | late accepted/total late | unfenced conc/stale | trans | losses | max gap s | no-owner s | renew server p50/95/99/max ms | renew fail/total |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 00-smoke | 3 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 63/63/63/63(n=1) | 0/1 |
| 01-baseline-10s | 40 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 46/93/104/104(n=16) | 0/16 |
| 01-baseline-30s | 62 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 63/93/93/93(n=7) | 0/7 |
| 02-primary-crash-10s-retry1s | 60 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 5 | 0 | 9.96 | 45.0 | 34/68/68/68(n=3) | 0/3 |
|   ↳ {"failoverMax": 10.000406249999997, "failoverMean": 9.033463166599999, "failoverSeconds": [10.000406249999997, 9.497724250000001, 9.702744499999998, 8.036143666, 7.930297167]} ||||||||||||||
| 02-primary-crash-10s-retry5s | 51 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 4 | 0 | 11.41 | 41.2 | 183/183/183/183(n=2) | 0/2 |
|   ↳ {"failoverMax": 11.425587833, "failoverMean": 10.32296055175, "failoverSeconds": [10.874635166000001, 11.425587833, 8.907884999999998, 10.083734208]} ||||||||||||||
| 02-primary-crash-30s-retry5s | 120 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 3 | 0 | 33.59 | 93.2 | 100/100/100/100(n=2) | 0/2 |
|   ↳ {"failoverMax": 33.624001917, "failoverMean": 31.091808361333335, "failoverSeconds": [33.624001917, 32.177861542, 27.473561625]} ||||||||||||||
| 03-standby-crash | 30 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 51/66/105/105(n=12) | 0/12 |
| 04-authority-sigkill | 8 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 196/276/276/276(n=3) | 0/3 |
|   ↳ {"interruptionFromFirstCrashS": 1.027076875, "recoveryAfterLastRestartS": 0.088630541} ||||||||||||||
| 04-authority-sigkill-30s | 7 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
|   ↳ {"interruptionFromFirstCrashS": 0.354598333, "recoveryAfterLastRestartS": 0.040481625} ||||||||||||||
| 05-authority-reopen-inprocess | 8 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 83/83/83/83(n=2) | 0/2 |
|   ↳ {"interruptionFromFirstCrashS": 0.555123083, "recoveryAfterLastRestartS": 0.071312708} ||||||||||||||
| 06-repeated-authority-reopen | 21 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 71/209/209/209(n=8) | 1/9 |
|   ↳ {"interruptionFromFirstCrashS": 14.248509583, "recoveryAfterLastRestartS": 0.048902542} ||||||||||||||
| 06-repeated-authority-sigkill | 22 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 85/113/113/113(n=6) | 4/10 |
|   ↳ {"interruptionFromFirstCrashS": 14.468310542, "recoveryAfterLastRestartS": 0.045432791} ||||||||||||||
| 07-ruru-unreachable-blackhole | 31 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 15.66 | 15.7 | 104/104/104/104(n=2) | 1/3 |
|   ↳ {"recoveryAfterHealS": 2.8706055} ||||||||||||||
| 07-ruru-unreachable-reset | 29 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 1 | 13.70 | 13.7 | 90/90/90/90(n=2) | 7/9 |
|   ↳ {"recoveryAfterHealS": 0.932272667} ||||||||||||||
| 08-owner-partition-blackhole | 33 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 1.87 | 1.9 | 84/456/456/456(n=8) | 1/9 |
|   ↳ {"failoverS": 9.192823709} ||||||||||||||
| 08-owner-partition-reset | 31 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 1.19 | 1.2 | 77/122/122/122(n=8) | 7/15 |
|   ↳ {"failoverS": 8.51777525} ||||||||||||||
| 09-owner-responses-lost-blackhole-retry1000 | 75 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 4.29 | 4.3 | 55/91/115/115(n=26) | 0/26 |
| 09-owner-responses-lost-reset-retry1000 | 75 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 21.80 | 21.8 | 43/79/104/104(n=25) | 0/25 |
| 09-owner-responses-lost-reset-retry250 | 75 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 20.79 | 20.8 | 49/114/237/237(n=25) | 0/25 |
| 11-intermittent-loss | 90 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 74/191/339/339(n=35) | 13/48 |
| 12-latency-request-and-response-2s-jitter | 47 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/17 |
| 12-latency-response-0.5s | 38 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/15 |
| 12-latency-response-0.95s | 39 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/15 |
| 12-latency-response-1.5s | 38 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/15 |
| 12-latency-response-3.0s | 38 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/11 |
| 12-latency-response-8.5s | 38 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 2 | 15.24 | 27.1 | - | 0/2 |
| 13-lost-success-responses-0.5 | 56 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 3 | 0 | 13.31 | 35.8 | 72/150/150/150(n=10) | 0/10 |
| 13-lost-success-responses-0.9 | 56 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 23.17 | 34.5 | 102/455/455/455(n=10) | 0/10 |
| 14-duplicate-reorder | 75 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 5 | 5 | 1.88 | 6.2 | - | 1/29 |
| 15-simultaneous-restarts | 41 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 3 | 0 | 9.68 | 28.8 | 49/88/88/88(n=4) | 0/4 |
|   ↳ {"ownerlessAfterRestartS": [9.687090667, 9.449658459, 9.723291208]} ||||||||||||||
| 16-sigstop-owner | 49 | 0 | 0 | 0/0 | 3 | 0/3 | 15/3 | 3 | 3 | 1.63 | 4.4 | 54/94/94/94(n=7) | 0/7 |
| 17-duplicate-identity | 30 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 73/94/98/98(n=12) | 0/12 |
| 17b-zombie-restart-same-identity | 21 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 49/98/98/98(n=8) | 0/8 |
| 18-credential-rotation-revocation | 26 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 1.40 | 1.4 | 68/108/108/108(n=6) | 7/13 |
| 19-lease-duration-change | 44 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 0 | 15.73 | 15.7 | 80/89/89/89(n=4) | 0/4 |
| 20-corruption-base-clean | 16 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-base-sigkill | 60 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-and-wal-deleted-markers-kept | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-deleted-marker-kept | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-header-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-middle-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-tail-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-truncated-half | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-db-zero-length | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-highwater-deleted | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-highwater-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-highwater-rolled-back | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-intact | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-clean-marker-deleted | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-and-wal-deleted-markers-kept | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-deleted-marker-kept | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-header-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-middle-flip | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-tail-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-truncated-half | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-db-zero-length | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-highwater-deleted | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-highwater-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-highwater-rolled-back | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-intact | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-marker-deleted | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-wal-deleted | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-wal-middle-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-wal-tail-flip | 0 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-wal-truncated-half | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 20-corruption-sigkill-wal-truncated-last-64B | 11 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 21-disk-full | 32 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 1 | 15.24 | 15.2 | 26/28/28/28(n=3) | 7/10 |
| 22-backup-restore | 310 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 7 | 6 | 303.06 | 303.8 | 32/32/32/32(n=1) | 0/1 |
| 23-concurrent-acquires | 3 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 24a-flood-health | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 63/110/239/239(n=18) | 0/18 |
| 24b-flood-unauth-renew | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 86/303/638/638(n=19) | 0/19 |
| 24c-flood-web | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 74/109/137/137(n=18) | 0/18 |
| 24d-flood-coordination | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 90/332/1047/1047(n=18) | 0/18 |
| 24e-slowloris-24 | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 46/118/133/133(n=18) | 0/18 |
| 24e-slowloris-32 | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 43/64/93/93(n=19) | 0/19 |
| 24e-slowloris-64 | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 50/87/90/90(n=19) | 0/19 |
| 24f-slowloris-64-lease30 | 76 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 49/173/173/173(n=9) | 0/9 |
| 24g-flood-mixed | 47 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 76/140/177/177(n=19) | 0/19 |
| 25-failover-cycles-graceful | 65 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 120 | 120 | 0.51 | 25.3 | - | 0/0 |
| 25b-failover-cycles-crash | 168 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 15 | 0 | 10.06 | 138.5 | 33/64/64/64(n=5) | 0/5 |
|   ↳ {"failoverS": {"max": 10.097495875, "min": 7.810463375, "p50": 9.592061917, "p95": 9.985814083}} ||||||||||||||
| 26a-random-seed101-lease10 | 303 | 0 | 0 | 0/0 | 1 | 0/1 | 29/1 | 6 | 7 | 22.53 | 50.3 | 44/93/137/151(n=87) | 12/103 |
| 26b-random-seed202-lease10-nosuspend | 183 | 0 | 0 | 0/1 | 0 | 0/0 | 0/0 | 4 | 3 | 21.38 | 57.9 | 49/117/216/216(n=37) | 11/57 |
| 26c-random-seed303-lease30 | 243 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 2 | 2 | 181.84 | 183.0 | 35/35/35/35(n=2) | 1/5 |
