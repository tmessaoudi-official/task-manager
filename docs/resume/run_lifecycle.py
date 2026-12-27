"""REM-003, REC-010 and UIX-010 on the real schema: every path that ends an unfired run must name what brings it back."""
import itertools, pathlib, sqlite3, sys
from datetime import datetime as D, timedelta as T
SCHEMA=(pathlib.Path(__file__).resolve().parents[1]/'spec'/'schema.sql').read_text(encoding='utf-8')
seq=itertools.count()
ms=lambda s:int((D.fromisoformat(s)-D(1970,1,1)).total_seconds()*1000)
class App:
    def __init__(s, revive_any=False, old=False, no_zone_rule=False):
        s.db=sqlite3.connect(':memory:',isolation_level=None); s.db.executescript(SCHEMA); s.db.execute('PRAGMA foreign_keys=ON')
        s.now='2026-12-02T08:00'; s.allday='09:00'; s.posted=set(); s.revive_any=revive_any; s.old=old; s.no_zone_rule=no_zone_rule; s.setting_at=''; s.edited=''; s.west=0; s.written=0
        s.db.execute("INSERT INTO items(id,kind,title,status,due_kind,due_date,due_time,sort_key,created_at,updated_at) VALUES('t','task','x','open','datetime','2026-12-02','15:00','a',0,0)")
    def rem(s,kind='relative',date=None,time=None,offset=0):
        i=f'r{next(seq)}'; s.db.execute("INSERT INTO reminders(id,item_id,kind,at_date,at_time,offset_min,created_at,updated_at) VALUES(?,?,?,?,?,?,0,0)",(i,'t',kind,date,time,offset if kind=='relative' else None)); return i
    def key(s,r):
        k,d,t,o=s.db.execute('SELECT kind,at_date,at_time,offset_min FROM reminders WHERE id=?',(r,)).fetchone()
        if k=='relative':
            dk,d,t=s.db.execute("SELECT due_kind,due_date,due_time FROM items").fetchone()
            if dk=='none': return None
            t=t if dk=='datetime' else s.allday
            return (D.fromisoformat(d+'T'+t)+T(minutes=o)).isoformat(timespec='minutes')
        return d+'T'+t
    def over(s,r):   # an early reminder whose due has come has nothing more to tell (REM-003, NAG-018)
        dk,d,t=s.db.execute("SELECT due_kind,due_date,due_time FROM items").fetchone()
        return dk!='none' and s.key(r)<d+'T'+(t if dk=='datetime' else s.allday)<=s.now
    def at(s,k): return ms(k)+s.west*3600000   # the instant of a clock time, s.west hours west of the first zone
    def fly(s,hours,now): s.west=hours; s.now=now
    def write(s): s.written=s.at(s.now); s.edited=s.now
    def returns(s,row):   # rule 2: ended before its time; or its time came and the user has set it again since
        out,ended,at=s.db.execute('SELECT outcome,ended_at,scheduled_at FROM reminder_runs WHERE id=?',(row,)).fetchone()
        if s.no_zone_rule: return out=='cancelled' or out=='kept' and ended<at
        return out in ('cancelled','kept') if ended<at else out in ('cancelled','moved') and s.written>=ended
    def live(s,id,k): s.db.execute("UPDATE reminder_runs SET outcome='live',ended_at=NULL,chain_start_at=NULL,hour_from_at=NULL,snooze_count=0,slip_reason=NULL,scheduled_at=? WHERE id=?",(s.at(k),id))
    def end(s,id,o): s.db.execute("UPDATE reminder_runs SET outcome=?,ended_at=? WHERE id=?",(o,s.at(s.now),id))
    def run_pass(s):
        for r,en,rd,st,idl in s.db.execute("SELECT r.id,r.enabled,r.deleted_at,i.status,i.deleted_at FROM reminders r JOIN items i ON i.id=r.item_id").fetchall():
            k=s.key(r); lv=s.db.execute("SELECT id,occurrence_key FROM reminder_runs WHERE reminder_id=? AND outcome='live'",(r,)).fetchone()
            need=en and not rd and st=='open' and not idl and k is not None
            if not need:
                if lv and lv[0] not in s.posted and not s.old: s.end(lv[0],'cancelled')
                continue
            ahead=k>s.now
            if lv:
                if lv[1]==k: s.db.execute('UPDATE reminder_runs SET scheduled_at=? WHERE id=?',(s.at(k),lv[0])) if lv[0] not in s.posted else 0; continue
                if lv[0] in s.posted or not ahead: continue
                s.end(lv[0],'cancelled')
            if not ahead:
                allday=s.db.execute("SELECT due_kind FROM items").fetchone()[0]=='date'
                late=k>s.edited and (s.old or not allday or k>s.setting_at)
                late=late and (s.old or not s.over(r))
                row=s.db.execute('SELECT id,outcome FROM reminder_runs WHERE reminder_id=? AND occurrence_key=?',(r,k)).fetchone()
                if late and s.edited and row and not s.old and row[0] not in s.posted and s.returns(row[0]): s.live(row[0],k)   # ended before its time, and no pass ran until after it
                if late and not row and s.edited: s.db.execute("INSERT INTO reminder_runs(id,reminder_id,item_id,occurrence_key,scheduled_at,level,created_at,updated_at) VALUES(?,?,'t',?,?,'nudge',0,0)",(f'u{next(seq)}',r,k,s.at(k)))
                continue
            old=s.db.execute('SELECT id,outcome FROM reminder_runs WHERE reminder_id=? AND occurrence_key=?',(r,k)).fetchone()
            if old:
                if (old[1]=='cancelled' if s.old else s.returns(old[0])) or s.revive_any: s.live(old[0],k); s.posted.discard(old[0])
            else: s.db.execute("INSERT INTO reminder_runs(id,reminder_id,item_id,occurrence_key,scheduled_at,level,created_at,updated_at) VALUES(?,?,'t',?,?,'nudge',0,0)",(f'u{next(seq)}',r,k,s.at(k)))
    def end_all(s,early):   # user stopped it; early outcome when step 0 not fired
        for i,at in s.db.execute("SELECT id,scheduled_at FROM reminder_runs WHERE outcome='live'").fetchall(): s.end(i,early if at>s.at(s.now) else {'kept':'late','cancelled':'moved'}[early])
    def item(s,**k):
        s.db.execute('UPDATE items SET '+','.join(f'{c}=?' for c in k),tuple(k.values()))
    def reopen(s):
        s.item(status='open',completed_at=None)
        if s.old:
            for i,r,k in s.db.execute("SELECT id,reminder_id,occurrence_key FROM reminder_runs WHERE outcome='kept'").fetchall():
                if k>s.now: s.live(i,k)
        s.run_pass()
    def rows(s): return s.db.execute('SELECT occurrence_key,outcome FROM reminder_runs ORDER BY 1').fetchall()
def one(a,k): return [x for x in a.rows() if x[1]=='live']==[(k,'live')]
res=[]
def t(name,fn):
    try: ok,rows=fn()
    except Exception as e: ok,rows=False,repr(e)
    res.append(ok); print('PASS' if ok else 'FAIL',name,rows)
def roundtrip():
    a=App(); a.item(due_kind='date',due_date='2026-12-03',due_time=None); a.rem(); a.run_pass(); a.allday='08:00'; a.run_pass(); a.allday='09:00'; a.run_pass(); return one(a,'2026-12-03T09:00'),a.rows()
def moveback():
    a=App(); a.rem(); a.run_pass(); a.end_all('cancelled'); a.item(due_time='16:00'); a.run_pass(); a.end_all('cancelled'); a.item(due_time='15:00'); a.run_pass(); return one(a,'2026-12-02T15:00'),a.rows()
def restore():
    a=App(); a.rem(); a.run_pass(); a.end_all('cancelled'); a.item(deleted_at=5); a.run_pass(); mid=not [r for r in a.rows() if r[1]=='live']; a.item(deleted_at=None); a.run_pass(); return mid and one(a,'2026-12-02T15:00'),a.rows()
def reopen():
    a=App(); a.rem(); a.run_pass(); a.end_all('kept'); a.item(status='done',completed_at=1); a.run_pass(); a.reopen(); return one(a,'2026-12-02T15:00') and len(a.rows())==1,a.rows()
def reopen_late():
    a=App(); a.rem(); a.run_pass(); a.now='2026-12-02T15:10'; a.end_all('kept'); a.item(status='done',completed_at=1); a.reopen(); return a.rows()==[('2026-12-02T15:00','late')],a.rows()
def disable():
    a=App(); r=a.rem(); a.run_pass(); a.end_all('cancelled'); a.db.execute('UPDATE reminders SET enabled=0'); a.run_pass(); a.db.execute('UPDATE reminders SET enabled=1'); a.run_pass(); return one(a,'2026-12-02T15:00'),a.rows()
def recurring(any_):
    def f():
        a=App(any_); a.rem(); a.rem('absolute','2026-12-02','18:00'); a.run_pass(); a.end_all('kept'); a.item(due_date='2026-12-03')
        if not any_: a.db.execute("UPDATE reminders SET deleted_at=1 WHERE kind='absolute' AND at_date||'T'||at_time < '2026-12-03T15:00'")
        a.run_pass()
        return one(a,'2026-12-03T15:00'),a.rows()
    return f
def fired_setting():
    a=App(); a.item(due_kind='date',due_time=None); a.rem(); a.run_pass(); a.now='2026-12-02T09:30'; a.posted={r[0] for r in a.db.execute('SELECT id FROM reminder_runs')}; a.allday='11:00'; a.run_pass(); return a.rows()==[('2026-12-02T09:00','live')],a.rows()
def past_key():
    a=App(); a.now='2026-12-02T08:30'; a.item(due_kind='date',due_time=None); a.rem(); a.run_pass(); a.allday='08:00'; a.run_pass(); return one(a,'2026-12-02T09:00'),a.rows()
def undo_recurring():
    a=App(); a.rem(); a.run_pass(); snap=a.db.execute("SELECT id FROM reminder_runs WHERE outcome='live'").fetchall(); a.end_all('kept'); a.item(due_date='2026-12-03'); a.run_pass()
    a.item(due_date='2026-12-02'); [a.db.execute("UPDATE reminder_runs SET outcome='live',ended_at=NULL WHERE id=?",x) for x in snap]
    # Undo reverts its own write; the run the pass made for the 3rd must now go
    for i,k in a.db.execute("SELECT id,occurrence_key FROM reminder_runs WHERE outcome='live'").fetchall():
        if (i,) not in snap: a.end(i,'cancelled')
    a.run_pass(); return one(a,'2026-12-02T15:00'),a.rows()
for n,f in [('setting round trip',roundtrip),('move away and back',moveback),('delete then restore',restore),('complete early then reopen',reopen),('complete late then reopen',reopen_late),('disable then enable',disable),
 ('recurring completion, absolute reminder ahead',recurring(False)),('fired run, setting moved',fired_setting),('new key already past keeps old run',past_key),('undo of a recurring completion',undo_recurring)]: t(n,f)

def after_completion_same_key(o):
    def f():
        a=App(old=o); a.item(due_date='2026-12-03',due_time='09:00'); a.rem(); a.now='2026-12-02T22:00'; a.run_pass(); a.end_all('kept'); a.run_pass()  # next due = 2 + 1 = the 3rd again
        return one(a,'2026-12-03T09:00'),a.rows()
    return f
def reopen_without_reminder(o):
    def f():
        a=App(old=o); a.rem(); a.run_pass(); a.end_all('kept'); a.item(status='done',completed_at=1); a.db.execute('UPDATE reminders SET deleted_at=1'); a.reopen()
        return [r for r in a.rows() if r[1]=='live']==[],a.rows()
    return f
def setting_makes_past_run(o):
    def f():
        a=App(old=o); a.edited='2026-12-01T00:00'; a.item(due_kind='date',due_time=None); a.rem(); a.run_pass(); a.now='2026-12-02T09:05'; a.end_all('kept'); a.now='2026-12-02T11:00'; a.allday='10:00'; a.setting_at='2026-12-02T11:00'; a.run_pass()
        return a.rows()==[('2026-12-02T09:00','late')],a.rows()
    return f
def never_made():
    a=App(); a.edited='2026-12-01T00:00'; a.rem(); a.now='2026-12-02T18:00'; a.run_pass(); return one(a,'2026-12-02T15:00'),a.rows()
def undo_after_fire():
    a=App(); a.rem(); a.run_pass(); r1=a.db.execute("SELECT id FROM reminder_runs").fetchone()[0]; a.now='2026-12-02T15:20'; a.posted={r1}; a.end_all('cancelled'); a.item(due_date='2026-12-03'); a.run_pass()
    a.item(due_date='2026-12-02'); a.db.execute("UPDATE reminder_runs SET outcome='cancelled',ended_at=2 WHERE outcome='live'"); a.db.execute("UPDATE reminder_runs SET outcome='live',ended_at=NULL WHERE id=?",(r1,)); a.run_pass()
    return one(a,'2026-12-02T15:00'),a.rows()
def undo(a,before,item,rule):
    """Undo of an action on the item: put back the item and the runs it ended, then stop what went live since (UIX-010)."""
    a.item(**item)
    now={r[0] for r in a.db.execute("SELECT id FROM reminder_runs WHERE outcome='live'")}
    if rule=='new': stop=now-before
    elif rule=='all': stop=now                          # reading b): every run of the item
    else: stop=set()                                    # reading a): only runs of a reminder the action wrote
    for r in stop: a.end(r,'cancelled')
    for r in before-now: a.db.execute("UPDATE reminder_runs SET outcome='live',ended_at=NULL WHERE id=?",(r,))
    a.run_pass()
def live_ids(a): return {r[0] for r in a.db.execute("SELECT id FROM reminder_runs WHERE outcome='live'")}
def undo_without_run(rule):       # captured after its due time: a reminder and no run; moved to tomorrow; undone
    def f():
        a=App(); a.now='2026-12-02T20:30'; a.rem(); a.run_pass(); b=live_ids(a); a.item(due_date='2026-12-03'); a.run_pass(); undo(a,b,dict(due_date='2026-12-02'),rule)
        return live_ids(a)==set(),a.rows()
    return f
def undo_leaves_other_run(rule):  # an absolute reminder has fired and waits; the due moves and moves back
    def f():
        a=App(); a.item(due_date='2026-12-04'); a.rem(); a.rem('absolute','2026-12-02','15:00'); a.run_pass(); a.now='2026-12-02T15:20'
        a.posted={r[0] for r in a.db.execute("SELECT id FROM reminder_runs WHERE occurrence_key='2026-12-02T15:00'")}; b=live_ids(a)
        a.item(due_date='2026-12-05'); a.run_pass(); undo(a,b,dict(due_date='2026-12-04'),rule)
        return sorted(r[0] for r in a.rows() if r[1]=='live')==['2026-12-02T15:00','2026-12-04T15:00'],a.rows()
    return f
def setting_later_today():
    a=App(); a.item(due_kind='date',due_time=None); a.rem(); a.run_pass(); a.now='2026-12-02T09:05'; a.posted=live_ids(a); a.end_all('kept'); a.item(status='done',completed_at=1); a.now='2026-12-02T09:20'; a.reopen(); a.now='2026-12-02T09:30'; a.allday='10:00'; a.setting_at=a.now; a.run_pass()
    return one(a,'2026-12-02T10:00'),a.rows()
for n,f in [('undo when the task had no run',undo_without_run('new')),('undo leaves an untouched waiting run',undo_leaves_other_run('new')),('setting moved later today, task reopened',setting_later_today)]: t(n,f)
for n,f in [('undo when the task had no run',undo_without_run('written')),('undo leaves an untouched waiting run',undo_leaves_other_run('all'))]:
    good,rows=f(); res.append(not good); print('OLD WORDING','fails as reported' if not good else 'UNEXPECTEDLY PASSES',n,rows)
for n,f in [('counted from completion, same key',after_completion_same_key(False)),('reopened after its reminder was removed',reopen_without_reminder(False)),('setting moved past fired reminders',setting_makes_past_run(False)),('run never made is caught up',never_made),('undo of a reschedule after the fire',undo_after_fire)]: t(n,f)
for n,f in [('counted from completion, same key',after_completion_same_key(True)),('reopened after its reminder was removed',reopen_without_reminder(True)),('setting moved past fired reminders',setting_makes_past_run(True))]:
    good,rows=f(); res.append(not good); print('OLD RULE', 'fails as reported' if not good else 'UNEXPECTEDLY PASSES', n, rows)
def ring_then(what, pass_at):     # REC-010: Monday ignored, its run closed, Tuesday's ring waits; then Done or Skip on Tuesday at 08:00
    def f():
        a=App(); a.edited='2026-12-01T00:00'; a.rem(); a.item(due_date='2026-12-07',due_time='09:00'); a.now='2026-12-07T08:00'; a.run_pass()
        a.now='2026-12-08T04:00'; a.end(a.db.execute("SELECT id FROM reminder_runs").fetchone()[0],'broken'); a.item(due_date='2026-12-08'); a.run_pass()   # the ring has the key of Tuesday
        a.now='2026-12-08T08:00'; a.end_all(what); a.edited=a.now; a.now=pass_at; a.run_pass()                  # the due moves on to Tuesday: the same key
        return a.rows()==[('2026-12-07T09:00','broken'),('2026-12-08T09:00','live')],a.rows()
    return f
for n,f in [('Done before the ring',ring_then('kept','2026-12-08T08:01')),('Skip before the ring',ring_then('cancelled','2026-12-08T08:01')),
 ('Done before the ring, pass after it',ring_then('kept','2026-12-08T09:30')),('Skip before the ring, pass after it',ring_then('cancelled','2026-12-08T09:30'))]: t(n,f)
def early_never_made(o,now,want,absolute=False):   # a reminder an hour before a due at 15:00, and no pass until now
    def f():
        a=App(old=o); a.edited='2026-12-01T00:00'; a.rem('absolute','2026-12-02','14:00') if absolute else a.rem(offset=-60); a.rem(); a.now=now; a.run_pass(); return a.rows()==[(f'2026-12-02T{k}','live') for k in want],a.rows()
    return f
t('early reminder never made, due ahead',early_never_made(False,'2026-12-02T14:30',['14:00','15:00']))
t('early reminder never made, due has come',early_never_made(False,'2026-12-02T15:00',['15:00']))
t('early reminder with a date of its own never made, due has come',early_never_made(False,'2026-12-02T15:00',['15:00'],True))
def early_ended(now,out):   # completed before the early reminder, reopened at once, and no pass until now
    def f():
        a=App(); a.edited='2026-12-01T00:00'; a.rem(offset=-60); a.run_pass(); a.end_all('kept'); a.now=now; a.run_pass(); return a.rows()==[('2026-12-02T14:00',out)],a.rows()
    return f
t('early run ended before its time, due ahead',early_ended('2026-12-02T14:30','live'))
t('early run ended before its time, due has come',early_ended('2026-12-02T15:00','kept'))
good,rows=early_never_made(True,'2026-12-02T15:00',['15:00'])(); res.append(not good); print('OLD RULE','fails as reported' if not good else 'UNEXPECTEDLY PASSES','early reminder never made, due has come',rows)
def west(kind, old=False):   # rang at 09:00, then five hours west, where 09:00 lies ahead again
    def f():
        a=App(no_zone_rule=old); a.now='2026-12-02T07:00'; a.write(); a.item(due_time='09:00'); a.rem(); a.rem(offset=-60) if kind=='early' else 0; a.run_pass(); a.posted=live_ids(a); a.now='2026-12-02T09:20'
        if kind=='early':     # the early one closes at the due; nobody writes anything
            a.end(a.db.execute("SELECT id FROM reminder_runs WHERE occurrence_key='2026-12-02T08:00'").fetchone()[0],'cancelled'); a.fly(5,'2026-12-02T04:20'); a.run_pass()
            return a.rows()==[('2026-12-02T08:00','cancelled'),('2026-12-02T09:00','live')],a.rows()
        if kind=='done':      # completed there, reopened here: that time is over
            a.end_all('kept'); a.fly(5,'2026-12-02T04:20'); a.write(); a.run_pass(); return a.rows()==[('2026-12-02T09:00','late')],a.rows()
        a.end_all('cancelled'); a.item(due_date='2026-12-03'); a.write(); a.run_pass(); a.end_all('cancelled'); a.fly(5,'2026-12-02T04:20'); a.item(due_date='2026-12-02'); a.write(); a.run_pass()
        return a.rows()==[('2026-12-02T09:00','live'),('2026-12-03T09:00','cancelled')],a.rows()
    return f
t('flown west, an early reminder that rang',west('early')); t('flown west, completed there and reopened here',west('done')); t('flown west, due moved away and back',west('back'))
for n,k in [('flown west, an early reminder that rang','early'),('flown west, due moved away and back','back')]:
    good,rows=west(k,True)(); res.append(not good); print('OLD RULE','fails as reported' if not good else 'UNEXPECTEDLY PASSES',n,rows)
ok,rows=recurring(True)(); print('CONTROL reviving any outcome wrongly rings:', not ok, rows)
sys.exit(not all(res) or ok)
