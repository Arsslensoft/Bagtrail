# Flutter rewrite plan

Goal: replace the React and Capacitor app (in `app/`, now deleted) with a Flutter app for
iOS and Android that does everything the current one does. There is no web
build.

Closed on 2026-10-25. `mobile/` has every screen and feature of `app/`,
with about 1,200 Dart tests that pass in Docker. `app/` was deleted on
2026-10-17; the old code is archived. It was closed with the
checks on real phones and the first Flutter release still open, as
listed under *Switching over* and *Testing*.

## Why

Most of the app's main features run inside a WebView, and that is where
they are weakest:

- On iOS, scanning runs zxing-wasm, because WKWebView has no
  `BarcodeDetector`.
- Tag guard takes photos and records video through `getUserMedia` and
  `MediaRecorder` in the WebView.
- Snap to add loads a 13 MB MediaPipe WASM runtime to run a 5 MB model.
- Phones can't print a found tag: WebViews don't print reliably, so only
  the web build offers Print (`tagOutput.ts`).
- PDFs hold only WinAnsi text. Other characters print as "?" (`pdf.ts`).

Without a web build, the main reason for a WebView app is gone. The PWA,
the localStorage and IndexedDB fallbacks and the browser print path serve
nothing that ships.

Scope today: about 26,000 lines of TypeScript outside tests, 69 Vitest
files, 6 Playwright specs and one Swift plugin.

## What stays the same

- The Go API in `api/`, and every route and header the app uses
  (`X-App-User-Id` and the attestation session token).
- The app id `com.arsslensoft.luggageorganizer`, so the Flutter app ships
  as an update to the same store listings.
- The permission texts in `Info.plist` and `AndroidManifest.xml`: camera,
  location, and the microphone note for camera sessions on iOS.
- Formats that other versions, other people or the server read:
  - `lo-trip` and `lo-bag` export files, and the QR import format.
  - Tag guard's event chain and seal manifests. They are hashed over
    `canonicalJson`, which is `JSON.stringify` with sorted keys, and
    `verifyChain` hashes them again when it checks a record. Dart has to
    produce the same bytes, or every existing record reads as tampered
    with. Dart's `jsonEncode` writes `20.0` where JavaScript writes `20`,
    so this needs its own encoder, tested against hashes the current app
    made.
  - The vault copy: `LOV1`, a 12-byte IV, then the AES-256-GCM ciphertext
    and its tag, with the key in the link's `#k=` fragment. The API's
    `viewer.html` decrypts it in a browser.
  - The found tag's art and its printed size.

## Data already on phones

This step matters only if a Capacitor build reaches users before the
switch.

- Records: one JSON file per key under `organizebags-data`, in `Library` on
  iOS and in the app's files directory on Android. The Flutter app reads
  and writes the same files, so nothing has to be converted.
- Photos and videos: one file each, in the folders `photoStore.ts` and
  `videoStore.ts` write under the app's data directory.
- Older values still in Capacitor Preferences (the `CapacitorStorage` group
  in UserDefaults and SharedPreferences): read them once and move them to
  files, as `storageBackend.ts` does now.
- `premium_user_id` has to carry over, because purchases are linked to it.
- Leave the old files alone until the new app has read them.

## Replacing each part

| Now | In Flutter |
|---|---|
| MUI, `theme.ts` | Material 3 widgets, with the tokens from `theme.ts` |
| TanStack Router | `go_router`, with the routes from `router.tsx` |
| TanStack Query and the stores | Riverpod (see Decisions) |
| axios | `http` or `dio` |
| Capacitor Filesystem and Preferences | `path_provider` and `dart:io` |
| `BarcodeDetector`, zxing-wasm | `mobile_scanner` (ML Kit on Android, Vision on iOS) |
| `@jcesarmobile/capacitor-ocr` | `google_mlkit_text_recognition`, or a channel to Apple Vision |
| MediaPipe WASM and `efficientnet_lite0.tflite` | `tflite_flutter` with the same model and `labels.ts` |
| `getUserMedia`, `MediaRecorder`, canvas frames | `camera` |
| EXIF reading (`exif.ts`) | `exif` |
| `navigator.geolocation` | `geolocator` |
| `@capgo/native-purchases` | `in_app_purchase` |
| `@capgo/capacitor-app-attest` | A package, or a channel per OS (see Decisions) |
| `@capacitor/local-notifications` | `flutter_local_notifications` |
| `@capacitor/share`, `@capawesome/capacitor-file-picker` | `share_plus`, `file_picker` |
| `crypto.subtle` (SHA-256, AES-GCM) | `crypto` and `cryptography` |
| `qrcode.react` | `qr_flutter` |
| `pdf.ts`, `window.print` | `pdf` and `printing`, with a font that covers more than WinAnsi |
| `mailto:` links (`compose.ts`) | `url_launcher` |
| `AudioContext` beep | A short bundled sound |
| `SystemBars`, clipboard | `SystemChrome`, `Clipboard` |
| `CustomsIntelligencePlugin.swift` | The same Swift behind a `MethodChannel` |

## Steps

Build the Flutter app in `mobile/`, beside `app/`, until it does
everything `app/` does. Then delete `app/`.

### 1. Ground work

- [x] Fixtures made by the current app: a trip with bags, a tag guard
  record with a sealed chain, a vault copy, `lo-trip` and `lo-bag` files,
  and boarding pass and bag tag barcode strings. Both apps test against
  them. Done for tag guard (`mobile/test/fixtures/tag_guard`, written by
  the TypeScript modules with a fixed clock). The trip files and barcode
  strings are covered by the ported tests and their sample passes, and
  the bag QR format is checked against the text `JSON.stringify` wrote.
- [x] The Flutter project: app id, permission texts, theme, routes and the
  empty screens.
- [x] Storage: one file per key in the same folders, with the Preferences
  move.

### 2. Logic, ported with its tests

- [x] Trips and bags, the allowance rules, customs, boarding pass and bag
  tag parsing, item matching, airports, money and dates.
- [x] Packing lists and templates, return check and claim pack.
- [x] Tag guard: canonical JSON, SHA-256, the event chain, seals, checks,
  EXIF and the vault. They pass against the fixtures' hashes.
- [x] The API client: errors, attestation sessions and premium claims.

### 3. Screens

- [x] Home, trips, a trip, a bag and settings.
- [x] Packing, return check, claim pack, customs, found tag and tag guard
  with its check-in and arrival wizards.

### 4. Phone features

- [x] Scanning: product barcodes, bag tags, boarding passes and QR imports.
- [x] OCR of bag tags and scale displays.
- [x] Snap to add.
- [x] Photos, video and location for tag guard.
- [x] Reminders, sharing, picking files and composing email.
- [x] PDFs and printing found tags at their real size.
- [x] Purchases and the paywall.
- [x] Attestation.
- [x] The Apple Intelligence channel for customs.

### 5. Switching over

- [ ] Check everything on both phones (see Testing).
- [ ] Release with a higher version code and build number than the last
  Capacitor build.
- [x] Delete `app/`, and update `CLAUDE.md` and the build workflows (done
  2026-10-17, ahead of the device checks above).
  `.github/workflows/mobile.yml` already checks `mobile/` on every
  change.

## Testing

- **Dart unit tests** replace the Vitest files. Port each file's cases
  before its code, so the fixes they hold carry over. They run, with
  `flutter analyze`, on the Flutter SDK alone, without the Android SDK or
  Xcode, in Docker for example.
- **Widget tests** replace Testing Library for screens and sheets.
- **`integration_test`** replaces the Playwright specs, or Patrol where a
  test has to tap system dialogs. These need an emulator or a phone. For
  now the specs run as widget tests through the real router
  (`mobile/test/flows`), with fakes for the camera and scanner.
- **Fixtures:** chains and seals made by the current app verify in the new
  one, and vault copies made by the new app open in `viewer.html`.
- **On phones:**
  - scanning each barcode type: EAN and UPC, ITF and Code 128 bag tags,
    PDF417 and Aztec boarding passes, and QR;
  - OCR of a scale display;
  - snap to add;
  - recording video;
  - a sandbox purchase in each store;
  - App Attest on a physical iPhone, and Play Integrity from the internal
    testing track;
  - printing a found tag and measuring it.

## Decisions

Made:

- No web build (2026-10-15).
- The Go API doesn't change.
- **Rewrite.** The whole app moves to Flutter, rather than keeping
  Capacitor with native plugins for the weakest parts (2026-10-15).
- **State.** Riverpod 3: each record's providers rebuild when it is
  written.
- **OCR.** ML Kit on both platforms, with one package
  (`google_mlkit_text_recognition`).
- **Attestation.** A small channel per OS (`AppAttestChannel.swift`,
  `PlayIntegrityChannel.kt`): no maintained package covered App Attest
  and Play Integrity standard requests. The iOS key id stays under the
  Capacitor plugin's UserDefaults key, so an attested key carries over.

- **Order with sync.** Switch first, so sync's app side is written once, in
  Dart. `app/` is gone (2026-10-25).

## Risks

- Hashes that don't match. One differently formatted number breaks every
  existing seal. Test against the fixtures before writing any screen.
- Two apps drifting apart. Anything added to `app/` during the rewrite
  has to be added again. Keep `app/` to fixes only until the switch.
- Lost fixes. Much of the app's behaviour is recorded only in its tests.
  Port the tests first.
- Losing users' data, if a Capacitor build has shipped. A failed move
  loses trips, so the old files stay until they have been read.
- Builds for phones need the Android SDK and a Mac with Xcode, as they do
  now.
