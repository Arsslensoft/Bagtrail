import 'package:bagtrail/features/luggage/luggage_qr_sheet.dart';
import 'package:bagtrail/features/luggage/qr_transfer.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'bag_helpers.dart';

/// Remembers what would have been printed.
class _FakePrinter extends QRPrinter {
  final List<(Luggage, List<String>)> printed = [];

  @override
  Future<bool> printCodes(Luggage luggage, List<String> payloads) async {
    printed.add((luggage, payloads));
    return true;
  }
}

Luggage _bag({int count = 2}) => makeLuggage(
  id: 'bag-1',
  name: 'Carry-on',
  products: [
    for (var i = 0; i < count; i++)
      makeProduct(
        id: 'p$i',
        barcode: '20000000000${i.toString().padLeft(2, '0')}',
        name: count > 2 ? 'Item $i with a long enough name to need several codes' : 'Item $i',
      ),
  ],
);

void main() {
  late FakeSharer sharer;
  late _FakePrinter printer;

  setUp(() {
    sharer = FakeSharer();
    printer = _FakePrinter();
  });

  Future<void> open(WidgetTester tester, Luggage luggage) async {
    useTallScreen(tester, size: const Size(420, 1200));
    await pumpScreen(
      tester,
      storage: seedBags(luggages: [luggage]),
      overrides: [sharer.asOverride, qrPrinterProvider.overrideWithValue(printer)],
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showLuggageQRSheet(context, luggageId: luggage.id),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  group('luggage QR sheet', () {
    testWidgets('shows one code for a bag that fits in one', (tester) async {
      await open(tester, _bag());

      expect(find.text('QR Code — Carry-on'), findsOneWidget);
      expect(find.text('Scan with another device to load all 2 products'), findsOneWidget);
      expect(find.bySemanticsLabel('QR code for Carry-on'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(find.bySemanticsLabel('Next code'), findsNothing);
    });

    testWidgets('pages through the codes of a bag too big for one', (tester) async {
      final bag = _bag(count: 40);
      final parts = getQRPayloads(bag).length;
      await open(tester, bag);

      expect(find.text('Too much for one code — scan all $parts to import everything'), findsOneWidget);
      expect(find.text('Code 1 of $parts'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Next code'));
      await tester.pumpAndSettle();
      expect(find.text('Code 2 of $parts'), findsOneWidget);
      expect(find.text('Save 2/$parts'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Show code 1'));
      await tester.pumpAndSettle();
      expect(find.text('Code 1 of $parts'), findsOneWidget);
    });

    testWidgets('copies the code shown, and says so for a moment', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final bag = _bag();
      await open(tester, bag);

      await tester.tap(find.text('Copy'));
      await tester.pump();

      expect(decodeLuggagePayload(copied!)!.name, 'Carry-on');
      expect(find.text('Copied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
    });

    testWidgets('saves the code shown as an image', (tester) async {
      await open(tester, _bag());

      await tester.runAsync(() async {
        await tester.tap(find.text('Save'));
        for (var i = 0; i < 20 && sharer.shared.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pumpAndSettle();

      final (file, copy) = sharer.shared.single;
      expect(file.fileName, 'Carry_on_qr.png');
      expect(file.mimeType, 'image/png');
      expect(file.bytes.sublist(0, 4), [0x89, 0x50, 0x4e, 0x47]);
      expect(copy.title, 'QR Code — Carry-on');
    });

    testWidgets('prints every code', (tester) async {
      final bag = _bag(count: 40);
      await open(tester, bag);

      await tester.tap(find.text('Print'));
      await tester.pumpAndSettle();

      final (luggage, payloads) = printer.printed.single;
      expect(luggage.name, 'Carry-on');
      expect(payloads.length, getQRPayloads(bag).length);
    });
  });

  group('qrCodeFor', () {
    test('uses error correction M for a code that fits it', () {
      expect(qrCodeFor(encodeLuggagePayload(_bag())).errorCorrectLevel, QrErrorCorrectLevel.M);
    });

    test('falls back to L for the largest codes, which M cannot hold', () {
      final payload = '{"app":"lo","v":1,"id":"x","name":"${'x' * 2800}","p":[]}';
      final code = qrCodeFor(payload);
      expect(code.errorCorrectLevel, QrErrorCorrectLevel.L);
      expect(() => QrImage(code), returnsNormally);
    });
  });

  test('names saved codes after the bag', () {
    expect(qrImageFileName('Big suitcase'), 'Big_suitcase_qr.png');
    expect(qrImageFileName('Big suitcase', part: 2, total: 3), 'Big_suitcase_qr_2of3.png');
    expect(qrImageFileName('Mum/Dad'), 'Mum_Dad_qr.png');
    expect(qrImageFileName('../../Documents/x'), 'Documents_x_qr.png');
    expect(qrImageFileName('  ✈  '), 'bag_qr.png');
  });
}
