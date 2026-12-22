#!/usr/bin/env python3
"""Static checks of QLT-006 that the Dart analyser does not do. Exit status 0 means that all pass.

  layers        import rules between domain, data, platform and ui (AND-003)
  files         Kotlin never names the app database, Dart never names the native store (DAT-006)
  channels      no hand-written platform channel outside generated files (AND-005)
  strings       no text in widget code: every string literal in ui/ is a key or holds values only (PRD-006)
  translations  English and French have the same entries (PRD-006)
  clock         the time is read in one file only (QLT-005)
  dependencies  no resolved package asks for the network or collects data (SAF-011)
  permissions   the release package declares exactly the list of AND-002; only with --permissions FILE

Usage: python3 tools/check-code.py [--permissions FILE]
       needs `flutter pub get` in app/; FILE holds one permission per line, as CI reads them from the built package
"""
import json
import pathlib
import re
import sys
from urllib.parse import unquote, urljoin, urlparse

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = ROOT / "app"
LIB = APP / "lib"

# What each layer must not import: other layers, and packages by the start of their name.
LAYERS = {
    "domain": ({"data", "platform", "ui"}, ("flutter", "drift", "sqlite3", "material_ui", "nagdone_native")),
    "data": ({"ui"}, ("material_ui", "nagdone_native")),
    "platform": ({"data", "ui"}, ("drift", "sqlite3", "material_ui")),
    "ui": (set(), ("drift", "sqlite3", "nagdone_native")),
}
CLOCK = LIB / "platform/system_clock.dart"
# AND-002: the list of M1, then what libraries add. A milestone that adds a permission adds it here.
PERMISSIONS = {
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.SCHEDULE_EXACT_ALARM",
    "android.permission.RECEIVE_BOOT_COMPLETED",
    "android.permission.VIBRATE",
    "android.permission.WAKE_LOCK",
}
FROM_LIBRARIES = {
    "android.permission.ACCESS_NETWORK_STATE",
    "android.permission.FOREGROUND_SERVICE",
    "app.nagdone.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
}
COLLECTORS = re.compile(
    r"analytics|crashlytics|sentry|datadog|bugsnag|mixpanel|amplitude|posthog|appsflyer|adjust_sdk|google_mobile_ads|"
    r"segment|firebase|facebook|onesignal|instabug|newrelic|matomo|countly|remote_config"
)

problems = []


def fail(check, path, line, text):
    where = path.relative_to(ROOT) if path.is_relative_to(ROOT) else path
    problems.append(f"FAIL {check}: {where}{f':{line}' if line else ''}: {text}")


def sources(suffix):
    for base in (APP, ROOT / "packages"):
        for path in sorted(base.rglob(f"*{suffix}")):
            parts = path.relative_to(base).parts
            if not {"build", ".dart_tool", ".gradle", "test", "pigeon"} & set(parts) and ".g." not in path.name:
                yield path


def literals(code):
    """Yields (line, text before, literal without its interpolated values) for each string literal of Dart code."""
    i, n = 0, len(code)
    while i < n:
        if code.startswith("//", i):
            i = code.find("\n", i) if "\n" in code[i:] else n
        elif code.startswith("/*", i):
            i = code.find("*/", i) + 2 if "*/" in code[i:] else n
        elif code[i] in "'\"":
            start, raw = i, i > 0 and code[i - 1] == "r" and not (i > 1 and (code[i - 2].isalnum() or code[i - 2] == "_"))
            quote = code[i] * 3 if code.startswith(code[i] * 3, i) else code[i]
            i += len(quote)
            text = []
            while i < n and not code.startswith(quote, i):
                if not raw and code[i] == "\\":
                    i += 2
                elif not raw and code.startswith("${", i):
                    end, depth = i + 2, 1
                    while end < n and depth:
                        depth += {"{": 1, "}": -1}.get(code[end], 0)
                        end += 1
                    inner = code[i + 2 : end - 1]
                    line = code.count("\n", 0, i)
                    for at, before, value in literals(inner):
                        yield line + at, before, value
                    i = end
                elif not raw and code[i] == "$":
                    i += 1 + len(re.match(r"\w*", code[i + 1 :]).group())
                else:
                    text.append(code[i])
                    i += 1
            i += len(quote)
            yield code.count("\n", 0, start) + 1, code[max(0, start - 80) : start], "".join(text)
        else:
            i += 1


def check_layers():
    for layer, (layers, packages) in LAYERS.items():
        for path in sorted((LIB / layer).rglob("*.dart")):
            for match in re.finditer(r"^\s*(?:import|export|part)\s+['\"]([^'\"]+)", path.read_text(), re.M):
                target = match.group(1)
                line = path.read_text().count("\n", 0, match.start(1)) + 1
                if target.startswith("package:nagdone/"):
                    inside = pathlib.PurePosixPath(target.removeprefix("package:nagdone/"))
                elif ":" in target:
                    name = target.removeprefix("package:").split("/")[0]
                    if name.startswith(packages) or (layer == "domain" and target == "dart:ui"):
                        fail("layers", path, line, f"{layer} imports {target}")
                    continue
                else:
                    resolved = (path.parent / target).resolve()
                    if not resolved.is_relative_to(LIB):
                        fail("layers", path, line, f"{target} lies outside lib/")
                        continue
                    inside = resolved.relative_to(LIB)
                if inside.parts[0] in layers:
                    fail("layers", path, line, f"{layer} imports {inside.parts[0]}")


def check_text():
    forbidden = [
        (".kt", "files", re.compile(r"nagdone\.db"), "native code opens only the native store"),
        (".dart", "files", re.compile(r"native\.db"), "Dart opens only the app database"),
        *[(s, "channels", re.compile(r"\b(Method|Event|BasicMessage)Channel(<[^>]*>)?\("), "channels are generated") for s in (".kt", ".dart")],
        (".dart", "clock", re.compile(r"\bDateTime\s*\.\s*(now|timestamp)\b"), "ask the Clock"),
        (".kt", "channels", re.compile(r"\bBinaryMessenger\.send\b"), "channels are generated"),
    ]
    for suffix, check, pattern, why in forbidden:
        for path in sources(suffix):
            if check == "clock" and path == CLOCK:
                continue
            for number, line in enumerate(path.read_text().splitlines(), 1):
                if pattern.search(line):
                    fail(check, path, number, f"{line.strip()[:80]} - {why}")


def check_strings():
    for path in sorted((LIB / "ui").rglob("*.dart")):
        for line, before, text in literals(path.read_text()):
            directive = re.search(r"(^|\n)\s*(import|export|part)\s[^;]*$", before)
            if re.search(r"[^\W\d_]", text) and not directive and not re.search(r"\bKey\(\s*r?$", before):
                fail("strings", path, line, f"{text.strip()[:60]!r} belongs in lib/l10n")


def check_translations():
    english, french = ({k for k in json.loads((LIB / f"l10n/app_{l}.arb").read_text()) if k[0] != "@"} for l in ("en", "fr"))
    for key in sorted(english ^ french):
        fail("translations", LIB / f"l10n/app_{'fr' if key in english else 'en'}.arb", 0, f"{key} is missing")


def check_dependencies():
    config = APP / ".dart_tool/package_config.json"
    if not config.exists():
        sys.exit("run `flutter pub get` in app/ first")
    for package in json.loads(config.read_text())["packages"]:
        if COLLECTORS.search(package["name"]):
            fail("dependencies", APP / "pubspec.yaml", 0, f"{package['name']} is a package that collects data")
        home = pathlib.Path(unquote(urlparse(urljoin(config.as_uri(), package["rootUri"])).path))
        manifest = home / "android/src/main/AndroidManifest.xml"
        if manifest.exists() and re.search(r'uses-permission[^>]*"android\.permission\.INTERNET"', manifest.read_text()):
            fail("dependencies", APP / "pubspec.yaml", 0, f"{package['name']} asks for android.permission.INTERNET")


def check_permissions(listing):
    declared = set(pathlib.Path(listing).read_text().split())
    for name in sorted(declared - PERMISSIONS - FROM_LIBRARIES):
        fail("permissions", APP, 0, f"{name} is declared and not in AND-002")
    for name in sorted(PERMISSIONS - declared):
        fail("permissions", APP, 0, f"{name} of AND-002 is not declared")


def main():
    check_layers()
    check_text()
    check_strings()
    check_translations()
    check_dependencies()
    if "--permissions" in sys.argv:
        check_permissions(sys.argv[sys.argv.index("--permissions") + 1])
    print("\n".join(problems) or "code checks: PASS")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
