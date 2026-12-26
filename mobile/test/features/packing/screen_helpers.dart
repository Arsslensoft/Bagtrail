import 'dart:convert';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/features/claim_pack/claim_pack_page.dart';
import 'package:bagtrail/features/packing/packing_page.dart';
import 'package:bagtrail/features/return_check/return_check_page.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/test_app.dart';

/// Helpers for the packing list, return check and claim pack screen tests,
/// standing in for the Capacitor tests' `renderApp` and `seedAppData`.

/// Storage in memory holding [trips] and [luggages], and [records] (key to
/// a value written as JSON).
AppStorage seededStorage({List<Trip> trips = const [], List<Luggage> luggages = const [], Map<String, Object?> records = const {}}) =>
    memoryStorage({
      StorageKeys.trips: jsonEncode([for (final trip in trips) trip.toJson()]),
      StorageKeys.luggages: jsonEncode([for (final luggage in luggages) luggage.toJson()]),
      for (final MapEntry(:key, :value) in records.entries) key: jsonEncode(value),
    });

/// A tall window, so a whole screen is built and in view without scrolling.
void useTallWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// The [Semantics] labelled [label]: a section, a group or a row, as
/// `getByRole('region', { name })` found them in the Capacitor tests.
Finder labelled(String label) => find.byWidgetPredicate((widget) => widget is Semantics && widget.properties.label == label);

/// What [child] finds inside what [parent] finds.
Finder inside(Finder parent, Finder child) => find.descendant(of: parent, matching: child);

/// Scrolls what [finder] finds to the middle of its list, so nothing pinned
/// over the page covers it, taps it and lets everything settle.
Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  expect(finder, findsOneWidget);
  final scrollable = find.ancestor(of: finder, matching: find.byType(Scrollable));
  if (scrollable.evaluate().isNotEmpty) {
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pump();
  }
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Opens the swiped row named [row] with a long press, and taps its [action].
Future<void> rowAction(WidgetTester tester, String row, String action) async {
  final swipe = find.byWidgetPredicate((widget) => widget is SwipeActions && widget.label == row);
  expect(swipe, findsOneWidget);
  await tester.longPress(swipe);
  await tester.pumpAndSettle();
  await tapAndSettle(tester, inside(swipe, find.text(action)));
}

/// The texts in [finder]'s [Text] widgets, in order.
List<String> textsIn(WidgetTester tester, Finder finder) => [
  for (final text in tester.widgetList<Text>(inside(finder, find.byType(Text)))) text.data ?? text.textSpan?.toPlainText() ?? '',
];

/// Pumps [host] on a page of its own at [location], the trip's
/// (`/trips/:tripId`) or a bag's (`/trips/:tripId/luggage/:luggageId`),
/// under a router with the real packing, return check and claim pack pages
/// beneath, so tapping a card opens them. The trip and bag pages are other
/// screens' work; this stands in for them.
Future<(ProviderContainer, GoRouter)> pumpCardHost(
  WidgetTester tester, {
  required String location,
  required Widget Function(GoRouterState state) host,
  AppStorage? storage,
  List<Override> overrides = const [],
}) async {
  useReducedMotion(tester);
  useTallWindow(tester);
  final container = ProviderContainer(
    overrides: [
      ...testOverrides(storage: storage),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  Widget page(GoRouterState state) => Scaffold(
    body: SafeArea(
      child: ListView(padding: const EdgeInsets.all(20), children: [host(state)]),
    ),
  );
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const SizedBox(),
        routes: [
          GoRoute(
            path: 'trips/:tripId',
            builder: (context, state) => page(state),
            routes: [
              GoRoute(
                path: 'luggage/:luggageId',
                builder: (context, state) => page(state),
                routes: [
                  GoRoute(
                    path: 'claim',
                    builder: (context, state) =>
                        ClaimPackPage(tripId: state.pathParameters['tripId']!, luggageId: state.pathParameters['luggageId']!),
                  ),
                ],
              ),
              GoRoute(
                path: 'packing',
                builder: (context, state) => PackingPage(tripId: state.pathParameters['tripId']!),
              ),
              GoRoute(
                path: 'return',
                builder: (context, state) => ReturnCheckPage(tripId: state.pathParameters['tripId']!),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildAppTheme(Brightness.dark, Accent.violet),
        debugShowCheckedModeBanner: false,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (container, router);
}

/// Where [router] is now.
String currentPath(GoRouter router) => router.state.uri.path;
