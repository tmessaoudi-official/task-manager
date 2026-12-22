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
    done = subprocess.run(["adb", *args], capture_output=True, timeout=timeout)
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


def widget():
    open_app()
    send("ui", test="pin")
    tap("add automatically|add to home screen|add")
    wait_for("widget placed", lambda: report()["condition"]["widget_count"] > 0, 30)
    open_app()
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


def restricted():
    send("chain", test="restricted", n=3, gap=60)
    close_app()
    sh(f"am set-standby-bucket {APP} restricted")
    log("bucket " + sh(f"am get-standby-bucket {APP}"))
    time.sleep(3 * 60 + 20)
    fires("restricted", 3, 700)
    sh(f"am set-standby-bucket {APP} active")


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
    open_app()
    send("ui", test="folder")
    tap("use this folder")
    tap("allow")
    wait_for("folder", lambda: report()["condition"]["folder_chosen"], 30)
    send("ui", test="backup")
    send("chain", test="restart", n=4, first=240, gap=30)
    time.sleep(5)
    adb("reboot")
    time.sleep(15)
    wait_boot()
    fires("restart", 4, 420)
    if not [e for e in events("backup") if e["data"]["opened_since_boot"] is False]:
        for job in re.findall(rf"JOB #u?0?a?\d*/(\d+): \S+ {re.escape(APP)}/", sh("dumpsys jobscheduler")):
            log(f"job {job}: " + sh(f"cmd jobscheduler run -f {APP} {job}", check=False))
    wait_for("backup after the restart", lambda: [e for e in events("backup") if e["data"]["opened_since_boot"] is False], 120)
    log("files: " + sh("ls /sdcard/Documents"))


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


STEPS = [packages, stress, burst, real_done, save, widget, doze, restricted, cold, restart, withdrawn, force_stop, bluetooth]


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    wanted = sys.argv[2:]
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
    (OUT / "logcat.txt").write_text(sh("logcat -d -v time | grep -E 'nagdone|flutter|AndroidRuntime' | tail -3000", check=False))
    log(f"failed steps: {failed or 'none'}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
