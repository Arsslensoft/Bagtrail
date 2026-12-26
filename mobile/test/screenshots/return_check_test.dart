import 'package:bagtrail/features/return_check/return_check.dart';
import 'package:bagtrail/features/return_check/return_check_card.dart';
import 'package:bagtrail/features/return_check/return_check_page.dart';
import 'package:bagtrail/features/return_check/store.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/packing/screen_helpers.dart';
import '../helpers/fixtures.dart';
import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';

/// Renders the return check to PNG for looking at the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/return_check_test.dart
void main() {
  setUpAll(loadAppFonts);

  final out = makeTrip(
    id: 'out',
    name: 'Lisbon in November',
    color: '#7CC4FF',
    change: (t) => t.copyWith(fromAirportCode: 'CDG', toAirportCode: 'LIS', departureAt: '2026-11-02T08:00:00Z'),
  );
  final back = makeTrip(
    id: 'back',
    name: 'Back to Paris',
    color: '#FFB547',
    change: (t) =>
        t.copyWith(direction: TripDirection.incoming, fromAirportCode: 'LIS', toAirportCode: 'CDG', departureAt: '2026-11-09T18:00:00Z'),
  );
  final porto = makeTrip(
    id: 'porto',
    name: 'Porto weekend',
    color: '#FF8A73',
    change: (t) => t.copyWith(fromAirportCode: 'ORY', toAirportCode: 'OPO', departureAt: '2026-10-01T08:00:00Z'),
  );
  final outBag = makeLuggage(
    id: 'out-bag',
    tripId: 'out',
    name: 'Big suitcase',
    products: [
      makeProduct(id: 'o1', barcode: 'item:phone charger', name: 'Phone charger'),
      makeProduct(id: 'o2', barcode: 'item:socks', name: 'Socks', quantity: 4),
      makeProduct(id: 'o3', barcode: '400', name: 'Sun cream'),
      makeProduct(id: 'o4', barcode: 'item:camera', name: 'Camera'),
      makeProduct(id: 'o5', barcode: 'item:rain jacket', name: 'Rain jacket'),
      makeProduct(id: 'o6', barcode: 'item:swimsuit', name: 'Swimsuit'),
      makeProduct(id: 'o7', barcode: 'item:paperback', name: 'Paperback'),
    ],
  );
  final backBag = makeLuggage(
    id: 'back-bag',
    tripId: 'back',
    name: 'Big suitcase',
    products: [
      makeProduct(id: 'b1', barcode: 'item:phone charger', name: 'Phone charger'),
      makeProduct(id: 'b2', barcode: 'item:socks', name: 'Socks', quantity: 3),
      makeProduct(id: 'b3', barcode: 'item:camera', name: 'Camera'),
      makeProduct(id: 'b4', barcode: '560', name: 'Port wine', change: (p) => p.copyWith(boughtOnTrip: true)),
      makeProduct(id: 'b5', barcode: '561', name: 'Sardine tins', quantity: 3),
    ],
  );

  Future<void> markSome(WidgetTester tester, ReturnCheckStore store) async {
    store
      ..setReturnMark('back', 'sun cream', ReturnMark.leaving)
      ..setReturnMark('back', 'paperback', ReturnMark.ticked);
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    final name = brightness.name;

    testWidgets('return check, filled, $name', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester, size: const Size(393, 1700));
      final container = await pumpScreen(
        tester,
        brightness: brightness,
        const ReturnCheckPage(tripId: 'back'),
        storage: seededStorage(trips: [out, back], luggages: [outBag, backBag]),
      );
      await markSome(tester, container.read(returnCheckStoreProvider));
      await takeScreenshot(tester, 'return_check_filled_$name');
    });

    testWidgets('return check, pick the trip, $name', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester);
      final away = makeTrip(
        id: 'away',
        name: 'Away',
        change: (t) => t.copyWith(direction: TripDirection.incoming),
      );
      await pumpScreen(
        tester,
        brightness: brightness,
        const ReturnCheckPage(tripId: 'away'),
        storage: seededStorage(trips: [out, porto, away], luggages: [outBag]),
      );
      await takeScreenshot(tester, 'return_check_pick_$name');
    });
  }

  testWidgets('return check, all accounted for, dark', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester);
    final container = await pumpScreen(
      tester,
      const ReturnCheckPage(tripId: 'back'),
      storage: seededStorage(trips: [out, back], luggages: [outBag, backBag]),
    );
    final store = container.read(returnCheckStoreProvider);
    for (final key in ['sun cream', 'rain jacket', 'swimsuit', 'paperback', 'sock']) {
      store.setReturnMark('back', key, ReturnMark.ticked);
    }
    await tester.pumpAndSettle();
    await takeScreenshot(tester, 'return_check_done_dark');
  });

  testWidgets('return check, nothing to check, dark', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester);
    await pumpScreen(
      tester,
      const ReturnCheckPage(tripId: 'back'),
      storage: seededStorage(trips: [out, back], luggages: [backBag]),
    );
    await takeScreenshot(tester, 'return_check_nothing_dark');
  });

  testWidgets('return check, picker, dark', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await pumpApp(
      tester,
      location: '/trips/back/return',
      storage: seededStorage(trips: [out, porto, back], luggages: [outBag, backBag]),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Change'));
    await tester.pumpAndSettle();
    await takeScreenshot(tester, 'return_check_picker_dark');
  });

  testWidgets('return check, large text, dark', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester, size: const Size(393, 1900));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final container = await pumpScreen(
      tester,
      const ReturnCheckPage(tripId: 'back'),
      storage: seededStorage(trips: [out, back], luggages: [outBag, backBag]),
    );
    await markSome(tester, container.read(returnCheckStoreProvider));
    await takeScreenshot(tester, 'return_check_large_text_dark');
  });

  testWidgets('return check, cards, light', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester, size: const Size(393, 420));
    await pumpScreen(
      tester,
      brightness: Brightness.light,
      const Scaffold(
        body: Padding(
          padding: EdgeInsets.fromLTRB(20, 80, 20, 20),
          child: Column(
            children: [
              ReturnCheckCard(tripId: 'out'),
              SizedBox(height: 12),
              ReturnCheckCard(tripId: 'back'),
              SizedBox(height: 12),
              ReturnCheckCard(tripId: 'solo'),
            ],
          ),
        ),
      ),
      storage: seededStorage(
        trips: [
          out,
          back,
          makeTrip(id: 'solo', name: 'Rome'),
        ],
        luggages: [
          outBag,
          backBag,
          makeLuggage(id: 'solo-bag', tripId: 'solo', products: [makeProduct()]),
        ],
      ),
    );
    await takeScreenshot(tester, 'return_check_cards_light');
  });
}
