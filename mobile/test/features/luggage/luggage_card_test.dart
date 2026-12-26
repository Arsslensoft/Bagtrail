import 'package:bagtrail/features/luggage/luggage_card.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../trips/helpers.dart';

void main() {
  late List<String> calls;

  setUp(() => calls = []);

  Future<void> pumpCard(WidgetTester tester, Luggage luggage, {int declareCount = 0, bool export = true}) async {
    useTallPhone(tester);
    await pumpScreen(
      tester,
      Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: Align(
            alignment: Alignment.topLeft,
            // In a box as tall as the card, as the trip page's grid gives it.
            child: SizedBox(
              width: 180,
              child: IntrinsicHeight(
                child: LuggageCard(
                  luggage: luggage,
                  declareCount: declareCount,
                  onDelete: (id) => calls.add('delete $id'),
                  onEdit: (bag) => calls.add('edit ${bag.id}'),
                  onExport: export ? (bag) => calls.add('export ${bag.id}') : null,
                ),
              ),
            ),
          ),
        ),
      ),
      storage: seededStorage(luggages: [luggage]),
    );
    await tester.pumpAndSettle();
  }

  group('bag card', () {
    testWidgets('shows what is packed and that the bag has no tag yet', (tester) async {
      await pumpCard(
        tester,
        makeLuggage(
          name: 'Carry-on',
          products: [
            makeProduct(quantity: 2),
            makeProduct(id: 'p2', barcode: '2', name: 'Socks'),
          ],
          change: (l) => l.copyWith(description: 'Cabin'),
        ),
      );

      expect(find.text('Carry-on'), findsOneWidget);
      expect(find.text('Cabin'), findsOneWidget);
      expect(find.textContaining('3 items · 2 products', findRichText: true), findsOneWidget);
      expect(find.text('No tag yet'), findsOneWidget);
      expect(find.textContaining('declare'), findsNothing);
    });

    testWidgets('counts one item and one product without plurals', (tester) async {
      await pumpCard(tester, makeLuggage(products: [makeProduct()]));

      expect(find.textContaining('1 item · 1 product', findRichText: true), findsOneWidget);
    });

    testWidgets('says when it is tagged, and how many items to declare', (tester) async {
      await pumpCard(tester, makeLuggage(change: (l) => l.copyWith(baggageTag: '0176123456')), declareCount: 2);

      expect(find.text('Tagged'), findsOneWidget);
      expect(find.text('2 declare'), findsOneWidget);
      expect(find.bySemanticsLabel('Carry-on, 0 items, 0 products, 2 to declare, Tagged'), findsOneWidget);
    });

    testWidgets('offers saving, editing and deleting the bag', (tester) async {
      await pumpCard(tester, makeLuggage(id: 'bag-1', name: 'Carry-on'));

      await tapRowAction(tester, 'Carry-on', 'Save as JSON');
      await tapRowAction(tester, 'Carry-on', 'Edit');
      expect(calls, ['export bag-1', 'edit bag-1']);

      await tapRowAction(tester, 'Carry-on', 'Delete');
      expect(find.text('Delete Carry-on and all its products? This cannot be undone.'), findsOneWidget);
      await tester.tap(inSheet('Delete'));
      await tester.pumpAndSettle();
      expect(calls.last, 'delete bag-1');
    });

    testWidgets('leaves saving out where it is not offered', (tester) async {
      await pumpCard(tester, makeLuggage(name: 'Carry-on'), export: false);

      await tester.longPress(rowOf('Carry-on'));
      await tester.pumpAndSettle();

      expect(find.text('Save as JSON'), findsNothing);
      expect(find.text('Edit'), findsOneWidget);
    });
  });
}
