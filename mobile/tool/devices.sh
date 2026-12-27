# Picks the simulator or emulator the tests run on. Sourced by
# simulator_test.sh and e2e.sh, whose tests erase the app's data, so iOS
# uses a simulator of its own rather than one with a traveller's trips.
#
# iOS: the "Luggage E2E" iPhone on the newest iOS runtime installed, made
# on first use and again when a newer runtime arrives. Simulator builds are
# x86_64 only, since Google ML Kit ships no arm64 simulator slice, so they
# run under Rosetta. Set IOS_DEVICE to a UDID to use another.
#
# Android: a running emulator, or the AVD named in AVD, booted.

ios_e2e_name="Luggage E2E"

# Prints the UDID of the iOS simulator to use, booted and ready.
ios_device() {
  local udid="${IOS_DEVICE:-}"
  if [ -z "$udid" ]; then
    local runtime
    runtime="$(xcrun simctl list runtimes available -j | python3 -c '
import json, sys
runtimes = [r for r in json.load(sys.stdin)["runtimes"] if r.get("platform") == "iOS"]
runtimes.sort(key=lambda r: tuple(int(part) for part in r["version"].split(".")))
print(runtimes[-1]["identifier"] if runtimes else "")
')"
    [ -n "$runtime" ] || { echo "No iOS simulator runtime. Add one in Xcode > Settings > Components." >&2; return 1; }
    udid="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
for device in json.load(sys.stdin)["devices"].get(sys.argv[1], []):
    if device["name"] == sys.argv[2]:
        print(device["udid"])
        break
' "$runtime" "$ios_e2e_name")"
    [ -n "$udid" ] || udid="$(xcrun simctl create "$ios_e2e_name" com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro "$runtime")"
  fi
  xcrun simctl bootstatus "$udid" -b >/dev/null
  # The keyboard's first-use tip would cover the keys the tests tap.
  xcrun simctl spawn "$udid" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
  echo "$udid"
}

# Prints the serial of the Android emulator to use, booted.
android_device() {
  local serial
  serial="$(adb devices | awk '$1 ~ /^emulator-/ && $2 == "device" { print $1; exit }')"
  if [ -z "$serial" ]; then
    [ -n "${AVD:-}" ] || { echo "No emulator running. Start one, or set AVD to the name of one to boot (emulator -list-avds)." >&2; return 1; }
    emulator -avd "$AVD" -no-window -no-audio -no-boot-anim >/dev/null 2>&1 &
    adb wait-for-device
    until [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do sleep 2; done
    serial="$(adb devices | awk '$1 ~ /^emulator-/ && $2 == "device" { print $1; exit }')"
  fi
  # On a slow machine the emulator's own launcher stops responding, and the system's dialog about it
  # would cover the app in every flow. A fault in the app still fails the flow it happens in.
  adb -s "$serial" shell settings put global hide_error_dialogs 1 >/dev/null
  echo "$serial"
}
