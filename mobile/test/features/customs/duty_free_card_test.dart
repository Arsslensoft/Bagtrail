import 'package:bagtrail/features/customs/duty_free.dart';
import 'package:bagtrail/features/customs/duty_free_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

Future<void> _pump(WidgetTester tester, Map<String, Object?> allowance, {String? country}) => pumpScreen(
  tester,
  Scaffold(
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [DutyFreeCard(allowance: AllowanceCheck.fromJson(allowance), country: country)],
    ),
  ),
);

void main() {
  group('duty-free allowance', () {
    testWidgets('shows nothing for a domestic trip', (tester) async {
      await _pump(tester, {'status': 'domestic'});
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('says there are no limits within one customs area', (tester) async {
      await _pump(tester, {'status': 'exempt', 'regionName': 'the European Union'});
      expect(find.text('No duty-free limits on this route'), findsOneWidget);
      expect(find.text("You're travelling within the European Union, so there are no duty-free quantity or value limits."), findsOneWidget);
    });

    testWidgets('says when the destination has no verified limits', (tester) async {
      await _pump(tester, {'status': 'unsupported'}, country: 'Lima (LIM, PE)');
      expect(find.text('Duty-free limits not checked'), findsOneWidget);
      expect(find.text("We don't have verified duty-free limits for Lima (LIM, PE) yet. Check its customs website."), findsOneWidget);
    });

    testWidgets('counts the goods bought on the trip against their limit', (tester) async {
      await _pump(tester, {
        'status': 'within',
        'regionName': 'the European Union',
        'goods': {
          'status': 'within',
          'limit': 430,
          'total': 300,
          'currency': 'EUR',
          'counted': ['Watch'],
          'unpriced': ['Scarf'],
          'unconverted': ['Rug'],
          'source': 'eu-goods',
        },
      });
      expect(find.text('Within the duty-free allowance'), findsOneWidget);
      expect(find.text('Limits for the European Union, per person.'), findsOneWidget);
      expect(find.text('€300 of €430'), findsOneWidget);
      expect(find.text('Within'), findsOneWidget);
      expect(find.bySemanticsLabel('Goods allowance used'), findsOneWidget);
      expect(find.text('No price yet, so not counted: Scarf.'), findsOneWidget);
      expect(find.text("Couldn't convert the currency of: Rug."), findsOneWidget);
    });

    for (final (total, limit, currency, shown) in [
      (430.4, 430.0, 'EUR', '€430.40 of €430.00'),
      (429.6, 430.0, 'EUR', '€429.60 of €430.00'),
      (430.0, 430.0, 'EUR', '€430 of €430'),
      (431.0, 430.0, 'EUR', '€431 of €430'),
      (3000.4, 3000.0, 'AED', 'AED 3,000.40 of AED 3,000.00'),
    ]) {
      testWidgets('shows $total against $limit $currency as $shown', (tester) async {
        await _pump(tester, {
          'status': total > limit ? 'over' : 'within',
          'goods': {
            'status': total > limit ? 'over' : 'within',
            'limit': limit,
            'total': total,
            'currency': currency,
            'counted': ['Watch'],
            'unpriced': <String>[],
            'unconverted': <String>[],
            'source': 'eu-goods',
          },
        });
        expect(find.text(shown), findsOneWidget);
      });
    }

    testWidgets('asks for prices before it can count the goods', (tester) async {
      await _pump(tester, {
        'status': 'within',
        'goods': {
          'status': 'nothing_counted',
          'limit': 430,
          'total': 0,
          'currency': 'EUR',
          'counted': <String>[],
          'unpriced': <String>[],
          'unconverted': <String>[],
          'source': 'eu-goods',
        },
      });
      expect(find.text('The limit is €430. Mark the items you bought abroad, with their price, to check it.'), findsOneWidget);
      expect(find.text('Within'), findsNothing);
    });

    testWidgets('lists each part of a shared allowance and what it could not measure', (tester) async {
      await _pump(tester, {
        'status': 'over',
        'groups': [
          {
            'section': 'tobacco',
            'label': 'Tobacco',
            'status': 'over',
            'used': 1.5,
            'lines': [
              {
                'label': 'cigarettes',
                'amount': 300,
                'limit': 200,
                'unit': 'items',
                'items': ['Marlboro'],
              },
              {
                'label': 'cigars',
                'amount': 10,
                'limit': 50,
                'unit': 'items',
                'items': ['Cohiba'],
              },
            ],
            'unmeasured': ['Pipe tobacco'],
            'source': 'tobacco',
          },
          {
            'section': 'alcohol',
            'label': 'Spirits',
            'status': 'over',
            'lines': [
              {
                'label': 'spirits',
                'amount': 1,
                'limit': 0,
                'unit': 'L',
                'items': ['Gin'],
              },
            ],
            'source': 'alcohol',
          },
        ],
        'uncovered': ['Perfume'],
        'assumptions': ['You are an adult.', 'You travel by air.'],
      });
      expect(find.text('Over the duty-free allowance'), findsOneWidget);
      expect(find.text('300 cigarettes · limit 200'), findsOneWidget);
      expect(find.text('10 cigars · limit 50'), findsOneWidget);
      expect(find.text('Marlboro, Cohiba'), findsOneWidget);
      expect(find.text('These share one allowance: the parts add up.'), findsOneWidget);
      expect(
        find.text('Size unknown, so not counted: Pipe tobacco. Add the bottle size, or the tobacco weight, to the item.'),
        findsOneWidget,
      );
      expect(find.text('1 L of 0 L (no duty-free allowance)'), findsOneWidget);
      expect(find.text('No duty-free allowance is listed for: Perfume. Declare them.'), findsOneWidget);
      expect(find.text('Assumes: You are an adult; You travel by air.'), findsOneWidget);
      expect(find.text('Over'), findsNWidgets(2));
    });

    testWidgets('says when a mix of allowances fits none of them', (tester) async {
      await _pump(tester, {
        'status': 'over',
        'groups': [
          {
            'section': 'tobacco',
            'label': 'Tobacco, one of these',
            'status': 'over',
            'exclusive': true,
            'mixed': true,
            'lines': [
              {'label': 'cigarettes', 'amount': 150, 'limit': 200, 'unit': 'items', 'items': <String>[]},
              {'label': 'tobacco', 'amount': 200, 'limit': 250, 'unit': 'g', 'items': <String>[]},
            ],
            'source': 'tobacco',
          },
        ],
      });
      expect(find.text("You can use only one of these allowances, and this mix doesn't fit any single one."), findsOneWidget);
      expect(find.text('These share one allowance: the parts add up.'), findsNothing);
      expect(find.bySemanticsLabel('Tobacco, one of these allowance used'), findsNothing);
    });
  });
}
