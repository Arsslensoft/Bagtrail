# Privacy

Bagtrail keeps what a traveller writes, photographs and scans on their phone,
and sends none of it anywhere. There is no server, no account, no analytics
and no advertising. Nothing reaches the people who make the app.

The policy travellers read is on
[arsslensoft.com](https://arsslensoft.com/bagtrail/privacy/), in English,
French, Spanish and Arabic. Its text is in that site's own repository
(`src/i18n/legal/bagtrail-privacy.ts`). This file is for whoever changes the
app: when something here changes, change the policy too.

This file isn't legal advice.

## What holds the app to it

- `mobile/test/core/offline_test.dart` fails if code that could open a
  connection, or a package made for one, is added to the app.
- Android release builds don't have the internet permission, and drop it even
  when a library asks for it, so the system refuses any connection.
- iOS has no such permission. There the app uses only Apple's own frameworks
  to read barcodes and the text on photos, and none that report to anyone.

## Where data can go, by the traveller's hand

| What | When | Who gets it |
|---|---|---|
| A trip file or a bag's QR code | Shared from the trip or the bag | Whoever they send or show it to. The boarding pass and the photos stay out |
| Backup file | Made in settings | Wherever they save it. It is encrypted with their passphrase |
| Claim pack, tag guard report | Shared for a claim | The airline, or whoever they send it to. The report holds photos, times and places |
| "If found" tag | Printed | Anyone who scans it reads the name, number, address and note they put on it. The app says so before making one |
| Links to a flight, a map or a rule's source | Tapped | The site that opens in the browser, which sees the flight, place or page |
| The phone's own backup | If they have it on | Apple or Google, under the traveller's account |

## On the phone

- The app lock encrypts the records and photos with a key in the Keychain or
  Keystore, behind the traveller's PIN.
- "Delete all data" in settings removes everything but the app's colours.
- Location is asked for in tag guard only, to note where a record was made.

## For the stores

- Apple's App Privacy answer is "Data Not Collected", and Google's Data
  safety form "No data collected" and "No data shared".
- Both stores ask for the address of a privacy policy:
  `https://arsslensoft.com/bagtrail/privacy/`.
