import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/features/packing/item_sheet.dart';
import 'package:bagtrail/features/packing/packing_list_card.dart';
import 'package:bagtrail/features/packing/packing_page.dart';
import 'package:bagtrail/features/packing/suggest_sheet.dart';
import 'package:bagtrail/features/packing/template_sheet.dart';
import 'package:bagtrail/features/packing/types.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/packing/screen_helpers.dart';
import '../helpers/fixtures.dart';
import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';

/// Renders the packing list and its sheets to PNG for looking at the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/packing_test.dart
void main() {
  setUpAll(loadAppFonts);

  final trip = makeTrip(
    name: 'Lisbon in November',
    color: '#7CC4FF',
    change: (t) => t.copyWith(fromAirportCode: 'CDG', toAirportCode: 'LIS', departureAt: '2026-11-02T08:00:00Z'),
  );
  final porto = makeTrip(id: 'porto', name: 'Porto in March', color: '#FF8A73');
  final carryOn = makeLuggage(
    name: 'Carry-on',
    products: [
      makeProduct(id: 'p1', barcode: 'item:t-shirt', name: 'T-shirts', quantity: 2),
      makeProduct(id: 'p2', barcode: 'item:socks', name: 'Socks', quantity: 5),
      makeProduct(id: 'p3', barcode: 'item:phone charger', name: 'Phone charger'),
      makeProduct(id: 'p4', barcode: 'item:toothbrush', name: 'Toothbrush'),
    ],
  );
  final portoBag = makeLuggage(
    id: 'porto-bag',
    tripId: 'porto',
    name: 'Backpack',
    products: [
      makeProduct(id: 'q1', barcode: 'item:rain jacket', name: 'Rain jacket'),
      makeProduct(id: 'q2', barcode: 'item:camera', name: 'Camera'),
    ],
  );

  Map<String, Object?> item(String id, String name, String category, {int quantity = 1, bool? ticked, String? reason}) => {
    'id': id,
    'name': name,
    'quantity': quantity,
    'category': category,
    'reason': ?reason,
    'ticked': ?ticked,
  };

  final items = [
    item('a', 'Passport', 'documents', ticked: true),
    item('b', 'Boarding pass', 'documents'),
    item('c', 'Travel insurance', 'documents'),
    item('d', 'T-shirts', 'clothing', quantity: 4),
    item('e', 'Socks', 'clothing', quantity: 5),
    item('f', 'Rain jacket', 'clothing', reason: 'Rain on 3 days'),
    item('g', 'Toothbrush', 'toiletries'),
    item('h', 'Sunscreen', 'toiletries', reason: 'Sunny afternoons'),
    item('i', 'Phone charger', 'electronics'),
    item('j', 'Plug adapter', 'electronics', reason: 'Portugal uses type F plugs'),
  ];

  Map<String, Object?> lists(List<Map<String, Object?>> items) => {
    StorageKeys.packingLists: {
      'trip-1': {'items': items, 'updatedAt': stamp},
    },
  };

  for (final brightness in Brightness.values) {
    final name = brightness.name;

    testWidgets('packing list, empty, $name', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester);
      await pumpScreen(
        tester,
        brightness: brightness,
        const PackingPage(tripId: 'trip-1'),
        storage: seededStorage(trips: [trip], luggages: [carryOn]),
      );
      await takeScreenshot(tester, 'packing_empty_$name');
    });

    testWidgets('packing list, filled, $name', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester, size: const Size(393, 1500));
      await pumpScreen(
        tester,
        brightness: brightness,
        const PackingPage(tripId: 'trip-1'),
        storage: seededStorage(trips: [trip], luggages: [carryOn], records: lists(items)),
      );
      await takeScreenshot(tester, 'packing_filled_$name');
    });

    testWidgets('packing list, suggestions, $name', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester, size: const Size(393, 1300));
      await pumpScreen(
        tester,
        brightness: brightness,
        SuggestSheet(trip: trip, defaultNights: 7, listed: const ['Socks']),
        storage: seededStorage(trips: [trip]),
      );
      await tester.tap(find.bySemanticsLabel('Suggest a list'));
      await tester.pumpAndSettle();
      await takeScreenshot(tester, 'packing_suggestions_$name');
    });
  }

  testWidgets('packing list, all packed, dark', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester);
    await pumpScreen(
      tester,
      const PackingPage(tripId: 'trip-1'),
      storage: seededStorage(
        trips: [trip],
        luggages: [carryOn],
        records: lists([
          item('a', 'Passport', 'documents', ticked: true),
          item('e', 'Socks', 'clothing', quantity: 5),
          item('i', 'Phone charger', 'electronics'),
          item('g', 'Toothbrush', 'toiletries'),
        ]),
      ),
    );
    await takeScreenshot(tester, 'packing_all_packed_dark');
  });

  testWidgets('packing list, large text, dark', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester, size: const Size(393, 1500));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpScreen(
      tester,
      const PackingPage(tripId: 'trip-1'),
      storage: seededStorage(trips: [trip], luggages: [carryOn], records: lists(items)),
    );
    await takeScreenshot(tester, 'packing_large_text_dark');
  });

  testWidgets('packing list, suggest form, dark', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester, size: const Size(393, 1000));
    await pumpScreen(
      tester,
      SuggestSheet(trip: trip, defaultNights: 7, listed: const []),
      storage: seededStorage(trips: [trip]),
    );
    await tester.tap(find.bySemanticsLabel('Beach'));
    await tester.tap(find.bySemanticsLabel('City'));
    await tester.pumpAndSettle();
    await takeScreenshot(tester, 'packing_suggest_form_dark');
  });

  testWidgets('packing list, templates, dark', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester, size: const Size(393, 1400));
    await pumpScreen(
      tester,
      const TemplateSheet(tripId: 'trip-1'),
      storage: seededStorage(
        trips: [trip, porto],
        luggages: [carryOn, portoBag],
        records: {
          StorageKeys.packingTemplates: [
            {
              'id': 't1',
              'name': 'Weekend away',
              'items': [
                {'name': 'Socks', 'quantity': 2, 'category': 'clothing'},
                {'name': 'Toothbrush', 'quantity': 1, 'category': 'toiletries'},
                {'name': 'Phone charger', 'quantity': 1, 'category': 'electronics'},
              ],
            },
          ],
        },
      ),
    );
    await takeScreenshot(tester, 'packing_templates_dark');
  });

  testWidgets('packing list, edit item, light', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester);
    await pumpScreen(
      tester,
      brightness: Brightness.light,
      const ItemSheet(
        item: PackingItem(id: 'd', name: 'T-shirts', quantity: 4, category: PackingCategory.clothing),
      ),
    );
    await takeScreenshot(tester, 'packing_item_light');
  });

  testWidgets('packing list, card, light', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester, size: const Size(393, 300));
    await pumpScreen(
      tester,
      brightness: Brightness.light,
      const Scaffold(
        body: Padding(
          padding: EdgeInsets.fromLTRB(20, 80, 20, 20),
          child: Column(children: [PackingListCard(tripId: 'trip-1')]),
        ),
      ),
      storage: seededStorage(trips: [trip], luggages: [carryOn], records: lists(items)),
    );
    await takeScreenshot(tester, 'packing_card_light');
  });
}
