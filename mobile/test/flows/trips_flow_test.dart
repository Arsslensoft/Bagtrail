import 'dart:convert';

import 'package:bagtrail/features/trips/trip_detail_page.dart';
import 'package:bagtrail/features/trips/trip_sheet.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_media_picker.dart';
import '../features/trips/helpers.dart';
import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

/// The flows of `app/e2e/trips.spec.ts`, through the real router.
void main() {
  group('with no trips', () {
    testWidgets('creates a trip and keeps it after a restart', (tester) async {
      useTallPhone(tester);
      use24HourClock(tester);
      final storage = memoryStorage();
      await pumpApp(tester, storage: storage);
      await tester.pumpAndSettle();
      expect(find.text('No trips yet'), findsOneWidget);

      await tester.tap(find.text('Create trip'));
      await tester.pumpAndSettle();
      expect(find.text('New trip'), findsOneWidget);
      await tester.enterText(fieldOf('Trip name'), 'Paris, autumn');
      await tester.enterText(fieldOf('From'), 'tun');
      await tester.enterText(fieldOf('To'), 'cdg');
      await tester.pumpAndSettle();
      expect(find.text('Tunis'), findsOneWidget);
      expect(find.text('Paris'), findsOneWidget);
      // A month from now: 14 November, at half past nine.
      await pickDateTime(tester, 'Departure', months: 1, day: 14, hour: 9, minute: 30);
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(find.byType(TripSheet), findsNothing);

      expect(find.text('NEXT DEPARTURE'), findsOneWidget);
      expect(find.text('Paris, autumn'), findsOneWidget);

      // The app starts again, reading the same records. The old one goes
      // first, so the new one's provider scope starts afresh.
      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester, storage: storage);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paris, autumn'));
      await tester.pumpAndSettle();

      expect(find.byType(TripDetailPage), findsOneWidget);
      expect(find.text('Paris, autumn'), findsOneWidget);
      expect(find.text('Departs in '), findsOneWidget);
    });

    testWidgets('will not create a trip without a name', (tester) async {
      useTallPhone(tester);
      await pumpApp(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create trip'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create'));
      await tester.pump();

      expect(find.text('Name is required'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('No trips yet'), findsOneWidget);
    });
  });

  group('with a packed trip', () {
    testWidgets('exports the trip to a file, deletes it, and imports it back', (tester) async {
      useTallPhone(tester);
      final sharer = FakeSharer();
      final picker = FakeMediaPicker();
      await pumpApp(
        tester,
        storage: seededStorage(
          trips: [makeTrip(id: 'trip-1', name: 'Summer in Lisbon')],
          luggages: [
            makeLuggage(id: 'bag-1', tripId: 'trip-1', name: 'Carry-on', products: [makeProduct(quantity: 2)]),
          ],
        ),
        overrides: [sharer.asOverride, picker.asOverride],
      );
      await tester.pumpAndSettle();
      expect(find.text('1 upcoming · 1 bag · 2 items'), findsOneWidget);

      await tapRowAction(tester, 'Summer in Lisbon', 'Export JSON');
      final exported = sharer.saved.single;
      expect(exported.fileName, matches(RegExp(r'^Summer_in_Lisbon_\d{4}-\d{2}-\d{2}\.json$')));

      await tapRowAction(tester, 'Summer in Lisbon', 'Delete');
      await tester.tap(inSheet('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('No trips yet'), findsOneWidget);

      picker.queueFile(exported.fileName, utf8.encode(exported.json));
      await tester.tap(find.text('Import a trip file'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Imported trip "Summer in Lisbon"'), findsOneWidget);
      expect(find.text('1 upcoming · 1 bag · 2 items'), findsOneWidget);
      await tester.tap(find.text('Summer in Lisbon'));
      await tester.pumpAndSettle();
      expect(find.text('Carry-on'), findsOneWidget);
    });
  });
}
