# Tag guard plan

Goal: make tag guard very easy to use at the airport, and make its record
strong enough to help clear a traveller whose bags were tampered with, or
whose tag was moved onto someone else's bag.

The motivating case: in 2023 two Brazilian travellers were held for 38 days
in Frankfurt after handlers at Guarulhos moved their tags onto bags of
cocaine. Airport CCTV of the swap is what freed them.

Closed on 2026-10-26. Ticked items are built and committed. The commits
are listed after each item. They are of the Capacitor app, which the Flutter
rewrite replaced: the feature now lives in `mobile/lib/features/tag_guard`,
ported with its tests and checked against hashes the old app made (see
`docs/plans/done/flutter-rewrite.md`). The recording safety plan
(`docs/plans/done/recording-safety.md`) later moved the start of check-in home
and took the camera out of the desk and carousel steps, so the wizard and
the video at the desk are now as that plan describes. It was closed with
the runs on real phones, the production signing certificate and the
reviews by native speakers and a lawyer still open, as listed under
*Still open*.

## Weak spots found in the first version

- [x] Times came from the phone's own clock. The server now signs each seal,
  and an independent authority timestamps it (`f9d5f9f`, `1307867`).
- [x] Re-encoding photos dropped their EXIF data, and the first version took
  old gallery photos. The in-app camera now keeps the bytes it takes, and a
  picked file is marked as picked, with the original file's hash and EXIF
  time (`ea75665`).
- [x] Unsealing deleted the first seal. Seals now have versions, and the old
  one stays in the history (`a1b5482`).
- [x] Carousel checks were not sealed. They now get a seal of their own, which
  is certified too (`a1b5482`, `1307867`, `b866313`).
- [x] The claim pack's packed-bag photos were not in the seal. They are now
  (`a1b5482`, `b866313`).
- [x] No desk number or location, which investigators need to find the CCTV.
  Both are recorded now (`e994249`, `b866313`).
- [x] The evidence lived only on the phone. An encrypted copy now goes to a
  trusted contact (`cb10d31`, `de09e4c`).
- [x] The report was in English only. Labels and the notice now also appear
  in the destination's language (`0f71e88`, `b866313`).

## Evidence

- [x] 1. Independent timestamp. The server gets an RFC 3161 token for the
  seal's SHA-256 from FreeTSA, falling back to DigiCert, then Sectigo
  (`f9d5f9f`, `1307867`).
- [x] 2. Keep every version. Every change is chained by hash to the one
  before it, and unsealing keeps the old seal (`a1b5482`).
- [x] 3. CCTV request in one tap. A letter asks the airline and both airports
  to keep their footage and baggage scan records (`7bb1000`, `b866313`).
- [x] 4. Desk number and location, with a warning when the phone is more than
  15 km from the departure airport (`e994249`, `b866313`).
- [x] 5. Numbered zip ties, tape or locks, and the weight on arrival. A
  broken seal, or a weight that differs by 1 kg or more, is reported as
  tampering (`a1b5482`, `b866313`).
- [x] 6. Packed-bag photos from the claim pack in the seal (`a1b5482`,
  `b866313`).
- [x] 7. Originals and the camera only: an in-app camera, with a marked
  fallback to picking a file (`ea75665`).
- [x] 8. Video at the desk: up to 20 seconds, with no sound (`ea75665`,
  `b866313`).
- [x] 9. Encrypted copy off the phone: AES-256-GCM, with the key only in the
  link. The server holds only ciphertext, for a year (`cb10d31`, `de09e4c`).

## Ease of use

- [x] Airport mode: an animated six-step check-in wizard (bags, photos,
  details, claim stubs, seal, send) and an arrival flow (`b866313`).
- [x] The tag number is read off the tag photo: from its barcode, else from
  its printed digits (`5b0530e`, `161a405`).
- [x] Reminders three hours before departure and on landing (`ead7033`).
- [x] The trusted contact is set once. Sending opens WhatsApp, SMS or mail
  with the message written (`de09e4c`, `b866313`).
- [x] A statement card in the destination's language with the English under
  it, and the translated report: 15 languages plus English (`0f71e88`,
  `b866313`, `85ad132`).

## Asked for on top

- [x] Read the weight off the scale photo with the phone's own OCR (Vision on
  iOS, ML Kit on Android), not an AI call (`161a405`). The first version, which
  sent the photo to an AI model on the server (`5b0530e`), was replaced, and
  its server endpoint was never kept.
- [x] The server signs the sealed record with its X.509 certificate (a
  detached CMS signature) and timestamps it. Both can be checked with openssl
  (`f9d5f9f`, `3339f29`, `1307867`).
- [x] An interactive animated wizard (`b866313`).
- [x] Several bags checked in at the same time, in any order (`b866313`).
- [x] Claim numbers handed over only at the end: sealing does not wait for
  them, and a scanned stub goes to the bag still without one (`a1b5482`,
  `b866313`).
- [x] Large copies. Cloudflare cuts requests at 100 s, so a copy of 30 to
  40 MB with videos failed on slow airport Wi-Fi. A copy over 2 MB now goes
  up in 2 MB parts that resume where the server stands, and the stored copy
  and the viewer are unchanged (`74acce2`, `f51a582`).
- [x] Traditional Chinese for Taiwan, Hong Kong and Macao, which got
  Simplified before (`85ad132`).

## Still open

- [ ] Run it on an iPhone and an Android phone: the `camera` package's
  photos and its video (the format each OS records); OCR on real scale
  displays (`google_mlkit_text_recognition`); the location prompt;
  notifications (`flutter_local_notifications`); sending to WhatsApp, SMS and
  mail; and uploading the encrypted copy, in parts on slow Wi-Fi.
- [ ] Give the server a production signing certificate (`GUARD_SIGNING_CERT`,
  `GUARD_SIGNING_KEY`). Without one it makes a development CA. For use in
  court, consider an eIDAS qualified seal certificate and a qualified
  timestamp authority.
- [ ] Have native speakers review the statement card and report translations,
  including the new Traditional Chinese.
- [ ] Have a lawyer review the wording before marketing the record as
  evidence.

## Decisions

- Tag guard stays free: certifying and the encrypted copy are limited per IP
  rather than sold.
- A message to the trusted contact opens ready to send, because the phone
  cannot send it silently.
- Only the seal's SHA-256 goes to the server for signing, never the record.
