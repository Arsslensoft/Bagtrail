import 'package:bagtrail/features/tag_guard/cctv_sheet.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'guard_test_kit.dart';

void main() {
  late GuardFakes fakes;
  late List<MethodCall> platform;

  Future<ProviderContainer> open(WidgetTester tester) async {
    usePhoneSize(tester);
    fakes = GuardFakes();
    platform = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      platform.add(call);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final container = await pumpScreen(
      tester,
      const CctvSheet(tripId: 'trip-1'),
      storage: guardStorage(
        trips: [
          makeTrip(
            change: (t) => t.copyWith(flightNumber: 'TK1883', fromAirportCode: 'IST', toAirportCode: 'FRA'),
          ),
        ],
        luggages: [makeLuggage()],
        record: guardRecordJson(),
      ),
      overrides: fakes.overrides,
    );
    await tester.pumpAndSettle();
    return container;
  }

  List<String> requests(ProviderContainer container) => [
    for (final event in container.read(guardStoreProvider).getGuardRecord('trip-1').events)
      if (event.type == 'cctv-requested') event.data['via']! as String,
  ];

  group('the CCTV letter', () {
    testWidgets('opens an email with the letter, and notes the request only once the traveller says it went', (tester) async {
      final container = await open(tester);
      expect(find.textContaining('Request to preserve CCTV and baggage records: flight TK1883'), findsOneWidget);

      await tester.tap(find.text('Write the email'));
      await tester.pumpAndSettle();

      expect(fakes.links.opened.single, startsWith('mailto:?subject=Request%20to%20preserve%20CCTV'));
      // A draft with nobody to send it to yet is not a request.
      expect(requests(container), isEmpty);
      expect(find.text('Your mail app opened with the letter. Add their addresses and send it there.'), findsOneWidget);

      await tester.tap(find.text('I sent it'));
      await tester.pumpAndSettle();
      expect(requests(container), ['email']);
      expect(find.text('Noted in your record: you asked for the footage to be kept.'), findsOneWidget);
      expect(find.text('I sent it'), findsNothing);
    });

    testWidgets('notes no request when no mail app opened, and says so', (tester) async {
      final container = await open(tester);
      fakes.links.opens = false;

      await tester.tap(find.text('Write the email'));
      await tester.pumpAndSettle();

      expect(fakes.links.opened, hasLength(1));
      expect(requests(container), isEmpty);
      expect(find.text('No mail app opened. Share the letter or copy it instead.'), findsOneWidget);
    });

    testWidgets('notes a share only when the letter went somewhere', (tester) async {
      final container = await open(tester);

      fakes.textSharer.sends = false;
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(requests(container), isEmpty);

      fakes.textSharer.sends = true;
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(fakes.textSharer.shared.last.title, startsWith('Request to preserve CCTV'));
      expect(fakes.textSharer.shared.last.text, startsWith('Dear Sir or Madam,'));
      expect(requests(container), ['share']);
    });

    testWidgets('copies the subject and the letter', (tester) async {
      final container = await open(tester);

      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      final copied = platform.singleWhere((call) => call.method == 'Clipboard.setData').arguments as Map<Object?, Object?>;
      expect(copied['text'], matches(RegExp(r'^Request to preserve CCTV.*\n\nDear Sir or Madam,', dotAll: true)));
      expect(find.text('Copied. Paste it into an email or the airline’s web form.'), findsOneWidget);
      // Copied is not sent.
      expect(requests(container), isEmpty);

      await tester.tap(find.text('I sent it'));
      await tester.pumpAndSettle();
      expect(requests(container), ['copy']);
    });
  });
}
