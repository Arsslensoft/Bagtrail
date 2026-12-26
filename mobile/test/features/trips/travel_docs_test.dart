import 'package:bagtrail/features/trips/travel_docs.dart';
import 'package:bagtrail/utils/baggage_tag.dart';
import 'package:bagtrail/utils/boarding_pass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'helpers.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget child, {List<Uri>? opened}) async {
    useTallPhone(tester);
    await pumpScreen(
      tester,
      Scaffold(
        body: ListView(padding: const EdgeInsets.all(20), children: [child]),
      ),
      overrides: [externalUrlOpenerProvider.overrideWithValue((url) async => opened?.add(url))],
    );
    await tester.pumpAndSettle();
  }

  group('LuggageTag', () {
    testWidgets('prints the airline, the destination and the grouped tag number', (tester) async {
      await show(
        tester,
        LuggageTag(
          info: parseBaggageTag('0057123456')!,
          destinationCode: 'LIS',
          destinationName: 'Lisbon',
          flightNumber: 'TP1351',
          dateLabel: 'Sat 17 Oct',
        ),
      );

      expect(find.text('KLM ROYAL DUTCH AIRLINES'), findsOneWidget);
      expect(find.text('TP1351 · SAT 17 OCT'), findsOneWidget);
      expect(find.text('LIS'), findsOneWidget);
      expect(find.text('LISBON'), findsOneWidget);
      expect(find.text(formatBaggageTag('0057123456')), findsOneWidget);
    });

    testWidgets('says when the airline or the destination is not known', (tester) async {
      await show(tester, LuggageTag(info: parseBaggageTag('0999123456')!));

      expect(find.text('AIRLINE 999'), findsOneWidget);
      expect(find.text('— — —'), findsOneWidget);
      expect(find.text('DESTINATION NOT SET'), findsOneWidget);
    });
  });

  group('TagBreakdown', () {
    testWidgets('explains each part of the number', (tester) async {
      final info = parseBaggageTag('0057123456')!;
      await show(tester, TagBreakdown(info: info));

      expect(find.text('Tag type'), findsOneWidget);
      expect(find.text('Airline'), findsOneWidget);
      expect(find.text('Serial'), findsOneWidget);
      expect(find.textContaining('KLM Royal Dutch Airlines', findRichText: true), findsOneWidget);
      expect(find.textContaining('123456', findRichText: true), findsOneWidget);
    });

    testWidgets('says when the airline is unknown', (tester) async {
      await show(tester, TagBreakdown(info: parseBaggageTag('0999123456')!));

      expect(find.textContaining('Unknown airline', findRichText: true), findsOneWidget);
    });
  });

  group('BoardingPassTicket', () {
    testWidgets('lays the pass out like the paper one, and tracks the flight', (tester) async {
      final opened = <Uri>[];
      await show(tester, BoardingPassTicket(bp: parseBoardingPass(iataSampleBoardingPass)!), opened: opened);

      expect(find.text('DESMARAIS / LUC'), findsOneWidget);
      expect(find.text('YUL'), findsOneWidget);
      expect(find.text('FRA'), findsOneWidget);
      expect(find.text('AC834'), findsOneWidget);
      // Day 226 of 2026, the year nearest the test's clock; the sealed date reads it in 2000, as Aug 13.
      expect(find.text('Aug 14'), findsOneWidget);
      expect(find.text('1A'), findsOneWidget);
      expect(find.text('ABC123'), findsOneWidget);

      await tester.tap(find.text('Track on FlightAware'));
      await tester.pump();

      expect(opened, [Uri.parse('https://flightaware.com/live/flight/AC834')]);
    });
  });
}
