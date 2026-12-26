import 'dart:typed_data';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/features/claim_pack/claim_pack_card.dart';
import 'package:bagtrail/features/claim_pack/claim_pack_page.dart';
import 'package:bagtrail/features/claim_pack/expense_sheet.dart';
import 'package:bagtrail/features/claim_pack/types.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../features/packing/screen_helpers.dart';
import '../helpers/fixtures.dart';
import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';

/// Renders the claim pack to PNG for looking at the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/claim_pack_test.dart
void main() {
  setUpAll(loadAppFonts);

  Uint8List photo(int r, int g, int b) {
    final image = img.Image(width: 96, height: 96);
    img.fill(image, color: img.ColorRgb8(r, g, b));
    img.fillCircle(image, x: 48, y: 52, radius: 26, color: img.ColorRgb8((r + 90) % 256, (g + 60) % 256, (b + 40) % 256));
    return img.encodeJpg(image, quality: 80);
  }

  final trip = makeTrip(
    name: 'Tokyo & Kyoto',
    color: '#F49AC1',
    change: (t) => t.copyWith(arrivalAt: '2026-10-10T20:00:00Z'),
  );
  final bag = makeLuggage(
    name: 'Blue suitcase',
    color: '#7CC4FF',
    products: [
      makeProduct(
        id: 'cam',
        barcode: 'item:camera',
        name: 'Camera',
        change: (p) => p.copyWith(value: 649.9, currency: 'EUR', photoId: 'cam-photo'),
      ),
      makeProduct(
        id: 'jacket',
        barcode: 'item:rain jacket',
        name: 'Rain jacket',
        change: (p) => p.copyWith(value: 129, currency: 'EUR', photoId: 'jacket-photo'),
      ),
      makeProduct(id: 'tee', barcode: 'item:t-shirt', name: 'T-shirt', quantity: 3),
      makeProduct(
        id: 'shoes',
        barcode: 'item:trainers',
        name: 'Trainers',
        change: (p) => p.copyWith(value: 95, currency: 'EUR'),
      ),
    ],
    change: (l) => l.copyWith(baggageTag: '0017123456'),
  );

  final delayed = ClaimRecord(
    luggageId: 'bag-1',
    updatedAt: stamp,
    status: ClaimStatus.delayed,
    fileReference: 'HNDLH12345',
    reportedOn: '2026-10-10',
    deliveryAddress: 'Hotel Gracery, 1-19-1 Kabukicho, Shinjuku · +33 6 12 34 56 78',
    packedPhotoIds: const ['packed-1', 'packed-2'],
    expenses: const [
      Expense(
        id: 'e1',
        date: '2026-10-11',
        description: 'Toothbrush and toothpaste',
        category: ExpenseCategory.toiletries,
        amount: 7.4,
        currency: 'EUR',
        receiptPhotoId: 'receipt-1',
      ),
      Expense(
        id: 'e2',
        date: '2026-10-11',
        description: 'T-shirt and socks',
        category: ExpenseCategory.clothing,
        amount: 32,
        currency: 'EUR',
      ),
    ],
  );

  Future<AppStorage> storage({ClaimRecord? record}) async {
    final storage = seededStorage(
      trips: [trip],
      luggages: [bag],
      records: {
        StorageKeys.claimPack: {if (record != null) 'bag-1': record.toJson()},
      },
    );
    await storage.itemPhotos.save('cam-photo', photo(40, 44, 52));
    await storage.itemPhotos.save('jacket-photo', photo(200, 90, 60));
    await storage.claimPhotos.save('packed-1', photo(90, 120, 200));
    await storage.claimPhotos.save('packed-2', photo(120, 160, 110));
    await storage.claimPhotos.save('receipt-1', photo(235, 235, 225));
    return storage;
  }

  for (final brightness in Brightness.values) {
    final name = brightness.name;

    testWidgets('claim pack, delayed, $name', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester);
      await pumpScreen(
        tester,
        brightness: brightness,
        const ClaimPackPage(tripId: 'trip-1', luggageId: 'bag-1'),
        storage: await tester.runAsync(() => storage(record: delayed)),
      );
      await takeScreenshot(tester, 'claim_pack_delayed_$name');
      // The rest of the page, a screen at a time.
      for (final part in [2, 3, 4]) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -640));
        await takeScreenshot(tester, 'claim_pack_delayed_${name}_$part');
      }
    });

    testWidgets('claim pack, empty, $name', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester);
      await pumpScreen(
        tester,
        brightness: brightness,
        const ClaimPackPage(tripId: 'trip-1', luggageId: 'bag-1'),
        storage: await tester.runAsync(storage),
      );
      await takeScreenshot(tester, 'claim_pack_empty_$name');
    });
  }

  testWidgets('claim pack, kept ready, dark', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester, size: const Size(393, 1900));
    await pumpScreen(
      tester,
      const ClaimPackPage(tripId: 'trip-1', luggageId: 'bag-1'),
      storage: await tester.runAsync(storage),
    );
    await takeScreenshot(tester, 'claim_pack_ready_dark');
  });

  testWidgets('claim pack, large text, dark', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester, size: const Size(393, 3400));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpScreen(
      tester,
      const ClaimPackPage(tripId: 'trip-1', luggageId: 'bag-1'),
      storage: await tester.runAsync(() => storage(record: delayed)),
    );
    await takeScreenshot(tester, 'claim_pack_large_text_dark');
  });

  testWidgets('claim pack, cost, dark', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester);
    await pumpScreen(
      tester,
      ExpenseSheet(luggageId: 'bag-1', defaultCurrency: 'EUR', expense: delayed.expenses.first),
      storage: await tester.runAsync(() => storage(record: delayed)),
    );
    await takeScreenshot(tester, 'claim_pack_cost_dark');
  });

  testWidgets('claim pack, new cost tried empty, light', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester);
    await pumpScreen(
      tester,
      brightness: Brightness.light,
      const ExpenseSheet(luggageId: 'bag-1', defaultCurrency: 'EUR'),
      storage: await tester.runAsync(storage),
    );
    await tester.tap(find.bySemanticsLabel('Save'));
    await tester.pumpAndSettle();
    await takeScreenshot(tester, 'claim_pack_cost_empty_light');
  });

  testWidgets('claim pack, cards, light', skip: !screenshotsEnabled, (tester) async {
    usePhoneScreen(tester, size: const Size(393, 300));
    await pumpScreen(
      tester,
      brightness: Brightness.light,
      const Scaffold(
        body: Padding(
          padding: EdgeInsets.fromLTRB(20, 80, 20, 20),
          child: Column(children: [ClaimPackCard(luggageId: 'bag-1')]),
        ),
      ),
      storage: await tester.runAsync(() => storage(record: delayed)),
    );
    await takeScreenshot(tester, 'claim_pack_card_light');
  });
}
