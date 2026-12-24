"""Random interleavings of the rules in REM-003, 005, 007, 008, 010, 011, 018 for one-step plans (M1).
Invariants: (a) an open task's reminder is announced at least once when its time has passed and the app/pass ran or alarm could fire;
(b) never announced twice for the same chain start; (c) nothing is announced after Done was pressed; (d) an armed reminder, first or snoozed, is
announced at its time while notifications are on.

Usage: python3 docs/resume/reminder_model.py [spec|old_done|insert_anyway|no_ahead_rule|late_alarm]
"spec" must report 0 violations; the four others each break one rule and must report some.
Not modelled: zones, chains of more than one step, several reminders on one task, two engines at once, recurrence.
"""
import random, sys
VARIANT = sys.argv[1] if len(sys.argv) > 1 else 'spec'
class W:
    def __init__(s, rnd):
        s.r = rnd; s.t = 0; s.n = 0
        s.items = {}; s.runs = {}               # Dart: id -> dict(open), run -> dict(key,start,out)
        s.st = {}; s.deliv = []; s.inbox = []   # native
        s.applied = set(); s.openpass = None; s.notif_ok = True; s.shown = []; s.late = []; s.done_at = {}
    def id(s): s.n += 1; return s.n
    # -- Dart
    def save(s): i = s.id(); s.items[i] = dict(open=True, due=s.t + s.r.randint(2, 12)); s.passreq()
    def passreq(s): s.need = True
    def drain(s):
        for a in s.inbox:
            if a['ack'] is None:
                if a['id'] not in s.applied:
                    s.applied.add(a['id']); u = s.runs.get(a['run'])
                    if a['k'] == 'done' and VARIANT != 'old_done' and s.items[a['item']]['open'] and not (u and u['out'] in ('kept', 'late')):
                        s.items[a['item']]['open'] = False
                        for x in s.runs.values():
                            if x['item'] == a['item'] and x['out'] == 'live': x['out'] = 'kept'
                    elif u and u['out'] == 'live':
                        if a['k'] == 'done':
                            s.items[a['item']]['open'] = False
                            for x in s.runs.values():
                                if x['item'] == a['item'] and x['out'] == 'live': x['out'] = 'kept'
                        else: u['start'] = a['until']
                a['ack'] = s.t
    def begin(s):
        if s.openpass: return
        s.drain()
        for i, it in s.items.items():
            if not it['open']: continue
            lv = [k for k, u in s.runs.items() if u['item'] == i and u['out'] == 'live']
            for k in lv:
                u = s.runs[k]; row = s.st.get(k)
                posted = row['next'] > 0 if row else u['at'] <= s.t
                if u['key'] != it['due'] and not posted and u['start'] is None and it['due'] > s.t: u['out'] = 'cancelled'; lv = []
            if not lv and it['due'] > s.t:
                old = [k for k, u in s.runs.items() if u['item'] == i and u['key'] == it['due']]
                if old:
                    if s.runs[old[0]]['out'] == 'cancelled': s.runs[old[0]].update(out='live', start=None, at=it['due'])
                else: s.runs[s.id()] = dict(item=i, key=it['due'], at=it['due'], start=None, out='live')
        snap = {k: dict(item=u['item'], fire=u['start'] if u['start'] is not None else u['at']) for k, u in s.runs.items() if u['out'] == 'live'}
        s.openpass = (s.t, len(s.inbox), snap); s.need = False
        s.opened_seq = {a['id'] for a in s.inbox if a['ack'] is not None}
    def sync(s):
        if not s.openpass: return
        _, _, snap = s.openpass; s.openpass = None
        for k in [k for k in s.st if k not in snap]: del s.st[k]
        for k, v in snap.items():
            ahead = any(a['id'] not in s.opened_seq and (a['run'] == k or (a['k'] == 'done' and a['item'] == v['item'])) for a in s.inbox)
            row = s.st.get(k)
            if row and ahead and VARIANT != 'no_ahead_rule': continue
            if not row and VARIANT not in ('no_ahead_rule','insert_anyway') and any(a['id'] not in s.opened_seq and a['k'] == 'done' and a['item'] == v['item'] for a in s.inbox): s.need = True; continue
            last = max([d['at'] for d in s.deliv if d['run'] == k], default=-1)
            nxt = 0 if v['fire'] > last else 1
            if row and row['fire'] == v['fire']: row['dec'] = False
            else: s.st[k] = dict(item=v['item'], fire=v['fire'], next=nxt, dec=False, new=row is None)
        s.arm()
    # -- native
    def arm(s):
        for k, row in list(s.st.items()):
            if row['dec'] or row['next'] > 0 or row['fire'] > s.t - (3 if VARIANT == 'late_alarm' else 0): continue
            if row.pop('new', False) and s.t - row['fire'] > 1000: row['next'] = 1; continue
            if not s.notif_ok: continue
            row['next'] = 1; s.deliv.append(dict(run=k, at=s.t)); s.shown.append((k, row['item'], row['fire'], s.t))
    def press(s, kind):
        c = [k for k, r in s.st.items() if r['next'] > 0 and not r['dec']]
        if not c: return
        k = s.r.choice(c); row = s.st[k]; a = dict(id=s.id(), run=k, item=row['item'], k=kind, ack=None)
        if kind == 'done':
            for r in s.st.values():
                if r['item'] == row['item']: r['dec'] = True
            s.done_at[row['item']] = s.t
        else: a['until'] = s.t + 3; row.update(fire=s.t + 3, next=0)
        s.inbox.append(a)
def go(seed):
    w = W(random.Random(seed)); w.need = False; log = []
    for _ in range(80):
        a = w.r.choice(['tick'] * 5 + ['save', 'begin', 'begin', 'sync', 'sync', 'done', 'snooze', 'snooze', 'drain', 'move', 'off', 'on', 'lost'])
        log.append((w.t, a))
        if a == 'tick':
            w.t += 1; w.arm()
            if w.notif_ok: w.late += [(k, r['fire'], w.t) for k, r in w.st.items() if r['fire'] == w.t and r['next'] == 0 and not r['dec']]
        elif a == 'save': w.save()
        elif a == 'begin': w.begin()
        elif a == 'sync': w.sync()
        elif a in ('done', 'snooze'): w.press(a)
        elif a == 'drain': w.drain(); w.need = True
        elif a == 'off': w.notif_ok = False
        elif a == 'on': w.notif_ok = True
        elif a == 'lost' and w.r.random() < .3 and not w.openpass and all(x['ack'] is not None for x in w.inbox): w.st = {}; w.deliv = w.deliv
        elif a == 'move':
            c = [i for i, x in w.items.items() if x['open'] and i not in w.done_at]
            if c:   # a user edit: ends the live run as REM-020 says
                i = w.r.choice(c)
                for k, u in w.runs.items():
                    if u['item'] == i and u['out'] == 'live': u['out'] = 'moved' if u['at'] <= w.t else 'cancelled'
                w.items[i]['due'] = w.t + w.r.randint(1, 8); w.need = True
    w.notif_ok = True; w.sync(); w.begin(); w.sync(); w.t += 20; w.arm(); w.begin(); w.sync()
    if w.late: return seed, 'late', w.late[0], log
    seen = set()
    for k, i, fire, at in w.shown:
        if (k, fire) in seen: return seed, 'announced twice', (k, i, fire, at), log
        seen.add((k, fire))
        if i in w.done_at and at > w.done_at[i]: return seed, 'announced after Done', (k, i, fire, at), log
    for k, u in w.runs.items():
        want = u['start'] if u['start'] is not None else u['at']
        if u['out'] == 'live' and (k, want) not in seen: return seed, 'never announced', (k, u), log
bad = [x for x in map(go, range(60000)) if x]
print(VARIANT, 'violations:', len(bad), 'of 60000')
kinds = {}
for b in bad: kinds.setdefault(b[1], b)
for k, b in kinds.items(): print(' ', k, 'seed', b[0], b[2], 'count', sum(x[1] == k for x in bad))
if bad and VARIANT == 'spec':
    b = min(bad, key=lambda x: len(x[3])); print(b[3])
sys.exit(bool(bad) != (VARIANT != 'spec'))
