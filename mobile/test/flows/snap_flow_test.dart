import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/snap_to_add/recognizer.dart';
import 'package:bagtrail/features/tag_guard/camera/capture.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_camera.dart';
import '../fakes/fake_recognizer.dart';
import '../fakes/fake_scanner.dart';
import '../features/luggage/bag_helpers.dart';
import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

/// `app/e2e/snap.spec.ts`, through the real router. The spec ran the real
/// model in a browser; here the camera and the model are fakes (the model
/// needs TensorFlow Lite, which only the phone has), and the recogniser's
/// own tests cover the model's labels.
void main() {
  Future<void> pumpBag(WidgetTester tester, AppStorage storage, FakeRecognizer recognizer) async {
    useTallScreen(tester, size: const Size(420, 1400));
    await pumpApp(
      tester,
      location: '/trips/trip-1/luggage/bag-1',
      storage: storage,
      overrides: [
        ...FakeScanner().overrides,
        FakeCamera().asOverride,
        recognizer.asOverride,
        photoPreparerProvider.overrideWithValue((bytes) async => bytes),
        videoLengthReaderProvider.overrideWithValue((_) async => null),
      ],
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('names an item from a photo on the device and keeps the photo with it', (tester) async {
    final storage = seedBags(
      trips: [makeTrip(id: 'trip-1')],
      luggages: [makeLuggage(id: 'bag-1', name: 'Carry-on')],
    );
    final recognizer = FakeRecognizer([const Suggestion('Sunglasses', 0.87), const Suggestion('Glasses', 0.08)]);
    await pumpBag(tester, storage, recognizer);

    await tap(tester, find.text('Snap to add').first);
    await tap(tester, find.bySemanticsLabel('Take a photo of the item'));
    await emitCapture(tester);
    await tester.pumpAndSettle();

    final suggestion = find.descendant(
      of: find.bySemanticsLabel('Suggestions'),
      matching: find.bySemanticsLabel(RegExp(r'^Sunglasses \d+%$')),
    );
    expect(tester.getSemantics(suggestion), isSemantics(isToggled: true));
    expect(tester.widget<TextField>(find.widgetWithText(TextField, 'Name')).controller!.text, 'Sunglasses');
    await tap(tester, find.text('Add Sunglasses'));
    expect(find.text('Sunglasses added. Snap the next one.'), findsOneWidget);
    await tap(tester, find.text('Done'));

    expect(productRow('Sunglasses'), findsOneWidget);
    // The photo was stored on the phone, so it is still there when the bag is opened again.
    await pumpBag(tester, storage, recognizer);
    expect(find.descendant(of: productRow('Sunglasses'), matching: find.byType(Image)), findsOneWidget);
    await settleUnmount(tester);
  });
}
