# Contributing to Bagtrail

Thank you for helping. Bagtrail is an app for trips, the bags in them and what is packed in each bag, for iOS
and Android, written in Flutter, and free software under the [GNU AGPL v3 only](LICENSE).

By taking part you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md). To report a vulnerability,
don't open an issue: follow the [security policy](.github/SECURITY.md).

## Before you start

- **Bugs and ideas**: search the [issues](https://github.com/Arsslensoft/Bagtrail/issues) first, then open one with the bug report or feature
  request form. For a question, see [SUPPORT.md](SUPPORT.md).
- **A change that is more than a small fix**: open an issue, or comment on one, and say what you plan before
  you write it. Plans of larger changes live in [`docs/plans`](docs/plans).
- **Where things are**: `mobile/` is the app, `ml/` trains its models, `docs/` holds notes and `tool/` the
  scripts of CI. See [CLAUDE.md](CLAUDE.md) and [`mobile/README.md`](mobile/README.md).

## What a change must keep

- **The app never goes online.** No server, no account, no analytics, and no "just one" lookup. What it needs
  to know ships with it. `mobile/test/core/offline_test.dart` and CI check this.
- **What people already have keeps opening**: records, backups, trip files, QR codes and tag guard records.
  Don't edit or regenerate a file in `mobile/test/fixtures` to make a test pass.
- **Customs rules come from official pages**, named in the rule file with the date they were read.
  [`docs/customs-rules.md`](docs/customs-rules.md) says how.

## Set up

You need the Flutter SDK, version 3.47.7 (the one CI uses), and, for the native code, the Android SDK with a
JDK 17, and Xcode. Where Flutter isn't installed, `mobile/tool/docker/flutter.sh '<command>'` runs a command
against `mobile/` in a container.

```sh
cd mobile
flutter pub get --enforce-lockfile
```

## Run the checks

CI runs all of these on every pull request ([`ci.yml`](.github/workflows/ci.yml)); please run them before you
push.

```sh
cd mobile

# The page width, 140, comes from analysis_options.yaml: don't pass -l.
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test

# The Kotlin tests and lint
flutter build apk --config-only --debug
cd android && ./gradlew :app:testDebugUnitTest :app:lintDebug
```

The tests on a simulator or an emulator are slow, so CI runs them only when asked
([`device-tests.yml`](.github/workflows/device-tests.yml)); [`mobile/README.md`](mobile/README.md) says how to
run them yourself.

A new dependency's licence must be one an AGPL-3.0-only program may use: the Licences check fails otherwise,
and a reviewed exception goes in `tool/ci/license-overrides.json` with the reason. A package that opens
connections can't be added.

## Commits

One change per commit, as a [Conventional Commit](https://www.conventionalcommits.org/en/v1.0.0/):
`type(scope): what it does now`, in plain words, lower case after the colon, with no full stop.

- Types: `feat`, `fix`, `test`, `chore`, `docs`, `refactor`, `revert`. Add `!` before the colon for a breaking
  change.
- The scope is the area touched: `trips`, `luggage`, `packing`, `scan`, `snap`, `boarding-pass`, `baggage-tag`,
  `departure-board`, `allowance`, `customs`, `tag-guard`, `claim-pack`, `found-tag`, `return-check`, `app-lock`,
  `backup`, `storage`, `export`, `settings`, `ui`, `deps`, `e2e`, `android`, `ios`, `ml`, and `mobile` for the
  app as a whole. The repository around it has `ci`, `repo`, `release` and `security`.
- The body, wrapped at about 72 columns, says what was wrong or missing, what the code does now, and what
  checked it.

```text
fix(scan): read a boarding pass with no seat yet
chore(deps): update go_router to 18.2
```

**Sign off every commit.** Bagtrail uses the [Developer Certificate of Origin](https://developercertificate.org)
(DCO), not a contributor licence agreement: by signing off you say that you wrote the change, or have the right
to submit it, under the project's licence. `git commit -s` adds the line, with the name and email of your git
configuration, which must be the commit's author. To add it to commits you already made:
`git rebase --signoff main`.

**Work done with an AI tool.** You are the author and answer for the change: read it and run it. Say which
tool helped with an `Assisted-by: <model> via <tool>` footer, and don't add a `Co-Authored-By` line for it.

## Pull requests

1. Fork the repository (or branch, with write access), and branch from `main`.
2. Make your commits as above, and run the checks.
3. Open the pull request against `main` and fill in its template. Its **title** is a Conventional Commit too,
   since it becomes the commit when the pull request is squash-merged, and then a line of the changelog.
4. CI runs: **CI gate**, **DCO**, **Conventional Commits**, **Licences**, **REUSE**, the secret scan, dependency
   review and CodeQL. A maintainer reviews it. Answer comments by pushing new commits.
5. Keep it small. A pull request that does one thing is reviewed faster than one that does five.

## Licensing

Your contribution is under the [AGPL v3 only](LICENSE), like the rest: the DCO is your statement of that. The
repository follows the [REUSE](https://reuse.software) specification: [`REUSE.toml`](REUSE.toml) says which
licence each file is under. New third-party data, fonts or code need their licence named there and their source
in [`docs/bundled-data.md`](docs/bundled-data.md).

## Releases

Releases are made by the owner. release-please keeps a release pull request open on `main`; merging it tags the
version, which starts the release build and the store builds. The version and its build number in
`mobile/pubspec.yaml` are set in that pull request.
