"""Deterministic model of Ruru LeaseStore.apply + restart quarantine (mirrors
Sources/WitnessKit/LeaseStore.swift at cbf77aa/HEAD). Used only to check audit traces."""
import copy

class Store:
    def __init__(self, rows=None, t0=0.0):
        self.rows = rows if rows is not None else {}   # durable: cluster -> dict(owner, term, expiry, duration)
        self.t0 = t0; self.current = set()
        longest = max([r['duration'] for r in self.rows.values() if r['expiry'] > 0], default=0)
        self.recovering_until = t0 + longest if longest > 0 else 0
    def apply(self, now, action, cluster, node, term, L):
        if now < self.recovering_until: return ('503', 'authority_recovering')
        prev = self.rows.get(cluster)
        live = prev is not None and cluster in self.current and prev['expiry'] > now
        if action == 'acquire':
            if live:
                if not (prev['owner'] == node and term <= prev['term']): return ('409', 'ownership_held')
                self.current.add(cluster); return ('200', prev['term'], prev['expiry'] - now)
            pt = prev['term'] if prev else 0
            if term > pt + 100: return ('400', 'invalid_request')
            t = max(pt, term) + 1
            self.rows[cluster] = dict(owner=node, term=t, expiry=now + L, duration=L)
            self.current.add(cluster); return ('200', t, L)
        if not (live and prev['owner'] == node and prev['term'] == term): return ('409', 'ownership_expired_or_changed')
        if action == 'release':
            self.rows[cluster] = dict(owner='', term=term, expiry=0, duration=L); return ('200', 'released')
        rem = max(L, prev['expiry'] - now)
        self.rows[cluster] = dict(owner=node, term=term, expiry=now + rem, duration=rem)
        return ('200', term, rem)

def margin(d): return min(2.0, d / 10)

def trace(name, steps):
    print(f"\n== {name}")
    for s in steps: print("  ", s)

L = 300.0
# T1: two processes share nodeID 'bot-a' (clone / second launch)
s = Store(); out = []
g1 = s.apply(0, 'acquire', 'c', 'bot-a', 0, L); out.append(('t=0 P1 acquire', g1))
g2 = s.apply(10, 'acquire', 'c', 'bot-a', 0, L); out.append(('t=10 P2 (fresh process, highestTerm=0) acquire', g2))
out.append(('P1 deadline', 0 + g1[2] - margin(g1[2]), 'P2 deadline', 10 + g2[2] - margin(g2[2]), 'same term', g1[1] == g2[1]))
out.append(('t=15 P1 renew', s.apply(15, 'renew', 'c', 'bot-a', g1[1], L)))
out.append(('t=16 P2 renew', s.apply(16, 'renew', 'c', 'bot-a', g2[1], L)))
out.append(('t=20 P2 release', s.apply(20, 'release', 'c', 'bot-a', g2[1], L)))
gb = s.apply(22, 'acquire', 'c', 'bot-b', 0, L); out.append(('t=22 bot-b acquire', gb))
out.append(('t=25 P1 renew (learns loss only now; RuruClient.maintain would wait until ~L/3)', s.apply(25, 'renew', 'c', 'bot-a', g1[1], L)))
trace('T1 duplicate nodeID: both hold the same live grant; one release hands the lease to bot-b while P1 still trusts its deadline', out)

# T2: delayed release from a previous incarnation arrives after same-node re-acquire
s = Store(); out = []
g = s.apply(0, 'acquire', 'c', 'bot-a', 0, L)
out.append(('t=0 acquire', g, '; t=50 release R1 sent, delayed in transit; process restarts maintain'))
g2 = s.apply(51, 'acquire', 'c', 'bot-a', g[1], L); out.append(('t=51 re-acquire', g2))
out.append(('t=53 delayed R1 delivered', s.apply(53, 'release', 'c', 'bot-a', g[1], L)))
out.append(('t=58 bot-b acquire', s.apply(58, 'acquire', 'c', 'bot-b', 0, L), 'bot-a still trusts deadline', 51 + g2[2] - 2))
trace('T2 delayed release kills a re-acquired same-term lease', out)

# T3: power loss drops the WAL tail containing an acknowledged acquire (fsync without F_FULLFSYNC)
s = Store(); out = []
s.apply(0, 'acquire', 'c', 'bot-a', 0, L); s.apply(5, 'release', 'c', 'bot-a', 1, L)
durable = copy.deepcopy(s.rows)                    # what reached stable media
gb = s.apply(100, 'acquire', 'c', 'bot-b', 1, L)   # acknowledged, lost on power cut at t=101
out.append(('t=100 bot-b acquired (acked)', gb, 'deadline', 100 + L - 2))
s2 = Store(rows=durable, t0=190)                   # reboot ~90 s later
out.append(('t=190 restart; recovering_until', s2.recovering_until, '(0 = no quarantine, released row has expiry 0)'))
out.append(('t=191 bot-c acquire', s2.apply(191, 'acquire', 'c', 'bot-c', 0, L), 'same term as bot-b, bot-b still valid'))
trace('T3 lost acknowledged commit after power loss -> zero quarantine, duplicate term', out)

# T4: Ruru restart always ends current ownership (renew refused during quarantine)
s = Store(); out = []
g = s.apply(0, 'acquire', 'c', 'bot-a', 0, L)
for t in range(5, 61, 5): g = s.apply(t, 'renew', 'c', 'bot-a', 1, L)
crash, R = 61, 20                                  # restart takes 20 s
s2 = Store(rows=copy.deepcopy(s.rows), t0=crash + R)
owner_deadline = 60 + L - 2
out.append(('last renew t=60, owner deadline', owner_deadline, 'quarantine ends', s2.recovering_until,
            'owner gap', s2.recovering_until - owner_deadline))
out.append(('renew during quarantine', s2.apply(200, 'renew', 'c', 'bot-a', 1, L)))
trace('T4 restart quarantine: bot outage ~= restart time + ~2 s + poll, independent of L', out)
