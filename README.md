<p align="center">
  <img alt="" src="mobile/tool/icons/icon.svg" width="112">
</p>

<h1 align="center">Bagtrail</h1>

<h3 align="center">Every bag. Every item. Every trip.</h3>

<p align="center">
  Your trips, the bags in them and what is packed in each bag, on your phone and nowhere else.
</p>

<p align="center">
  <a href="https://github.com/Arsslensoft/Bagtrail/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/Arsslensoft/Bagtrail/actions/workflows/ci.yml/badge.svg"></a>
  <a href="https://github.com/Arsslensoft/Bagtrail/actions/workflows/release.yml"><img alt="Release" src="https://github.com/Arsslensoft/Bagtrail/actions/workflows/release.yml/badge.svg"></a>
  <a href="https://github.com/Arsslensoft/Bagtrail/actions/workflows/codeql.yml"><img alt="CodeQL" src="https://github.com/Arsslensoft/Bagtrail/actions/workflows/codeql.yml/badge.svg"></a>
  <a href="https://github.com/Arsslensoft/Bagtrail/actions/workflows/licences.yml"><img alt="Licences and REUSE" src="https://github.com/Arsslensoft/Bagtrail/actions/workflows/licences.yml/badge.svg"></a>
  <a href="https://scorecard.dev/viewer/?uri=github.com/Arsslensoft/Bagtrail"><img alt="OpenSSF Scorecard" src="https://api.scorecard.dev/projects/github.com/Arsslensoft/Bagtrail/badge"></a>
  <a href="LICENSE"><img alt="Licence: AGPL-3.0-only" src="https://img.shields.io/badge/licence-AGPL--3.0--only-blue"></a>
  <img alt="Version" src="https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2FArsslensoft%2FBagtrail%2Fmain%2F.release-please-manifest.json&query=%24%5B%27.%27%5D&label=version&color=informational">
  <br>
  <img alt="Android 7.0+" src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white">
  <img alt="iOS 18.6+" src="https://img.shields.io/badge/iOS-18.6%2B-000000?logo=apple&logoColor=white">
  <img alt="Flutter 3.47" src="https://img.shields.io/badge/Flutter-3.47-02569B?logo=flutter&logoColor=white">
  <img alt="Network calls: none" src="https://img.shields.io/badge/network_calls-none-success">
  <img alt="Telemetry: none" src="https://img.shields.io/badge/telemetry-none-success">
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#getting-started">Getting started</a> ·
  <a href="#releases">Releases</a> ·
  <a href="https://arsslensoft.com/bagtrail/">Website</a>
</p>

Bagtrail is free, and everything it does happens on the phone: there is no server, no account and
no network call. Trips move between phones as files and QR codes.

<p align="center">
  <img alt="A trip" src="fastlane/metadata/android/en-US/images/phoneScreenshots/1.png" width="200">
  <img alt="A bag and its items" src="fastlane/metadata/android/en-US/images/phoneScreenshots/2.png" width="200">
  <img alt="The customs check" src="fastlane/metadata/android/en-US/images/phoneScreenshots/3.png" width="200">
  <img alt="Tag guard" src="fastlane/metadata/android/en-US/images/phoneScreenshots/4.png" width="200">
</p>

## Features

- **Packing.** Trips, bags and items, with templates, packing suggestions and a return check. Scan a
  barcode and Bagtrail names the product from its own list of about 57,500.
- **Snap to add.** Photograph an item and a model on the phone names it.
- **Departure board.** Scan a boarding pass or a bag tag to fill in the flight. It shows on a
  split-flap board, in widgets, and as a Live Activity on iPhone.
- **Customs check.** What to declare or leave at home, from the official rules of 15 regions, and
  your duty-free allowance.
- **Tag guard.** A sealed, signed record of each bag, its tag and the scale at the check-in desk.
- **Claim pack.** A PDF with what an airline asks for when a bag is lost, late or damaged.
- **"If found" tags.** A printed QR code that shows a finder the contact details you chose.
- **Weight and allowance**, **encrypted backups** and an **app lock** that encrypts what the app keeps.

The customs check is guidance, not legal advice: confirm with the border agency before you travel.

## Privacy

What you write, photograph and scan stays on your phone. The [privacy policy](PRIVACY.md) says it in
full, and the project holds itself to it:

- [`offline_test.dart`](mobile/test/core/offline_test.dart) fails if code that could open a connection
  is added to the app.
- Android release builds have no internet permission, so the system refuses any connection. CI checks
  every release build for it.

## Getting started

| Folder | What it is |
|--------|------------|
| [`mobile/`](mobile/) | The Flutter app for iOS and Android |
| [`ml/`](ml/) | What trains the two small models the app runs |
| [`docs/`](docs/) | Notes, such as where the [bundled data](docs/bundled-data.md) comes from |
| [`tool/`](tool/) | The scripts of CI and of the repository's settings |

Run commands from inside a folder; its README says how:

```sh
cd mobile
flutter pub get
flutter test
flutter run
```

## Releases

- A `v*` tag builds the app for both stores ([`store.yml`](.github/workflows/store.yml)): the bundle
  goes to Google Play's internal testing and the iOS build to TestFlight. Started by hand, the same
  workflow sends a build to closed testing, open testing or production on Google Play.
- The tag also builds the APKs twice on separate machines, checks that they are the same byte for byte,
  and drafts a GitHub release with them ([`release.yml`](.github/workflows/release.yml)). The owner
  signs them away from any build machine.
- [release-please](https://github.com/googleapis/release-please) proposes the next version and writes
  the changelog from the commits.

## Bundled data and assets

The app looks nothing up online, so it carries what it needs to know. [`docs/bundled-data.md`](docs/bundled-data.md)
names the source and the terms of every file, and [`REUSE.toml`](REUSE.toml) its licence.

- **Product names**: [Open Food Facts](https://world.openfoodfacts.org) and
  [Open Beauty Facts](https://world.openbeautyfacts.org) contributors, under the
  [Open Database License](LICENSES/ODbL-1.0.txt).
- **Airports**: [OurAirports](https://ourairports.com/data/), public domain. **Climate**:
  [NASA POWER](https://power.larc.nasa.gov/). **Exchange rates**: European Central Bank.
- **Models**: made for Bagtrail from open data and open models, credited in the same document.
- **Fonts**: [Geist](https://github.com/vercel/geist-font) and [Noto Sans](https://github.com/notofonts),
  under the SIL Open Font License.

On Android, barcodes and the text on photos are read by Google ML Kit. It works on the phone, but it is
not free software.

## Contributing and security

Contributions are welcome: [CONTRIBUTING.md](CONTRIBUTING.md) explains how to run the checks, the commit
rules and the DCO sign-off (`git commit -s`). Please follow the [Code of Conduct](CODE_OF_CONDUCT.md). To
report a vulnerability, don't open an issue: use a [private security advisory](https://github.com/Arsslensoft/Bagtrail/security/advisories/new),
as the [security policy](.github/SECURITY.md) says. For help, see [SUPPORT.md](SUPPORT.md); for how
decisions are made, [GOVERNANCE.md](GOVERNANCE.md).

## Licence

Bagtrail is free software under the [GNU Affero General Public License v3.0 only](LICENSE). The
third-party data, fonts and code it bundles keep their own licences, listed under
[Bundled data and assets](#bundled-data-and-assets).
