import 'dart:convert';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/features/tag_guard/camera/capture.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/product.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../fakes/fake_camera.dart';
import '../fakes/fake_recognizer.dart';
import '../fakes/fake_scanner.dart';
import '../helpers/fixtures.dart';
import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';

/// A product shot: a soft studio backdrop with the item as a simple shape.
Uint8List samplePhoto({required int backdrop, required int item, bool round = false, int size = 240}) {
  final image = img.Image(width: size, height: size);
  img.fill(image, color: img.ColorRgb8((backdrop >> 16) & 0xff, (backdrop >> 8) & 0xff, backdrop & 0xff));
  final ink = img.ColorRgb8((item >> 16) & 0xff, (item >> 8) & 0xff, item & 0xff);
  final shade = img.ColorRgba8(0, 0, 0, 40);
  if (round) {
    img.fillCircle(image, x: size ~/ 2 + 6, y: size ~/ 2 + 10, radius: size ~/ 3, color: shade, antialias: true);
    img.fillCircle(image, x: size ~/ 2, y: size ~/ 2, radius: size ~/ 3, color: ink, antialias: true);
  } else {
    img.fillRect(image, x1: size ~/ 4 + 6, y1: size ~/ 5 + 10, x2: size * 3 ~/ 4 + 6, y2: size * 4 ~/ 5 + 10, color: shade, radius: 18);
    img.fillRect(image, x1: size ~/ 4, y1: size ~/ 5, x2: size * 3 ~/ 4, y2: size * 4 ~/ 5, color: ink, radius: 18);
  }
  return img.encodePng(image);
}

const sampleTagNumber = '0203456789';
final sampleBoardingPass = buildBoardingPass(
  name: 'SILVA/ANA',
  pnr: 'K7Q2XD',
  from: 'LHR',
  to: 'LIS',
  carrier: 'TP',
  flight: '1351',
  julian: '290',
  compartment: 'Y',
  seat: '014C',
  sequence: '0112',
);

final sampleTrip = makeTrip(
  id: 'trip-1',
  name: 'Lisbon in October',
  color: '#B9A6FF',
  change: (t) => t.copyWith(fromAirportCode: 'LHR', toAirportCode: 'LIS', flightNumber: 'TP1351', departureAt: '2026-10-17T07:40:00.000Z'),
);

/// What a cabin bag for a long weekend holds.
final sampleProducts = [
  makeProduct(
    id: 'headphones',
    barcode: '4548736132597',
    name: 'WH-1000XM5 headphones',
    change: (p) => p.copyWith(brand: 'Sony', value: 349, currency: 'EUR', weightGrams: 250, photoId: 'photo-headphones'),
  ),
  makeProduct(
    id: 'sunscreen',
    barcode: '3337875546430',
    name: 'Anthelios SPF 50+',
    change: (p) => p.copyWith(brand: 'La Roche-Posay', netContent: '200 ml', description: 'Sun cream'),
  ),
  makeProduct(
    id: 'powerbank',
    barcode: '0848061073096',
    name: 'Power bank 10000 mAh',
    change: (p) => p.copyWith(brand: 'Anker'),
  ),
  makeProduct(
    id: 'nutella',
    name: 'Nutella',
    quantity: 2,
    change: (p) => p.copyWith(brand: 'Ferrero', netContent: '350 g'),
  ),
  makeProduct(
    id: 'tshirt',
    barcode: 'item:t-shirt',
    name: 'T-shirt',
    quantity: 4,
    change: (p) => p.copyWith(photoId: 'photo-tshirt'),
  ),
  makeProduct(id: 'passport', barcode: 'item:passport', name: 'Passport'),
  makeProduct(
    id: 'unknown',
    barcode: '5449000000996',
    name: '5449000000996',
    change: (p) => p.copyWith(resolved: false, description: 'Barcode: 5449000000996'),
  ),
];

Luggage sampleBag({List<Product>? products, Luggage Function(Luggage luggage)? change}) {
  final bag = makeLuggage(
    id: 'bag-1',
    name: 'Carry-on',
    color: '#B9A6FF',
    products: products ?? sampleProducts,
    change: (l) => l.copyWith(kind: LuggageKind.cabin),
  );
  return change == null ? bag : change(bag);
}

/// The sample trip and [bags] in [brightness], with the items' photos.
Future<AppStorage> sampleBagStorage(Brightness brightness, {List<Luggage>? bags, List<Trip>? trips}) async {
  final storage = memoryStorage({
    StorageKeys.trips: jsonEncode([
      for (final trip in trips ?? [sampleTrip]) trip.toJson(),
    ]),
    StorageKeys.luggages: jsonEncode([
      for (final bag in bags ?? [sampleBag()]) bag.toJson(),
    ]),
    StorageKeys.appearance: jsonEncode({'scheme': brightness.name, 'accent': 'violet'}),
  });
  await storage.itemPhotos.save('photo-headphones', samplePhoto(backdrop: 0xE9E4DA, item: 0x2B2D33, round: true));
  await storage.itemPhotos.save('photo-tshirt', samplePhoto(backdrop: 0xDCE6F0, item: 0x4F7CC2));
  return storage;
}

/// The app at [location] over [storage], like a phone, with the camera faked.
Future<void> openBagApp(
  WidgetTester tester,
  AppStorage storage, {
  String location = '/trips/trip-1/luggage/bag-1',
  FakeScanner? scanner,
  FakeCamera? camera,
  FakeRecognizer? recognizer,
  List<Override> overrides = const [],
}) async {
  usePhoneScreen(tester);
  await pumpApp(
    tester,
    location: location,
    storage: storage,
    overrides: [
      ...(scanner ?? FakeScanner()).overrides,
      (camera ?? FakeCamera()).asOverride,
      (recognizer ?? FakeRecognizer()).asOverride,
      photoPreparerProvider.overrideWithValue((bytes) async => bytes),
      videoLengthReaderProvider.overrideWithValue((_) async => null),
      ...overrides,
    ],
  );
  await settleForScreenshot(tester);
}

/// Brings [finder] to the middle of the screen, clear of the bars, and taps it.
Future<void> tapCentred(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Scrolls the page by [dy] and lets it settle.
Future<void> scrollPage(WidgetTester tester, double dy) async {
  await tester.drag(find.byType(CustomScrollView).first, Offset(0, -dy));
  await tester.pumpAndSettle();
}

/// Renders the bag page and its sheets to PNG for looking at the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/bag_test.dart
void main() {
  setUpAll(loadAppFonts);

  for (final brightness in Brightness.values) {
    final scheme = brightness.name;

    testWidgets('bag, $scheme', skip: !screenshotsEnabled, (tester) async {
      await openBagApp(tester, await sampleBagStorage(brightness));
      await takeScreenshot(tester, 'bag_$scheme');
    });

    testWidgets('bag items, $scheme', skip: !screenshotsEnabled, (tester) async {
      await openBagApp(tester, await sampleBagStorage(brightness));
      await scrollPage(tester, 420);
      await takeScreenshot(tester, 'bag_items_$scheme');
    });

    testWidgets('empty bag, $scheme', skip: !screenshotsEnabled, (tester) async {
      await openBagApp(tester, await sampleBagStorage(brightness, bags: [sampleBag(products: const [])]));
      await scrollPage(tester, 260);
      await takeScreenshot(tester, 'bag_empty_$scheme');
    });

    testWidgets('bag tag and pass, $scheme', skip: !screenshotsEnabled, (tester) async {
      final bag = sampleBag(
        change: (l) => l.copyWith(baggageTag: sampleTagNumber, boardingPass: sampleBoardingPass),
      );
      await openBagApp(tester, await sampleBagStorage(brightness, bags: [bag]));
      await tester.tap(find.text('Tag & pass'));
      await tester.pumpAndSettle();
      await scrollPage(tester, 330);
      await takeScreenshot(tester, 'bag_docs_$scheme');
    });

    testWidgets('bag boarding pass, $scheme', skip: !screenshotsEnabled, (tester) async {
      final bag = sampleBag(
        change: (l) => l.copyWith(baggageTag: sampleTagNumber, boardingPass: sampleBoardingPass),
      );
      await openBagApp(tester, await sampleBagStorage(brightness, bags: [bag]));
      await tester.tap(find.text('Tag & pass'));
      await tester.pumpAndSettle();
      await scrollPage(tester, 900);
      await takeScreenshot(tester, 'bag_pass_$scheme');
    });

    testWidgets('item details, $scheme', skip: !screenshotsEnabled, (tester) async {
      await openBagApp(tester, await sampleBagStorage(brightness));
      await tapCentred(tester, find.bySemanticsLabel('Details of WH-1000XM5 headphones'));
      await settleForScreenshot(tester);
      await takeScreenshot(tester, 'item_details_$scheme');
    });

    testWidgets('bag QR code, $scheme', skip: !screenshotsEnabled, (tester) async {
      await openBagApp(tester, await sampleBagStorage(brightness));
      await tester.tap(find.byTooltip('QR Code'));
      await settleForScreenshot(tester);
      await takeScreenshot(tester, 'bag_qr_$scheme');
    });
  }

  testWidgets('bag without tag or pass, dark', skip: !screenshotsEnabled, (tester) async {
    await openBagApp(tester, await sampleBagStorage(Brightness.dark));
    await tester.tap(find.text('Tag & pass'));
    await tester.pumpAndSettle();
    await scrollPage(tester, 330);
    await takeScreenshot(tester, 'bag_docs_empty_dark');
  });

  testWidgets('bag tag being typed, light', skip: !screenshotsEnabled, (tester) async {
    await openBagApp(tester, await sampleBagStorage(Brightness.light));
    await tester.tap(find.text('Tag & pass'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Assign baggage tag'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('baggage-tag-number')), '02034');
    await scrollPage(tester, 330);
    await takeScreenshot(tester, 'bag_tag_typing_light');
  });

  testWidgets('bag split over several QR codes, light', skip: !screenshotsEnabled, (tester) async {
    final many = [
      for (var i = 0; i < 40; i++)
        makeProduct(
          id: 'p$i',
          barcode: '20000000000${i.toString().padLeft(2, '0')}',
          name: 'Item $i with a long enough name to need several codes',
        ),
    ];
    await openBagApp(tester, await sampleBagStorage(Brightness.light, bags: [sampleBag(products: many)]));
    await tester.tap(find.byTooltip('QR Code'));
    await settleForScreenshot(tester);
    await tester.tap(find.bySemanticsLabel('Next code'));
    await settleForScreenshot(tester);
    await takeScreenshot(tester, 'bag_qr_parts_light');
  });

  testWidgets('bag at a large text size, light', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openBagApp(tester, await sampleBagStorage(Brightness.light));
    await takeScreenshot(tester, 'bag_large_text_light');
  });

  testWidgets('bag items at a large text size, dark', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openBagApp(tester, await sampleBagStorage(Brightness.dark));
    await scrollPage(tester, 560);
    await takeScreenshot(tester, 'bag_items_large_text_dark');
  });

  testWidgets('item details at a large text size, light', skip: !screenshotsEnabled, (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openBagApp(tester, await sampleBagStorage(Brightness.light));
    await tapCentred(tester, find.bySemanticsLabel('Details of Anthelios SPF 50+'));
    await settleForScreenshot(tester);
    await takeScreenshot(tester, 'item_details_large_text_light');
  });

  testWidgets('bag not found, dark', skip: !screenshotsEnabled, (tester) async {
    await openBagApp(tester, await sampleBagStorage(Brightness.dark), location: Routes.luggage('trip-1', 'missing'));
    await takeScreenshot(tester, 'bag_not_found_dark');
  });
}
