#!/usr/bin/env bash
# Runs the tests in integration_test/ on an iOS simulator or an Android
# emulator, where the app keeps its records in real files and its keys in
# the real Keychain or Keystore. Which simulator: see devices.sh.
#
#   tool/simulator_test.sh ios
#   tool/simulator_test.sh android
#   tool/simulator_test.sh ios integration_test/app_lock_test.dart
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
mobile="$(cd "$here/.." && pwd)"
# shellcheck source=devices.sh
. "$here/devices.sh"

[ $# -ge 1 ] || { echo "usage: $0 ios|android [test files...]" >&2; exit 2; }
platform="$1"
shift
targets=("$@")
[ ${#targets[@]} -gt 0 ] || targets=(integration_test)

case "$platform" in
  ios) device="$(ios_device)" ;;
  android) device="$(android_device)" ;;
  *)
    echo "usage: $0 ios|android [test files...]" >&2
    exit 2
    ;;
esac

cd "$mobile"
flutter test "${targets[@]}" -d "$device"
