#!/usr/bin/env bash
# Signs a release's unsigned APKs with Bagtrail's release key, on the owner's machine and never on
# a build machine. The signed file is the built file with a signature added and nothing else changed.
#
#   tool/release/sign.sh <keystore> <key alias> <dir with the unsigned APKs>
#
# Each bagtrail-<version>-<abi>-unsigned.apk gives bagtrail-<version>-<abi>.apk beside it, and
# SHA256SUMS lists every file of the release. It uses the newest build-tools in $ANDROID_HOME, or
# APKSIGNER and ZIPALIGN if they are set. It asks for the keystore's password once, unless
# BAGTRAIL_KEYSTORE_PASSWORD holds it, and hands it to apksigner through that variable.
set -euo pipefail

[ $# -eq 3 ] || { echo "usage: $0 <keystore> <key alias> <dir with the unsigned APKs>" >&2; exit 2; }
keystore="$1"
alias="$2"
dir="$3"
tools="$(find "${ANDROID_HOME:-$HOME/Android/Sdk}/build-tools" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -V | tail -n 1)"
apksigner="${APKSIGNER:-$tools/apksigner}"
zipalign="${ZIPALIGN:-$tools/zipalign}"

if [ -z "${BAGTRAIL_KEYSTORE_PASSWORD:-}" ]; then
  read -rs -p "Keystore password: " BAGTRAIL_KEYSTORE_PASSWORD
  echo
fi
export BAGTRAIL_KEYSTORE_PASSWORD

shopt -s nullglob
unsigned=("$dir"/bagtrail-*-unsigned.apk)
[ ${#unsigned[@]} -gt 0 ] || { echo "sign.sh: no bagtrail-*-unsigned.apk in $dir" >&2; exit 1; }

for apk in "${unsigned[@]}"; do
  signed="${apk%-unsigned.apk}.apk"
  # The build aligns its APKs; signing must not change a byte of what it built.
  "$zipalign" -c -p 4 "$apk"
  "$apksigner" sign --ks "$keystore" --ks-key-alias "$alias" --ks-pass env:BAGTRAIL_KEYSTORE_PASSWORD \
    --v4-signing-enabled false --in "$apk" --out "$signed"
  "$apksigner" verify --print-certs "$signed" | grep -i 'SHA-256'
done

(cd "$dir" && sha256sum bagtrail-*.apk > SHA256SUMS && cat SHA256SUMS)
