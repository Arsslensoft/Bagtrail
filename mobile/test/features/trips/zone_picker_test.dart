import 'package:bagtrail/features/trips/zone_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';
import 'helpers.dart';

void main() {
  final at = DateTime.utc(2026, 11, 2, 1, 30);

  test("zoneLabel names the zone's city and its offset then, or the phone's time while its zone isn't known", () {
    expect(zoneLabel('Asia/Tokyo', at), 'Tokyo · UTC+9');
    expect(zoneLabel('America/Argentina/Buenos_Aires', at), 'Buenos Aires · UTC-3');
    expect(zoneLabel(null, at), startsWith("This phone's time · UTC"));
  });

  testWidgets('the picker ticks the zone in use, offers the phone’s first, and resolves to the one picked', (tester) async {
    useTallPhone(tester);
    final picked = <String?>[];
    await pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked.add(await showZonePicker(context, current: 'Asia/Tokyo', at: at, phone: 'Europe/Paris')),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('SUGGESTED'), findsOneWidget);
    expect(find.byKey(const ValueKey('zone-Europe/Paris-suggested')), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'tokyo');
    await tester.pumpAndSettle();
    final tokyo = find.byKey(const ValueKey('zone-Asia/Tokyo'));
    expect(find.descendant(of: tokyo, matching: find.byIcon(Icons.check_rounded)), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'lisbon');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lisbon'));
    await tester.pumpAndSettle();
    expect(picked, ['Europe/Lisbon']);
  });
}
