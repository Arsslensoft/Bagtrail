import 'dart:async';

import 'package:bagtrail/app.dart';
import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/time_zones.dart';
import 'package:bagtrail/features/departure_board/board_sync.dart';
import 'package:bagtrail/features/tag_guard/reminders.dart';
import 'package:bagtrail/router.dart';
import 'package:bagtrail/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// A fixed "now" for tests: Thursday 15 October 2026, 08:00 UTC.
final testNow = DateTime.utc(2026, 10, 15, 8);

/// Storage in memory, holding [records] (key to JSON text).
AppStorage memoryStorage([Map<String, String> records = const {}]) => AppStorage.memory(records: records);

/// The overrides every test needs: storage in memory, a fixed clock, and
/// notifications and widgets that go nowhere.
List<Override> testOverrides({AppStorage? storage, DateTime? now, MemoryBoardSurface? board}) => [
  appStorageProvider.overrideWithValue(storage ?? memoryStorage()),
  clockProvider.overrideWithValue(() => now ?? testNow),
  reminderNotificationsProvider.overrideWithValue(SilentReminders()),
  boardSurfaceProvider.overrideWithValue(board ?? MemoryBoardSurface()),
];

/// Puts the phone in the time zone named [zone], like `Europe/Paris`, for
/// what reads it from [phoneZoneProvider], whatever the machine's own.
Override phoneIn(String zone) => phoneZoneProvider.overrideWith(() => PhoneZone(zone));

/// The widgets' storage for tests: keeps what was saved and counts reloads.
class MemoryBoardSurface implements BoardSurface {
  /// Everything saved, in order.
  final saved = <String?>[];
  int reloads = 0;

  @override
  Future<void> save(String? json) async => saved.add(json);

  @override
  Future<void> reload() async => reloads++;

  /// What [launchedFrom] answers.
  Uri? launchUrl;
  final tapped = StreamController<Uri?>.broadcast();

  @override
  Future<Uri?> launchedFrom() async => launchUrl;

  @override
  Stream<Uri?> get taps => tapped.stream;
}

/// Notifications for tests: nothing is shown and nothing is pending.
class SilentReminders implements ReminderNotifications {
  /// What was scheduled, by id.
  final scheduled = <int, PlannedReminder>{};

  @override
  Future<String?> initialize({required void Function(String route) onTap}) async => null;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<List<PendingReminder>> pending() async => [for (final id in scheduled.keys) (id: id, payload: null)];

  @override
  Future<void> cancel(int id) async => scheduled.remove(id);

  @override
  Future<void> schedule(PlannedReminder reminder, {required String payload}) async => scheduled[reminder.id] = reminder;
}

/// Asks for less motion, as the phone's setting does, until the test ends:
/// entrances jump to their end and looping animations (route arcs, shimmer,
/// breathing scenes) hold still, so `pumpAndSettle` finishes.
void useReducedMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// Pumps [child] inside the app's theme, with storage in memory. Returns
/// the container, to read providers or the storage from. Motion is reduced
/// unless [reducedMotion] is false (see [useReducedMotion]).
Future<ProviderContainer> pumpScreen(
  WidgetTester tester,
  Widget child, {
  AppStorage? storage,
  DateTime? now,
  List<Override> overrides = const [],
  Brightness brightness = Brightness.dark,
  Accent accent = Accent.violet,
  bool reducedMotion = true,
}) async {
  if (reducedMotion) useReducedMotion(tester);
  final container = ProviderContainer(
    overrides: [
      ...testOverrides(storage: storage, now: now),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: buildAppTheme(brightness, accent), debugShowCheckedModeBanner: false, home: child),
    ),
  );
  await tester.pump();
  return container;
}

/// Pumps the whole app with its router at [location], with storage in
/// memory. Motion is reduced unless [reducedMotion] is false.
Future<(ProviderContainer, GoRouter)> pumpApp(
  WidgetTester tester, {
  String location = Routes.home,
  AppStorage? storage,
  DateTime? now,
  List<Override> overrides = const [],
  bool reducedMotion = true,
  MemoryBoardSurface? board,
}) async {
  if (reducedMotion) useReducedMotion(tester);
  final container = ProviderContainer(
    overrides: [
      ...testOverrides(storage: storage, now: now, board: board),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  final router = buildRouter(initialLocation: location);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    // Keyed by its container, so pumping the app again in one test starts a
    // fresh scope instead of reusing the last one's, which left its
    // providers' disposals on pending timers.
    UncontrolledProviderScope(
      key: ObjectKey(container),
      container: container,
      child: LuggageApp(router: router),
    ),
  );
  await tester.pump();
  return (container, router);
}
