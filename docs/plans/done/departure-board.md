# Departure board plan

Goal: the flight details the app already holds show up outside the app, on
a home-screen and lock-screen widget and on a Live Activity on iOS, or an
ongoing notification on Android, in the split-flap "Departure Board" style.
On top of that come a "time to leave" reminder and a nudge 24 h before
departure while the customs checklist is unfinished. Everything runs on the
phone, from data the app already has or the traveller types in. No flight
data API and no backend.

Closed on 2026-10-26. Ticked items are built and committed; the commits
are listed after each item. It was closed with the runs on simulators,
an emulator and real phones still open, as listed under *Steps* and
*Where it stands*. It has no live flight data.

## Where it started

- `Trip` (`mobile/lib/models/trip.dart`) has `flightNumber`,
  `fromAirportCode`, `toAirportCode`, `departureAt` and `arrivalAt`, filled
  in by hand or from a boarding pass. The boarding pass adds the seat and
  cabin (`mobile/lib/utils/boarding_pass.dart`). Neither has a gate,
  terminal or delay: bar-coded boarding passes don't carry them.
- The split-flap tiles and the countdown are Flutter widgets
  (`mobile/lib/ui/widgets/split_flap.dart`, `countdown.dart`), used on
  `next_trip_card.dart` and the trip page.
- Tag guard schedules local notifications through
  `flutter_local_notifications` (`features/tag_guard/reminders.dart`): one
  at the check-in desk `deskLead` (3 h) before departure, one on landing.
  Its sync cancels only notifications whose payload says `tagGuard`, and
  `reminderRoute` only accepts routes under `/trips/`. Android schedules
  them `inexactAllowWhileIdle`, with no exact-alarm permission.
- Customs keeps the ticked recommendations per trip in
  `customs_checklist` (`features/customs/checklist.dart`), and the last
  analysis in `cachedCustomsAnalysisProvider`.
- The app lock (`features/app_lock`) encrypts every record. While it is on,
  reminders leave the trip's name out.
- iOS deploys to 15.5, Android to `minSdk` 24. The repo has no app
  extension or Android app widget yet.

## What it shows, and what it can't

All data comes from the trip, so the widget is only as current as the trip.
There are no live gate or delay changes. Instead the traveller can type in
the gate, the terminal and a new departure time once the airport shows
them, and every surface follows. The trip page offers the FlightAware link
the boarding pass already has, for checking.

## Design

### New trip fields

- `gate`, `terminal` and `estimatedDepartureAt` (a delay: the new time,
  with `departureAt` kept as the scheduled one), all optional.
- Edited on the trip sheet and from a "Gate or delay changed?" row on the
  trip page near departure.
- `lo-trip` exports and QR transfer carry them. Older builds ignore unknown
  fields, so this needs no format bump. Check it against the sync plan's
  record shape.
- A helper `effectiveDeparture(trip)` returns `estimatedDepartureAt ??
  departureAt`. Every reminder and surface below uses it, tag guard's desk
  reminder included.

### The board snapshot

One Dart function, `boardSnapshot(trips, now, {private})`, picks the next
departing trip, or the one in the air, and turns it into a small JSON
object: flight, from and to, scheduled and effective departure, arrival,
gate, terminal, seat, bags packed out of total, and a state (`upcoming`,
`today`, `boarding`, `inFlight`, `landed`). It is a pure function, tested
like `planReminders`.

`mobile/lib/features/departure_board/` keeps it in step: a provider watches
the trips, luggage and app lock, as `guardReminderSyncProvider` does, and
writes the snapshot whenever it changes. It goes to the shared storage the
widgets read (`home_widget`: an App Group `UserDefaults` on iOS,
`SharedPreferences` on Android) and asks them to reload.

### iOS widget

- A WidgetKit extension, `DepartureBoard`, in SwiftUI, with an App Group
  shared with Runner. The extension deploys to iOS 16, for the lock-screen
  families. The app stays at 15.5.
- Families: small and medium on the home screen; rectangular, circular and
  inline on the lock screen.
- Split-flap tiles drawn in SwiftUI with Geist Mono, which the extension
  bundles, and the app's colour tokens copied in. Widgets can't run
  animations, so the tiles are still.
- The timeline holds one entry per change of state (24 h before, 3 h
  before, departure, arrival). The countdown is `Text(date, style: .timer)`,
  which ticks without a reload, so the refresh budget isn't a concern.
- Tapping opens the trip page. The app has no URL scheme yet, so this adds
  one for the widgets on both platforms, mapped to the trip's route in the
  router.

### Live Activity

- ActivityKit, iOS 16.1 and up, with the UI in the same extension: lock
  screen, and the Dynamic Island where the phone has one. A countdown to
  departure, the gate, seat and route, then "In flight" with arrival time.
- Started from the app, through a small method channel (as
  `customs/intelligence.dart` uses), when the app comes to the foreground
  within 6 h of departure, or from a "Show on lock screen" button on the
  trip page. A local notification 6 h before departure says "Tap to put
  your flight on the lock screen". Without a push server the app can't
  start one while it's closed.
- Updated from the app when the trip changes (a gate typed in). No push
  updates.
- iOS ends a Live Activity after 8 h. It is started with a `staleDate` at
  arrival and ended when the app sees the flight has landed. A long-haul
  flight drops off the lock screen during the flight; that is accepted.
- The traveller can turn it off in settings, and iOS's own switch applies.

### Android widget

- An App Widget with a classic `RemoteViews` layout, not Glance: its
  `Chronometer` counts down to departure without updates (`setCountDown`,
  API 24). The layout follows the iOS medium size, with the tiles as
  drawables and Geist Mono.
- `HomeWidgetProvider` from `home_widget` reads the snapshot. The app
  updates it on change, and an `updatePeriodMillis` of 30 min moves it from
  one state to the next while the app is closed.

### Android ongoing notification

- The Android stand-in for the Live Activity: an ongoing notification on
  its own channel, with a chronometer counting down to departure
  (`usesChronometer`, `chronometerCountDown` in
  `flutter_local_notifications`), and the gate and seat in the text.
- Scheduled for 6 h before departure, so unlike iOS it appears without the
  app being opened. Cancelled on landing, and rescheduled when the trip
  changes.
- On Android 16, promote it to a Live Update if the plugin supports the
  progress style by then. Otherwise this stays a later step.

### Reminders

- A second planner beside tag guard's, `planTripReminders`, with its own
  payload marker (`tripReminder`), so each sync cancels only its own.
  `reminderRoute` accepts both.
- **Time to leave**: at `effectiveDeparture − airport time − travel time`.
  The airport time defaults to `deskLead`, and the travel time to the
  airport is set by the traveller in settings, 45 min by default. It is
  off until the traveller sets it, since a wrong time is worse than none.
- **Customs nudge**: 24 h before departure, when the cached analysis has
  recommendations not ticked off, or when the trip has a destination and
  the check was never run. It opens the customs sheet. The sync also
  watches the checklist, so ticking the last item cancels the nudge.
- Both use `inexactAllowWhileIdle` on Android, like tag guard. A few
  minutes late is fine for these, and exact alarms need a permission Play
  only grants to alarm and calendar apps.
- Settings gets a *Trip reminders* section next to tag guard's, with a
  switch for each and the travel time. The notification permission is the
  same one.

### The app lock

- While the lock is on, the snapshot is written with `private: true`: the
  widget shows a countdown only, "Your next flight", with no route, flight
  or seat, since shared storage isn't encrypted and the lock screen is
  public.
- Live Activities and the ongoing notification aren't started while the
  lock is on, and turning the lock on ends any that are running.
- Reminders leave the trip's name out, as tag guard's do.

### Deleting the data

`DataDeleter.deleteLocalData` also clears the snapshot, reloads the widgets,
ends any Live Activity and cancels the trip reminders and the ongoing
notification.

### Left out

- **Live gate and delay data.** It needs a paid flight data API and a
  backend to push updates. The fields above take the traveller's own
  updates instead.
- **Travel time from a maps service.** MapKit gives a free estimate on iOS,
  but Android has no free equivalent, and the estimate would be made when
  the reminder is scheduled, not when the traveller leaves. Both platforms
  use the travel time the traveller sets.
- **Push-to-start and remote updates** for Live Activities, which need an
  APNs server.

## Steps

- [x] `feat(trips)`: `gate`, `terminal` and `estimatedDepartureAt`, the
  sheet and the "Gate or delay changed?" row, export and import, and
  `effectiveDeparture` used by tag guard's reminders (890ba23).
- [x] `feat(departure-board)`: `boardSnapshot` and the sync provider
  writing it through `home_widget` (bf2b4ca).
- [x] `feat(ios)`: the `DepartureBoard` widget extension, App Group,
  families and timeline, and the `bagtrail://` scheme (85d3aab).
- [x] `feat(android)`: the App Widget with the chronometer (af492d6).
- [x] `feat(ios)`: the Live Activity, its method channel, start, update and
  end (490e910).
- [x] `feat(departure-board)`: the time-to-leave reminder, the customs
  nudge, the 6 h lock-screen prompt and the Android ongoing notification,
  with their settings (b23458f). One commit, as all four come from one
  planner.
- [x] `feat(departure-board)`: clearing everything in `deleteLocalData`
  (e81dfb2). The private snapshot and ending activities on lock came with
  each surface.
- [ ] Run the app on simulators and an emulator: the widgets in each
  family, a widget tap opening the trip, the Live Activity starting and
  updating.
- [ ] Check on a real iPhone and Android phone: the widget counts down with
  the app closed for a day; a gate typed in reaches the widget and the Live
  Activity; the reminders arrive with the app killed; with the lock on, the
  lock screen shows no trip details.

## Where it stands

What checked it:

- `flutter analyze` and the full `flutter test` suite (1352 passing), with
  tests for the new fields, the snapshot's states and choice of trip, the
  private snapshot, the sync, widget taps, when the Live Activity starts,
  updates and ends, the reminder planner, the settings and deleting the
  data.
- The `DepartureBoard` extension target builds for the simulator with no
  errors or warnings (`xcodebuild -target DepartureBoard -sdk
  iphonesimulator`), and `FlightActivityChannel.swift` type-checks against
  Flutter's simulator framework at iOS 15.5.
- A Swift check and `BoardSnapshotTest.kt` read snapshots written by
  `board.dart` and step through each state, so the three readers agree.
- `flutter build apk --debug` builds with the widget.

What wasn't run, and why:

- The whole iOS app: Xcode 26.5 on the build Mac lacks the iOS 26.5
  platform component, so `flutter build ios` stops before building. Install
  it from Xcode > Settings > Components, then run the simulator checks.
- Android: no emulator image is installed on the build Mac.

Where it differs from the design above:

- The extension deploys to iOS 16.1, the first with ActivityKit, rather
  than 16.0.
- The Android widget's tiles use the system monospace font: RemoteViews
  can't take Geist Mono before Android 12.
- The settings are one *Departure board* section: where the widget is
  added, "Flight on the lock screen" (the Live Activity on iOS, the
  countdown notification on Android), "Time to leave" with its travel
  time, and "Customs reminder". The two reminders are off until turned
  on, and turning one on asks for notifications.
- A landed flight stays on the board for 2 h, then the next one shows.
- The customs nudge opens the trip with the check open
  (`/trips/<id>?open=customs`).

## Open questions

1. **Free or premium?** A feature that costs nothing to run
   stays free. The widget also spreads the app.
   Recommended: the widget and reminders free; the Live Activity and
   ongoing notification could be premium if a showcase is wanted there.
2. **Default travel time.** 45 min, or no default, so the reminder only
   exists once the traveller sets one? The plan leaves it off until set.
3. **Which widget sizes first?** The plan starts with small, medium and the
   lock-screen rectangle; the rest can follow.
