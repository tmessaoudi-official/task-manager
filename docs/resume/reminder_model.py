"""Random interleavings of the rules in REM-003, 005, 007, 008, 010, 011, 012, 018 and REC-010 for one-step plans.
Invariants: (a) an open task's reminder is announced at least once when its time has passed and the app/pass ran or alarm could fire;
(b) never announced twice for the same chain start; (c) nothing is announced after Done was pressed; (d) an armed reminder, first or snoozed, is
announced at its time while notifications are on; (e) a repeating task is announced at every occurrence after the last Done, as long as
one pass has ended since the occurrence before it; (f) a task that has rung and waits for an answer has a notification, unless the user
swiped it away or snoozed one of its reminders; (g) a snooze counts once for each time the reminder came. A third of the tasks repeat, every
PERIOD ticks; half of the others have a second reminder, later than the due, which the user can remove.

Usage: python3 docs/resume/reminder_model.py [spec|old_done|insert_anyway|no_ahead_rule|late_alarm|no_ring|no_safety|drop_answered|drop_ring|
       stay_hidden|hidden_by_snooze|ignore_swipe|orphans|snooze_again|any_other]
"spec" must report 0 violations; the others each break one rule and must report some.
Not modelled: zones (run_lifecycle.py), chains of more than one step and early reminders (corpus/outcomes.tsv), two engines at once, moving or
skipping a repeating task, a restart, notifications that go because they were switched off.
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
        s.shade = set(); s.swiped = set(); s.unseen = []   # runs whose notification shows; tasks whose notification the user swiped away
    def id(s): s.n += 1; return s.n
    # -- Dart
    def save(s):
        i = s.id(); s.items[i] = it = dict(open=True, due=s.t + s.r.randint(2, 12), rep=s.r.random() < .34)
        it['rems'] = [0] if it['rep'] or s.r.random() < .5 else [0, s.r.randint(1, 6)]; s.passreq()   # after the due; None once removed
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
                        else: u['start'] = a['until']; u['snoozes'] = u.get('snoozes', 0) + 1
                a['ack'] = s.t
    def begin(s):
        if s.openpass: return
        s.drain()
        for i, it in s.items.items():
            for j, after in enumerate(it['rems']):
                if it['open'] and after is not None: s.correct(i, it, j, it['due'] + after)
        snap = {k: dict(item=u['item'], sn=u['start'] is not None, fire=u['start'] if u['start'] is not None else u['at'], safe=s.ring(s.items[u['item']], max(u['at'], s.t)) if s.items[u['item']]['rep'] else None) for k, u in s.runs.items() if u['out'] == 'live'}
        s.openpass = (s.t, len(s.inbox), snap); s.need = False
        s.opened_seq = {a['id'] for a in s.inbox if a['ack'] is not None}
    def correct(s, i, it, j, due):   # REM-003 for reminder j of the task, which comes at due
        own = {k: u for k, u in s.runs.items() if u['item'] == i and u['rem'] == j}
        lv = [k for k, u in own.items() if u['out'] == 'live']
        for k in list(lv):
            u = s.runs[k]; row = s.st.get(k); start = u['start'] if u['start'] is not None else u['at']
            if it['rep'] and s.t >= min(start + DAY_END, s.ring(it, u['at'])): u['out'] = 'broken'; lv.remove(k); continue   # NAG-013
            posted = row['next'] > 0 if row else u['at'] <= s.t
            if u['key'] != due and not posted and u['start'] is None and due > s.t: u['out'] = 'cancelled'; lv = []
        want = due if due > s.t else None
        if want is None and it['rep'] and VARIANT != 'no_ring':     # REC-010: the ring just missed, else the next one
            last = s.ring(it, s.t) - PERIOD
            made = any(u['key'] == last for u in own.values())
            want = last if last > due and not made else last + PERIOD
            now_due = [u for u in own.values() if u['key'] == due]
            if last <= due and (not now_due or now_due[0]['out'] == 'kept' and now_due[0]['ended'] < due): want = due
        if not lv and want is not None:
            old = [u for u in own.values() if u['key'] == want]
            if not old: s.runs[s.id()] = dict(item=i, rem=j, key=want, at=want, start=None, out='live')
            elif old[0]['out'] == 'cancelled' or old[0]['out'] == 'kept' and old[0]['ended'] < want: old[0].update(out='live', start=None, at=want)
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
            if VARIANT == 'drop_answered' or not any(a['id'] not in s.opened_seq and a['k'] == 'done' and a['item'] == s.st[k]['item'] for a in s.inbox): s.take_away(k)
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
            if nxt and not row: s.shade.add(k); s.swiped.discard(v['item'])   # a run that has fired gets its notification back, silently
            if row and row['fire'] == v['fire']: row['dec'] = False; row['safe'] = v['safe']
            else: s.st[k] = dict(item=v['item'], fire=v['fire'], next=nxt, dec=False, new=row is None, safe=v['safe'], sn=v['sn'])
        if VARIANT != 'orphans': s.shade &= set(s.st)   # what the lost store had posted
        s.arm()
    # -- native
    def take_away(s, k):        # REM-005: a deleted row takes its notification with it; another reminder of the task that waits shows again
        gone = s.st.pop(k); seen = k in s.shade; s.shade.discard(k)
        waiting = gone.get('sn') and gone['next'] == 0 and not gone['dec'] and VARIANT != 'hidden_by_snooze'
        if VARIANT == 'stay_hidden' or not (seen or waiting or VARIANT == 'ignore_swipe'): return
        rest = [x for x, r in s.st.items() if r['item'] == gone['item'] and not r['dec']]
        if any(r in s.shade or s.st[r].get('sn') and s.st[r]['next'] == 0 for r in rest): return
        last = {d['run']: n for n, d in enumerate(s.deliv)}   # what it hid had come before it; what came after it, the user swiped away
        rung = [r for r in rest if s.st[r]['next'] > 0 and (VARIANT == 'any_other' or last.get(r, -1) < last.get(k, -1))]
        if rung: s.shade.add(max(rung, key=lambda r: last.get(r, -1)))
    def post(s, k, row):        # REM-008: the new notification replaces those of the task that have no step left
        for x, r in s.st.items():
            if r['item'] == row['item'] and r['next'] > 0: s.shade.discard(x)
        s.shade.add(k); s.swiped.discard(row['item'])
    def swipe(s):
        if not s.shade: return
        k = s.r.choice(sorted(s.shade)); s.shade.discard(k); i = s.runs[k]['item']
        if not any(s.runs[x]['item'] == i for x in s.shade): s.swiped.add(i)
    def look(s):                # (f)
        if not s.notif_ok: return
        for i in {r['item'] for r in s.st.values()}:
            rows = {k: r for k, r in s.st.items() if r['item'] == i and not r['dec']}
            snoozed = any(r.get('sn') and r['next'] == 0 for r in rows.values()); shows = any(k in s.shade for k in rows)
            if any(r['next'] > 0 for r in rows.values()) and not shows and not snoozed and i not in s.swiped: s.unseen.append((i, s.t, rows))
            if any(s.runs[k]['item'] == i and k not in s.st for k in s.shade): s.unseen.append((i, s.t, 'a notification that no row can take away'))
            if shows and i in s.swiped: s.unseen.append((i, s.t, 'came back after a swipe'))
    def arm(s):
        for k, row in list(s.st.items()):
            if row['safe'] is not None and row['safe'] <= s.t and s.notif_ok and (VARIANT != 'no_safety' or row['dec']):   # REM-012, once
                safe, row['safe'] = row['safe'], None
                if row['dec'] or row['next'] > 0 or row['fire'] > s.t: row['next'] = 1; s.shown.append((k, row['item'], safe, s.t)); s.post(k, row); continue
            if row['dec'] or row['next'] > 0 or row['fire'] > s.t - (3 if VARIANT == 'late_alarm' else 0): continue
            if row.pop('new', False) and s.t - row['fire'] > 1000: row['next'] = 1; continue
            if not s.notif_ok: continue
            row['next'] = 1; s.deliv.append(dict(run=k, at=s.t)); s.shown.append((k, row['item'], row['fire'], s.t)); s.post(k, row)
    def press(s, kind, again=False):
        c = [k for k, r in s.st.items() if r['next'] > 0 and not r['dec'] and k in s.shade]
        if again: c = [k for k, r in s.st.items() if r['next'] == 0 and r.get('sn') and not r['dec']] if VARIANT == 'snooze_again' else []   # REM-010: nothing is posted, so nothing happens
        if not c: return
        k = s.r.choice(c); row = s.st[k]; a = dict(id=s.id(), run=k, item=row['item'], k=kind, ack=None, at=s.t)
        if kind == 'done':
            for r in s.st.values():
                if r['item'] == row['item']:
                    r['dec'] = True
                    if r['safe'] is not None and r['safe'] <= s.t: r['safe'] = None
            s.done_at[row['item']] = s.t; s.shade -= {x for x, r in s.st.items() if r['item'] == row['item']}
        else: a['until'] = s.t + 3; row.update(fire=s.t + 3, next=0, sn=True); s.shade.discard(k)
        s.inbox.append(a)
def go(seed):
    w = W(random.Random(seed)); w.need = False; log = []; rings = []
    for _ in range(80):
        a = w.r.choice(['tick'] * 5 + ['save', 'begin', 'begin', 'sync', 'sync', 'done', 'snooze', 'snooze', 'drain', 'move', 'off', 'on', 'lost', 'again', 'swipe', 'remove'])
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
        elif a == 'again': w.press('snooze', again=True)
        elif a == 'swipe': w.swipe()
        elif a == 'remove':
            c = [i for i, x in w.items.items() if x['open'] and len(x['rems']) == 2 and None not in x['rems'] and i not in w.done_at]
            if c:   # the user removes one of the two reminders (REM-020)
                i = w.r.choice(c); j = w.r.randrange(2); w.items[i]['rems'][j] = None; w.need = True
                for u in w.runs.values():
                    if u['item'] == i and u['rem'] == j and u['out'] == 'live': u['out'] = 'moved' if u['at'] <= w.t else 'cancelled'; u['ended'] = w.t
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
        w.look()
    w.notif_ok = True; w.sync(); w.begin(); w.sync(); w.t += 20; w.arm(); w.begin(); w.sync()
    if w.late: return seed, 'late', w.late[0], log
    if w.unseen: return seed, 'waits unseen, or is shown after a swipe', w.unseen[0], log
    for k, u in w.runs.items():
        if u.get('snoozes', 0) > sum(x[0] == k for x in w.shown): return seed, 'a snooze counted twice', (k, u), log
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
    w = W(random.Random(0)); w.items[w.id()] = dict(open=True, due=10, rep=True, rems=[0]); w.need = False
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
