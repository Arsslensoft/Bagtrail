# Bagtrail for iOS and Android

The Flutter app that replaced the React and Capacitor app, as
`../docs/plans/done/flutter-rewrite.md` describes. Its app id is
`com.arsslensoft.bagtrail`.

## Running it

Needs Flutter 3.47 (Dart 3.13). Builds for phones need the Android SDK, and
a Mac with Xcode for iOS.

```sh
flutter run
flutter build appbundle
flutter build ipa
```

There is nothing to configure: the app calls no server. Release builds for
Android don't even hold the internet permission.

Android release builds are signed with the upload key named in
`android/key.properties`, which git ignores: `storeFile` (absolute, or
relative to `android/`), `storePassword`, `keyAlias` and `keyPassword`.
Without it they come out unsigned. To run a release build on a phone of your
own, sign it with the debug key:

```sh
ORG_GRADLE_PROJECT_signReleaseWithDebugKey=true flutter run --release
```

## Checking it

```sh
flutter analyze
flutter test
```

Both run on the Flutter SDK alone, so they also run in Docker, without the
Android SDK or Xcode. Where Flutter isn't installed, `tool/docker/flutter.sh`
builds an image with Flutter 3.47.7 and runs a command on a copy of
`mobile/`:

```sh
tool/docker/flutter.sh 'flutter analyze && flutter test'
tool/docker/flutter.sh --write 'dart format lib test'
```

`integration_test` runs on an iOS simulator or an Android emulator, with
the records in real files and the app lock's keys in the real Keychain or
Keystore. Each test starts by erasing what the app keeps on that simulator.

```sh
tool/simulator_test.sh ios       # the "Luggage E2E" iPhone, made on first use
tool/simulator_test.sh android   # a running emulator, or AVD=<name> to boot one
tool/simulator_test.sh ios integration_test/app_lock_test.dart
```

`e2e` holds end-to-end flows for [Maestro](https://docs.maestro.dev), which
installs the built app and drives it from outside, as a traveller would:
the system's permission prompts, the share sheet and restarts included.
They cover trips and bags kept across restarts, the app lock (PIN,
recovery code, erasing), tag guard as far as a simulator's lack of a camera
allows, sharing a trip, the weight and battery rules with the claim pack up
to its PDF, and the customs check. Items go in by name, since a simulator
has no camera. Each flow starts from a clean install. Needs Maestro (`brew install mobile-dev-inc/tap/maestro`) and Java
17 or later.

```sh
tool/e2e.sh ios                  # builds, installs and runs every flow
tool/e2e.sh android
tool/e2e.sh ios e2e/flows/app_lock.yaml
SKIP_BUILD=1 tool/e2e.sh ios     # the last build again
```

Reports, screenshots and logs land in `build/e2e`. Flows find widgets by
their accessibility labels, which Flutter merges: an empty state's title
and text are one label, so flows match it with `"(?s)No trips yet.*"`.

Both use a simulator of their own, since they erase the app's data (see
`tool/devices.sh`). On iOS that is the "Luggage E2E" iPhone on the newest
iOS runtime installed. Simulator builds are x86_64 only, since Google ML
Kit ships no arm64 simulator slice, so they run under Rosetta.

The GitHub workflow `.github/workflows/ci.yml` runs formatting, analysis,
the tests and the release builds on every pull request and push to `main`.
The simulator tests and the end-to-end flows are slow, so they run only when
asked: `gh workflow run device-tests.yml --ref main`.

`test/screenshots` renders screens to PNG, for looking at the design without
a phone:

```sh
flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots
```

The PNGs land in `test/screenshots/goldens`, which git ignores.

`tool/illustrations` draws the scenes in `assets/illustrations` (Node, then
`node build.js`) and renders contact sheets of them (`node preview.js`).

## Layout

- `lib/core`: storage, ids, dates and JSON.
- `lib/models`: trips, bags and items, in the JSON the records hold.
- `lib/data`: the trips and bags repository and its providers.
- `lib/features`: one folder per feature, with its logic, providers and screens.
- `lib/ui`: the design system: theme tokens, motion, shared widgets and the
  illustrations.
- `assets`: fonts, illustrations, the snap-to-add and item models, the scanner
  beep, and the data the app looks things up in
  ([`../docs/bundled-data.md`](../docs/bundled-data.md)).
- `integration_test`: tests that run on a simulator, inside the app.
- `e2e`: Maestro's end-to-end flows, which drive the installed app; shared
  steps such as making a trip are in `e2e/subflows`.
- `tool`: the Docker image for checking without Flutter, the runners for
  simulators, the illustrations' generator, and the scripts that make the
  bundled data.

State lives in Riverpod providers. Each record is one JSON file, read at
start; `watchRecords` rebuilds a provider when its record is written.
