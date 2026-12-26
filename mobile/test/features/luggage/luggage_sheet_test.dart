import 'package:bagtrail/core/time.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/luggage/luggage_sheet.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../trips/helpers.dart';

String _colorOf(String label) => luggageColors.firstWhere((c) => c.label == label).hex;

/// A page with a button that opens the bag sheet, keeping what it resolves to.
class _Host extends StatelessWidget {
  const _Host({required this.results, this.existing});

  final List<Luggage?> results;
  final Luggage? existing;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () async => results.add(await showLuggageSheet(context, tripId: 'trip-1', existing: existing)),
          child: const Text('Open'),
        ),
      ),
    ),
  );
}

void main() {
  late List<Luggage?> results;

  setUp(() => results = []);

  Future<TripsRepository> setup(WidgetTester tester, {Luggage? existing}) async {
    useTallPhone(tester);
    final container = await pumpScreen(
      tester,
      _Host(results: results, existing: existing),
      storage: seededStorage(trips: [makeTrip()], luggages: [?existing]),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return container.read(tripsRepositoryProvider);
  }

  group('bag sheet', () {
    testWidgets('requires a name, and clears the error once one is typed', (tester) async {
      final trips = await setup(tester);

      await tester.tap(find.text('Create'));
      await tester.pump();
      expect(find.text('Name is required'), findsOneWidget);
      expect(trips.luggages(), isEmpty);

      await tester.enterText(fieldOf('Name'), 'Carry-on');
      await tester.pump();
      expect(find.text('Name is required'), findsNothing);
    });

    testWidgets('treats a name of only spaces as missing', (tester) async {
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Name'), '   ');
      await tester.tap(find.text('Create'));
      await tester.pump();

      expect(trips.luggages(), isEmpty);
      expect(find.byType(LuggageSheet), findsOneWidget);
    });

    testWidgets('creates a bag with trimmed fields and the default colour', (tester) async {
      final trips = await setup(tester);

      expect(find.text('New bag'), findsOneWidget);
      expect(find.text('A suitcase, backpack or tote you pack for this trip'), findsOneWidget);
      await tester.enterText(fieldOf('Name'), '  Carry-on  ');
      await tester.enterText(fieldOf('Description (optional)'), '   ');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      final bag = trips.luggages().single;
      expect(bag.toJson(), {
        'id': bag.id,
        'tripId': 'trip-1',
        'name': 'Carry-on',
        'color': luggageColors[0].hex,
        'createdAt': isoString(testNow),
        'updatedAt': isoString(testNow),
        'products': <Object?>[],
      });
      expect(find.byType(LuggageSheet), findsNothing);
      expect(results.single?.id, bag.id);
    });

    testWidgets('saves the picked colour, and the bag takes it on', (tester) async {
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Name'), 'Backpack');
      await tester.tap(find.bySemanticsLabel('Amber'));
      await tester.pump();
      expect(tester.widget<BagGlyph>(find.byType(BagGlyph)).color, hexColor(_colorOf('Amber')));
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      expect(trips.luggages().single.color, _colorOf('Amber'));
    });

    testWidgets('edits an existing bag, starting from its values', (tester) async {
      final bag = makeLuggage(
        name: 'Carry-on',
        color: '#EC4899',
        change: (l) => l.copyWith(description: 'Cabin'),
      );
      final trips = await setup(tester, existing: bag);

      expect(find.text('Edit bag'), findsOneWidget);
      expect(textOf(tester, 'Name'), 'Carry-on');

      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      final saved = trips.luggages().single;
      expect((saved.name, saved.description, saved.color), ('Carry-on', 'Cabin', '#EC4899'));
      expect(saved.updatedAt, isoString(testNow));
    });

    testWidgets('cancels without saving', (tester) async {
      final trips = await setup(tester);

      await tester.enterText(fieldOf('Name'), 'Carry-on');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(trips.luggages(), isEmpty);
      expect(results, [null]);
    });
  });
}
