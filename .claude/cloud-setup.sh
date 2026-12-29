#!/usr/bin/env bash
# Installs Flutter and the Android SDK in a claude.ai cloud session; anywhere else it does nothing.
# The developer's kit (claude-code-setup) runs it as root while the environment is made and gives it two minutes. The
# downloads take longer, so they run on in the background. In the session: .claude/cloud-setup.sh --wait
# joins that run, or starts it again when it failed or was cut off, and ends with "ok" (exit 0), or with "failed" or
# "cut off" (exit 1): the last means that the run it had joined died, so run it once more.
set -uo pipefail
[[ "${CLAUDE_CODE_REMOTE:-}" == true && "$(realpath -m -- "${HOME:-}")" == /root ]] || exit 0
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 0

mkdir -p var
log=var/cloud-setup.log lock=var/cloud-setup.lock result=var/cloud-setup.result
flutter=var/toolchain/flutter/bin/flutter sdk_tools=var/toolchain/sdk/cmdline-tools/latest/bin

ready() {
  [[ "$(cat "$result" 2> /dev/null)" == ok && "$result" -nt spikes/toolchain.sh ]] &&
    [[ -x $flutter && -d $sdk_tools && -f var/toolchain/env.sh ]]
}

install() {
  local need=() command
  for command in git:git curl:curl unzip:unzip xz:xz-utils python3:python3 javac:openjdk-17-jdk-headless; do
    command -v "${command%%:*}" > /dev/null || need+=("${command#*:}")
  done
  if ((${#need[@]})); then
    export DEBIAN_FRONTEND=noninteractive
    # The first of these finishes an installation of packages that was cut off; apt-get refuses to work before that.
    # While somebody else installs packages it fails, and so does this run: the next one goes on from there.
    dpkg --configure -a && apt-get update -qq && apt-get install -y -qq --reinstall "${need[@]}" || return 1
  fi
  # Left by a run that was cut off: the toolchain script would take half a download for a whole one.
  rm -rf var/toolchain/dl var/toolchain/sdk/cmdline-tools/cmdline-tools
  # And it believes its own note that a part is installed, also when that part is gone.
  [[ -x $flutter ]] || rm -f var/toolchain/flutter.installed
  [[ -d $sdk_tools ]] || rm -f var/toolchain/cmdline-tools.installed
  bash spikes/toolchain.sh || return 1
  rm -rf var/toolchain/dl
  # shellcheck disable=SC1091
  . var/toolchain/env.sh
  (cd app && flutter pub get --enforce-lockfile && flutter gen-l10n) || return 1
  (cd packages/nagdone_native && flutter pub get --enforce-lockfile)
}

if [[ "${1:-}" == --install ]]; then
  # The proxy of a session has its own certificate; while the environment is made, that file does not exist yet.
  [[ -f "${CCS_EXTRA_CA_FILE:-}" ]] && export SSL_CERT_FILE="$CCS_EXTRA_CA_FILE"
  if install; then outcome=ok; else outcome=failed; fi
  echo "nagdone: $outcome after $SECONDS s"
  echo "$outcome" > "$result"
  exit 0
fi

# The installer and what it starts inherit the lock, so it is free only when they are gone (dpkg has a lock of its own).
exec 9> "$lock"
if flock -n 9; then
  if ! ready; then
    rm -f "$result"
    # -f: no child of this shell, so stopping a command that waits does not stop the installation.
    setsid -f bash .claude/cloud-setup.sh --install < /dev/null >> "$log" 2>&1
    echo "nagdone: installing Flutter in the background, log $log"
  fi
else
  echo "nagdone: the installation is still running, log $log"
fi
exec 9>&-
[[ "${1:-}" == --wait ]] || exit 0

exec 9> "$lock"
flock 9
[[ -f "$result" ]] || echo "cut off" > "$result"
cat "$result"
[[ "$(cat "$result")" == ok ]] || { tail -n 20 "$log"; exit 1; }
