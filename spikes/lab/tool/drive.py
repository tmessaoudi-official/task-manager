#!/usr/bin/env python3
"""Drives the installed lab over ADB, the way a user would, and saves its report and screenshots.

python3 tool/drive.py out-folder [step...]     default: every step, in order

Made for emulators: it kills processes, forces Doze, reboots and changes permissions of the lab app only. It shows that
the lab works. Answers about real phones come from the phone.
"""

import json
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from pathlib import Path

APP = "app.nagdone.lab"
RECEIVER = f"{APP}/app.nagdone.lab_native.CommandReceiver"
ACTIVITY = f"{APP}/app.nagdone.nagdone_lab.MainActivity"
OUT = Path(sys.argv[1])


def adb(*args, check=True, binary=False, timeout=120):
    try:
        done = subprocess.run(["adb", *args], capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        if check:
            raise
        return b"" if binary else ""     # a phone that is going down answers nothing
    if check and done.returncode != 0:
        raise RuntimeError(f"adb {' '.join(args)}: {done.stderr.decode()} {done.stdout.decode()}")
    return done.stdout if binary else done.stdout.decode(errors="replace").strip()


def sh(command, **kw):
    return adb("shell", command, **kw)


def log(text):
    print(time.strftime("%H:%M:%S"), text, flush=True)


def send(cmd, **extras):
    parts = [f"am broadcast --include-stopped-packages -n {RECEIVER} -a LAB --es cmd {cmd}"]
    for key, value in extras.items():
        flag = "--ez" if isinstance(value, bool) else "--ei" if isinstance(value, int) else "--es"
        parts.append(f"{flag} {key} {str(value).lower() if isinstance(value, bool) else value}")
    out = sh(" ".join(parts))
    if "result=-1" not in out or "app not open" in out:
        raise RuntimeError(f"command {cmd} {extras} not handled: {out}")


def report():
    send("report")
    time.sleep(1)
    return json.loads(sh(f"cat /sdcard/Android/data/{APP}/files/report.json"))


def events(kind, data=None):
    return [e for e in (data or report())["events"] if e["kind"] == kind]


def wait_for(what, ready, seconds, every=5):
    end = time.time() + seconds
    while time.time() < end:
        found = ready()
        if found:
            log(f"{what}: done")
            return found
        time.sleep(every)
    raise TimeoutError(what)


def shot(name):
    (OUT / f"{name}.png").write_bytes(adb("exec-out", "screencap", "-p", binary=True))


def nodes():
    sh("uiautomator dump /sdcard/ui.xml", check=False)
    text = sh("cat /sdcard/ui.xml", check=False)
    try:
        return list(ET.fromstring(text[text.index("<?xml"):]).iter("node"))
    except (ValueError, ET.ParseError):
        return []


def tap(pattern, seconds=30, after=None):
    """Taps the first element whose text or description matches (after the one with the text [after], when given);
    raises with what is on the screen when there is none."""
    end = time.time() + seconds
    seen = []
    while time.time() < end:
        seen = nodes()
        found = after is None
        for node in seen:
            label = node.get("text") or node.get("content-desc") or ""
            if not found:
                found = label == after
                continue
            if re.fullmatch(pattern, label, re.I):
                x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds")))
                sh(f"input tap {(x1 + x2) // 2} {(y1 + y2) // 2}")
                log(f"tapped {label!r}")
                return
        time.sleep(2)
    shot("tap-failed")
    raise RuntimeError(f"no {pattern!r} on screen: {[n.get('text') or n.get('content-desc') for n in seen if n.get('text') or n.get('content-desc')]}")


def tap_step(title):
    """Presses the button of a step of the lab, scrolling down to it like a person."""
    for _ in range(15):
        for node in nodes():
            if node.get("resource-id") == title:
                x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds")))
                if y2 - y1 > 40:     # not cut off by the edge of the screen
                    sh(f"input tap {(x1 + x2) // 2} {(y1 + y2) // 2}")
                    log(f"pressed the button of {title!r}")
                    return
        sh("input swipe 540 1700 540 1000 400")
        time.sleep(1)
    shot("step-not-found")
    raise RuntimeError(f"no button for {title!r}")


def open_app():
    sh(f"am start -W -n {ACTIVITY}")
    time.sleep(3)


def close_app():
    """Home, then end the background process. Unlike a force stop this leaves its alarms alone."""
    sh("input keyevent KEYCODE_HOME")
    # Android spares a process that has just been on the screen or still draws the widget.
    for _ in range(30):
        time.sleep(2)
        sh(f"am kill {APP}")
        time.sleep(1)
        if not sh(f"pidof {APP}", check=False):
            return
    raise RuntimeError("the app is still running after am kill")


def root():
    if "cannot" in adb("root", check=False):
        raise RuntimeError("this system image has no root shell")
    time.sleep(5)
    adb("wait-for-device")


def power_cycle():
    """Restarts as a person does. `adb reboot` skips the orderly end, and with it what the system would have saved."""
    before = sh("cat /proc/sys/kernel/random/boot_id")
    sh("sync; svc power reboot", check=False)
    # Without a phone the answer is empty; only another id proves that this is not the old boot, still going down.
    wait_for("a new boot", lambda: sh("cat /proc/sys/kernel/random/boot_id", check=False) not in ("", before), 400, 3)
    wait_for("boot", lambda: sh("getprop sys.boot_completed", check=False) == "1", 400, 3)


def wait_boot():
    adb("wait-for-device", timeout=300)
    wait_for("boot", lambda: sh("getprop sys.boot_completed", check=False) == "1", 400, 3)
    time.sleep(10)
    sh("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard", check=False)


def fires(test, count, seconds):
    """Waits until [count] exact fires or announcements of [test] are recorded."""
    def ready():
        data = report()
        got = [f for f in data["fires"] if f["test"] == test and f["kind"] == "exact"]
        caught = [d for d in data["deliveries"] if d["run_id"] == test and d["catch_up"] == 1]
        return len(got) + len(caught) >= count
    wait_for(f"{count} fires of {test}", ready, seconds, 10)


# Steps


def packages():
    open_app()
    found = wait_for("package checks", lambda: events("package_checks"), 180)
    log(json.dumps(found[-1]["data"], ensure_ascii=False))
    shot("app")


def stress():
    open_app()
    send("ui", test="stress")
    found = wait_for("stress test", lambda: events("stress"), 420, 10)
    log(json.dumps(found[-1]["data"]))


def burst():
    open_app()
    send("ui", test="burst")
    wait_for("200 presses", lambda: len([p for p in report()["presses"] if p["test"] == "burst"]) >= 200, 180)
    wait_for("drain of the presses", lambda: report()["pending_actions"] == 0, 180)


def on_screen(pattern):
    return any(re.fullmatch(pattern, n.get("text") or n.get("content-desc") or "", re.I) for n in nodes())


def place_widget():
    open_app()
    send("ui", test="pin")
    tap("add automatically|add to home screen|add")
    wait_for("widget placed", lambda: report()["condition"]["widget_count"] > 0, 30)
    # The home screen queues a new widget while it is paused and saves it when it is next shown (Launcher3, ItemInstallQueue);
    # a restart before that throws the widget away.
    sh("input keyevent KEYCODE_HOME")
    time.sleep(2)
    wait_for("the widget on the home screen", lambda: on_screen(r"nothing here|.*\brow \d"), 60, 2)
    time.sleep(5)
    shot("widget-placed")
    open_app()


def choose_folder():
    open_app()
    send("ui", test="folder")
    tap("use this folder")
    tap("allow")
    wait_for("folder", lambda: report()["condition"]["folder_chosen"], 30)


def widget():
    place_widget()
    send("ui", test="widget")
    wait_for("widget rows", lambda: events("widget_rows"), 60)
    close_app()
    time.sleep(3)
    shot("widget-before")
    tap("today, row 2")
    wait_for("tick", lambda: events("widget_tick"), 30, 2)
    time.sleep(2)
    shot("widget-ticked")
    wait_for("page turn", lambda: events("widget_turn"), 330, 10)
    # What the home screen shows, not what the lab believes it shows.
    wait_for("the next day on the home screen", lambda: on_screen("next day, row 1"), 20, 2)
    shot("widget-next-day")
    open_app()
    wait_for("the ticked task done in the app", lambda: events("widget_applied"), 30, 2)
    send("ui", test="widget_seen")


def real_done():
    """The tap a person makes: on the button of a notification, with the app closed."""
    open_app()
    send("ui", test="real_done")
    time.sleep(3)
    close_app()
    title = "Lab: press Done here"
    try:
        def shade():
            sh("cmd statusbar expand-notifications")
            time.sleep(2)
            if not on_screen(title):
                sh("input swipe 540 5 540 1600 400")
                time.sleep(2)
            return on_screen(title)
        wait_for("the notification", shade, 40, 1)
        shot("notification")
        if not on_screen("done"):
            tap("expand", after=title)
        tap("done")
        wait_for("the press applied", lambda: [p for p in report()["presses"] if p["test"] == "by_hand" and p["acked_elapsed"]], 60)
    finally:
        sh("cmd statusbar collapse")


def save():
    open_app()
    send("ui", test="save")
    tap("save")
    wait_for("the saved file read back", lambda: events("report_saved"), 60)


def doze():
    """Each fire has a check 30 seconds before it, which shows whether the phone was in deep Doze until then."""
    send("chain", test="doze", n=4, first=90, gap=90, probe=30)
    close_app()
    sh("dumpsys battery unplug; input keyevent KEYCODE_SLEEP; dumpsys deviceidle enable")
    # Android refuses Doze within 30 to 60 minutes of an alarm clock and leaves it minutes before one. On a phone the
    # test waits for hours instead; here both limits are lowered, which newer versions allow to a root shell only.
    try:
        root()
        sh("device_config set_sync_disabled_for_tests until_reboot", check=False)
        sh("device_config put device_idle min_time_to_alarm 2000")
        sh("device_config put alarm_manager min_device_idle_fuzz 500")
        sh("device_config put alarm_manager max_device_idle_fuzz 1000")
        time.sleep(3)
        # A fire ends Doze, so it is forced again after each. The report is asked for only at the end: a broadcast every
        # few seconds would disturb the idle phone.
        for _ in range(4):
            log(sh("dumpsys deviceidle force-idle deep", check=False) + ", " + sh("dumpsys deviceidle get deep", check=False))
            time.sleep(90)
        fires("doze", 4, 60)
        slept = [f for f in report()["fires"] if f["test"] == "doze" and f["kind"] == "probe" and f["data"]["doze"]]
        if not slept:
            raise RuntimeError("no check found the phone in deep Doze")
        log(f"{len(slept)} checks in deep Doze")
    finally:
        sh("device_config delete device_idle min_time_to_alarm", check=False)
        sh("device_config delete alarm_manager min_device_idle_fuzz; device_config delete alarm_manager max_device_idle_fuzz", check=False)
        sh("dumpsys deviceidle unforce; dumpsys battery reset; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard", check=False)


def battery(restricted):
    """The user's battery setting. It is not the standby bucket: Android keeps the two apart."""
    sh(f"cmd appops set {APP} RUN_ANY_IN_BACKGROUND {'ignore' if restricted else 'allow'}; cmd appops write-settings")


def held_back(test):
    """Raises unless the phone held back a control alarm of [test]: without one the state under test had no effect."""
    data = report()
    plan = [e for e in data["events"] if e["kind"] == "chain_started" and e["data"]["test"] == test][-1]["data"]["plan"]
    late = {}
    for f in data["fires"]:
        if f["test"] == test and f["kind"] == "control":
            late[f["planned_at"]] = f["fired_at"] - f["planned_at"]
    log("controls: " + ", ".join(f"{late[at - 30000]} ms late" if at - 30000 in late else "never" for at in plan))
    if all(late.get(at - 30000, 1e9) <= 10000 for at in plan):
        raise RuntimeError("no control alarm was held back")


def restricted():
    """More than a minute between two fires: until then Android counts the app as active and holds nothing back."""
    battery(restricted=True)
    sh("dumpsys battery unplug")
    open_app()
    send("chain", test="restricted", n=3, gap=150, control=30)
    close_app()
    time.sleep(3 * 150 + 15)
    fires("restricted", 3, 60)
    held_back("restricted")


def restart_restricted():
    """REM-007: with battery use restricted, does the app hear of a restart before somebody opens it?"""
    battery(restricted=True)
    open_app()
    start = time.time()
    send("chain", test="restart_restricted", n=3, first=300, gap=30)
    time.sleep(5)
    power_cycle()
    wait_boot()
    # Asking for a report would start the app and so release what the phone holds back.
    time.sleep(max(0, start + 400 - time.time()))
    open_app()
    fires("restart_restricted", 1, 60)
    log("told: " + ", ".join(f"{e['data']['why']} {e['elapsed']} ms after boot {e['boot']}" for e in events("rearm")))
    battery(restricted=False)


def bucket():
    battery(restricted=False)
    sh("dumpsys battery unplug")
    open_app()
    send("chain", test="bucket", n=4, first=180, gap=120, control=30)
    close_app()
    sh(f"am set-standby-bucket {APP} restricted")
    now = sh(f"am get-standby-bucket {APP}")
    log(f"bucket {now}")
    if now != "45" and sh("getprop ro.build.version.sdk") == "31":
        log("API 31 does not put an app there that was used a moment ago: nothing to see here")
        return
    time.sleep(180 + 3 * 120 + 15)
    fires("bucket", 4, 60)
    held_back("bucket")
    sh(f"am set-standby-bucket {APP} active; dumpsys battery reset")


def swiped():
    """The gesture itself: the lab must see it, because pressing Home proves nothing. Android may swallow the first one to
    close a tip that it shows once. Where no gesture works on an emulator, the task is removed by the call that the
    gesture ends in, and the log says so."""
    def left():
        return [line.strip() for line in sh("dumpsys activity recents").splitlines() if APP in line]

    open_app()
    start = time.time()
    send("chain", test="swiped", n=3, first=150, gap=60)
    width, height = map(int, re.findall(r"\d+", sh("wm size").splitlines()[-1])[:2])
    log("recent: " + " | ".join(left()[:5]))
    # Fast and slow, from the app and from the home screen, where the card is a picture and no longer the running app.
    for number, (first_home, duration) in enumerate(((False, 250), (False, 700), (True, 250), (True, 1000)), 1):
        if first_home:
            sh("input keyevent KEYCODE_HOME")
            time.sleep(2)
        if first_home or number == 1:
            sh("input keyevent KEYCODE_APP_SWITCH")
            time.sleep(3)
        shot(f"recents-{number}")
        sh(f"input swipe {width // 2} {height * 7 // 10} {width // 2} {height // 25} {duration}")
        time.sleep(3)
        if not left():
            log(f"swiped away by gesture {number}")
            break
    else:
        shot("recents-after")
        log("no gesture worked: " + " | ".join(left()[:5]))
        recents = "\n".join(left())
        task = re.search(r"\bTask\{\w+ #(\d+)|\b(?:taskId|mTaskId|id)=(\d+)", recents)
        if task:
            log("am stack remove: " + sh(f"am stack remove {task.group(1) or task.group(2)}", check=False))
            time.sleep(3)
        if left():
            raise RuntimeError("the app is still among the recent ones")
        log("removed by the call behind the gesture")
    log("process afterwards: " + (sh(f"pidof {APP}", check=False) or "gone"))
    if time.time() - start > 140:
        raise RuntimeError("the first reminder may have come before the app was gone")
    sh("input keyevent KEYCODE_HOME")
    time.sleep(max(0, start + 280 - time.time()))
    fires("swiped", 3, 60)


def widget_restart():
    """AND-009: the page turns after a restart and in deep Doze, with the app never opened."""
    open_app()
    start = time.time()
    send("ui", test="widget_restart")
    wait_for("widget rows", lambda: [e for e in events("widget_started") if e["data"]["first"] == "w-day0-1"], 30, 2)
    power_cycle()
    wait_boot()
    sh("dumpsys battery unplug; input keyevent KEYCODE_SLEEP")
    log(sh("dumpsys deviceidle force-idle deep", check=False))
    # The page turns ten to eleven minutes after the start; a report in between would wake the app.
    time.sleep(max(0, start + 11 * 60 + 75 - time.time()))
    data = report()
    sh("dumpsys deviceidle unforce; dumpsys battery reset; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard", check=False)
    turns = [e for e in events("widget_turn", data) if e["data"]["first"].startswith("w-day")]
    log(json.dumps([{"at": e["at"], "doze": e["data"]["doze"], "late": e["data"]["late_ms"]} for e in turns]))
    log(json.dumps([{"at": e["at"], **e["data"]} for e in events("widget_drawn", data)[-4:]]))
    if not turns or not turns[0]["data"]["doze"]:
        raise RuntimeError("the page did not turn, or the phone was not in deep Doze")
    time.sleep(5)
    shot("widget-after-restart")


def cold():
    open_app()
    send("ui", test="cold_short")
    time.sleep(3)
    close_app()
    # Asking for a report starts the process, so nothing is asked until all six presses are over.
    time.sleep(200)
    wait_for("6 presses with the app closed", lambda: len([p for p in report()["presses"] if p["test"] == "cold_short"]) >= 6, 60)
    wait_for("their drain", lambda: report()["pending_actions"] == 0, 90)


def restart():
    """One restart answers two questions: the chain (SPK-001) and the backup with the app never opened (SPK-007)."""
    choose_folder()
    send("ui", test="backup")
    send("chain", test="restart", n=4, first=300, gap=30)
    time.sleep(5)
    power_cycle()
    wait_boot()
    fires("restart", 4, 480)
    send("backup")
    wait_for("backup after the restart", lambda: [e for e in events("backup") if e["data"]["opened_since_boot"] is False], 120)
    log("files: " + sh("ls /sdcard/Documents"))


def frozen():
    """SPK-007: the app that owns the folder is frozen when the backup calls it, as Android does with idle apps. One run
    may try only once and has to fail; the next one, with a second try, has to write its file."""
    if int(sh("getprop ro.build.version.sdk")) < 36:
        return log("this Android has no command to freeze an app: nothing to see here")
    owner = "com.android.externalstorage"
    choose_folder()

    def backup(**how):
        before = report()
        count = {kind: len(events(kind, before)) for kind in ("backup", "backup_refused")}
        send("backup", period="frozen", **how)
        result = wait_for("a backup", lambda: events("backup")[count["backup"]:], 60, 2)[0]["data"]
        return result["ok"], len(events("backup_refused")) - count["backup_refused"], result["error"]

    try:
        for how, wanted in (({"tries": 1}, False), ({}, True)):
            # A backup first: only a running app can be frozen.
            backup()
            if "Freezing" not in (said := sh(f"am freeze --sticky {owner}")):
                raise RuntimeError(f"the app of the folder was not frozen: {said}")
            # Android keeps the connection of the backup before for some seconds, and would end the lab with that app.
            time.sleep(12)
            ok, refused, error = backup(**how)
            kind = "with a second try" if wanted else "with one try"
            log(f"{kind}: written {ok}, {refused} refused, {error}")
            if ok != wanted or not refused:
                raise RuntimeError(f"{kind}: written {ok}, {refused} refused, {error}")
    finally:
        sh(f"am unfreeze {owner}", check=False)


def restart_locked():
    """REM-007 behind a PIN: until the first unlock the phone tells the app nothing, and afterwards it must catch up."""
    open_app()
    sh("locksettings set-pin 1234")
    try:
        start = time.time()
        send("chain", test="restart_locked", n=3, first=240, gap=60)
        time.sleep(5)
        power_cycle()
        time.sleep(max(0, start + 330 - time.time()))
        if sh("getprop sys.user.0.ce_available") == "true":
            raise RuntimeError("the phone was not locked")
        log("locked until now")
        # The bouncer needs a moment, and swallows what is typed before it is there.
        def unlocked():
            sh("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard", check=False)
            time.sleep(3)
            sh("input text 1234; input keyevent KEYCODE_ENTER", check=False)
            time.sleep(5)
            return sh("getprop sys.user.0.ce_available") == "true"
        wait_for("the unlock", unlocked, 90, 1)
        fires("restart_locked", 2, 240)
    finally:
        sh("locksettings clear --old 1234", check=False)


def days():
    """The three days alone, by the button a person presses, on a phone whose clock jumps from one moment to the next.
    It proves the way from the start to the closing notification. How a phone treats an idle app for days it cannot show."""
    place_widget()
    choose_folder()
    sh("settings put global auto_time 0")
    open_app()
    tap_step("Three days alone")
    time.sleep(3)
    shot("days-start")
    plan = wait_for("the start", lambda: [e for e in events("chain_started") if e["data"]["test"] == "three_days"], 30, 2)[-1]["data"]["plan"]
    turn = wait_for("the widget", lambda: [e for e in events("widget_started") if e["data"]["first"].startswith("w-day")], 30, 2)[-1]["data"]["turn_at"]
    began = events("backup_started")[-1]["at"]
    power_cycle()
    wait_boot()
    root()
    # The home screen checks its widgets while it loads. The app runs by then: the restart itself started it.
    time.sleep(20)
    # Every failure is gathered: one run takes too long to learn of them one at a time.
    wrong = [] if report()["condition"]["widget_count"] else ["the widget was lost at the restart"]
    sh("dumpsys battery unplug; input keyevent KEYCODE_SLEEP")
    day = 86_400_000
    jobs = [began + n * day + n * 300_000 for n in (1, 2, 3)]   # each more than a day after the one before it
    turns = [turn + n * day for n in range(4) if turn + n * day < plan[-1]]
    for at in sorted(plan + turns + jobs):
        sh(f"date @{at // 1000 - 12}")
        moment = "the daily file" if at in jobs else "the page turn" if at in turns else "a reminder"
        log(f"now {sh('date')}, 12 seconds before {moment}")
        if at not in jobs:
            log(sh("dumpsys deviceidle force-idle deep", check=False))
        time.sleep(22)
        if at in jobs:
            # Once a day the phone is picked up and charged: until then Android keeps the job waiting, also when forced.
            sh("dumpsys deviceidle unforce; dumpsys battery reset; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard", check=False)
            time.sleep(3)
            # "JOB #u0a145/7: …" or, since Android 14, "JOB <namespace>:u0a216/7: …" (JobStatus.printUniqueId).
            jobs_now = sorted(set(re.findall(rf"JOB (?:#|(\S+):)u0a\d+/(\d+): .*\b{re.escape(APP)}/", sh("dumpsys jobscheduler"))))
            if not jobs_now:
                log("no job of the lab is waiting")
            for space, job in jobs_now:
                log(sh(f"cmd jobscheduler run -f {f'-n {space} ' if space else ''}{APP} {job}", check=False))
            time.sleep(15)
            sh("dumpsys battery unplug; input keyevent KEYCODE_SLEEP")
    done = "Lab: the three days are done"
    shown = done in sh("dumpsys notification --noredact")
    data = report()
    rang = [f for f in data["fires"] if f["test"] == "three_days" and f["kind"] == "exact"]
    late = [f["fired_at"] - f["planned_at"] for f in rang]
    pages = [e["data"]["first"] for e in events("widget_turn", data)]
    files = [e for e in events("backup", data) if e["data"]["period"] == "24h" and e["data"]["ok"] and e["data"]["opened_since_boot"] is False]
    refused = [e["data"]["importance"] for e in events("backup_refused", data)]
    log(f"reminders {late} ms late, pages {pages}, {len(files)} daily files, closing notification {shown}")
    log(f"{len(refused)} calls that the app of the folder did not answer, at importance {refused}")
    log("files: " + sh("ls /sdcard/Documents"))
    sh("dumpsys deviceidle unforce; dumpsys battery reset; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard", check=False)
    sh("cmd statusbar expand-notifications")
    time.sleep(3)
    shot("days-done")
    sh("cmd statusbar collapse")
    if len(rang) != 4:
        wrong.append(f"{len(rang)} of 4 reminders")
    if any(ms > 5000 for ms in late):
        wrong.append(f"a reminder came {max(late)} ms late")
    if len(pages) < len(turns):
        wrong.append(f"{len(pages)} of {len(turns)} pages")
    if len(files) < 3:
        wrong.append(f"{len(files)} of 3 daily files")
    if not shown:
        wrong.append("no closing notification")
    if wrong:
        for event in data["events"]:
            log(f"{event.get('at')} {event['kind']} {json.dumps(event['data'])[:300]}")
        raise RuntimeError(", ".join(wrong))


def withdrawn():
    open_app()
    send("chain", test="withdrawn", n=3, first=60, gap=60, backstop=True)
    time.sleep(2)
    sh(f"appops set {APP} SCHEDULE_EXACT_ALARM deny")
    time.sleep(3)
    log("process after the withdrawal: " + (sh(f"pidof {APP}", check=False) or "gone"))
    # No report before the end: asking for one starts the process, which must not happen here.
    time.sleep(9 * 60)
    data = report()
    log(json.dumps([d for d in data["deliveries"] if d["run_id"] == "withdrawn"]))
    sh(f"appops set {APP} SCHEDULE_EXACT_ALARM allow")


def force_stop():
    open_app()
    send("chain", test="force_stop", n=2, gap=45)
    time.sleep(2)
    sh(f"am force-stop {APP}")
    time.sleep(120)
    open_app()
    fires("force_stop", 1, 60)


def bluetooth():
    """No radio on an emulator: a root shell sends the broadcasts, which shows only that the receiver works each time."""
    open_app()
    send("ui", test="bluetooth")
    wait_for("the test started", lambda: events("bluetooth_started"), 20, 2)
    root()
    close_app()
    # Nothing ends the process between two events except the lab itself; each of them must start it again.
    for _ in range(3):
        for event in ("ACL_CONNECTED", "ACL_DISCONNECTED"):
            sh(f"am broadcast -a android.bluetooth.device.action.{event} -n {APP}/app.nagdone.lab_native.BluetoothReceiver")
            time.sleep(8)
    data = report()
    seen = events("bt_connect", data) + events("bt_disconnect", data)
    log("process ages: " + ", ".join(str(e["data"]["process_age_ms"]) for e in seen))
    if len(seen) != 6 or any(e["data"]["process_age_ms"] >= 5000 for e in seen):
        raise RuntimeError("an event was lost or found the process still running")


STEPS = [
    packages, stress, burst, real_done, save, widget, doze, cold, restart, swiped, withdrawn, force_stop, frozen, restricted,
    restart_restricted, bucket, bluetooth, widget_restart,
    restart_locked, days,
]


def main():
    wanted = sys.argv[2:]
    if unknown := set(wanted) - {step.__name__ for step in STEPS}:
        sys.exit(f"no such step: {', '.join(sorted(unknown))}")
    OUT.mkdir(parents=True, exist_ok=True)
    failed = []
    wait_boot()
    for step in STEPS:
        if wanted and step.__name__ not in wanted:
            continue
        log(f"== {step.__name__}")
        try:
            step()
        except Exception as error:  # one broken step must not hide the results of the others
            log(f"FAILED {step.__name__}: {error}")
            failed.append(step.__name__)
            shot(f"failed-{step.__name__}")
        (OUT / "report.json").write_text(json.dumps(report(), indent=1, ensure_ascii=False))
    (OUT / "logcat.txt").write_text(sh("logcat -d -v time | grep -E 'nagdone|flutter|externalstorage|WM-|AndroidRuntime|AppWidget|Launcher' | tail -3000", check=False))
    log(f"failed steps: {failed or 'none'}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
