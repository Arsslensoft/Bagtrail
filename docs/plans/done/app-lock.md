# App lock plan

Goal: a traveller can lock the app with a PIN. While it is on, everything
the app keeps on the phone is encrypted, and nobody can open the app or
read its files without the PIN. It is off by default.

Closed on 2026-10-25. Ticked items are built and committed; the commits
are listed after each item. It was closed with the Android run and the
checks on real phones still open, as listed under *Steps*.

## Where it started

- Every record is a plain JSON file in `organizebags-data`
  (`mobile/lib/core/storage/record_store.dart`), and every photo and video
  is a plain file in a folder under `Documents` or `files`
  (`blob_store.dart`). Anyone with a backup, a file browser on a rooted
  phone or a Mac with the phone plugged in can read them.
- `main` reads every record before the first frame, and the providers read
  them synchronously from `RecordStore`'s cache afterwards.
- Files made for sharing (`lo-trip` and `lo-bag` exports, claim PDFs) stay in
  the cache in plain text.
- Tag guard's reminders put the trip's name on the lock screen
  (`features/tag_guard/reminders.dart`).
- The app switcher shows a snapshot of the last screen.
- `android:allowBackup="true"`, and iOS backs up `Library` and `Documents`.
- The only crypto is tag guard's encrypted copy
  (`features/tag_guard/vault.dart`): AES-256-GCM through the `cryptography`
  package. No secure-storage package has been picked.

## What a PIN can and can't do

A 6-digit PIN has a million values. A key derived only from the PIN can be
brute-forced offline in hours, however slow the derivation. So the key also
depends on a **device secret** that never leaves the phone's Keychain or
Keystore:

- A copied file, a backup or a stolen data folder can't be decrypted, even
  with the PIN, because the device secret isn't in any of them.
- On the phone itself, the app limits guesses (see *Wrong PINs*). This
  limit is enforced by the app, not by the Secure Enclave: someone who can
  pull Keychain items off a jailbroken or rooted phone can still try every
  PIN. A longer passcode is the defence there, so the setup offers one.

This is the honest limit of a PIN in an app. The plan doesn't claim more
than this, and the settings screen shouldn't either.

## Design

### Keys

- **Data key.** A random AES-256 key, made when the lock is turned on. It
  encrypts every record and file. It is never stored unwrapped.
- **Device secret.** 32 random bytes in secure storage, readable only on
  this device while it is unlocked: `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`
  on iOS, not synchronised to iCloud Keychain; Keystore-backed on Android,
  and left out of backups.
- **PIN key.** Argon2id over the PIN, with a random 16-byte salt, then
  HKDF-SHA-256 over that and the device secret. It wraps the data key with
  AES-256-GCM.
- **Recovery key.** 256 random bits shown once as 52 letters and digits
  (Crockford Base32, in groups of four). It wraps a second copy of the data
  key without the device secret, so it also opens a backup restored to a
  new phone. It was 128 bits and 26 characters until the lock had to be
  post-quantum (below).
- Changing the PIN wraps the data key again. Nothing is re-encrypted.

Argon2id comes from the `cryptography` package (`DartArgon2id`), running on
a background isolate. Its cost is set by timing it on the oldest phone we
support, aiming for about half a second. The parameters are saved with the
salt so they can be raised later.

Built with 46 MiB and two passes, about 150 ms on an M-series Mac in
compiled Dart; still to be timed on a phone.

### Post-quantum

The lock has no public-key step: AES-256-GCM, HKDF-SHA-256 and Argon2id
throughout, so Shor's algorithm has nothing to break, and adding ML-KEM
here would protect nothing. Grover's search halves a key's strength, so
every secret is 256 bits (the data key, the device key, each wrapping key
and the recovery code), which leaves 128 bits against a quantum computer.
A test checks the lengths. The PIN itself has little entropy either way;
the device key is what stops an attack on a copied file. Where
post-quantum key exchange does matter is the sync plan's ECDH P-256.

Secure storage is `flutter_secure_storage`, which the sync plan can then
reuse for its account key. A native channel, as attestation has, is the
fallback if its Android backup behaviour or iOS options fall short.

### What is on disk

- `organizebags-lock.json` beside the records folder, so the record store
  doesn't take it for a record. Never encrypted: format version, salt,
  Argon2 parameters, the wrapped data key, the recovery copy, and the auto-lock
  setting. Its presence means the lock is on.
- Each encrypted file, record or blob: `LOE1`, a 12-byte nonce, the
  ciphertext and its 16-byte tag, as the vault's `LOV1` format is. The key
  name or blob id is the associated data, so files can't be swapped for one
  another.
- File names stay as they are. The ids in them are random UUIDs, apart from
  the record names, which only say what kind of data is there.
- Left in plain text: `app_appearance`, so the lock screen has the
  traveller's colours, and the premium user ids, so purchases are confirmed
  at launch as today. Neither says anything about trips.
- Secure storage holds the device secret and the wrong-attempt count.

### Storage changes

- `RecordStore` and `BlobStore` get an optional cipher. With one, they
  encrypt in `_writeFile` and `save`, and decrypt in `_loadAll` and `load`.
  Their callers don't change.
- Each file says whether it is encrypted, through the `LOE1` header, so a
  half-finished switch is still readable (see *Turning it on and off*).
- `AppStorage.open` reads `lock.json` first. With the lock on, it returns a
  locked storage that knows its folders but has read nothing.
- No stored clip is played from its file (`GuardVideoStore.videoFile` has
  no callers), so nothing is decrypted to the cache. A clip recorded while
  the lock is on is read into memory and encrypted, rather than copied as
  it is. Clips are capped at 40 MB.

### Start and unlock

- `main` opens storage. Lock off: as today. Lock on: it runs a small
  `LockApp` with only the lock screen and no `ProviderContainer`.
- After the right PIN, the data key decrypts the records, and `main`'s
  current steps run (migration, photo sweeps, premium, reminder sync) in a
  new container, then the real app replaces the lock screen. This order
  matters: run on sealed records, the photo sweeps would see no bags and
  delete every photo.
- A notification tap that launched the app opens its screen after unlock.

### Locking again

- Auto-lock after the app has been in the background for a set time:
  immediately, after 1 minute (default) or after 5 minutes. A "Lock now"
  action sits in settings.
- Locking again covers the running app with the lock screen
  (`LockCover`) rather than throwing the data away, as first planned. On
  Android, taking a photo or picking a file pauses the app; closing the
  container then would break the pick in flight. The app underneath keeps
  its screens but isn't painted, focused, tapped or read out. The data key
  stays in memory until the app is closed. Dart can't wipe memory reliably
  in any case.
- While the lock is on, the cache's share folders are emptied at start and
  on coming back to a locked app, not on leaving it: on Android another app
  may still be reading a shared file then.

### The lock screen and setup

- Settings gets a *Privacy* section with the switch, *Change PIN*, auto-lock
  and the recovery key.
- Turning it on: choose a 6-digit PIN, or a longer passcode of letters and
  digits; confirm it; see the recovery key and confirm it was saved; then the
  data is encrypted with a progress bar.
- Turning it off, or changing the PIN, asks for the current PIN.
- The lock screen: number pad (or keyboard for a passcode), the attempts
  left before a delay, "Use recovery code", and "Forgot it?", which erases
  everything after a second confirmation. After the recovery code, the lock
  screen stays up until a new PIN is chosen.

### Turning it on and off

- On: write `lock.json` with the wrapped key, then rewrite every record and
  blob encrypted, each through a temp file renamed over the old one, as
  `RecordStore` writes now. Then delete the share folders.
- An interrupted run resumes at the next start: `lock.json` exists, so every
  file without the header is encrypted then.
- Off: the reverse, and `lock.json` and the secure-storage items go last.
- A large tag guard library may take some seconds. The progress bar covers
  it; the app stays on that screen until the switch is done.

### Wrong PINs

- Five free attempts, then waits of 30 s, 1 min, 5 min, 15 min and 1 h
  between attempts.
- The count lives in secure storage, so deleting a file doesn't reset it,
  and is cleared by a right PIN or the recovery key.
- The waits use the device clock, so changing the clock can shorten them.
  The device secret is what protects copied data; the waits only slow
  someone holding the unlocked phone.
- "Erase after 10 wrong PINs" is an option, off by default.

### Other leaks closed while the lock is on

- **Reminders.** "Your trip" instead of the trip name, and nothing about
  bags.
- **App switcher.** On iOS, `SceneDelegate` covers the window when the app
  is about to go inactive. On Android, `FLAG_SECURE` is set, which also
  blocks screenshots in the app; the settings screen says so.
- **Backups.** Encrypted files are still backed up. Without the device
  secret they open on a new phone only with the recovery key. Android's
  backup rules leave out the secure-storage prefs, which would be useless
  there.
- **Reinstall on iOS.** Keychain items outlive the app. If secure storage
  holds a device secret but there is no `lock.json`, the leftover items are
  deleted at start.
- **Deleting the data.** `DataDeleter.deleteLocalData` also removes
  `lock.json` and the secure-storage items, which turns the lock off.

### Left out

- **Biometrics.** Face ID or a fingerprint is another way in, so it stays
  out of the first version. It would come later as an option, with the data
  key kept in a biometry-bound Keychain item and a `BiometricPrompt`
  `CryptoObject`, not a `local_auth` yes or no that releases nothing.
- **A lock per trip.** Trips share their records with each other
  (`trips_data`, `luggages_data`, `packing_lists` and the rest hold every
  trip). Locking one trip would mean splitting its data out of each of them
  into its own encrypted records, with a placeholder in the list, and
  handling export, QR transfer and reminders for it. The sync plan's per-trip
  space keys fit that well, so it should wait for sync (open question 1).

## Steps

- [x] The `LOE1` cipher. `b686176`
- [x] `RecordStore` and `BlobStore` take a cipher; sealed records, half
  encrypted folders. `087b29a`
- [x] Keys, the lock file, secure storage, the switch on and off that
  resumes after an interruption, waits, erasing, the recovery key, and the
  Android backup rules. `884e574`
- [x] The locked start, the lock screen, unlock, auto-lock and lock now.
  `abfef1a`
- [x] The settings section: setup, turning off, change PIN, a new recovery
  code. `2c6a532`
- [x] The snapshot cover on iOS, `FLAG_SECURE` on Android, neutral
  reminder text, and emptying the share folders. `a291707`
- [x] A 256-bit recovery code, for post-quantum keys. `8ba686d`
- Dropped: decrypting videos for playback, since no stored clip is played.
- [x] End-to-end tests on a simulator (`mobile/integration_test/app_lock_flow_test.dart`,
  run with `tool/simulator_test.sh`): turned on from settings, the trips
  and a photo are ciphertext on disk and the lock file holds no PIN; after
  a restart through `LockGate` only the PIN opens the app; without the
  device key, as after a restore, the recovery code opens it and a new PIN
  is set; a switch cut off part way is finished; turning off decrypts and
  removes the device key; the native cover channel answers. All pass on an
  iPhone 16 Pro simulator on iOS 18.6. Argon2id took 345 to 636 ms there,
  on the Mac's processor.
- [ ] The same tests on an Android emulator (the CI job runs them; not
  run locally, which has no Android system image).
- [ ] Time Argon2id on the oldest phone supported, and lower or raise its
  cost.
- [ ] By hand on a phone: the app switcher shows the cover; a photo picked
  with auto-lock at once still arrives; a real backup restored to another
  phone opens only with the recovery code.

## Decisions

- Taken with the plan's recommendations when building started
  (2026-10-25), as none had been answered yet; each can still be changed.
  - **The whole app**, not one trip at a time. Locking single trips is
    possible later, best built on the sync plan's per-trip keys.
  - **A recovery code is offered.** Without one, a forgotten PIN or a new
    phone means the data is gone.
  - **Free.** It protects data the app already holds.
- **Post-quantum** (2026-10-25): every secret is 256 bits; see *Keys*.
