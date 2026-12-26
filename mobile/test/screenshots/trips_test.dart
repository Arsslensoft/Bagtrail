import 'dart:convert';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/product.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_scanner.dart';
import '../features/trips/helpers.dart';
import '../helpers/fixtures.dart';
import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';

/// Trips and bags as a traveller would have them, for the screenshots.
final sampleTrips = [
  Trip(
    id: 'lisbon',
    name: 'Lisbon in October',
    description: 'Conference, then a weekend away',
    color: '#7CC4FF',
    direction: TripDirection.outgoing,
    flightNumber: 'TP1351',
    fromAirportCode: 'LHR',
    toAirportCode: 'LIS',
    departureAt: '2026-10-17T07:40:00.000Z',
    arrivalAt: '2026-10-17T10:15:00.000Z',
    createdAt: stamp,
    updatedAt: stamp,
  ),
  Trip(
    id: 'tokyo',
    name: 'Tokyo & Kyoto',
    color: '#FF8A73',
    direction: TripDirection.outgoing,
    flightNumber: 'JL44',
    fromAirportCode: 'LHR',
    toAirportCode: 'HND',
    departureAt: '2026-12-03T11:20:00.000Z',
    createdAt: stamp,
    updatedAt: stamp,
  ),
  Trip(id: 'oslo', name: 'Weekend in Oslo', description: 'A cabin by the fjord', color: '#B9A6FF', createdAt: stamp, updatedAt: stamp),
  Trip(
    id: 'rome',
    name: 'Rome with the family',
    color: '#FFB547',
    direction: TripDirection.incoming,
    fromAirportCode: 'FCO',
    toAirportCode: 'LHR',
    departureAt: '2026-09-02T16:05:00.000Z',
    arrivalAt: '2026-09-02T18:00:00.000Z',
    createdAt: stamp,
    updatedAt: stamp,
  ),
];

Product _item(String id, String name, {int quantity = 1}) =>
    Product(id: id, barcode: 'item:$id', name: name, quantity: quantity, addedAt: stamp);

final sampleLuggages = [
  Luggage(
    id: 'roller',
    tripId: 'lisbon',
    name: 'Cabin roller',
    description: 'Clothes and shoes',
    color: '#E8C77E',
    createdAt: stamp,
    updatedAt: '2026-10-14T18:00:00.000Z',
    baggageTag: '0176123456',
    products: [_item('shirts', 'Linen shirts', quantity: 4), _item('trainers', 'Trainers'), _item('jacket', 'Rain jacket')],
  ),
  Luggage(
    id: 'backpack',
    tripId: 'lisbon',
    name: 'Backpack',
    description: 'Laptop and chargers',
    color: '#7FE3B5',
    createdAt: stamp,
    updatedAt: stamp,
    products: [_item('laptop', 'Laptop'), _item('charger', 'USB-C charger', quantity: 2), _item('gin', 'Gin from duty free')],
  ),
  Luggage(id: 'tote', tripId: 'lisbon', name: 'Beach tote', color: '#F49AC1', createdAt: stamp, updatedAt: stamp),
  Luggage(
    id: 'suitcase',
    tripId: 'tokyo',
    name: 'Big suitcase',
    color: '#9AA4B2',
    createdAt: stamp,
    updatedAt: stamp,
    products: [_item('kimono', 'Gifts', quantity: 3)],
  ),
];

/// [trips] and [luggages] in [brightness], with the violet accent.
AppStorage sampleStorage(Brightness brightness, {List<Trip>? trips, List<Luggage>? luggages}) => seededStorage(
  trips: trips ?? sampleTrips,
  luggages: luggages ?? sampleLuggages,
  records: {
    StorageKeys.appearance: jsonEncode({'scheme': brightness.name, 'accent': 'violet'}),
  },
);

/// Renders the trips screen to PNG for looking at the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/trips_test.dart
void main() {
  setUpAll(loadAppFonts);

  Future<void> open(WidgetTester tester, AppStorage storage, {String location = '/'}) async {
    usePhoneScreen(tester);
    await pumpApp(tester, location: location, storage: storage, overrides: [...FakeScanner().overrides]);
  }

  for (final brightness in Brightness.values) {
    testWidgets('trips, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      await open(tester, sampleStorage(brightness));
      await takeScreenshot(tester, 'trips_${brightness.name}');
    });

    testWidgets('trips empty, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      await open(tester, sampleStorage(brightness, trips: const [], luggages: const []));
      await takeScreenshot(tester, 'trips_empty_${brightness.name}');
    });

    testWidgets('trip sheet filled from a boarding pass, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      final scanner = FakeScanner();
      usePhoneScreen(tester);
      await pumpApp(tester, storage: sampleStorage(brightness), overrides: [...scanner.overrides]);
      await settleForScreenshot(tester);
      await tester.tap(find.byTooltip('New trip from a boarding pass'));
      await settleForScreenshot(tester);
      await scanner.emitScan(tester, buildBoardingPass(from: 'LHR', to: 'LIS', carrier: 'TP', flight: '1351', julian: '290', seat: '014C'));
      await takeScreenshot(tester, 'trip_sheet_${brightness.name}');
      await tester.drag(find.byType(ListView), const Offset(0, -700));
      await takeScreenshot(tester, 'trip_sheet_dates_${brightness.name}');
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('trip sheet times in their zones, and the zone picker, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester);
      final back = makeTrip(
        id: 'back',
        name: 'Tokyo, home',
        change: (t) => t.copyWith(
          fromAirportCode: 'NRT',
          toAirportCode: 'CDG',
          flightNumber: 'AF275',
          departureAt: '2026-11-02T01:30:00.000Z',
          departureZone: 'Asia/Tokyo',
          arrivalAt: '2026-11-02T08:00:00.000Z',
          arrivalZone: 'Europe/Paris',
        ),
      );
      await pumpApp(
        tester,
        location: '/trips/back',
        storage: sampleStorage(brightness, trips: [back], luggages: const []),
        overrides: [...FakeScanner().overrides, phoneIn('Europe/Paris')],
      );
      await takeScreenshot(tester, 'trip_zones_page_${brightness.name}');
      await tester.tap(find.byTooltip('Edit'));
      await settleForScreenshot(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -700));
      await takeScreenshot(tester, 'trip_zones_sheet_${brightness.name}');
      await tester.tap(find.bySemanticsLabel('Departure time zone'));
      await takeScreenshot(tester, 'trip_zones_picker_${brightness.name}');
    });
  }

  testWidgets('trips past tab, dark', skip: !screenshotsEnabled, (tester) async {
    await open(tester, sampleStorage(Brightness.dark));
    await settleForScreenshot(tester);
    await tester.tap(find.text('Past'));
    await takeScreenshot(tester, 'trips_past_dark');
  });

  testWidgets('trips search, light', skip: !screenshotsEnabled, (tester) async {
    await open(tester, sampleStorage(Brightness.light));
    await settleForScreenshot(tester);
    await tester.tap(find.byTooltip('Search trips'));
    await settleForScreenshot(tester);
    await tester.enterText(find.byType(TextField), 'paris');
    await takeScreenshot(tester, 'trips_search_light');
  });

  testWidgets('trips at a large text size, dark', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, sampleStorage(Brightness.dark));
    await takeScreenshot(tester, 'trips_large_text_dark');
  });

  testWidgets('trip sheet at a large text size, light', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, sampleStorage(Brightness.light));
    await settleForScreenshot(tester);
    await tester.tap(find.text('New trip'));
    await takeScreenshot(tester, 'trip_sheet_large_text_light');
  });
}
