# Recording safety plan

Goal: tag guard never asks a traveller to film or photograph something
that could get them into legal trouble, and still gives them a record
strong enough to prove what happened to their bag. It gets there without
legal review, so the app must never depend on knowing what any country
allows.

Closed on 2026-10-26. Every step is built and committed, with the
commits after each. It was closed with the published terms, the runs on
an Android emulator and real phones, the translation review and the
legal review still open, as listed under *Still open*.

## Where it started

- The check-in video step tells the traveller to film staff: "the agent
  tagging the bag and it going onto the belt"
  (`mobile/lib/features/tag_guard/wizard/shots.dart`).
- The arrival check asks for photos at the carousel. In many countries the
  baggage hall for international arrivals is inside the customs or border
  area, where photography is often banned (the US federal inspection area,
  for one).
- Some countries make it an offence to film officials, airport staff or
  other people without their consent, or to photograph parts of an airport.
  The traveller is the one who would be stopped, fined or held.
- Audio is already off: `CameraRequest.audio` defaults to false and no
  caller turns it on, so wiretap and two-party consent laws don't apply.
- Nothing warns the traveller about any of this.

## Principles

- The same flow everywhere. No list of countries, no per-country rules: a
  list is a legal claim, and a wrong or missing entry is worse than none.
- The camera is for the traveller's own bag, in places nobody restricts:
  at home or the hotel before leaving, and after leaving the airport.
- Inside the airport the default flow needs no camera. Photos there are
  an opt-in extra, offered with a caution, never a step the record needs.
- The app never says that anything is legal or allowed. It says what it
  doesn't ask for and that local rules differ, and leaves it there.
- Never people in the frame. No step mentions staff, officials or other
  travellers except to say to keep them out.
- Footage of handlers is the airport's job. The app asks the airport to
  keep it (`tag_guard/cctv.dart`) instead of asking the traveller to film.

## Design

The record proves things about the bag, not about the people handling it.
The tag swap the record guards against is shown by a bag that left with an
unbroken, numbered seal and a known tag number, weight and look.

### Before the airport: record the bag at home

1. The packed bag, open (`PhotoKind.packed`), then closed with a numbered
   zip tie, tape or lock (`ClosureKind`), with the seal and its number
   readable (`PhotoKind.closure`).
2. The whole bag (`PhotoKind.bag`), and its weight on a home scale if
   there is one.
3. Optional: a short video of the bag alone, turned around and ending on
   the seal. The text says: "Film your bag at home before you leave."
4. Seal this part of the record there, so its server signature and
   timestamp show the bag was closed before it reached the airport.

The wizard opens here. A traveller already at the airport can still do it
before joining the queue.

### At the desk: no camera needed

1. The tag number, typed from the claim stub, or scanned from it. A scan
   keeps digits, not an image.
2. The weight on the desk scale, typed.
3. Seal the record again, as now.
4. Optional, behind a caution: close-ups of the bag on the scale and of
   the tag on the bag, "only if photos are allowed here, and only of your
   bag".
5. The claim stub photo can be added later, anywhere outside the airport.

### At arrival: check the bag before engaging with staff

At the carousel, before taking the bag to customs or talking to anyone:

1. Scan or type the tag number. Typing is always offered.
2. Confirm the seal: intact, broken or missing, and whether its number
   matches the one recorded at home.
3. Optional: the weight, if a scale is at hand.
4. Seal this check at once, as the carousel check is sealed now, so it
   shows it was made before the traveller reached customs.
5. Photos of the bag and the seal come once out of the airport, added to
   the same check as a later step.

A record without airport photos is the normal case, and the report and
claim pack say so plainly. A missing photo must not read as a weak record.

### What the app says

- A first-use note in tag guard: "Rules on filming and photos at airports
  differ by country. Tag guard never needs photos of people or of airport
  areas: record your bag at home and after you leave the airport."
- The caution on every opt-in airport photo, as above.
- The terms: the app doesn't give legal advice, and the traveller is
  responsible for following local rules on photos and filming. They back
  up the app's design rather than replace it.

### Left out

- A country list, for the reason above.
- Blurring faces. Where filming is the offence, blurring afterwards
  doesn't help, and no default step puts people in the frame anyway.

## Steps

- [x] 1. Rewrite the shot texts: no step mentions staff, every photo step
  says to keep people out of the frame, and the video is of the bag alone
  (`fd0c674`).
- [x] 2. Reorder check-in: the at-home part first (packed, seal, bag,
  optional video), sealed on its own. The manifest of that seal carries
  `"stage": "home"` and no desk; moving on to the desk leaves it signed in
  the history, and the desk's seal names it as `previous`. Photos at home
  carry no location, and the phone is asked where it is only at the desk
  (`c3cc96e`).
- [x] 3. The desk step without a camera: typed or scanned tag and weight
  (`c3cc96e`), with the airport photos as an opt-in behind the caution
  (`a1225cf`).
- [x] 4. The arrival check without a camera: tag number scanned or typed,
  the seal unbroken, broken or missing and its number matched, sealed on
  the spot (`99ef23c`).
- [x] 5. Photos added after leaving the airport, as a later step of the
  desk and arrival checks, from tag guard's page. A claim stub photo
  seals the record again as its next version; photos of the bag and its
  seal go into its carousel check, and the signed carousel seal they
  replace is kept in `earlierArrivalSeals` (`291a094`).
- [x] 6. The first-use note, the caution, and the wording for the terms,
  in a "Photos and filming" sheet (`f925185`).
- [x] 7. Point to the CCTV request where the record shows a problem: on
  tag guard's page, on a tag that isn't the traveller's, and in the report
  (`944fcd9`). The letter now times the check-in from the desk, not from
  photos taken at home (`231ad3d`).
- [x] 8. Tests for each, and report and claim pack wording for records
  without airport photos, in the report's 16 languages (`bf9585c`).

Found while building: the seal answers and the desk hint didn't fit a
phone (`400d9ba`), and the trip card warned "not sent" after the seal at
home (`eab4bc0`). The screenshot tests walk the new flow (`48f9d01`).

## Terms wording

The terms of use are published at `TERMS_URL`, outside this repository.
Add this, which the app already shows in its "Photos and filming" sheet:

> Tag guard doesn't give legal advice. You are responsible for following
> the local rules on photos and filming wherever you use it, including at
> airports and border controls.

## Still open

- [ ] Add the wording above to the published terms.
- [x] Run the Maestro tag guard flow (`mobile/e2e/flows/tag_guard.yaml`),
  rewritten for the new start: it passes on an iOS 18.6 simulator, from
  the bag at home to the record found at the desk (`4162f99`).
- [ ] The same flow on an Android emulator and in CI, and the whole flow
  by hand on an iPhone and an Android phone.
- [ ] Have native speakers review the two new report lines, the weight at
  home and the note on airport photos, with the other translations.
- [ ] Have a lawyer review the note, the caution and the terms wording,
  with the rest of tag guard's wording.
