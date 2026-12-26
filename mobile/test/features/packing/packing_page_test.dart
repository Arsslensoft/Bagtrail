import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/packing/item_sheet.dart';
import 'package:bagtrail/features/packing/packing_list_card.dart';
import 'package:bagtrail/features/packing/packing_page.dart';
import 'package:bagtrail/features/packing/store.dart';
import 'package:bagtrail/features/packing/suggest_sheet.dart';
import 'package:bagtrail/features/packing/types.dart';
import 'package:bagtrail/router.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'screen_helpers.dart';

final _trip = makeTrip(
  name: 'Lisbon',
  change: (t) => t.copyWith(fromAirportCode: 'CDG', toAirportCode: 'LIS', departureAt: '2026-11-02T08:00:00'),
);
final _bag = makeLuggage(
  name: 'Carry-on',
  products: [
    makeProduct(id: 'socks', barcode: 'item:socks', name: 'Socks', quantity: 2),
    makeProduct(id: 'charger', barcode: 'item:phone charger', name: 'Phone charger'),
  ],
);

void main() {
  Future<ProviderContainer> open(WidgetTester tester, {AppStorage? storage, String? location}) async {
    useTallWindow(tester);
    final (container, _) = await pumpApp(
      tester,
      location: location ?? Routes.packing('trip-1'),
      storage:
          storage ??
          seededStorage(
            trips: [_trip],
            luggages: [_bag],
            records: {StorageKeys.packingLists: <String, Object?>{}, StorageKeys.packingTemplates: <Object?>[]},
          ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  List<PackingItem> listOf(ProviderContainer container) => container.read(packingStoreProvider).getPackingList('trip-1').items;

  Future<void> addItem(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  AnimatedCheckbox checkbox(WidgetTester tester, Pattern label, {Finder? within}) {
    final box = find.byWidgetPredicate(
      (w) => w is AnimatedCheckbox && (label is String ? w.semanticLabel == label : label.allMatches(w.semanticLabel).isNotEmpty),
    );
    return tester.widget<AnimatedCheckbox>(within == null ? box : inside(within, box));
  }

  Finder heading(String text) =>
      find.byWidgetPredicate((w) => w is Semantics && (w.properties.header ?? false) && w.child is Text && (w.child! as Text).data == text);

  group('packing list page', () {
    testWidgets('sorts typed items into sections and ticks off what the bags hold', (tester) async {
      final container = await open(tester);
      expect(heading('Packing list'), findsOneWidget);
      expect(find.text('Nothing on the list yet'), findsOneWidget);

      await addItem(tester, '3 socks');
      await addItem(tester, 'Phone charger');
      await addItem(tester, 'Passport');

      final clothes = labelled('Clothes');
      expect(inside(clothes, find.text('2 of 3 in Carry-on')), findsOneWidget);
      expect(checkbox(tester, 'Packed socks', within: clothes).value, isFalse);
      final charger = checkbox(tester, 'Packed Phone charger', within: labelled('Tech'));
      expect(charger.value, isTrue);
      expect(charger.onChanged, isNull);
      expect(find.text('1/3'), findsOneWidget);

      await tapAndSettle(tester, inside(labelled('Documents & money'), find.bySemanticsLabel('Packed Passport')));

      expect(find.text('2/3'), findsOneWidget);
      expect(listOf(container).firstWhere((i) => i.name == 'Passport').ticked, isTrue);
    });

    testWidgets('says so when a typed item is already on the list', (tester) async {
      final container = await open(tester);

      await addItem(tester, 'Hat');
      await addItem(tester, 'hats');

      expect(find.text('hats is already on the list'), findsOneWidget);
      expect(listOf(container), hasLength(1));
    });

    testWidgets('adds a ready-made template, and undoes it', (tester) async {
      final container = await open(tester);

      await tapAndSettle(tester, find.bySemanticsLabel('Templates'));
      expect(find.text('Add from a template'), findsOneWidget);
      await tapAndSettle(tester, find.bySemanticsLabel('Use Beach'));

      expect(find.text('Added 10 items from Beach'), findsOneWidget);
      expect(listOf(container), hasLength(10));
      await tapAndSettle(tester, find.text('Undo'));
      expect(listOf(container), isEmpty);
    });

    testWidgets('packs like a past trip', (tester) async {
      final porto = makeTrip(id: 'porto', name: 'Porto in March');
      final portoBag = makeLuggage(
        id: 'porto-bag',
        tripId: 'porto',
        products: [makeProduct(id: 'jacket', barcode: 'item:rain jacket', name: 'Rain jacket')],
      );
      await open(
        tester,
        storage: seededStorage(trips: [_trip, porto], luggages: [_bag, portoBag]),
      );

      await tapAndSettle(tester, find.bySemanticsLabel('Templates'));
      await tapAndSettle(tester, inside(labelled('Pack like a past trip'), find.bySemanticsLabel('Use Porto in March')));

      expect(inside(labelled('Clothes'), find.text('Rain jacket')), findsOneWidget);
    });

    testWidgets('puts an item in a bag from the list', (tester) async {
      final container = await open(tester);
      await addItem(tester, '2 toothbrushes');

      await rowAction(tester, 'toothbrushes', 'Put in Carry-on');

      expect(checkbox(tester, 'Packed toothbrushes').value, isTrue);
      final product = container
          .read(tripsRepositoryProvider)
          .luggages()
          .single
          .products
          .firstWhere((p) => p.barcode == 'item:toothbrushes');
      expect((product.name, product.quantity), ('toothbrushes', 2));
      expect(find.text('Put toothbrushes in Carry-on'), findsOneWidget);
    });

    testWidgets('removes a packed item from its row, leaves the bag alone and brings it back', (tester) async {
      final container = await open(tester);
      await addItem(tester, '2 socks');
      expect(checkbox(tester, 'Packed socks').value, isTrue);

      final row = find.byWidgetPredicate((w) => w is SwipeActions && w.label == 'socks');
      expect(inside(row, find.text('Put in Carry-on')), findsNothing);
      await rowAction(tester, 'socks', 'Remove from list');

      expect(listOf(container), isEmpty);
      expect(find.text('Removed socks'), findsOneWidget);
      expect(container.read(tripsRepositoryProvider).luggages().single.products.firstWhere((p) => p.id == 'socks').quantity, 2);
      await tapAndSettle(tester, find.text('Undo'));
      expect(listOf(container).map((i) => i.name), ['socks']);
    });

    testWidgets('clears one section, leaves the others and the bags alone and brings it back', (tester) async {
      final container = await open(tester);
      await addItem(tester, '2 socks');
      await addItem(tester, 'Rain jacket');
      await addItem(tester, 'Passport');

      await tapAndSettle(tester, inside(labelled('Clothes'), find.bySemanticsLabel('Clear Clothes')));
      expect(find.text('Clear Clothes?'), findsOneWidget);
      await tapAndSettle(tester, find.bySemanticsLabel('Clear'));

      expect(listOf(container).map((i) => i.name), ['Passport']);
      expect(find.text('Cleared Clothes'), findsOneWidget);
      expect(labelled('Clothes'), findsNothing);
      expect(container.read(tripsRepositoryProvider).luggages().single.products.firstWhere((p) => p.id == 'socks').quantity, 2);
      await tapAndSettle(tester, find.text('Undo'));
      expect(listOf(container).map((i) => i.name), ['socks', 'Rain jacket', 'Passport']);
    });

    testWidgets('clears the whole list after asking and brings it back', (tester) async {
      final container = await open(tester);
      await addItem(tester, 'Rain jacket');
      await addItem(tester, 'Passport');

      await tapAndSettle(tester, find.bySemanticsLabel('Clear the list'));
      expect(find.text('Clear the list?'), findsOneWidget);
      await tapAndSettle(tester, find.bySemanticsLabel('Clear'));

      expect(listOf(container), isEmpty);
      expect(find.text('Nothing on the list yet'), findsOneWidget);
      await tapAndSettle(tester, find.text('Undo'));
      expect(listOf(container).map((i) => i.name), ['Rain jacket', 'Passport']);
    });

    testWidgets('brings a cleared list back from Undo after the page was left', (tester) async {
      final container = await open(tester);
      await addItem(tester, 'Rain jacket');
      await addItem(tester, 'Passport');

      await tapAndSettle(tester, find.bySemanticsLabel('Clear the list'));
      await tapAndSettle(tester, find.bySemanticsLabel('Clear'));
      expect(listOf(container), isEmpty);
      await tapAndSettle(tester, find.byTooltip('Go back'));
      expect(find.byType(PackingPage), findsNothing);
      await tapAndSettle(tester, find.text('Undo'));

      expect(listOf(container).map((i) => i.name), ['Rain jacket', 'Passport']);
    });

    testWidgets('edits an item, removes it and brings it back', (tester) async {
      final container = await open(tester);
      await addItem(tester, 'Jar of olives');

      await tapAndSettle(tester, find.bySemanticsLabel('Edit Jar of olives'));
      final sheet = find.byType(ItemSheet);
      expect(inside(sheet, find.text('Edit item')), findsOneWidget);
      expect(tester.widget<ToggleChip>(inside(sheet, find.widgetWithText(ToggleChip, 'Other'))).selected, isTrue);
      await tester.enterText(inside(sheet, find.byType(TextField)), 'Olives for Ana');
      await tapAndSettle(tester, inside(sheet, find.bySemanticsLabel('More')));
      await tapAndSettle(tester, inside(sheet, find.widgetWithText(ToggleChip, 'Gear')));
      await tapAndSettle(tester, inside(sheet, find.bySemanticsLabel('Save')));

      final edited = listOf(container).single;
      expect((edited.name, edited.quantity, edited.category), ('Olives for Ana', 2, PackingCategory.gear));
      expect(inside(labelled('Gear'), find.text('Olives for Ana ×2')), findsOneWidget);

      await tapAndSettle(tester, find.bySemanticsLabel('Edit Olives for Ana'));
      await tapAndSettle(tester, inside(find.byType(ItemSheet), find.bySemanticsLabel('Remove')));
      expect(listOf(container), isEmpty);
      await tapAndSettle(tester, find.text('Undo'));
      expect(listOf(container).map((i) => i.name), ['Olives for Ana']);
    });

    testWidgets('saves the list as a template for later trips', (tester) async {
      final container = await open(tester);
      await addItem(tester, 'Socks x5');

      await tapAndSettle(tester, find.bySemanticsLabel('Save as template'));
      expect(find.text('Save as template'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField).last).controller!.text, 'Lisbon');
      await tapAndSettle(tester, find.bySemanticsLabel('Save'));

      final saved = container.read(packingStoreProvider).getSavedTemplates();
      expect(saved.map((t) => t.name), ['Lisbon']);
      expect(saved.single.items, [const NewPackingItem(name: 'Socks', quantity: 5, category: PackingCategory.clothing)]);
      await tapAndSettle(tester, find.bySemanticsLabel('Templates'));
      expect(inside(labelled('Your templates'), find.bySemanticsLabel('Use Lisbon')), findsOneWidget);
    });

    testWidgets('says when the trip is gone', (tester) async {
      await open(tester, location: Routes.packing('nowhere'));

      expect(find.text('Trip not found.'), findsOneWidget);
    });
  });

  group('suggested list', () {
    testWidgets('plans for the place, the dates and the plans, then adds the items the traveller keeps', (tester) async {
      final container = await open(tester);
      await addItem(tester, '3 socks');

      await tapAndSettle(tester, find.bySemanticsLabel('Suggest a list'));
      final sheet = find.byType(SuggestSheet);
      expect(inside(sheet, find.text('Suggest a packing list')), findsOneWidget);
      expect(inside(sheet, find.text('Lisbon, PT')), findsOneWidget);
      await tapAndSettle(tester, inside(sheet, find.bySemanticsLabel('Hiking')));
      await tapAndSettle(tester, inside(sheet, find.bySemanticsLabel('Fewer nights')));
      await tapAndSettle(tester, inside(sheet, find.bySemanticsLabel('Suggest a list')));

      expect(inside(sheet, find.textContaining(RegExp(r'^Lisbon in November is usually \d+ to \d+\u00a0°C, with .*rain'))), findsOneWidget);
      expect(inside(sheet, find.textContaining('from NASA POWER, not a forecast')), findsOneWidget);
      expect(inside(sheet, find.textContaining('clothes for 7 days, plus what your plans need.')), findsOneWidget);
      expect(inside(sheet, find.text('Hiking boots')), findsOneWidget);
      // French plugs fit the sockets in Portugal.
      expect(inside(sheet, find.text('Travel adapter')), findsNothing);

      expect(checkbox(tester, RegExp('^Socks'), within: sheet).onChanged, isNull);
      expect(inside(sheet, find.text('On your list')), findsOneWidget);
      final keep = {'Hiking boots', 'Rain jacket'};
      for (final box in tester.widgetList<AnimatedCheckbox>(inside(sheet, find.byType(AnimatedCheckbox))).toList()) {
        if (box.onChanged != null && !keep.any(box.semanticLabel.startsWith)) box.onChanged!(false);
      }
      await tester.pumpAndSettle();
      await tapAndSettle(tester, inside(sheet, find.bySemanticsLabel('Add 2 items')));

      expect(find.text('Added 2 items from the suggested list'), findsOneWidget);
      expect([for (final i in listOf(container)) (i.name, i.quantity)], [('socks', 3), ('Rain jacket', 1), ('Hiking boots', 1)]);
    });

    testWidgets('plans for mild weather, and says so, when the trip has no destination or date', (tester) async {
      await open(
        tester,
        storage: seededStorage(
          trips: [makeTrip(name: 'Somewhere')],
          luggages: [_bag],
        ),
      );

      await tapAndSettle(tester, find.bySemanticsLabel('Suggest a list'));
      final sheet = find.byType(SuggestSheet);
      expect(inside(sheet, find.textContaining('Add the destination airport to the trip')), findsOneWidget);
      await tapAndSettle(tester, inside(sheet, find.bySemanticsLabel('Suggest a list')));

      expect(inside(sheet, find.text('No usual weather for this trip, so the list plans for mild weather.')), findsOneWidget);
      expect(inside(sheet, find.text('Payment card')), findsOneWidget);

      await tapAndSettle(tester, inside(sheet, find.bySemanticsLabel('Back')));
      expect(inside(sheet, find.text('Nights away')), findsOneWidget);
    });
  });

  group('packing list card', () {
    testWidgets('leads from the trip page to the list, with how much is packed', (tester) async {
      await pumpCardHost(
        tester,
        location: Routes.trip('trip-1'),
        storage: seededStorage(trips: [_trip], luggages: [_bag]),
        host: (state) => PackingListCard(tripId: state.pathParameters['tripId']!),
      );

      final card = find.bySemanticsLabel(RegExp('^Packing list'));
      expect(find.text('Start from a template or a past trip'), findsOneWidget);
      await tapAndSettle(tester, card);

      expect(heading('Packing list'), findsOneWidget);
    });

    testWidgets('says how much of the list is packed', (tester) async {
      await pumpCardHost(
        tester,
        location: Routes.trip('trip-1'),
        storage: seededStorage(
          trips: [_trip],
          luggages: [_bag],
          records: {
            StorageKeys.packingLists: {
              'trip-1': {
                'items': [
                  {'id': 'a', 'name': 'Socks', 'quantity': 2, 'category': 'clothing'},
                  {'id': 'b', 'name': 'Passport', 'quantity': 1, 'category': 'documents'},
                ],
                'updatedAt': stamp,
              },
            },
          },
        ),
        host: (state) => PackingListCard(tripId: state.pathParameters['tripId']!),
      );

      expect(find.text('1 of 2 packed'), findsOneWidget);
    });
  });
}
