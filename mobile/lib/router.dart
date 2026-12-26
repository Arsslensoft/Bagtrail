import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'features/claim_pack/claim_pack_page.dart';
import 'features/luggage/luggage_detail_page.dart';
import 'features/packing/packing_page.dart';
import 'features/return_check/return_check_page.dart';
import 'features/scan/scan_page.dart';
import 'features/settings/settings_page.dart';
import 'features/tag_guard/arrival_wizard.dart';
import 'features/tag_guard/check_in_wizard.dart';
import 'features/tag_guard/tag_guard_page.dart';
import 'features/trips/trip_detail_page.dart';
import 'features/trips/trips_page.dart';

/// The app's paths, as the Capacitor app's `router.tsx` had them. Each
/// screen is nested under the one it is opened from, so a deep link builds
/// the screens behind it and back goes where it should.
abstract final class Routes {
  static const home = '/';
  static const settings = '/settings';
  static String trip(String tripId) => '/trips/$tripId';

  /// The trip page with its customs check open, for the customs reminder.
  static String customs(String tripId) => '/trips/$tripId?open=customs';
  static String luggage(String tripId, String luggageId) => '/trips/$tripId/luggage/$luggageId';
  static String scan(String tripId, String luggageId) => '/trips/$tripId/luggage/$luggageId/scan';
  static String claim(String tripId, String luggageId) => '/trips/$tripId/luggage/$luggageId/claim';
  static String guard(String tripId) => '/trips/$tripId/guard';
  static String checkIn(String tripId) => '/trips/$tripId/guard/check-in';
  static String arrival(String tripId) => '/trips/$tripId/guard/arrival';
  static String packing(String tripId) => '/trips/$tripId/packing';
  static String returnCheck(String tripId) => '/trips/$tripId/return';
}

/// The navigator under the router, for code that has no context of its own,
/// like the paywall and notification taps.
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// The app's router.
GoRouter buildRouter({String initialLocation = Routes.home}) => GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: initialLocation,
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => const TripsPage(),
      routes: [
        GoRoute(path: 'settings', builder: (context, state) => const SettingsPage()),
        GoRoute(
          path: 'trips/:tripId',
          builder: (context, state) =>
              TripDetailPage(tripId: state.pathParameters['tripId']!, openCustoms: state.uri.queryParameters['open'] == 'customs'),
          routes: [
            GoRoute(
              path: 'luggage/:luggageId',
              builder: (context, state) =>
                  LuggageDetailPage(tripId: state.pathParameters['tripId']!, luggageId: state.pathParameters['luggageId']!),
              routes: [
                GoRoute(
                  path: 'scan',
                  builder: (context, state) =>
                      ScanPage(tripId: state.pathParameters['tripId']!, luggageId: state.pathParameters['luggageId']!),
                ),
                GoRoute(
                  path: 'claim',
                  builder: (context, state) =>
                      ClaimPackPage(tripId: state.pathParameters['tripId']!, luggageId: state.pathParameters['luggageId']!),
                ),
              ],
            ),
            GoRoute(
              path: 'guard',
              builder: (context, state) => TagGuardPage(tripId: state.pathParameters['tripId']!),
              routes: [
                GoRoute(
                  path: 'check-in',
                  builder: (context, state) => CheckInWizard(tripId: state.pathParameters['tripId']!),
                ),
                GoRoute(
                  path: 'arrival',
                  builder: (context, state) => ArrivalWizard(tripId: state.pathParameters['tripId']!),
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
