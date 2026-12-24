#!/usr/bin/env python3
"""Plays steps of drive.py against a pretended phone, in a second instead of an hour on ten emulators.

It proves that the steps run to their end and refuse what they must refuse. What a real phone does it cannot prove.
Usage: python3 spikes/lab/tool/test_drive.py
"""
import contextlib
import io
import json
import re
import sys
import tempfile
import unittest

sys.argv = ["drive.py", tempfile.mkdtemp()]
import drive  # noqa: E402

DAY = 86_400_000


class Phone:
    """Answers adb. Its clock is also the one of the driver: sleeping moves it on. Its home screen saves a new widget when it
    is next shown, and forgets one that it has not saved when the phone restarts (seen on API 31 and 36, run 51410402667)."""

    def __init__(self, gestures=99, removable=True, restarts=True, placed=False, shown=True, saved=True, jobs=True, silent=None, space=None, sdk=36, freezes=True, tries_again=True):
        self.now, self.boot, self.going_down = 1_800_000_000.0, 1, 0
        self.gestures, self.removable, self.restarts, self.widget, self.jobs = gestures, removable, restarts, placed, jobs
        self.space, self.sdk, self.freezes, self.tries_again = space, sdk, freezes, tries_again
        self.frozen, self.backups = False, []
        self.silent = silent   # the reminder that never comes
        self.shown, self.saves, self.saved_widget, self.on_home = shown, saved, placed, False
        self.recent, self.awake, self.charging, self.offset, self.pin = True, True, True, 0, False
        self.test, self.plan, self.turns, self.began = "", [], [], 0
        self.fired, self.pages, self.files, self.unlocked, self.commands = set(), set(), 0, True, []

    # the part of the module `time` that the driver uses
    def time(self):
        return self.now

    def sleep(self, seconds):
        self.now += max(0, seconds)

    def strftime(self, _):
        return "00:00:00"

    def wall(self):
        return int((self.now + self.offset) * 1000)

    def adb(self, *args, check=True, binary=False, timeout=120):
        if binary:
            return b""
        if args[0] != "shell":
            return ""
        if self.now < self.going_down:
            if check:
                raise RuntimeError("no devices found")
            return ""
        return "\n".join(filter(None, (self.answer(c.strip()) for c in args[1].split(";"))))

    def answer(self, command):
        self.commands.append(command)
        self.ring()
        if "boot_id" in command:
            return f"boot-{self.boot}"
        if command == "svc power reboot" and self.restarts:
            self.boot, self.going_down, self.unlocked = self.boot + 1, self.now + 40, not self.pin
            self.widget = self.saved_widget
        elif command == "getprop sys.boot_completed":
            return "1"
        elif command == "getprop ro.build.version.sdk":
            return str(self.sdk)
        elif command == "am freeze --sticky com.android.externalstorage":
            self.frozen = self.freezes
            return "Freezing process com.android.externalstorage (77) sticky=true"
        elif command == "am unfreeze com.android.externalstorage":
            self.frozen = False
        elif command == "wm size":
            return "Physical size: 1080x2400"
        elif command.startswith("input swipe"):
            self.gestures -= 1
            self.recent = self.recent and self.gestures > 0
        elif command.startswith("am stack remove 9") and self.removable:
            self.recent = False
        elif command == "dumpsys activity recents":
            return "* Recent #0: Task{cfc8839 #9 type=standard A=10216:app.nagdone.lab}" if self.recent else "Recent tasks"
        elif command == "input keyevent KEYCODE_HOME":
            self.saved_widget, self.on_home = self.widget and self.saves, True
        elif command.startswith("am start"):
            self.on_home = False
        elif command == "cat /sdcard/ui.xml":
            text = "Nothing here" if self.on_home and self.widget and self.shown else "Chrome"
            return f'<?xml version="1.0"?><hierarchy><node text="{text}"/></hierarchy>'
        elif command.startswith("locksettings"):
            self.pin = "set-pin" in command
        elif command == "getprop sys.user.0.ce_available":
            return str(self.unlocked).lower()
        elif command == "input text 1234":
            self.unlocked = True
        elif command == "input keyevent KEYCODE_WAKEUP":
            self.awake = True
        elif command == "input keyevent KEYCODE_SLEEP":
            self.awake = False
        elif command.startswith("dumpsys battery"):
            self.charging = "reset" in command
        elif command.startswith("date @"):
            self.offset = int(command[6:]) - self.now
        elif command == "dumpsys jobscheduler":
            # As Android 12 and Android 16 write it: since 14, the jobs of WorkManager live in a namespace.
            name = "app.nagdone.lab/androidx.work.impl.background.systemjob.SystemJobService"
            return f"JOB {self.space}:u0a216/7: abc123 @{self.space}@{name}" if self.space else f"JOB #u0a216/7: abc123 {name}"
        elif command == f"cmd jobscheduler run -f {'-n ' + self.space + ' ' if self.space else ''}app.nagdone.lab 7":
            self.files += self.jobs and self.awake and self.charging
        elif command.startswith("dumpsys notification"):
            return "Lab: the three days are done" if self.plan and len(self.fired) == len(self.plan) else ""
        elif command.startswith("am broadcast") and "--es cmd" in command:
            if "--es cmd chain" in command:
                self.test = re.search(r"--es test (\w+)", command).group(1)
                count, first, gap = (int(re.search(rf"--ei {name} (\d+)", command).group(1)) for name in ("n", "first", "gap"))
                self.plan = [self.wall() + (first + gap * n) * 1000 for n in range(count)]
            elif "--es test pin" in command:
                self.widget = True
            elif "--es test widget_restart" in command:
                self.turns = [self.wall() + 630_000]
            elif "--es period frozen" in command:
                # The refusal ends the frozen app; a new one answers the second call.
                again = self.tries_again and "--ei tries 1" not in command
                self.backups += [("backup_refused", None)] * self.frozen + [("backup", again or not self.frozen)]
                self.frozen = False
            elif "--es cmd backup" in command:
                self.files += 1
            return "Broadcast completed: result=-1"
        elif "report.json" in command:
            return json.dumps(self.report())
        return ""

    def ring(self):
        self.fired |= {at for n, at in enumerate(self.plan) if at <= self.wall() and n != self.silent}
        self.pages |= {at for at in self.turns if at <= self.wall() and self.widget}

    def start_days(self, _):
        start = self.wall()
        self.plan = [start + 3_600_000, start + DAY, start + 2 * DAY, start + 3 * DAY + 1000]
        self.turns = [start + 7_200_000 + n * DAY for n in range(3)]
        self.test, self.began = "three_days", start

    def report(self):
        turn = self.turns[0] if self.turns else 0
        events = [
            {"kind": "chain_started", "data": {"test": self.test, "plan": self.plan}},
            {"kind": "widget_started", "data": {"first": "w-day0-1", "turn_at": turn}},
            {"kind": "backup_started", "at": self.began, "data": {}},
        ]
        events += [{"kind": "backup", "data": {"period": "24h", "ok": True, "opened_since_boot": False}}] * self.files
        events += [{"kind": kind, "data": {"period": "frozen", "ok": ok, "error": "x"}} for kind, ok in self.backups]
        events += [{"kind": "widget_turn", "at": at, "data": {"first": "w-day1", "doze": True, "late_ms": 1}} for at in self.pages]
        return {
            "condition": {"widget_count": int(self.widget)}, "deliveries": [], "events": events,
            "fires": [{"test": self.test, "kind": "exact", "planned_at": at, "fired_at": at} for at in sorted(self.fired)],
        }


class Steps(unittest.TestCase):
    def play(self, step, **how):
        phone, out = Phone(**how), io.StringIO()
        drive.time, drive.adb = phone, phone.adb
        drive.choose_folder, drive.tap = lambda: None, lambda *_: None
        drive.tap_step = phone.start_days
        with contextlib.redirect_stdout(out):
            try:
                step()
                return phone, out.getvalue(), None
            except (RuntimeError, TimeoutError) as error:
                return phone, out.getvalue(), str(error)

    def test_an_unknown_step_is_an_error(self):
        drive.sys.argv, keep = ["drive.py", "out", "taps", "days"], drive.sys.argv
        try:
            with self.assertRaisesRegex(SystemExit, "no such step: taps"):
                drive.main()
        finally:
            drive.sys.argv = keep

    def test_a_restart_ends_only_with_another_boot(self):
        phone, _, error = self.play(drive.power_cycle)
        self.assertEqual((phone.boot, error), (2, None))
        self.assertEqual(self.play(drive.power_cycle, restarts=False)[2], "a new boot")

    def test_every_step_that_restarts_reaches_its_end(self):
        for step in (drive.restart, drive.restart_restricted, drive.restart_locked, drive.widget_restart):
            phone, out, error = self.play(step, placed=True)
            self.assertEqual((step.__name__, phone.boot, error), (step.__name__, 2, None), out)

    def test_swiped_by_a_gesture(self):
        for number in (1, 3, 4):
            _, out, error = self.play(drive.swiped, gestures=number)
            self.assertIsNone(error)
            self.assertIn(f"swiped away by gesture {number}", out)

    def test_swiped_by_the_call_behind_the_gesture(self):
        phone, out, error = self.play(drive.swiped)
        self.assertIsNone(error)
        self.assertIn("removed by the call behind the gesture", out)
        self.assertIn("am stack remove 9", phone.commands)

    def test_swiped_refuses_an_app_that_is_still_there(self):
        self.assertIn("still among the recent", self.play(drive.swiped, removable=False)[2])

    def test_a_frozen_folder_costs_a_backup_only_without_a_second_try(self):
        phone, out, error = self.play(drive.frozen)
        self.assertIsNone(error, out)
        self.assertEqual([ok for kind, ok in phone.backups if kind == "backup"], [True, False, True, True])
        self.assertEqual(phone.commands.count("am unfreeze com.android.externalstorage"), 1)
        self.assertIn("nothing to see here", self.play(drive.frozen, sdk=31)[1])

    def test_a_frozen_folder_that_was_not_frozen_proves_nothing(self):
        phone, _, error = self.play(drive.frozen, freezes=False)
        self.assertIn("0 refused", error)
        self.assertIn("am unfreeze com.android.externalstorage", phone.commands)
        self.assertIn("with a second try", self.play(drive.frozen, tries_again=False)[2])

    def test_the_three_days_with_a_daily_file_each(self):
        for space in (None, "androidx.work.systemjobscheduler"):
            phone, out, error = self.play(drive.days, space=space)
            self.assertIsNone(error, out)
            self.assertEqual((phone.files, len(phone.fired), phone.boot), (3, 4, 2))

    def test_the_three_days_refuse_a_lost_widget_or_missing_files(self):
        self.assertIn("on the home screen", self.play(drive.days, shown=False)[2])
        self.assertEqual(self.play(drive.days, saved=False)[2], "the widget was lost at the restart, 0 of 3 pages")
        self.assertEqual(self.play(drive.days, jobs=False)[2], "0 of 3 daily files")
        self.assertEqual(self.play(drive.days, saved=False, jobs=False)[2],
                         "the widget was lost at the restart, 0 of 3 pages, 0 of 3 daily files")

    def test_the_three_days_name_a_reminder_that_did_not_come(self):
        _, out, error = self.play(drive.days, silent=2)
        self.assertEqual(error, "3 of 4 reminders, no closing notification")
        self.assertIn(" widget_turn ", out)


if __name__ == "__main__":
    unittest.main(argv=["test_drive.py"])
