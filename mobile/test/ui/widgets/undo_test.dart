import 'dart:convert';

import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  group('removeProductWithUndo', () {
    Future<ProviderContainer> setup(WidgetTester tester) {
      final bag = makeLuggage(
        products: [
          makeProduct(id: 'p1', name: 'Nutella'),
          makeProduct(id: 'p2', barcode: '5000159484695', name: 'Toothpaste'),
          makeProduct(id: 'p3', barcode: '4006381333931', name: 'Sunscreen'),
        ],
      );
      return pumpScreen(
        tester,
        storage: memoryStorage({
          StorageKeys.luggages: jsonEncode([bag.toJson()]),
        }),
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              final products = ref.watch(luggageProvider('bag-1'))?.products ?? [];
              return ListView(
                children: [
                  for (final product in products)
                    ListTile(
                      title: Text(product.name),
                      trailing: IconButton(
                        tooltip: 'Remove ${product.name}',
                        icon: const Icon(Icons.close),
                        onPressed: () => removeProductWithUndo(context, ref, luggageId: 'bag-1', productId: product.id),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
    }

    List<String> names(ProviderContainer container) => [for (final p in container.read(luggageProvider('bag-1'))!.products) p.name];

    testWidgets('removes the item at once and offers to undo', (tester) async {
      final container = await setup(tester);

      await tester.tap(find.byTooltip('Remove Toothpaste'));
      await tester.pumpAndSettle();

      expect(names(container), ['Nutella', 'Sunscreen']);
      expect(find.text('Removed Toothpaste'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
    });

    testWidgets('puts the item back where it was on Undo', (tester) async {
      final container = await setup(tester);
      await tester.tap(find.byTooltip('Remove Toothpaste'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(names(container), ['Nutella', 'Toothpaste', 'Sunscreen']);
      expect(find.text('Removed Toothpaste'), findsNothing);
    });

    testWidgets('keeps the removal once the offer has run out', (tester) async {
      final container = await setup(tester);
      await tester.tap(find.byTooltip('Remove Nutella'));
      await tester.pumpAndSettle();

      await tester.pump(undoWindow + const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text('Removed Nutella'), findsNothing);
      expect(names(container), ['Toothpaste', 'Sunscreen']);
    });
  });

  group('showUndoSnack', () {
    Future<List<String>> setup(WidgetTester tester) async {
      final calls = <String>[];
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                for (final name in ['one', 'two'])
                  TextButton(
                    onPressed: () => showUndoSnack(
                      context,
                      'Removed $name',
                      onUndo: () => calls.add('undo $name'),
                      onExpire: () => calls.add('expire $name'),
                    ),
                    child: Text('Remove $name'),
                  ),
              ],
            ),
          ),
        ),
      );
      return calls;
    }

    testWidgets('says when Undo has run out, and not when it was pressed', (tester) async {
      final calls = await setup(tester);

      await tester.tap(find.text('Remove one'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(calls, ['undo one']);

      await tester.tap(find.text('Remove one'));
      await tester.pumpAndSettle();
      await tester.pump(undoWindow + const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(calls, ['undo one', 'expire one']);
    });

    testWidgets('runs out when the next one takes its place', (tester) async {
      final calls = await setup(tester);

      await tester.tap(find.text('Remove one'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove two'));
      await tester.pumpAndSettle();
      expect(calls, ['expire one']);
    });
  });
}
