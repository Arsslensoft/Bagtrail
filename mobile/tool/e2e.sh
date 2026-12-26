#!/usr/bin/env bash
# Runs the end-to-end flows in e2e/ with Maestro: builds the app, installs
# it on an iOS simulator or an Android emulator, and drives it from the
# outside as a traveller would, system prompts and share sheet included.
# Which simulator: see devices.sh.
#
#   tool/e2e.sh ios
#   tool/e2e.sh android
#   tool/e2e.sh ios e2e/flows/app_lock.yaml
#   SKIP_BUILD=1 tool/e2e.sh ios     # installs this script's last build again
#
# Needs Maestro (https://docs.maestro.dev) and Java 17 or later. Reports,
# screenshots and logs land in build/e2e.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
mobile="$(cd "$here/.." && pwd)"
# shellcheck source=devices.sh
. "$here/devices.sh"

[ $# -ge 1 ] || { echo "usage: $0 ios|android [flows...]" >&2; exit 2; }
platform="$1"
shift

command -v maestro >/dev/null || { echo "Maestro isn't installed: brew install mobile-dev-inc/tap/maestro" >&2; exit 1; }
export MAESTRO_CLI_NO_ANALYTICS=1
# Homebrew's Java isn't on the system's path.
if ! java -version >/dev/null 2>&1 && [ -d /opt/homebrew/opt/openjdk@17 ]; then
  export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
fi

# Montréal-Trudeau airport (YUL), where the flows' trips start, so tag
# guard's desk step finds the traveller at the airport.
case "$platform" in
  ios)
    device="$(ios_device)"
    xcrun simctl location "$device" set 45.4706,-73.7408
    ;;
  android)
    device="$(android_device)"
    adb -s "$device" emu geo fix -73.7408 45.4706
    ;;
  *)
    echo "usage: $0 ios|android [flows...]" >&2
    exit 2
    ;;
esac

cd "$mobile"

[ $# -gt 0 ] || set -- e2e

out=build/e2e
rm -rf "$out"
mkdir -p "$out"

# Builds, or with SKIP_BUILD reuses, the app and installs it. The build is
# copied aside, since flutter test writes its own over Flutter's.
apps=build/e2e-app
mkdir -p "$apps"
case "$platform" in
  ios)
    if [ "${SKIP_BUILD:-}" != "1" ]; then
      # Simulators run debug builds only.
      flutter build ios --simulator --debug
      rm -rf "$apps/Runner.app"
      cp -R build/ios/iphonesimulator/Runner.app "$apps/"
    fi
    xcrun simctl install "$device" "$apps/Runner.app"
    ;;
  android)
    if [ "${SKIP_BUILD:-}" != "1" ]; then
      flutter build apk --debug
      cp build/app/outputs/flutter-apk/app-debug.apk "$apps/"
    fi
    adb -s "$device" install -r "$apps/app-debug.apk"
    ;;
esac

maestro --device "$device" test "$@" --format junit --output "$out/report.xml" --test-output-dir "$out/flows"
