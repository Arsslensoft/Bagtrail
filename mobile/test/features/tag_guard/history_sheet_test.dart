import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/features/tag_guard/history_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'guard_test_kit.dart';

void main() {
  Future<void> open(WidgetTester tester, JsonMap record) async {
    usePhoneSize(tester, height: 1400);
    await pumpScreen(
      tester,
      const HistorySheet(tripId: 'trip-1'),
      storage: guardStorage(trips: [makeTrip()], luggages: [makeLuggage()], record: record),
    );
    await tester.pumpAndSettle();
  }

  group('the history sheet', () {
    testWidgets('says when nothing is sealed or changed yet', (tester) async {
      await open(tester, guardRecordJson());

      expect(find.text('Not sealed yet.'), findsOneWidget);
      expect(find.text('No changes yet.'), findsOneWidget);
      expect(find.text('Chain intact'), findsNothing);
    });

    testWidgets('lists the seals newest first, the replaced one marked so', (tester) async {
      await open(
        tester,
        guardRecordJson({
          'seals': [
            {'version': 1, 'sealedAt': guardStamp, 'manifest': '{}', 'sha256': 'ab' * 32, 'supersededAt': guardStamp},
            {
              'version': 2,
              'sealedAt': guardStamp,
              'manifest': '{}',
              'sha256': 'cd' * 32,
              'phoneSignature': phoneSignature.toJson(),
              'supersededAt': guardStamp,
            },
            {'version': 3, 'sealedAt': guardStamp, 'manifest': '{}', 'sha256': 'ef' * 32, 'phoneSignature': phoneSignature.toJson()},
          ],
          'events': sealedChain(),
        }),
      );

      expect(tester.getTopLeft(find.text('Version 2')).dy, lessThan(tester.getTopLeft(find.text('Version 1')).dy));
      expect(find.text('Current'), findsOneWidget);
      expect(find.text('Replaced'), findsNWidgets(2));
      expect(find.textContaining('· not signed'), findsOneWidget);
      expect(find.textContaining('· signed'), findsNWidgets(2));
      expect(find.text('cdcd cdcd cdcd cdcd'), findsOneWidget);
      expect(find.text('Chain intact'), findsOneWidget);
    });

    testWidgets('shows where the chain breaks when an event was changed', (tester) async {
      final events = sealedChain();
      events[1] = {
        ...events[1],
        'data': <String, Object?>{'version': 9},
      };
      await open(tester, guardRecordJson({'events': events}));

      expect(find.text('Broken at 2'), findsOneWidget);
      expect(find.text('Sealed'), findsOneWidget);
      expect(find.text('Picked bags'), findsOneWidget);
    });
  });
}
