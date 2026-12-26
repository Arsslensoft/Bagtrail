import 'dart:convert';

import 'package:bagtrail/features/scan/scanner_source.dart';
import 'package:bagtrail/features/tag_guard/i18n.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/router.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_camera.dart';
import '../../fakes/fake_scanner.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'guard_test_kit.dart';

const _tag = '0220123456';

void main() {
  late GuardFakes fakes;
  late FakeScanner scanner;

  Future<ProviderContainer> open(WidgetTester tester) async {
    usePhoneSize(tester);
    fakes = GuardFakes();
    scanner = FakeScanner();
    final (container, _) = await pumpApp(
      tester,
      location: Routes.arrival('trip-1'),
      storage: guardStorage(
        trips: [
          makeTrip(
            change: (t) => t.copyWith(flightNumber: 'TK1883', fromAirportCode: 'GRU', toAirportCode: 'FRA'),
          ),
        ],
        luggages: [makeLuggage(id: 'bag-1', name: 'Big suitcase')],
        record: guardRecordJson({
          'selected': ['bag-1'],
          'bags': [
            {
              'luggageId': 'bag-1',
              'checked': true,
              'tagNumber': _tag,
              'weightKg': 23.4,
              'marks': 'Yellow ribbon',
              'closure': {'kind': 'zip-tie', 'number': 'A123'},
              'photos': [photoJson('p1')],
            },
          ],
          'seals': [
            {'version': 1, 'sealedAt': guardStamp, 'manifest': '{}', 'sha256': 'cd' * 32},
          ],
          'updatedAt': guardStamp,
        }),
      ),
      overrides: [...fakes.overrides, FakeCamera().asOverride, ...scanner.overrides],
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> scanTag(WidgetTester tester, [String tag = _tag]) async {
    await tapText(tester, "Scan a bag's tag");
    await scanner.emitScan(tester, tag, format: ScanFormat.itf);
    await tester.pumpAndSettle();
  }

  AppButton button(WidgetTester tester, String label) => tester.widget<AppButton>(find.widgetWithText(AppButton, label));

  List<ArrivalCheck> arrivals(ProviderContainer container) => container.read(guardStoreProvider).getGuardRecord('trip-1').arrivals;

  group('at the carousel', () {
    testWidgets('compares the bag with its recorded photos, notes the seal and weight with no camera, and signs the checks', (
      tester,
    ) async {
      final container = await open(tester);

      await scanTag(tester);
      expect(find.text('This is the tag for Big suitcase'), findsOneWidget);
      expect(find.text('Yellow ribbon'), findsOneWidget);
      expect(find.text('23.4 kg at check-in'), findsOneWidget);
      await tapText(tester, "Yes, it's mine");

      // No camera at the carousel.
      expect(find.textContaining('Photo of'), findsNothing);
      await tapText(tester, 'Unbroken');
      expect(find.text('Does it still read no. A123?'), findsOneWidget);
      await tapText(tester, 'Yes');
      await tester.enterText(fieldLabelled('Weight now in kilograms'), '23.6');
      await tapText(tester, 'Collected');

      expect(find.text('Big suitcase collected'), findsOneWidget);
      final check = arrivals(container).single;
      expect(check.outcome, ArrivalOutcome.match);
      expect(check.luggageId, 'bag-1');
      expect(check.scannedTag, _tag);
      expect(check.weightKg, 23.6);
      expect(check.weightFrom, ValueFrom.typed);
      expect(check.closureIntact, isTrue);
      expect(check.closureState, ClosureState.intact);
      expect(check.closureNumberMatches, isTrue);
      expect(check.tagFrom, ValueFrom.scan);
      expect(check.photos, isNull);
      expect(container.read(guardStoreProvider).getGuardRecord('trip-1').arrivalSeal?.signature, isNotNull);
    });

    testWidgets('warns when the weight changed, and reports a broken seal as tampering', (tester) async {
      final container = await open(tester);

      await scanTag(tester);
      await tapText(tester, "Yes, it's mine");
      await tester.enterText(fieldLabelled('Weight now in kilograms'), '26.1');
      await tester.pumpAndSettle();
      expect(find.textContaining("That's 2.7 kg more than at check-in"), findsOneWidget);
      await tapText(tester, 'Broken');
      expect(find.textContaining("Don't open the bag"), findsOneWidget);
      await tapText(tester, 'Report it');

      expect(find.text('Your bag may have been opened'), findsOneWidget);
      final check = arrivals(container).single;
      expect(check.outcome, ArrivalOutcome.tampered);
      expect(check.weightKg, 26.1);
      expect(check.closureIntact, isFalse);
      expect(check.closureState, ClosureState.broken);

      await tapText(tester, 'Show the statement card');
      // The trip lands in Frankfurt, so the card opens in German, with the English under it.
      expect(find.text(emergencyStrings(Lang.de).title), findsOneWidget);
      await reveal(tester, find.text('ENGLISH'));
      expect(find.text('ENGLISH'), findsOneWidget);
      await reveal(tester, find.textContaining('I ask to speak to a lawyer'));
      expect(find.textContaining('I ask to speak to a lawyer'), findsOneWidget);
    });

    testWidgets("raises the alarm when the traveller's tag is on someone else's bag", (tester) async {
      await open(tester);

      await scanTag(tester);
      await tapText(tester, "No, it isn't");

      expect(find.text("Your tag is on a bag that isn't yours"), findsOneWidget);
      expect(find.textContaining('Property Irregularity Report'), findsOneWidget);
      await tapText(tester, 'Ask for the CCTV to be kept');
      expect(find.textContaining('On arrival at FRA'), findsOneWidget);
    });

    testWidgets('reports a seal with another number as tampering', (tester) async {
      final container = await open(tester);

      await scanTag(tester);
      await tapText(tester, "Yes, it's mine");
      expect(button(tester, 'Report it').onPressed, isNull);
      await tapText(tester, 'Unbroken');
      await tapText(tester, 'No, another number');
      expect(find.textContaining("Don't open the bag"), findsOneWidget);
      await tapText(tester, 'Report it');

      final check = arrivals(container).single;
      expect(check.outcome, ArrivalOutcome.tampered);
      expect((check.closureState, check.closureNumberMatches), (ClosureState.intact, false));
    });

    testWidgets('takes a tag number typed off the tag', (tester) async {
      final container = await open(tester);

      await tapText(tester, 'Type it');
      expect(button(tester, 'Check this tag').onPressed, isNull);
      await tester.enterText(fieldLabelled('Tag number'), '0220123456');
      await tester.pumpAndSettle();
      await tapText(tester, 'Check this tag');
      expect(find.text('This is the tag for Big suitcase'), findsOneWidget);
      await tapText(tester, "Yes, it's mine");
      await tapText(tester, 'Missing');
      await tapText(tester, 'Report it');

      final check = arrivals(container).single;
      expect((check.outcome, check.tagFrom, check.closureState), (ArrivalOutcome.tampered, ValueFrom.typed, ClosureState.missing));
    });

    testWidgets('says so when a scanned tag is not one of theirs', (tester) async {
      final container = await open(tester);

      await scanTag(tester, '0220999999');

      expect(find.textContaining("0 220 999999 isn't one of your tags"), findsOneWidget);
      await tapText(tester, 'Ask for the CCTV');
      expect(find.textContaining('preserve CCTV footage'), findsOneWidget);
      final check = arrivals(container).single;
      expect(check.outcome, ArrivalOutcome.notYours);
      expect(check.scannedTag, '0220999999');
      // Sealed and signed at once, as the other checks are.
      final arrivalSeal = container.read(guardStoreProvider).getGuardRecord('trip-1').arrivalSeal!;
      expect(arrivalSeal.manifest, contains('"scannedTag":"0220999999"'));
      expect(arrivalSeal.signature, isNotNull);
    });

    testWidgets('offers to send the updated file once every bag is here, and again after a problem', (tester) async {
      final container = await open(tester);
      container.read(guardStoreProvider).markShared('trip-1', 'share-sheet');
      Seal seal() => currentSeal(container.read(guardStoreProvider).getGuardRecord('trip-1'))!;

      await scanTag(tester);
      await tapText(tester, "Yes, it's mine");
      await tapText(tester, 'Collected');
      expect(find.textContaining("The file you sent doesn't have these checks."), findsOneWidget);

      await tapText(tester, 'Send the updated file');
      final shared = fakes.sharer.shared.single;
      expect(utf8.decode(shared.file.bytes), contains('<h3>arrival-signature.b64</h3>'));
      expect(find.text('The file you sent has these checks too.'), findsOneWidget);
      expect(find.text('Send the updated file'), findsNothing);
      expect(seal().sharedAt, isNotNull);

      await tapText(tester, 'Done');
      await tapText(tester, 'At the carousel');
      await scanTag(tester);
      await tapText(tester, "No, it isn't");
      await reveal(tester, find.text('Send the updated file'));
      expect(find.text('Send the updated file'), findsOneWidget);
    });

    testWidgets('reports a bag that never arrived', (tester) async {
      await open(tester);

      await tapText(tester, "Didn't arrive");

      expect(find.text("Your bag hasn't arrived"), findsOneWidget);
      expect(find.textContaining('Give them the number on your claim stub: 0 220 123456'), findsOneWidget);
    });
  });
}
