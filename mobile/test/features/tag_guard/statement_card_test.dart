import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/core/time.dart';
import 'package:bagtrail/features/tag_guard/i18n.dart';
import 'package:bagtrail/features/tag_guard/statement_card.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'guard_test_kit.dart';

void main() {
  Future<void> open(WidgetTester tester, Lang lang, {Trip Function(Trip trip)? change, String? phone, JsonMap seal = const {}}) async {
    usePhoneSize(tester, height: 2400);
    await pumpScreen(
      tester,
      StatementCard(tripId: 'trip-1', lang: lang),
      overrides: [if (phone != null) phoneIn(phone)],
      storage: guardStorage(
        trips: [
          makeTrip(
            // Late in the evening by the phone's clock, which is already the next day in UTC west of Greenwich.
            change: (t) {
              final trip = t.copyWith(
                flightNumber: 'TK1883',
                fromAirportCode: 'ist',
                departureAt: isoString(DateTime(2026, 10, 15, 23, 40)),
              );
              return change == null ? trip : change(trip);
            },
          ),
        ],
        luggages: [makeLuggage(id: 'bag-1', name: 'Big suitcase')],
        record: guardRecordJson({
          'selected': ['bag-1'],
          'bags': [
            {
              'luggageId': 'bag-1',
              'checked': true,
              'tagNumber': '0220123456',
              'weightKg': 23,
              'photos': [photoJson('p1')],
            },
          ],
          'seals': [
            {'version': 1, 'sealedAt': guardStamp, 'manifest': '{}', 'sha256': 'cd' * 32, ...seal},
          ],
        }),
        settings: {
          'contact': {'name': 'Maria Silva'},
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  group('the statement card', () {
    testWidgets('speaks the local language first, with the English under it', (tester) async {
      await open(tester, Lang.de);

      final de = emergencyStrings(Lang.de);
      final en = emergencyStrings(Lang.en);
      expect(find.text(de.title), findsOneWidget);
      expect(find.text('ENGLISH'), findsOneWidget);
      expect(find.text(en.title), findsOneWidget);
      expect(find.text(en.recorded(time: '2026-10-13 08:00')), findsOneWidget);
      // A contact in the settings is not a copy handed over.
      expect(find.text(en.copySentTo(name: 'Maria Silva')), findsNothing);
      expect(find.textContaining('Maria'), findsNothing);
      expect(find.text(en.cctv(flight: 'TK1883', date: '2026-10-15', airport: 'IST')), findsOneWidget);
      // The tag number never breaks across lines; the weight reads as JavaScript wrote it.
      expect(find.textContaining('0 220 123456'), findsNWidgets(2));
      expect(find.textContaining('${en.weight} 23 kg'), findsOneWidget);
    });

    testWidgets('says only what the record proves: the phone clock, and a copy only once it was sent', (tester) async {
      await open(
        tester,
        Lang.en,
        seal: {'sharedAt': '2026-10-13T08:20:00Z', 'sentTo': 'Maria Silva', 'phoneSignature': phoneSignature.toJson()},
      );

      final en = emergencyStrings(Lang.en);
      expect(find.text(en.recorded(time: '2026-10-13 08:00')), findsOneWidget);
      expect(find.text(en.copySentTo(name: 'Maria Silva')), findsOneWidget);
      expect(find.textContaining('At check-in'), findsNothing);
      expect(find.textContaining('cannot have been changed'), findsNothing);
      expect(find.textContaining("by my phone's clock"), findsOneWidget);
    });

    testWidgets('dates the flight on the clock of the airport it leaves from, wherever the phone is', (tester) async {
      // 23:40 in Istanbul on the 15th, already the 16th in Tokyo.
      await open(
        tester,
        Lang.en,
        phone: 'Asia/Tokyo',
        change: (t) => t.copyWith(departureAt: '2026-10-15T20:40:00.000Z', departureZone: 'Europe/Istanbul'),
      );

      expect(find.text(emergencyStrings(Lang.en).cctv(flight: 'TK1883', date: '2026-10-15', airport: 'IST')), findsOneWidget);
    });

    testWidgets('reads Arabic right to left, and switches language on a tap', (tester) async {
      await open(tester, Lang.ar);

      final title = find.text(emergencyStrings(Lang.ar).title);
      expect(Directionality.of(tester.element(title)), TextDirection.rtl);
      expect(Directionality.of(tester.element(find.text(emergencyStrings(Lang.en).title))), TextDirection.ltr);

      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      expect(title, findsNothing);
      expect(find.text('ENGLISH'), findsNothing);
      expect(find.text(emergencyStrings(Lang.en).title), findsOneWidget);
    });
  });
}
