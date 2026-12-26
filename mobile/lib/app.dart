import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/time_zones.dart';
import 'features/app_lock/lock_gate.dart';
import 'features/departure_board/board.dart';
import 'features/departure_board/board_sync.dart';
import 'features/departure_board/live_activity.dart';
import 'features/departure_board/trip_reminders.dart';
import 'features/settings/appearance.dart';
import 'features/tag_guard/reminders.dart';
import 'features/tag_guard/tidy.dart';
import 'router.dart';
import 'ui/theme/app_theme.dart';

/// The app: the router, painted in the traveller's scheme and accent.
class LuggageApp extends ConsumerStatefulWidget {
  const LuggageApp({super.key, this.router});

  /// The router to use; one is built when not given. Tests pass their own.
  final GoRouter? router;

  @override
  ConsumerState<LuggageApp> createState() => _LuggageAppState();
}

class _LuggageAppState extends ConsumerState<LuggageApp> with WidgetsBindingObserver {
  late final GoRouter _router = widget.router ?? buildRouter();

  @override
  void initState() {
    super.initState();
    // Keeps tag guard's airport reminders in step with the trips, as the
    // Capacitor app's layout did, without rebuilding the app on each change.
    ref.listenManual(guardReminderSyncProvider, (_, _) {}, fireImmediately: true);
    // And the widgets' departure board, and the Live Activity on iOS.
    ref.listenManual(departureBoardSyncProvider, (_, _) {}, fireImmediately: true);
    ref.listenManual(flightActivitySyncProvider, (_, _) {}, fireImmediately: true);
    // And the trip reminders beside tag guard's.
    ref.listenManual(tripReminderSyncProvider, (_, _) {}, fireImmediately: true);
    // And tag guard's records with the trips.
    ref.listenManual(guardTidyProvider, (_, _) {}, fireImmediately: true);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_openReminders());
      unawaited(_openWidgetTaps());
    });
  }

  StreamSubscription<Uri?>? _widgetTaps;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The phone may have landed in another time zone while the app was away.
    if (state == AppLifecycleState.resumed) unawaited(ref.read(phoneZoneProvider.notifier).refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_widgetTaps?.cancel());
    super.dispose();
  }

  /// Opens the trip a tapped departure board widget shows, and the one
  /// whose widget launched the app.
  Future<void> _openWidgetTaps() async {
    final surface = ref.read(boardSurfaceProvider);
    _widgetTaps = surface.taps.listen((url) {
      if (boardRoute(url) case final route?) _router.go(route);
    }, onError: (Object err) => debugPrint('Could not read a widget tap: $err'));
    try {
      if (boardRoute(await surface.launchedFrom()) case final route? when mounted) _router.go(route);
    } on Object catch (err) {
      debugPrint('Could not read the widget launch: $err');
    }
  }

  /// Sets notifications up, opens the screen a tapped reminder leads to,
  /// and the one whose reminder launched the app.
  Future<void> _openReminders() async {
    final launch = await ref.read(reminderNotificationsProvider).initialize(onTap: (route) => unawaited(_router.push(route)));
    if (launch != null && mounted) _router.go(launch);
  }

  @override
  Widget build(BuildContext context) {
    final appearance = ref.watch(appearanceProvider);
    return MaterialApp.router(
      title: 'Bagtrail',
      debugShowCheckedModeBanner: false,
      routerConfig: _router,
      // Over every screen, sheet and dialog, when the app lock is up.
      builder: (context, child) => LockCover(onErased: () => _router.go(Routes.home), child: child!),
      theme: buildAppTheme(Brightness.light, appearance.accent),
      darkTheme: buildAppTheme(Brightness.dark, appearance.accent),
      themeMode: appearance.scheme.themeMode,
      themeAnimationDuration: Motion.slow,
      themeAnimationCurve: Motion.out,
    );
  }
}
