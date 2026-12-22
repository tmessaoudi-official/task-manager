#!/usr/bin/env bash
# Installs the Phase 0 toolchain into one folder: Flutter and the Android SDK, each download checked against the
# checksum published by its vendor on 2026-12-22. Nothing is written outside that folder.
# Usage: bash spikes/toolchain.sh [target-folder] (default: var/toolchain, which git ignores)
# Running it accepts the Android SDK licences. Afterwards: . <target-folder>/env.sh
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
target=${1:-$root/var/toolchain}

flutter_version=3.50.4
flutter_sha256=42e2c5ae1fb14b1653570b17d5f7b30d11cc3fb412d03e695ef8150bb8abf468
tools_build=17093898
tools_sha1=004febf4fc1c08a429c3a8bb9811ce5b48c69652

mkdir -p "$target/dl" "$target/sdk/cmdline-tools"
target=$(cd "$target" && pwd)

fetch() { # url file checksum-tool checksum
  [ -f "$2" ] || curl -fsSL --retry 5 --retry-delay 10 -o "$2" "$1"
  echo "$4  $2" | "$3" -c -
}

if [ ! -x "$target/flutter/bin/flutter" ]; then
  fetch "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_$flutter_version-stable.tar.xz" \
    "$target/dl/flutter.tar.xz" sha256sum "$flutter_sha256"
  tar --no-same-owner -xf "$target/dl/flutter.tar.xz" -C "$target"
fi

if [ ! -d "$target/sdk/cmdline-tools/latest" ]; then
  fetch "https://dl.google.com/android/repository/commandlinetools-linux-${tools_build}_latest.zip" \
    "$target/dl/cmdline.zip" sha1sum "$tools_sha1"
  unzip -q "$target/dl/cmdline.zip" -d "$target/sdk/cmdline-tools"
  mv "$target/sdk/cmdline-tools/cmdline-tools" "$target/sdk/cmdline-tools/latest"
fi

cat > "$target/env.sh" <<EOF
export PUB_CACHE=$target/pub-cache GRADLE_USER_HOME=$target/gradle ANDROID_USER_HOME=$target/android-home
export ANDROID_HOME=$target/sdk ANDROID_SDK_ROOT=$target/sdk
export PATH=$target/flutter/bin:$target/sdk/cmdline-tools/latest/bin:$target/sdk/platform-tools:\$PATH
EOF
# shellcheck disable=SC1091
. "$target/env.sh"

flutter --disable-analytics > /dev/null
dart --disable-analytics > /dev/null
android --sdk="$ANDROID_HOME" sdk install platform-tools platforms/android-35 platforms/android-36 platforms/android-37.0 \
  build-tools/36.0.0 ndk/28.2.13676358 cmake/3.22.1
flutter --version
