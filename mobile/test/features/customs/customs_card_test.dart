import 'dart:convert';

import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/customs/checklist.dart';
import 'package:bagtrail/features/customs/customs_flow.dart';
import 'package:bagtrail/features/customs/customs_sheet.dart';
import 'package:bagtrail/features/customs/duty_free_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import 'customs_harness.dart';

Finder _inSheet(String text) => find.descendant(of: find.byType(CustomsSheet), matching: find.text(text));

Uri? _linkOf(WidgetTester tester, Finder finder) => tester.getSemantics(finder).getSemanticsData().linkUrl;

/// High-severity advice about the honey, titled [title].
Map<String, Object?> _honeyAdvice(String title, {String? topic = 'biosecurity'}) => {
  'severity': 'high',
  'title': title,
  'action': 'Tick yes for food on the incoming passenger card.',
  'rationale': 'Australia checks all food at the border.',
  'relatedItems': ['Manuka honey'],
  'sources': ['abf-food'],
  'topic': ?topic,
};

const _foodPage = {
  'id': 'abf-food',
  'title': 'Food you must declare',
  'url': 'https://www.abf.gov.au/entering-and-leaving-australia/can-you-bring-it-in/food',
};

void main() {
  final packed = [
    makeLuggage(products: [wine, honey]),
  ];

  group('customs check', () {
    testWidgets('shows the allowance, the advice and the official pages', (tester) async {
      await pumpCustomsCard(tester, storage: seedTrips(luggages: packed));

      await tester.tap(find.text('Run customs check'));
      await settleCheck(tester);

      expect(_inSheet('Checked on this phone'), findsOneWidget);
      expect(find.descendant(of: find.byType(CustomsSheet), matching: find.byType(DutyFreeCard)), findsOneWidget);
      // Four bottles are 3 L, over Australia's 2.25 L.
      expect(_inSheet('Declare all food, plant and animal items'), findsOneWidget);
      expect(_inSheet('Over a limit, duty applies to everything of that type'), findsOneWidget);
      await tester.ensureVisible(_inSheet('Official sources'));
    });

    testWidgets('shows why an action matters and opens its official page', (tester) async {
      final opened = <Uri>[];
      await pumpCustomsCard(
        tester,
        storage: seedTrips(
          luggages: packed,
          more: storedCheck(sydneyTrip, packed, recommendations: [_honeyAdvice('Declare the honey')], sources: [_foodPage]),
        ),
        opened: opened,
      );

      await tester.tap(find.text('Review 1 action'));
      await tester.pumpAndSettle();
      expect(_inSheet('Australia checks all food at the border.'), findsNothing);
      await tapVisible(tester, _inSheet('Why?'));
      await tester.pumpAndSettle();

      expect(_inSheet('Australia checks all food at the border.'), findsOneWidget);
      final cited = find.bySemanticsLabel('Food you must declare · abf.gov.au');
      expect(cited, findsNWidgets(2));
      await tapVisible(tester, cited.first);
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse(_foodPage['url']!)]);
    });

    testWidgets('opens only web pages over https from a stored check', (tester) async {
      // A trip file or a backup made by someone else can hold any address.
      final opened = <Uri>[];
      await pumpCustomsCard(
        tester,
        storage: seedTrips(
          luggages: packed,
          more: storedCheck(
            sydneyTrip,
            packed,
            recommendations: [_honeyAdvice('Declare the honey')],
            sources: [
              {..._foodPage, 'url': 'bagtrail-evil://open?x=1'},
            ],
            agencyUrl: 'tel:+61212345678',
          ),
        ),
        opened: opened,
      );

      await tester.tap(find.text('Review 1 action'));
      await tester.pumpAndSettle();

      // The agency shows as its name alone.
      expect(_inSheet('Australian Border Force (ABF)'), findsOneWidget);
      expect(_linkOf(tester, find.bySemanticsLabel('Australian Border Force (ABF)')), isNull);
      await tester.ensureVisible(_inSheet('Official sources'));
      await tester.pumpAndSettle();
      final source = find.bySemanticsLabel(RegExp('^Food you must declare'));
      expect(_linkOf(tester, source), isNull);

      await tester.tap(source);
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(find.text("Couldn't open the page."), findsOneWidget);
    });

    testWidgets('ticks two actions with the same topic, severity and items separately', (tester) async {
      final container = await pumpCustomsCard(
        tester,
        storage: seedTrips(
          luggages: packed,
          more: storedCheck(
            sydneyTrip,
            packed,
            recommendations: [_honeyAdvice('Declare the honey'), _honeyAdvice('Keep the honey sealed')],
          ),
        ),
      );
      await tester.tap(find.text('Review 2 actions'));
      await tester.pumpAndSettle();

      await tapVisible(tester, find.bySemanticsLabel('Mark as done: Keep the honey sealed'));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Mark as done: Declare the honey'), findsOneWidget);
      expect(find.bySemanticsLabel('Mark as not done: Keep the honey sealed'), findsOneWidget);
      expect(find.text('1/2 done'), findsOneWidget);
      expect(container.read(customsChecklistStoreProvider).getCustomsChecklist('trip-1'), {'topic:biosecurity|high|Manuka honey#2': true});
    });

    testWidgets('keeps the ticks of a check stored before topics', (tester) async {
      final container = await pumpCustomsCard(
        tester,
        storage: seedTrips(
          luggages: packed,
          more: {
            ...storedCheck(sydneyTrip, packed, recommendations: [_honeyAdvice('Declare the honey', topic: null)]),
            StorageKeys.customsChecklist: jsonEncode({
              'trip-1': {'Declare the honey': true},
            }),
          },
        ),
      );
      expect(container.read(cachedCustomsAnalysisProvider('trip-1'))?.recommendations.single.topic, isNull);

      await tester.tap(find.text('Review 1 action'));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Mark as not done: Declare the honey'), findsOneWidget);
      expect(find.text('1/1 done'), findsOneWidget);
    });
  });

  // The customs cases of the Capacitor app's TripDetailPage.test.tsx.
  group('customs check on the trip page', () {
    final sydney = makeTrip(
      id: 'trip-1',
      name: 'Sydney trip',
      change: (t) => t.copyWith(toAirportCode: 'SYD'),
    );

    testWidgets('starts with no bags and nothing to check', (tester) async {
      await pumpCustomsCard(tester, storage: seedTrips(trips: [sydney]));

      expect(tester.getSemantics(find.bySemanticsLabel('Add a bag to check customs')), isSemantics(isButton: true, isEnabled: false));
      await tester.tap(find.text('Add a bag to check customs'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomsSheet), findsNothing);
    });

    testWidgets('shows customs actions for the packed items, and reuses them until the bags change', (tester) async {
      final bag = makeLuggage(
        products: [
          makeProduct(name: 'Vodka'),
          makeProduct(id: 'p2', name: 'Dark chocolate'),
        ],
      );
      final container = await pumpCustomsCard(
        tester,
        storage: seedTrips(trips: [sydney], luggages: [bag]),
      );

      await tester.tap(find.text('Run customs check'));
      await settleCheck(tester);
      expect(_inSheet('Sydney (SYD, AU)'), findsOneWidget);
      expect(_inSheet('Checked on this phone'), findsOneWidget);
      expect(_inSheet('Check duty-free alcohol and tobacco limits'), findsOneWidget);
      expect(_inSheet('Declare all food, plant and animal items'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Go back'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomsSheet), findsNothing);
      await tester.tap(find.textContaining(RegExp(r'^Review \d+ actions?$')));
      await tester.pumpAndSettle();

      expect(_inSheet('Check duty-free alcohol and tobacco limits'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Go back'));
      await tester.pumpAndSettle();
      container.read(tripsRepositoryProvider).addProduct('bag-1', makeProduct(id: 'p3', name: 'Socks'));
      await tester.pumpAndSettle();
      expect(find.text('Run customs check'), findsOneWidget);
    });

    testWidgets('shows where the trip arrives and the customs tags of its items', (tester) async {
      final bag = makeLuggage(
        products: [
          makeProduct(name: 'Vodka'),
          makeProduct(id: 'p2', name: 'Dark chocolate'),
        ],
      );
      await pumpCustomsCard(
        tester,
        storage: seedTrips(trips: [sydney], luggages: [bag]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Arriving in Sydney'), findsOneWidget);
      final chips = tester.widgetList<Text>(find.textContaining(' · ')).map((t) => t.data).toList();
      expect(chips, ['2 · Declare', '1 · Strict Quarantine', '1 · Duty Limit', '1 · Biosecurity']);
    });

    testWidgets('asks for a destination when the trip has none', (tester) async {
      await pumpCustomsCard(tester, storage: seedTrips(trips: [makeTrip()]));
      await tester.pumpAndSettle();
      expect(find.text('Add a destination for local rules'), findsOneWidget);
    });

    testWidgets('ticks actions off and keeps them for the trip when it runs again', (tester) async {
      final bag = makeLuggage(products: [makeProduct(name: 'Vodka')]);
      final container = await pumpCustomsCard(
        tester,
        storage: seedTrips(trips: [sydney], luggages: [bag]),
      );

      await tester.tap(find.text('Run customs check'));
      await settleCheck(tester);
      final total = RegExp(r'^0/(\d+) done$').firstMatch(tester.widget<Text>(find.textContaining(RegExp(r'^0/\d+ done$'))).data!)![1];
      final tick = find.bySemanticsLabel('Mark as done: Check duty-free alcohol and tobacco limits');
      await tapVisible(tester, tick);
      await tester.pumpAndSettle();

      expect(find.text('1/$total done'), findsOneWidget);
      expect(find.bySemanticsLabel('Mark as not done: Check duty-free alcohol and tobacco limits'), findsOneWidget);
      expect(container.read(customsChecklistStoreProvider).getCustomsChecklist('trip-1'), {'topic:alcohol|medium|Vodka': true});

      await tapVisible(tester, find.text('Run again'));
      await settleCheck(tester);
      expect(find.text('1/$total done'), findsOneWidget);
      expect(find.bySemanticsLabel('Mark as not done: Check duty-free alcohol and tobacco limits'), findsOneWidget);
    });

    testWidgets('ticks the item names past while it analyses', (tester) async {
      await pumpCustomsCard(tester, storage: seedTrips(luggages: packed));

      await tester.pumpAndSettle();
      await tester.tap(find.text('Run customs check'));
      // The sheet's first frame is offstage, while heroes measure.
      await tester.pump();
      await tester.pump();
      expect(_inSheet('Reviewing 5 items'), findsOneWidget);
      expect(_inSheet('Checking Penfolds Shiraz 750ml…'), findsOneWidget);
      expect(_inSheet('Destination rules · Sydney (SYD)'), findsOneWidget);
      expect(_inSheet('Inventory · 1 bag, 5 items'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 190));
      expect(_inSheet('Checking Manuka honey…'), findsOneWidget);

      await settleCheck(tester);
      expect(_inSheet('Checked on this phone'), findsOneWidget);
    });
  });
}
