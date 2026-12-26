#!/usr/bin/env bash
# Checks that a release APK asks for no network permission, so Android refuses it any connection
# (docs/privacy.md). The manifest removes them even when a library asks for one.
#
#   tool/ci/check_offline_apk.sh <release.apk>...
set -euo pipefail

[ $# -gt 0 ] || { echo "usage: $0 <release.apk>..." >&2; exit 2; }
sdk="${ANDROID_HOME:-$HOME/Android/Sdk}"
aapt2="$(find "$sdk/build-tools" -name aapt2 -type f | sort -V | tail -n 1)"
[ -n "$aapt2" ] || { echo "no aapt2 in $sdk/build-tools" >&2; exit 2; }

for apk in "$@"; do
  permissions="$("$aapt2" dump permissions "$apk")"
  # The camera permission is always there: without it, the dump wasn't read.
  grep -q 'android.permission.CAMERA' <<<"$permissions" || { echo "::error::could not read the permissions of $apk"; exit 1; }
  if grep -E 'android\.permission\.(INTERNET|ACCESS_NETWORK_STATE|ACCESS_WIFI_STATE)' <<<"$permissions"; then
    echo "::error::$apk asks for a network permission"
    exit 1
  fi
  echo "$apk asks for no network permission."
done
