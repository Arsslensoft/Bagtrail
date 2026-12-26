#!/usr/bin/env bash
# Runs a command against mobile/ in a Flutter container, for machines
# without Flutter. The container works on a copy of mobile/, so several
# runs can go at once and nothing is written back, except with --write.
#
#   tool/docker/flutter.sh 'flutter analyze && flutter test'
#   tool/docker/flutter.sh 'flutter test test/features/packing'
#   tool/docker/flutter.sh --write 'dart format lib test'
#   OUT=/some/dir tool/docker/flutter.sh 'flutter test --dart-define=SCREENSHOTS=true \
#     --update-goldens test/screenshots; cp test/screenshots/goldens/*.png /out/'
#
# The first run builds the image (about 2 GB). Packages are kept in the
# bagtrail-pubcache volume; set ONLINE=1 after changing pubspec.yaml.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
mobile="$(cd "$here/../.." && pwd)"
image=bagtrail-flutter:3.47.7

write=0
if [ "${1:-}" = "--write" ]; then
  write=1
  shift
fi
[ $# -eq 1 ] || { echo "usage: $0 [--write] '<command>'" >&2; exit 2; }

docker image inspect "$image" >/dev/null 2>&1 || docker build -t "$image" -f "$here/Containerfile" "$here"

offline=--offline
[ "${ONLINE:-}" = "1" ] && offline=

# Git Bash would rewrite the container paths below as Windows paths.
export MSYS_NO_PATHCONV=1
out="${OUT:-$mobile/build/out}"
mkdir -p "$out"

if [ "$write" = "1" ]; then
  # In place, for the formatter; the package config it needs is removed after.
  docker run --rm -v "$mobile:/src" -v bagtrail-pubcache:/pub-cache "$image" \
    bash -c "set -e; flutter pub get $offline >/dev/null; trap 'rm -rf .dart_tool' EXIT; $1"
else
  docker run --rm -v "$mobile:/src:ro" -v bagtrail-pubcache:/pub-cache -v "$out:/out" "$image" \
    bash -c "set -eo pipefail; mkdir -p /w; tar -C /src --exclude=./build --exclude=./.dart_tool -cf - . | tar -C /w -xf -; cd /w; flutter pub get $offline >/tmp/pub.log 2>&1 || { cat /tmp/pub.log; exit 1; }; $1"
fi
