import 'dart:convert';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/features/customs/advisor.dart';
import 'package:bagtrail/features/customs/customs_card.dart';
import 'package:bagtrail/features/customs/customs_flow.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';

/// The Sydney trip of the Capacitor app's `TripDetailPage.cloud.test.tsx`.
final sydneyTrip = makeTrip(
  id: 'trip-1',
  name: 'Sydney trip',
  change: (t) => t.copyWith(fromAirportCode: 'CDG', toAirportCode: 'SYD'),
);
final wine = makeProduct(id: 'p-wine', name: 'Penfolds Shiraz 750ml', quantity: 4);
final honey = makeProduct(id: 'p-honey', barcode: '9400000000001', name: 'Manuka honey');

/// Storage holding [trips] and [luggages], as the app writes them.
AppStorage seedTrips({List<Trip>? trips, List<Luggage> luggages = const [], Map<String, String> more = const {}}) => memoryStorage({
  StorageKeys.trips: jsonEncode([
    for (final trip in trips ?? [sydneyTrip]) trip.toJson(),
  ]),
  StorageKeys.luggages: jsonEncode([for (final luggage in luggages) luggage.toJson()]),
  ...more,
});

/// A result kept for [trip] and [luggages], to show without running the
/// check: [recommendations] and [sources] as JSON.
Map<String, String> storedCheck(
  Trip trip,
  List<Luggage> luggages, {
  required List<Map<String, Object?>> recommendations,
  List<Map<String, Object?>> sources = const [],
  String? agencyUrl,
}) => {
  StorageKeys.customsCache: jsonEncode({
    trip.id: {
      'hash': computeTripContentHash(trip, luggages),
      'result': {
        'destinationLabel': 'Sydney (SYD, AU)',
        'borderAgencyName': 'Australian Border Force (ABF)',
        'borderAgencyUrl': ?agencyUrl,
        'summary': 'Declare the honey.',
        'recommendations': recommendations,
        'generatedAt': '2026-10-13T10:00:00Z',
        'sources': sources,
      },
    },
  }),
};

/// Pumps [CustomsCard] for `trip-1` on a page, as the trip page shows it.
/// The links it opens land in [opened].
Future<ProviderContainer> pumpCustomsCard(WidgetTester tester, {required AppStorage storage, List<Uri>? opened}) {
  tester.view.physicalSize = const Size(393, 852) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  return pumpScreen(
    tester,
    Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
        children: const [CustomsCard(tripId: 'trip-1')],
      ),
    ),
    storage: storage,
    overrides: [customsLinkOpenerProvider.overrideWithValue((url) async => opened?.add(url))],
  );
}

/// Lets the sheet open and the analysis, which shows for at least [customsMinAnalysis], finish.
Future<void> settleCheck(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(customsMinAnalysis);
  await tester.pumpAndSettle();
}

/// Scrolls [finder] into view, then taps it.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}
