"""Random interleavings of the rules in REM-003, 005, 007, 008, 010, 011, 012, 018 and REC-010 for one-step plans.
Invariants: (a) an open task's reminder is announced at least once when its time has passed and the app/pass ran or alarm could fire;
(b) never announced twice for the same chain start; (c) nothing is announced after Done was pressed; (d) an armed reminder, first or snoozed, is
announced at its time while notifications are on; (e) a repeating task is announced at every occurrence after the last Done, as long as
one pass has ended since the occurrence before it. A third of the tasks repeat, every PERIOD ticks.

Usage: python3 docs/resume/reminder_model.py [spec|old_done|insert_anyway|no_ahead_rule|late_alarm|no_ring|no_safety|drop_answered|drop_ring]
"spec" must report 0 violations; the others each break one rule and must report some.
Not modelled: zones, chains of more than one step, several reminders on one task (corpus/outcomes.tsv has both), two engines at
once, moving or skipping a repeating task.
"""
import random, sys
VARIANT = sys.argv[1] if len(sys.argv) > 1 else 'spec'
PERIOD, DAY_END = 10, 4   # ticks between two occurrences, and from a reminder to the next start of a logical day
class W:
    def __init__(s, rnd):
        s.r = rnd; s.t = 0; s.n = 0
        s.items = {}; s.runs = {}               # Dart: id -> dict(open), run -> dict(key,start,out)
        s.st = {}; s.deliv = []; s.inbox = []   # native
        s.applied = set(); s.openpass = None; s.notif_ok = True; s.shown = []; s.late = []; s.done_at = {}; s.synced = {}; s.off_at = -1
    def id(s): s.n += 1; return s.n
    # -- Dart
    def save(s): i = s.id(); s.items[i] = dict(open=True, due=s.t + s.r.randint(2, 12), rep=s.r.random() < .34); s.passreq()
    def complete(s, i, at):   # TSK-002, REC-001, REC-003
        it = s.items[i]
        for x in s.runs.values():
            if x['item'] == i and x['out'] == 'live': x['out'] = 'kept'; x['ended'] = at
        if it['rep']:
            while True:
                it['due'] += PERIOD
                if it['due'] > at: break
        else: it['open'] = False
    def passreq(s): s.need = True
    def drain(s):
        for a in s.inbox:
            if a['ack'] is None:
                if a['id'] not in s.applied:
                    s.applied.add(a['id']); u = s.runs.get(a['run'])
                    if a['k'] == 'done' and VARIANT != 'old_done' and s.items[a['item']]['open'] and not (u and u['out'] in ('kept', 'late')):
                        s.complete(a['item'], a['at'])
                    elif u and u['out'] == 'live':
                        if a['k'] == 'done': s.complete(a['item'], a['at'])
                        else: u['start'] = a['until']
                a['ack'] = s.t
    def begin(s):
        if s.openpass: return
        s.drain()
        for i, it in s.items.items():
            if not it['open']: continue
            lv = [k for k, u in s.runs.items() if u['item'] == i and u['out'] == 'live']
            for k in list(lv):
                u = s.runs[k]; row = s.st.get(k); start = u['start'] if u['start'] is not None else u['at']
                if it['rep'] and s.t >= min(start + DAY_END, s.ring(it, u['at'])): u['out'] = 'broken'; lv.remove(k); continue   # NAG-013
                posted = row['next'] > 0 if row else u['at'] <= s.t
                if u['key'] != it['due'] and not posted and u['start'] is None and it['due'] > s.t: u['out'] = 'cancelled'; lv = []
            want = it['due'] if it['due'] > s.t else None
            if want is None and it['rep'] and VARIANT != 'no_ring':     # REC-010: the ring just missed, else the next one
                last = s.ring(it, s.t) - PERIOD
                made = any(u['item'] == i and u['key'] == last for u in s.runs.values())
                want = last if last > it['due'] and not made else last + PERIOD
                now_due = [u for u in s.runs.values() if u['item'] == i and u['key'] == it['due']]
                if last <= it['due'] and (not now_due or now_due[0]['out'] == 'kept' and now_due[0]['ended'] < it['due']): want = it['due']
            if not lv and want is not None:
                old = [k for k, u in s.runs.items() if u['item'] == i and u['key'] == want]
                if old:
                    o = s.runs[old[0]]
                    if o['out'] == 'cancelled' or o['out'] == 'kept' and o['ended'] < want: o.update(out='live', start=None, at=want)
                else: s.runs[s.id()] = dict(item=i, key=want, at=want, start=None, out='live')
        snap = {k: dict(item=u['item'], fire=u['start'] if u['start'] is not None else u['at'], safe=s.ring(s.items[u['item']], max(u['at'], s.t)) if s.items[u['item']]['rep'] else None) for k, u in s.runs.items() if u['out'] == 'live'}
        s.openpass = (s.t, len(s.inbox), snap); s.need = False
        s.opened_seq = {a['id'] for a in s.inbox if a['ack'] is not None}
    def ring(s, it, after):     # the first occurrence later than both the current one and `after`
        due = it['due'] + PERIOD
        while due <= after: due += PERIOD
        return due
    def keep_ring(s, v):        # REM-005: the rows of this task stay as they are, but one of them takes the next ring when none holds one
        rows = [r for r in s.st.values() if r['item'] == v['item']]
        if VARIANT != 'drop_ring' and rows and v['safe'] is not None and all(r['safe'] is None for r in rows): rows[0]['safe'] = v['safe']
    def sync(s):
        if not s.openpass: return
        begun, _, snap = s.openpass; s.openpass = None
        for v in snap.values(): s.synced[v['item']] = begun
        for k in [k for k in s.st if k not in snap]:   # an answered row stays until its Done is applied: it may hold the next ring
            if VARIANT == 'drop_answered' or not any(a['id'] not in s.opened_seq and a['k'] == 'done' and a['item'] == s.st[k]['item'] for a in s.inbox): del s.st[k]
        for k, v in snap.items():
            if v['safe'] is not None and v['safe'] <= s.t: v['safe'] = None; s.need = True   # past when handed over: the next pass sees to it
            ahead = any(a['id'] not in s.opened_seq and (a['run'] == k or (a['k'] == 'done' and a['item'] == v['item'])) for a in s.inbox)
            row = s.st.get(k)
            if row and ahead and VARIANT != 'no_ahead_rule':
                s.keep_ring(v)
                continue
            if not row and VARIANT not in ('no_ahead_rule','insert_anyway') and any(a['id'] not in s.opened_seq and a['k'] == 'done' and a['item'] == v['item'] for a in s.inbox): s.need = True; s.keep_ring(v); continue
            last = max([d['at'] for d in s.deliv if d['run'] == k], default=-1)
            nxt = 0 if v['fire'] > last else 1
            if row and row['fire'] == v['fire']: row['dec'] = False; row['safe'] = v['safe']
            else: s.st[k] = dict(item=v['item'], fire=v['fire'], next=nxt, dec=False, new=row is None, safe=v['safe'])
        s.arm()
    # -- native
    def arm(s):
        for k, row in list(s.st.items()):
            if row['safe'] is not None and row['safe'] <= s.t and s.notif_ok and (VARIANT != 'no_safety' or row['dec']):   # REM-012, once
                safe, row['safe'] = row['safe'], None
                if row['dec'] or row['next'] > 0 or row['fire'] > s.t: row['next'] = 1; s.shown.append((k, row['item'], safe, s.t)); continue
            if row['dec'] or row['next'] > 0 or row['fire'] > s.t - (3 if VARIANT == 'late_alarm' else 0): continue
            if row.pop('new', False) and s.t - row['fire'] > 1000: row['next'] = 1; continue
            if not s.notif_ok: continue
            row['next'] = 1; s.deliv.append(dict(run=k, at=s.t)); s.shown.append((k, row['item'], row['fire'], s.t))
    def press(s, kind):
        c = [k for k, r in s.st.items() if r['next'] > 0 and not r['dec']]
        if not c: return
        k = s.r.choice(c); row = s.st[k]; a = dict(id=s.id(), run=k, item=row['item'], k=kind, ack=None, at=s.t)
        if kind == 'done':
            for r in s.st.values():
                if r['item'] == row['item']:
                    r['dec'] = True
                    if r['safe'] is not None and r['safe'] <= s.t: r['safe'] = None
            s.done_at[row['item']] = s.t
        else: a['until'] = s.t + 3; row.update(fire=s.t + 3, next=0)
        s.inbox.append(a)
def go(seed):
    w = W(random.Random(seed)); w.need = False; log = []; rings = []
    for _ in range(80):
        a = w.r.choice(['tick'] * 5 + ['save', 'begin', 'begin', 'sync', 'sync', 'done', 'snooze', 'snooze', 'drain', 'move', 'off', 'on', 'lost'])
        log.append((w.t, a))
        if a == 'tick':
            w.t += 1; w.arm()
            for i, it in w.items.items():       # (e)
                if not it['rep'] or not w.notif_ok or w.off_at > w.t - PERIOD or (w.t - it['due']) % PERIOD: continue
                pressed = w.done_at.get(i, -1)
                if w.t > max(it['due'], pressed) and w.synced.get(i, -99) >= w.t - PERIOD and not any(x[1] == i and x[3] == w.t for x in w.shown): rings.append((i, w.t))
            if w.notif_ok: w.late += [(k, r['fire'], w.t) for k, r in w.st.items() if r['fire'] == w.t and r['next'] == 0 and not r['dec']]
        elif a == 'save': w.save()
        elif a == 'begin': w.begin()
        elif a == 'sync': w.sync()
        elif a in ('done', 'snooze'): w.press(a)
        elif a == 'drain': w.drain(); w.need = True
        elif a == 'off': w.notif_ok = False; w.off_at = w.t
        elif a == 'on': w.notif_ok = True; w.off_at = w.t
        elif a == 'lost' and w.r.random() < .3 and not w.openpass and all(x['ack'] is not None for x in w.inbox): w.st = {}; w.synced = {}
        elif a == 'move':
            c = [i for i, x in w.items.items() if x['open'] and not x['rep'] and i not in w.done_at]
            if c:   # a user edit: ends the live run as REM-020 says
                i = w.r.choice(c)
                for k, u in w.runs.items():
                    if u['item'] == i and u['out'] == 'live': u['out'] = 'moved' if u['at'] <= w.t else 'cancelled'
                w.items[i]['due'] = w.t + w.r.randint(1, 8); w.need = True
    w.notif_ok = True; w.sync(); w.begin(); w.sync(); w.t += 20; w.arm(); w.begin(); w.sync()
    if w.late: return seed, 'late', w.late[0], log
    if rings: return seed, 'an occurrence passed in silence', rings[0], log
    seen = set()
    for k, i, fire, at in w.shown:
        if (k, fire) in seen: return seed, 'announced twice', (k, i, fire, at), log
        seen.add((k, fire))
        if i in w.done_at and at > w.done_at[i] and (not w.items[i]['rep'] or fire <= w.done_at[i]): return seed, 'announced after Done', (k, i, fire, at), log
    for k, u in w.runs.items():
        want = u['start'] if u['start'] is not None else u['at']
        if u['out'] == 'live' and want <= w.t and (k, want) not in seen: return seed, 'never announced', (k, u), log
def overtaken():
    """The rarest silent day, played on purpose: no pass came after the ring at 20, and Done is pressed while the next pass is open."""
    w = W(random.Random(0)); w.items[w.id()] = dict(open=True, due=10, rep=True); w.need = False
    def until(t):
        while w.t < t: w.t += 1; w.arm()
    w.begin(); w.sync(); until(26); w.begin(); until(27); w.press('done'); w.sync(); until(30)
    silent = {10, 20, 30} - {x[3] for x in w.shown}
    return ('script', 'an occurrence passed in silence', min(silent), w.shown) if silent else None
bad = [x for x in [overtaken(), *map(go, range(60000))] if x]
print(VARIANT, 'violations:', len(bad), 'of 60000')
kinds = {}
for b in bad: kinds.setdefault(b[1], b)
for k, b in kinds.items(): print(' ', k, 'seed', b[0], b[2], 'count', sum(x[1] == k for x in bad))
if bad and VARIANT == 'spec':
    b = min(bad, key=lambda x: len(x[3])); print(b[3])
sys.exit(bool(bad) != (VARIANT != 'spec'))
