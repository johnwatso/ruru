#!/usr/bin/env -S python3 -I
"""Prints a compact table of every chaos scenario summary (latest run per scenario)."""
import json, os, sys

root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.environ.get("CHAOS_ROOT", ""), "logs")
latest = {}
with open(os.path.join(root, "all-summaries.jsonl")) as f:
    for line in f:
        d = json.loads(line)
        latest[d["scenario"]] = d

def lat(d, key):
    l = d.get(key, {})
    if not l.get("n"):
        return "-"
    return "%.0f/%.0f/%.0f/%.0f(n=%d)" % (l["p50ms"], l["p95ms"], l["p99ms"], l["maxms"], l["n"])

print("| scenario | dur s | overlaps | term viol | auth definite/possible | fenced rej | late accepted/total late | unfenced conc/stale | trans | losses | max gap s | no-owner s | renew server p50/95/99/max ms | renew fail/total |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for name in sorted(latest):
    d = latest[name]
    print("| %s | %.0f | %d | %d | %d/%d | %d | %s/%s | %d/%d | %d | %d | %.2f | %.1f | %s | %d/%d |" % (
        name, d["durationS"], d["overlaps"], d["termViolations"], d["authorityDefiniteOverlaps"],
        d["authorityPossibleOverlaps"], d["fencedRejected"], d.get("fencedAcceptedAfterDeadline", "-"),
        d.get("effectsAfterDeadline", "-"), d["unfencedConcurrentPairs"], d["unfencedStaleLandings"],
        d["transitions"], d["ownershipLosses"], d["maxNoOwnerGapS"], d["noOwnerTimeS"],
        lat(d, "renewServerLatency"), d["renewFailures"], d["renewTotal"]))
    extra = {k: v for k, v in d.items() if k in ("failoverSeconds", "failoverMean", "failoverMax", "recoveryAfterLastRestartS",
                                               "interruptionFromFirstCrashS", "recoveryAfterHealS", "ownerBeliefAfterCutS",
                                               "failoverS", "overlapSeconds", "ownerlessAfterRestartS")}
    if extra:
        print("|   ↳ %s ||||||||||||||" % json.dumps(extra))
