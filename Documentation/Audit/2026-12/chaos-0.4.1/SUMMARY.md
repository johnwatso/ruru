# Ruru 0.4.1 fault campaign

**Release gate failed.** In 26a the simulated receiver that checks only lease terms accepted an expired action. The [release rule](../../../RELEASING.md#build-and-validate) allows the deliberate negative control in 16 only. The stable build remains available pending review. Treat deployment validation as outstanding.

ShipHook published [0.4.1 (2026121816)](https://github.com/johnwatso/ruru/releases/tag/v0.4.1) at 16:30 NZDT on 18 December 2026 while the suite was running. The loopback campaign used `Scripts/Chaos/run_chaos.sh --full` on an isolated checkout of `ba7cd405f99d7579651e08117e50ea4e7f92e999` with temporary storage. [Runner results](progress.txt) use NZDT. The distributed ZIP has SHA-256 `6eda7bcbea93c7126550becd95299c111533224d9c5d9488540e39f115ebd471`.

## What happened in 26a

The test used seed 101, a ten-second lease, worker suspensions and authority faults. All 94 grants seen in 26a matched authority decisions.

- Worker `B#4` began action 67 under term 4 with 5.527 seconds left on the client deadline. The test suspended the process about 56 ms later. On resumption, the action landed **5.336 seconds after the deadline**. The receiver's highest observed term remained 4. The first term 5 action landed 4.517 seconds later.
- Worker `A#1` finished a term 7 action 4.179 seconds late. The receiver had already observed term 8 and rejected that action.

The [late action records](late-effects.jsonl) use monotonic nanosecond offsets relative to each action's client deadline. A negative value precedes that deadline. `firstHigherTermLandNs` describes delivery at the receiver, independent of when the authority granted ownership. The receiver model accepts an action if its term equals or exceeds the highest term observed so far. Replaying actions in delivery order reproduced the summary counts.

The [earlier 0.3.0 candidate](../candidate-0.3.0/README.md#fault-campaign) also saw a late action in 26a, which the term check rejected. Replaying a seed fixes the schedule of injected faults but cannot fix OS scheduling. The deterministic expiry regression and application-confirmed takeover both passed in this run. Application confirmation does not fence an external write.

Before deployment, review how each integration handles in-flight work across suspension, including whether a downstream receiver can enforce an expiry or deduplicate actions. Rehearse dispatch, cancellation and resumption with an isolated receiver and repeat the full gate. This run sent no real Discord actions. It cannot establish what an external service would have accepted.

## Campaign results

**40 of 41 tests passed.** The 23 scenario, three storage, ten load and two authority tests passed. Two of three randomized tests passed. The real-clock takeover took 10.20 seconds for a ten-second lease. The seeded authority test covered 1,200 ticks and 61 terms.

Across [84 scenario summaries](all-summaries.jsonl) there were zero participant overlaps, zero definite or possible authority overlaps, zero decreasing terms and zero term reuse. Of 29,269 synthetic actions, five landed late. The receiver rejected all three in scenario 16 and one of the two in 26a.

All 83 scenarios in the [0.2.1 baseline](../fixed-chaos-0.2.1/SUMMARY.md) ran again, plus application-confirmed takeover. The baseline showed the same three rejected effects in 16 and no rejected or stale landings in 26a. The longest ownership gap in 26c grew from 48.93 to 180.37 seconds under injected faults. These gaps measure time without observed ownership. Application outage duration remains unknown.

The table shows the number of late actions accepted by the term check over all late arrivals. The unfenced column counts concurrent action pairs and arrivals after a newer term in a model without receiver checks. Neither count measures concurrent lease ownership.

| scenario | dur s | overlaps | term viol | auth definite/possible | fenced rej | late accepted/total late | unfenced conc/stale | trans | losses | max gap s | no-owner s | renew server p50/95/99/max ms | renew fail/total |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 00-smoke | 4 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 29/29/29/29(n=1) | 0/1 |
| 01-baseline-10s | 40 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 45/94/95/95(n=16) | 0/16 |
| 01-baseline-30s | 60 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 74/96/96/96(n=7) | 0/7 |
| 02-primary-crash-10s-retry1s | 61 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 5 | 0 | 10.48 | 46.4 | 31/45/45/45(n=3) | 0/3 |
|   ↳ {"failoverMax": 10.513242834, "failoverMean": 9.314215191799999, "failoverSeconds": [10.513242834, 10.308103958, 9.331227625, 8.451216375, 7.967285167]} ||||||||||||||
| 02-primary-crash-10s-retry5s | 63 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 4 | 0 | 14.91 | 52.6 | 40/40/40/40(n=2) | 0/2 |
|   ↳ {"failoverMax": 14.934183375, "failoverMean": 13.17518364575, "failoverSeconds": [14.934183375, 13.817811458, 9.630728458, 14.318011292]} ||||||||||||||
| 02-primary-crash-30s-retry5s | 116 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 3 | 0 | 32.05 | 89.6 | 98/98/98/98(n=2) | 0/2 |
|   ↳ {"failoverMax": 32.061486083999995, "failoverMean": 29.894490597666664, "failoverSeconds": [32.061486083999995, 29.306677459, 28.315308250000005]} ||||||||||||||
| 03-standby-crash | 30 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 50/95/96/96(n=12) | 0/12 |
| 04-authority-sigkill | 7 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 55/55/55/55(n=2) | 0/2 |
|   ↳ {"interruptionFromFirstCrashS": 0.306658917, "recoveryAfterLastRestartS": 0.02131125} ||||||||||||||
| 04-authority-sigkill-30s | 7 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
|   ↳ {"interruptionFromFirstCrashS": 0.28185675, "recoveryAfterLastRestartS": 0.029625917} ||||||||||||||
| 05-authority-reopen-inprocess | 7 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 44/44/44/44(n=2) | 0/2 |
|   ↳ {"interruptionFromFirstCrashS": 0.22896, "recoveryAfterLastRestartS": 0.010345625} ||||||||||||||
| 06-repeated-authority-reopen | 20 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 53/93/93/93(n=7) | 0/7 |
|   ↳ {"interruptionFromFirstCrashS": 13.037715542, "recoveryAfterLastRestartS": 0.017072459} ||||||||||||||
| 06-repeated-authority-sigkill | 20 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 53/93/93/93(n=8) | 0/8 |
|   ↳ {"interruptionFromFirstCrashS": 13.586963916, "recoveryAfterLastRestartS": 0.023271} ||||||||||||||
| 07-ruru-unreachable-blackhole | 30 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 14.87 | 14.9 | 53/53/53/53(n=2) | 1/3 |
|   ↳ {"recoveryAfterHealS": 2.184831667} ||||||||||||||
| 07-ruru-unreachable-reset | 28 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 1 | 13.42 | 13.4 | 47/47/47/47(n=2) | 7/9 |
|   ↳ {"recoveryAfterHealS": 0.588020417} ||||||||||||||
| 08-owner-partition-blackhole | 31 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 1.33 | 1.3 | 54/98/98/98(n=8) | 1/9 |
|   ↳ {"failoverS": 8.623728417} ||||||||||||||
| 08-owner-partition-reset | 31 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 1.18 | 1.2 | 56/97/97/97(n=8) | 7/15 |
|   ↳ {"failoverS": 8.499210209} ||||||||||||||
| 09-owner-responses-lost-blackhole-retry1000 | 75 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 3.92 | 3.9 | 48/93/97/97(n=26) | 0/26 |
| 09-owner-responses-lost-reset-retry1000 | 75 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 10.38 | 10.4 | 50/98/99/99(n=29) | 0/29 |
| 09-owner-responses-lost-reset-retry250 | 75 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 20.84 | 20.8 | 37/79/96/96(n=25) | 0/25 |
| 11-intermittent-loss | 90 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 53/95/96/96(n=36) | 13/49 |
| 12-latency-request-and-response-2s-jitter | 45 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/17 |
| 12-latency-response-0.5s | 37 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/15 |
| 12-latency-response-0.95s | 37 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/15 |
| 12-latency-response-1.5s | 37 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/15 |
| 12-latency-response-3.0s | 37 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/11 |
| 12-latency-response-8.5s | 37 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 2 | 15.39 | 26.9 | - | 0/2 |
| 13-lost-success-responses-0.5 | 56 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 3 | 0 | 11.73 | 32.7 | 45/92/96/96(n=13) | 0/13 |
| 13-lost-success-responses-0.9 | 56 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 3 | 1 | 17.35 | 37.7 | 40/56/123/123(n=13) | 0/13 |
| 14-duplicate-reorder | 75 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 5 | 5 | 2.52 | 8.2 | - | 1/27 |
| 15-simultaneous-restarts | 41 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 3 | 0 | 9.80 | 28.8 | 50/90/90/90(n=4) | 0/4 |
|   ↳ {"ownerlessAfterRestartS": [9.415297083, 9.816743375, 9.718212917]} ||||||||||||||
| 16-sigstop-owner | 50 | 0 | 0 | 0/0 | 3 | 0/3 | 15/3 | 3 | 3 | 2.04 | 5.1 | 55/94/94/94(n=7) | 0/7 |
| 17-duplicate-identity | 30 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 53/93/96/96(n=12) | 0/12 |
| 17b-zombie-restart-same-identity | 20 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 54/90/90/90(n=8) | 0/8 |
| 18-credential-rotation-revocation | 28 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 1.44 | 1.4 | 57/95/95/95(n=7) | 7/14 |
| 19-lease-duration-change | 43 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 0 | 15.41 | 15.4 | 88/96/96/96(n=4) | 0/4 |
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
| 21-disk-full | 32 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 1 | 15.22 | 15.2 | 45/48/48/48(n=3) | 7/10 |
| 22-backup-restore | 308 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 7 | 6 | 301.93 | 302.8 | 34/34/34/34(n=1) | 0/1 |
| 23-concurrent-acquires | 3 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | - | 0/0 |
| 24a-flood-health | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 48/92/105/105(n=18) | 0/18 |
| 24b-flood-unauth-renew | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 71/96/96/96(n=18) | 0/18 |
| 24c-flood-web | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 53/99/108/108(n=19) | 0/19 |
| 24d-flood-coordination | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 61/91/95/95(n=18) | 0/18 |
| 24e-slowloris-24 | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 45/92/93/93(n=18) | 0/18 |
| 24e-slowloris-32 | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 39/58/96/96(n=18) | 0/18 |
| 24e-slowloris-64 | 46 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 42/88/93/93(n=19) | 0/19 |
| 24f-slowloris-64-lease30 | 76 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 55/88/88/88(n=9) | 0/9 |
| 24g-flood-mixed | 47 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 0 | 0 | 0.00 | 0.0 | 56/80/82/82(n=19) | 0/19 |
| 25-failover-cycles-graceful | 58 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 120 | 120 | 0.26 | 18.1 | - | 0/0 |
| 25b-failover-cycles-crash | 171 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 15 | 0 | 10.44 | 141.5 | 37/98/98/98(n=5) | 0/5 |
|   ↳ {"failoverS": {"max": 10.471991459, "min": 8.254103291, "p50": 9.657443833, "p95": 10.295378083}} ||||||||||||||
| 26a-random-seed101-lease10 | 303 | 0 | 0 | 0/0 | 1 | 1/2 | 17/1 | 10 | 12 | 20.12 | 76.3 | 48/95/96/106(n=69) | 11/86 |
| 26b-random-seed202-lease10-nosuspend | 183 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 6 | 5 | 17.33 | 51.4 | 47/97/98/98(n=36) | 2/51 |
| 26c-random-seed303-lease30 | 243 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 2 | 2 | 180.37 | 181.2 | 73/98/98/98(n=6) | 0/8 |
| application-confirmed | 32 | 0 | 0 | 0/0 | 0 | 0/0 | 0/0 | 1 | 1 | 31.14 | 31.2 | - | 0/0 |
