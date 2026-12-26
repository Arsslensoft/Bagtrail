import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/features/tag_guard/events.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/tag_guard_card.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'guard_test_kit.dart';

void main() {
  Future<LinkCard> card(WidgetTester tester, {JsonMap? record}) async {
    await pumpScreen(
      tester,
      const Scaffold(body: TagGuardCard(tripId: 'trip-1')),
      storage: guardStorage(
        trips: [makeTrip()],
        luggages: [makeLuggage(id: 'bag-1', name: 'Big suitcase')],
        record: record,
      ),
    );
    return tester.widget<LinkCard>(find.byType(LinkCard));
  }

  final picked = {
    'selected': ['bag-1'],
    'bags': [
      {'luggageId': 'bag-1', 'checked': true, 'photos': <Object?>[]},
    ],
  };
  JsonMap seal([String? sharedAt]) =>
      compactJson({'version': 1, 'sealedAt': guardStamp, 'manifest': '{}', 'sha256': 'cd' * 32, 'sharedAt': sharedAt});

  group('TagGuardCard', () {
    testWidgets('invites the traveller to record their bags at home, then at the desk', (tester) async {
      final link = await card(tester);
      expect(link.title, 'Tag guard');
      expect(link.status, 'Record your checked bags at home, then at the desk');
      expect(link.warn, isFalse);
    });

    testWidgets('counts the bags recorded before the seal', (tester) async {
      final link = await card(tester, record: guardRecordJson(picked));
      expect(link.status, '1 bag recorded, not sealed');
    });

    testWidgets('warns while the seal has not been sent', (tester) async {
      final link = await card(
        tester,
        record: guardRecordJson({
          ...picked,
          'seals': [seal()],
        }),
      );
      expect(link.status, 'Sealed, not sent yet');
      expect(link.warn, isTrue);
    });

    testWidgets('leads on to the desk once sealed at home, without a warning', (tester) async {
      final link = await card(
        tester,
        record: guardRecordJson({
          ...picked,
          'seals': [
            {'version': 1, 'sealedAt': guardStamp, 'manifest': '{"stage":"home"}', 'sha256': 'cd' * 32},
          ],
        }),
      );
      expect(link.status, 'Sealed at home · the desk is next');
      expect(link.warn, isFalse);
    });

    testWidgets('says the record is sealed and sent', (tester) async {
      final link = await card(
        tester,
        record: guardRecordJson({
          ...picked,
          'seals': [seal(guardStamp)],
        }),
      );
      expect(link.status, 'Sealed and sent · 1 bag');
      expect(link.warn, isFalse);
    });

    testWidgets('asks to send it again once a carousel check follows', (tester) async {
      final link = await card(
        tester,
        record: guardRecordJson({
          ...picked,
          'seals': [seal(guardStamp)],
          'arrivals': [
            {'at': guardStamp, 'outcome': 'match', 'luggageId': 'bag-1'},
          ],
          'events': [
            for (final event in appendEvent(
              appendEvent(const [], GuardEventType.shared, const {'version': 1, 'via': 'share-sheet'}, guardStamp),
              GuardEventType.arrival,
              const {'outcome': 'match'},
              guardStamp,
            ))
              event.toJson(),
          ],
        }),
      );
      expect(link.status, 'Checked at the carousel · send it again');
      expect(link.warn, isTrue);
    });
  });
}
