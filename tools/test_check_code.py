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
    ("a permission outside the list", add("permissions.txt", "android.permission.CAMERA\n"), "permissions"),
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
        ignore = shutil.ignore_patterns("build", ".gradle", "__pycache__", "*.apk")
        for folder in ("app", "packages", "tools"):
            shutil.copytree(REPO / folder, base / folder, ignore=ignore)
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
