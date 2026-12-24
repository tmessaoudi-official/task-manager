#!/usr/bin/env python3
"""Static checks of QLT-006 that the Dart analyser does not do. Exit status 0 means that all pass.

  layers        import rules between domain, data, platform and ui, and no file outside them (AND-003)
  files         Kotlin never names the app database, Dart never names the native store (DAT-006)
  channels      no hand-written platform channel outside generated files (AND-005)
  strings       no text in widget code (PRD-006): a string literal holds values only, or stands where nobody reads it,
                or its line says `// not shown: why`; none in the calls that fill a notification in Kotlin
  translations  English and French have the same entries with the same values in them, and plurals that suit French
                (PRD-006); an entry that reads the same in both says `"x-same": true` in its English details
  clock         the time is read in one file only, and domain and data code builds no time in the zone of the device
                (QLT-005)
  dependencies  no resolved package asks for the network or has the name of a known collector (SAF-011), and the app
                and the plugin name exactly the versions of chapter 15, so that adding one is a decision (QLT-013)
  names         no Python tool or driver defines a function twice: the second one silently replaces the first
  permissions   the release package declares exactly the list of AND-002; only with --permissions FILE

Usage: python3 tools/check-code.py [--permissions FILE]
       needs `flutter pub get` in app/; FILE holds one permission per line, as CI reads them from the built package
"""
import ast
import json
import os
import pathlib
import re
import sys
from urllib.parse import unquote, urljoin, urlparse

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = ROOT / "app"
LIB = APP / "lib"

# The parts of lib/ that each layer may import, and the packages it must not, by the start of their name.
LAYERS = {
    "domain": ({"domain"}, ()),
    "data": ({"data", "domain"}, ("material_ui", "cupertino_ui", "nagdone_native")),
    "platform": ({"platform", "domain"}, ("drift", "sqlite3", "material_ui", "cupertino_ui")),
    "ui": ({"ui", "domain", "l10n"}, ("drift", "sqlite3", "nagdone_native")),
}
# Pure Dart, and all that domain may import besides itself.
PURE = {"collection", "intl", "meta", "timezone", "uuid"}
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
    r"segment|firebase|facebook|onesignal|instabug|newrelic|matomo|countly|remote_config|aptabase|clarity|uxcam|"
    r"smartlook|statsig|launchdarkly|advertising_id|rollbar|raygun|embrace"
)

problems = []


def fail(check, path, line, text):
    where = path.relative_to(ROOT) if path.is_relative_to(ROOT) else path
    if "GITHUB_ACTIONS" in os.environ:
        print(f"::error title=QLT-006 {check}::{where} {text}")
    problems.append(f"FAIL {check}: {where}{f':{line}' if line else ''}: {text}")


def sources(suffix):
    for base in (APP, ROOT / "packages"):
        for path in sorted(base.rglob(f"*{suffix}")):
            parts = path.relative_to(base).parts
            if not {"build", ".dart_tool", ".gradle", "test", "pigeon"} & set(parts) and ".g." not in path.name:
                yield path


TOKEN = re.compile(
    r"""(r?'''.*?'''|r?\"\"\".*?\"\"\"|'(?:\\.|[^'\\\n])*'|"(?:\\.|[^"\\\n])*")|//[^\n]*|/\*.*?\*/""", re.S
)


def without_comments(code):
    """Dart code with its comments blanked and its line numbers kept."""
    return TOKEN.sub(lambda m: m.group(1) or "\n" * m.group().count("\n"), code)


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
    for path in sorted(LIB.rglob("*.dart")):
        layer = path.relative_to(LIB).parts[0]
        if layer not in LAYERS:
            if layer not in ("l10n", "main.dart"):
                fail("layers", path, 0, f"lies outside {', '.join(LAYERS)}")
            continue
        parts, packages = LAYERS[layer]
        code = without_comments(path.read_text())
        for directive in re.finditer(r"^[ \t]*(?:import|export|part)\s[^;]*;", code, re.M):
            line = code.count("\n", 0, directive.start()) + 1
            for target in re.findall(r"['\"]([^'\"]+)['\"]", directive.group()):
                name = target.removeprefix("package:").split("/")[0]
                if name == "nagdone":
                    inside = pathlib.PurePosixPath(target.removeprefix("package:nagdone/"))
                elif ":" in target:
                    pure = name in PURE or target.startswith("dart:") and target != "dart:ui"
                    if not pure if layer == "domain" else name.startswith(packages):
                        fail("layers", path, line, f"{layer} imports {target}")
                    continue
                else:
                    resolved = (path.parent / target).resolve()
                    if not resolved.is_relative_to(LIB):
                        fail("layers", path, line, f"{target} lies outside lib/")
                        continue
                    inside = resolved.relative_to(LIB)
                if inside.parts[0] not in parts:
                    fail("layers", path, line, f"{layer} imports {inside}")


def check_names():
    for path in sorted(p for base in ("tools", "spikes", "docs/resume") for p in (ROOT / base).rglob("*.py")):
        if "var" in path.relative_to(ROOT).parts:
            continue
        scopes = [n for n in ast.walk(ast.parse(path.read_text())) if isinstance(n, (ast.Module, ast.ClassDef))]
        for scope in scopes:
            seen = set()
            for node in scope.body:
                if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                    if node.name in seen:
                        fail("names", path, node.lineno, f"{node.name} is defined twice")
                    seen.add(node.name)


CHANNEL = re.compile(
    r"\b(Optional)?(Method|Event|BasicMessage)Channel\s*[<(]|[bB]inaryMessenger\s*[?!]*\.\s*(send|setMessageHandler)\b"
)
CLOCK_READ = re.compile(r"\b((TZ)?DateTime\s*\.\s*(now|timestamp)|TimeOfDay\s*\.\s*now)\b|\.v[17]\(\s*\)")
DEVICE_ZONE = re.compile(
    r"\.toLocal\(|\.timeZone(Offset|Name)\b|\btz\.local\b|package:clock/|(?<![\w.])DateTime\s*\(|\bDateTime\.(try)?[pP]arse\(|"
    r"\bDateTime\.from(Milli|Micro)secondsSinceEpoch\((?![^;]*isUtc:\s*true)"
)
NOTIFICATION_TEXT = re.compile(r"\.\s*(setContent(Title|Text)|setSubText|setTicker|addAction|bigText)\s*\([^)]*\"[^\"]*[A-Za-z]")


def check_text():
    def report(check, path, code, pattern, why):
        for number, line in enumerate(code.splitlines(), 1):
            if pattern.search(line):
                fail(check, path, number, f"{line.strip()[:80]} - {why}")

    for path in sources(".kt"):
        report("files", path, path.read_text(), re.compile(r"nagdone\.db"), "native code opens only the native store")
        report("channels", path, path.read_text(), CHANNEL, "channels are generated")
        report("strings", path, path.read_text(), NOTIFICATION_TEXT, "texts come from the resources")
    for path in sources(".dart"):
        report("files", path, path.read_text(), re.compile(r"native\.db"), "Dart opens only the app database")
        report("channels", path, path.read_text(), CHANNEL, "channels are generated")
        if path != CLOCK:
            code = without_comments(path.read_text())
            report("clock", path, code, CLOCK_READ, "ask the Clock")
            if path.is_relative_to(LIB / "domain") or path.is_relative_to(LIB / "data"):
                report("clock", path, code, DEVICE_ZONE, "ask the Clock")


# Where a literal is a name and no text: a key, a route, an index.
NAME = re.compile(r"(Key(<[^()]*>)?\(|\b(path|debugLabel|restorationId):|\.(go|push|replace)\(|[\w)\]]\[)\s*r?$")


def check_strings():
    for path in sorted((LIB / "l10n").glob("*.dart")):
        if ".g." not in path.name:
            fail("strings", path, 0, "only generated code belongs in lib/l10n")
    for path in [LIB / "main.dart", *sorted((LIB / "ui").rglob("*.dart"))]:
        if ".g." in path.name:
            continue
        code = path.read_text()
        lines = code.splitlines()
        for line, before, text in literals(code):
            directive = re.search(r"(^|\n)\s*(import|export|part)\s[^;]*$", before)
            if re.search(r"[^\W\d_]", text) and not directive and not NAME.search(before):
                if "// not shown: " not in lines[line - 1]:
                    fail("strings", path, line, f"{text.strip()[:60]!r} belongs in lib/l10n")


def values_in(text):
    """The names of the values that a message shows or counts."""
    branches = re.sub(r"(\b(zero|one|two|few|many|other)|=\d+)\s*\{", "<", text)
    return set(re.findall(r"\{\s*(\w+)\s*[,}]", branches))


def check_translations():
    english, french = (json.loads((LIB / f"l10n/app_{language}.arb").read_text()) for language in ("en", "fr"))
    names = [{key for key in texts if key[0] != "@"} for texts in (english, french)]
    for key in sorted(names[0] ^ names[1]):
        fail("translations", LIB / f"l10n/app_{'fr' if key in english else 'en'}.arb", 0, f"{key} is missing")
    for key in sorted(names[0] & names[1]):
        path = LIB / "l10n/app_fr.arb"
        if not english[key].strip() or not french[key].strip():
            fail("translations", path, 0, f"{key} is empty")
        elif english[key] == french[key] and not english.get(f"@{key}", {}).get("x-same"):
            fail("translations", path, 0, f"{key} is still in English")
        if values_in(english[key]) != values_in(french[key]):
            fail("translations", path, 0, f"{key} does not show the same values as in English")
        for text in (english[key], french[key]):
            # French counts 0 as one, so a branch for exactly 1 hides the number that is shown.
            if re.search(r",\s*plural\s*,", text) and ("=1{" in text.replace(" ", "") or not re.search(r"\bone\s*\{", text)):
                fail("translations", path, 0, f"{key} needs a branch one{{...}}, not =1{{...}}")


def pinned_versions():
    """Package name to version, from the tables of sections 15.1 and 15.2."""
    pins = {}
    for line in (ROOT / "docs/spec/15-pins.md").read_text().split("\n## 15.3 ")[0].splitlines():
        cells = [cell.strip() for cell in line.split("|")[1:3]]
        if len(cells) == 2 and cells[0].startswith("`"):
            pins.update(zip(re.findall(r"`(\w+)`", cells[0]), cells[1].split(" / ")))
        elif len(cells) == 2 and (named := re.match(r"`(\w+)` ([\w.+-]+)", cells[1])):
            pins[named[1]] = named[2]
    return pins


def check_versions(pubspec, pins):
    text = pubspec.read_text()
    if re.search(r"^dependency_overrides:", text, re.M):
        fail("dependencies", pubspec, 0, "overrides a dependency")
    for section, exact in (("dependencies", True), ("dev_dependencies", False)):
        block = re.search(rf"^{section}:\n((?:[ \t]+.*\n|[ \t]*#.*\n|\n)*)", text + "\n", re.M)
        for name, version, nested in re.findall(r"^  (\w+):[ \t]*(.*)\n((?:    .*\n)*)", block[1] if block else "", re.M):
            if nested.strip() in ("sdk: flutter", "path: ../packages/nagdone_native"):
                continue
            version = version.strip("'\" ")
            if name in pins or exact:
                if version != pins.get(name):
                    fail("dependencies", pubspec, 0, f"{name} {version or '(no version)'}: chapter 15 (docs/spec/15-pins.md) "
                         f"says {pins.get(name, 'nothing about it')}")
            elif not re.fullmatch(r"\^?\d+\.\d+\.\d+[\w.+-]*", version):
                fail("dependencies", pubspec, 0, f"{name} needs a version from pub.dev")


def check_dependencies():
    config = APP / ".dart_tool/package_config.json"
    if not config.exists():
        sys.exit("run `flutter pub get` in app/ first")
    pins = pinned_versions()
    for pubspec in (APP / "pubspec.yaml", ROOT / "packages/nagdone_native/pubspec.yaml"):
        check_versions(pubspec, pins)
    for path in sources(".gradle.kts"):
        for name in re.findall(r"[\"']([\w.-]+:[\w.-]+):[\w.+-]+[\"']", path.read_text()):
            if COLLECTORS.search(name):
                fail("dependencies", path, 0, f"{name} is a package that collects data")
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
    check_names()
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
