import 'package:bagtrail/features/scan/scanner_source.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_camera.dart';
import '../../../fakes/fake_scanner.dart';
import '../../../helpers/fixtures.dart';
import '../../../helpers/test_app.dart';
import '../guard_test_kit.dart';

void main() {
  late FakeScanner scanner;
  late GuardFakes fakes;

  /// The check-in wizard at the desk, for two bags photographed at home and without stubs.
  Future<ProviderContainer> open(WidgetTester tester) async {
    usePhoneSize(tester);
    scanner = FakeScanner();
    fakes = GuardFakes(position: airportPosition);
    final (container, _) = await pumpApp(
      tester,
      location: Routes.checkIn('trip-1'),
      storage: guardStorage(
        trips: [makeTrip()],
        luggages: [
          makeLuggage(id: 'bag-1', name: 'Big suitcase'),
          makeLuggage(id: 'bag-2', name: 'Duffel'),
        ],
        record: guardRecordJson({
          'selected': ['bag-1', 'bag-2'],
          'desk': {'desk': '42'},
          'bags': [
            {
              'luggageId': 'bag-1',
              'checked': true,
              'photos': [photoJson('p1')],
            },
            {
              'luggageId': 'bag-2',
              'checked': true,
              'photos': [photoJson('p2')],
            },
          ],
        }),
      ),
      overrides: [...fakes.overrides, ...scanner.overrides, FakeCamera().asOverride],
    );
    await tester.pumpAndSettle();
    return container;
  }

  BagEvidence evidence(ProviderContainer container, String bagId) =>
      container.read(guardStoreProvider).getGuardRecord('trip-1').bags.firstWhere((b) => b.luggageId == bagId);

  group('the desk step', () {
    testWidgets('asks which bag a stub is for when more than one is still without one', (tester) async {
      final container = await open(tester);
      expect(find.text('At the check-in desk'), findsOneWidget);
      expect(find.textContaining('No camera needed.'), findsOneWidget);

      await tapText(tester, 'Scan a claim stub');
      // Not a bag tag: the scanner says so and keeps looking.
      await scanner.emitScan(tester, '3017620422003', format: ScanFormat.ean13);
      expect(find.text("That isn't a bag tag. Aim at the barcode on the tag."), findsOneWidget);
      await scanner.emitScan(tester, '0220654321', format: ScanFormat.itf);
      await tester.pumpAndSettle();

      expect(find.text('Which bag is this stub for?'), findsOneWidget);
      expect(find.text('0 220 654321'), findsOneWidget);
      await tapText(tester, 'Duffel');

      expect(find.text('0 220 654321 added to Duffel.'), findsOneWidget);
      expect(evidence(container, 'bag-2').tagNumber, '0220654321');
      expect(evidence(container, 'bag-2').tagFrom, ValueFrom.scan);
      expect(evidence(container, 'bag-1').tagNumber, isNull);
    });

    testWidgets('keeps a typed number once it has ten digits, and says when it has not', (tester) async {
      final container = await open(tester);

      await tester.enterText(fieldLabelled('Tag number for Big suitcase'), '02201');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Tag numbers have 10 digits.'), findsOneWidget);
      expect(evidence(container, 'bag-1').tagNumber, isNull);

      await tester.enterText(fieldLabelled('Tag number for Big suitcase'), '0220123456');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('0 220 123456'), findsOneWidget);
      expect(evidence(container, 'bag-1').tagNumber, '0220123456');
      expect(evidence(container, 'bag-1').tagFrom, ValueFrom.typed);
      expect(find.text('Typed'), findsOneWidget);
    });

    testWidgets('keeps the weight typed off the desk scale', (tester) async {
      final container = await open(tester);

      await tester.enterText(fieldLabelled('Weight of Duffel on the desk scale'), '18,2');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(evidence(container, 'bag-2').weightKg, 18.2);
      expect(evidence(container, 'bag-2').weightFrom, ValueFrom.typed);

      await tester.enterText(fieldLabelled('Weight of Duffel on the desk scale'), 'heavy');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Enter the weight in kilograms, for example 23.4.'), findsOneWidget);
      expect(evidence(container, 'bag-2').weightKg, 18.2);
    });

    testWidgets('offers photos only when asked, behind a caution, and keeps where they were taken', (tester) async {
      final container = await open(tester);
      expect(find.text('Open the camera'), findsNothing);
      expect(find.textContaining('Only if photos are allowed here, and only of your bag.'), findsOneWidget);

      await tapText(tester, 'Add photos of my bags');
      await tapText(tester, 'Open the camera');
      expect(find.text('Big suitcase · Scale'), findsOneWidget);
      expect(find.textContaining('Only if photos are allowed here, and only of your bag.'), findsWidgets);
      await emitCapture(tester);
      await tester.pumpAndSettle();
      expect(find.text('Big suitcase · Tag'), findsOneWidget);
      fakes.barcodes.values.add('0220123456');
      await emitCapture(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Close camera'));
      await tester.pumpAndSettle();

      final photos = evidence(container, 'bag-1').photos.where((p) => p.kind != PhotoKind.bag).toList();
      expect([for (final photo in photos) photo.kind], [PhotoKind.scale, PhotoKind.tag]);
      expect(photos.every((photo) => photo.location != null), isTrue);
      expect(evidence(container, 'bag-1').tagNumber, '0220123456');
      expect(evidence(container, 'bag-1').tagFrom, ValueFrom.photo);
    });
  });
}
