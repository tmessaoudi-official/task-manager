#!/usr/bin/env python3
"""Proves tools/check-code.py: an untouched copy passes, and each broken copy fails with the name of its check.

Usage: python3 tools/test_check_code.py        needs `flutter pub get` in app/ first
"""
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
KOTLIN = "packages/nagdone_native/android/src/main/kotlin/app/nagdone/nagdone_native/Extra.kt"


def add(path, text):
    def change(root):
        (root / path).parent.mkdir(parents=True, exist_ok=True)
        (root / path).write_text(text)
    return change


def package(name, permission=None, manifest="src/main"):
    """A dependency that `flutter pub get` would have resolved."""
    def change(root):
        home = root / "cache" / name
        home.mkdir(parents=True)
        if permission:
            folder = home / "android" / manifest
            folder.mkdir(parents=True)
            (folder / "AndroidManifest.xml").write_text(f'<manifest><uses-permission\n android:name="{permission}" /></manifest>')
        config = root / "app/.dart_tool/package_config.json"
        data = json.loads(config.read_text())
        data["packages"].append({"name": name, "rootUri": home.as_uri(), "packageUri": "lib/"})
        config.write_text(json.dumps(data))
    return change


def dependency(name, version="1.0.0", where="app", section="dependencies"):
    def change(root):
        path = root / where / "pubspec.yaml"
        text = path.read_text()
        assert f"\n{section}:\n" in text
        path.write_text(text.replace(f"\n{section}:\n", f"\n{section}:\n  {name}: {version}\n", 1))
    return change


def translate(english, french, **details):
    """One entry more, in both languages."""
    def change(root):
        for language, value in (("en", english), ("fr", french)):
            path = root / f"app/lib/l10n/app_{language}.arb"
            data = json.loads(path.read_text()) | {"extra": value}
            if language == "en":
                data["@extra"] = details
            path.write_text(json.dumps(data))
    return change


def permissions(*extra, without=()):
    names = {"POST_NOTIFICATIONS", "SCHEDULE_EXACT_ALARM", "RECEIVE_BOOT_COMPLETED", "VIBRATE", "WAKE_LOCK"} - set(without)
    return add("permissions.txt", "".join(f"android.permission.{n}\n" for n in [*sorted(names), *extra]))


def dart(where, *lines):
    return add(f"app/lib/{where}", "\n".join(lines) + "\n")


def drop_french(root):
    path = root / "app/lib/l10n/app_fr.arb"
    data = json.loads(path.read_text())
    data.pop(sorted(k for k in data if not k.startswith("@"))[0])
    path.write_text(json.dumps(data))


# name, change, name of the check that must report it (None: must still pass)
CASES = [
    ("domain imports Flutter", add("app/lib/domain/x.dart", "import 'package:flutter/foundation.dart';\n"), "layers"),
    ("domain imports the database", add("app/lib/domain/x.dart", "import 'package:drift/drift.dart';\n"), "layers"),
    ("domain imports platform", add("app/lib/domain/x.dart", "import '../platform/x.dart';\n"), "layers"),
    ("domain imports platform by package name", add("app/lib/domain/x.dart", "import 'package:nagdone/platform/x.dart';\n"), "layers"),
    ("domain exports the user interface", add("app/lib/domain/deep/x.dart", 'export "../../ui/shell.dart";\n'), "layers"),
    ("user interface imports the database", add("app/lib/ui/x.dart", "import 'package:drift/drift.dart';\n"), "layers"),
    ("data imports the user interface", add("app/lib/data/x.dart", "import '../ui/shell.dart';\n"), "layers"),
    ("domain imports domain", add("app/lib/domain/x.dart", "import 'clock.dart';\n"), None),
    ("Kotlin names the app database", add(KOTLIN, 'val file = "nagdone.db"\n'), "files"),
    ("Dart names the native store", add("app/lib/data/x.dart", "const file = 'native.db';\n"), "files"),
    ("Dart names its own database", add("app/lib/data/x.dart", "const file = 'nagdone.db';\n"), None),
    ("hand-written channel in Dart", add("app/lib/platform/x.dart", "final c = MethodChannel('x');\n"), "channels"),
    ("hand-written channel in Kotlin", add(KOTLIN, 'val c = EventChannel(messenger, "x")\n'), "channels"),
    ("text in a widget", add("app/lib/ui/x.dart", "final t = Text('Hello');\n"), "strings"),
    ("text with a value in a widget", add("app/lib/ui/x.dart", "final t = Text(\"$n tasks\");\n"), "strings"),
    ("text over two lines in a widget", add("app/lib/ui/x.dart", "final t = Text('''\nHello\n''');\n"), "strings"),
    ("a value alone and a key in a widget", add("app/lib/ui/x.dart", "final t = Text('$n', key: const Key('n'));\n// it's a remark\n"), None),
    ("a translation missing in French", drop_french, "translations"),
    ("the clock read outside the clock", add("app/lib/data/x.dart", "final n = DateTime.now();\n"), "clock"),
    ("the time zone read through the clock", add("app/lib/data/x.dart", "final n = DateTime.timestamp();\n"), "clock"),
    ("a package that asks for the network", package("net", "android.permission.INTERNET"), "dependencies"),
    ("a package that asks for it in debug only", package("net", "android.permission.INTERNET", "src/debug"), None),
    ("an analytics package", package("firebase_analytics"), "dependencies"),
    ("a permission outside the list", permissions("CAMERA"), "permissions"),
    ("a permission of the list missing", permissions(without=["VIBRATE"]), "permissions"),
    ("the permissions of the list and of libraries", permissions("FOREGROUND_SERVICE"), None),
    ("domain imports the translations", dart("domain/x.dart", "import '../l10n/strings.g.dart';"), "layers"),
    ("domain imports the start of the app", dart("domain/x.dart", "import 'package:nagdone/main.dart';"), "layers"),
    ("domain imports a package nobody listed", dart("domain/x.dart", "import 'package:sqflite/sqflite.dart';"), "layers"),
    ("domain imports dart:ui", dart("domain/x.dart", "import 'dart:ui';"), "layers"),
    ("domain imports platform on a condition", dart("domain/x.dart", "import 'clock.dart'",
        "    if (dart.library.io) '../platform/system_clock.dart';"), "layers"),
    ("domain imports what it may", dart("domain/x.dart", "import 'dart:math';", "import 'package:timezone/timezone.dart';"), None),
    ("user interface imports data", dart("ui/x.dart", "import '../data/database.dart';"), "layers"),
    ("user interface imports platform", dart("ui/x.dart", "import '../platform/system_clock.dart';"), "layers"),
    ("a file outside the layers", dart("widgets/x.dart", "final x = 1;"), "layers"),
    ("text in the start of the app", dart("main.dart", "void main() => runApp(Text('Hello'));"), "strings"),
    ("generated code in the user interface", dart("ui/x.g.dart", "const name = 'selectedTabProvider';"), None),
    ("names that nobody reads", dart("ui/x.dart", "final a = [PageStorageKey<String>('inbox'), ValueKey('a')];",
        "final b = GoRoute(path: '/task/:id');", "final c = context.go('/task/$id');", "final d = Text('${row['title']}');",
        "final e = DateFormat('HH:mm'); // not shown: a pattern"), None),
    ("text in a list of the user interface", dart("ui/x.dart", "final a = ['Hello'];"), "strings"),
    ("the clock read through the time zone package", dart("domain/x.dart", "final n = tz.TZDateTime.now(paris);"), "clock"),
    ("the zone of the device read by domain code", dart("domain/x.dart", "final n = at.toLocal();"), "clock"),
    ("the clock package in data code", dart("data/x.dart", "import 'package:clock/clock.dart';"), "clock"),
    ("a remark about the clock", dart("domain/x.dart", "/// Never DateTime.now() here.", "/* nor DateTime.now() */",
        "final a = 'x'; // DateTime.now()"), None),
    ("a clock read behind a text with slashes", dart("data/x.dart", "final a = 'http://x'; final n = DateTime.now();"), "clock"),
    ("a channel of nested types in Dart", dart("platform/x.dart",
        "const c = BasicMessageChannel<Map<String, Object?>>('x', codec);"), "channels"),
    ("a channel of nested types in Kotlin", add(KOTLIN, 'val c = BasicMessageChannel<List<Any?>>(messenger, "x", codec)\n'), "channels"),
    ("an optional channel", dart("platform/x.dart", "const c = OptionalMethodChannel('x');"), "channels"),
    ("the raw messenger in Dart", dart("platform/x.dart", "final r = binding.defaultBinaryMessenger.send('x', null);"), "channels"),
    ("the raw messenger in Kotlin", add(KOTLIN,
        'fun f(b: B) = b.binaryMessenger.setMessageHandler("x") { m, r -> r.reply(null) }\n'), "channels"),
    ("a dependency that chapter 15 does not name", dependency("statsig"), "dependencies"),
    ("a dependency that chapter 15 turned down", dependency("home_widget"), "dependencies"),
    ("a dependency in the version of chapter 15", dependency("go_router", "18.2.1"), None),
    ("a dependency in another version", dependency("go_router"), "dependencies"),
    ("a dependency in any version", dependency("go_router", "any"), "dependencies"),
    ("a dependency with no version", dependency("go_router", ""), "dependencies"),
    ("a dependency in a range of versions", dependency("go_router", "^18.2.1"), "dependencies"),
    ("a dependency from a git address", dependency("go_router", "\n    git: https://example.org/x.git"), "dependencies"),
    ("a dependency of the plugin", dependency("statsig", where="packages/nagdone_native"), "dependencies"),
    ("a development package from a git address", dependency("lints", "\n    git: https://example.org/x.git",
        section="dev_dependencies"), "dependencies"),
    ("an overridden dependency", lambda root: (root / "app/pubspec.yaml").write_text(
        (root / "app/pubspec.yaml").read_text() + "\ndependency_overrides:\n  intl: 0.20.3\n"), "dependencies"),
    ("a collector in the plugin's Gradle file", lambda root: (root / "packages/nagdone_native/android/extra.gradle.kts").write_text(
        'dependencies { implementation("com.google.firebase:firebase-analytics:1.0") }\n'), "dependencies"),
    ("a French text that is empty", translate("Hello", ""), "translations"),
    ("a French text that is still English", translate("Good morning", "Good morning"), "translations"),
    ("a word that is the same in French", translate("Notes", "Notes", **{"x-same": True}), None),
    ("a French text that lost its value", translate("Hello {who}", "Bonjour"), "translations"),
    ("a French plural for one only", translate("{n, plural, one{1 task} other{{n} tasks}}",
        "{n, plural, =1{1 tâche} other{{n} tâches}}"), "translations"),
    ("a plural in both languages", translate("{n, plural, one{{n} task} other{{n} tasks}}",
        "{n, plural, one{{n} tâche} other{{n} tâches}}"), None),
    ("hand-written code among the translations", dart("l10n/labels.dart", "const hello = 'Hello';"), "strings"),
    ("text in a notification", add(KOTLIN, 'fun f(b: B) = b.setContentTitle("Reminder")\n'), "strings"),
    ("text on a notification button", add(KOTLIN, 'fun f(b: B) = b.addAction(0, "Snooze 10 min", intent)\n'), "strings"),
    ("a notification text from the resources", add(KOTLIN, "fun f(b: B) = b.setContentTitle(context.getString(R.string.reminder))\n"), None),
    ("a local time built by domain code", dart("domain/x.dart", "final a = DateTime(2027, 3, 28, 9);"), "clock"),
    ("a local time read from text", dart("domain/x.dart", "final a = DateTime.parse(text);"), "clock"),
    ("a local time from a number", dart("data/x.dart", "final a = DateTime.fromMillisecondsSinceEpoch(at);"), "clock"),
    ("an instant from a number", dart("data/x.dart", "final a = DateTime.fromMillisecondsSinceEpoch(at, isUtc: true);",
        "final b = DateTime.utc(2027, 3, 28);"), None),
    ("the time of day of the device", dart("ui/x.dart", "final a = TimeOfDay.now();"), "clock"),
    ("an id that reads the clock itself", dart("data/x.dart", "final a = const Uuid().v7();"), "clock"),
    ("a function defined twice", add("tools/extra.py", "def a(): pass\ndef b(): pass\ndef a(): b()\n"), "names"),
    ("the same method in two classes", add("tools/extra.py",
        "class A:\n    def a(self): pass\nclass B:\n    def a(self): pass\n"), None),
]


def run(root):
    command = [sys.executable, str(root / "tools/check-code.py")]
    if (root / "permissions.txt").exists():
        command += ["--permissions", str(root / "permissions.txt")]
    done = subprocess.run(command, capture_output=True, text=True)
    return done.returncode, done.stdout + done.stderr


def main():
    failed = 0
    with tempfile.TemporaryDirectory() as tmp:
        base = pathlib.Path(tmp) / "base"
        # What the builds leave, among it 250 MB below .dart_tool, would be copied once for each case.
        ignore = shutil.ignore_patterns("build", ".gradle", "__pycache__", "*.apk", "flutter_build", "hooks_runner")
        for folder in ("app", "packages", "tools"):
            shutil.copytree(REPO / folder, base / folder, ignore=ignore)
        (base / "docs/spec").mkdir(parents=True)
        shutil.copy(REPO / "docs/spec/15-pins.md", base / "docs/spec")
        for number, (name, change, expected) in enumerate([("untouched copy", lambda root: None, None), *CASES]):
            root = pathlib.Path(tmp) / f"case{number}"
            shutil.copytree(base, root)
            change(root)
            code, out = run(root)
            ok = code == 0 if expected is None else code == 1 and f"FAIL {expected}:" in out
            failed += not ok
            print(f"{'ok  ' if ok else 'FAIL'} {name}" + ("" if ok else f" (exit {code}, wanted {expected})\n{out[-800:]}"))
    print(f"{len(CASES) + 1 - failed} of {len(CASES) + 1} cases as expected")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
