import 'dart:io';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/tag_guard/ocr.dart';
import 'package:bagtrail/features/tag_guard/read_photo.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

final photo = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);

class FakeBarcodes implements BarcodeReader {
  List<String> values = [];
  Object? error;
  int calls = 0;

  @override
  Future<List<String>> readTagBarcodes(Uint8List bytes) async {
    calls++;
    if (error case final error?) throw error;
    return values;
  }
}

class FakeText implements TextReader {
  List<OcrLine>? lines;
  final seen = <Uint8List>[];

  @override
  Future<List<OcrLine>?> recognizeText(Uint8List bytes) async {
    seen.add(bytes);
    return lines;
  }
}

/// The phone's decoder, answering with [values] and noting what it was asked.
class FakeScanner extends MobileScannerPlatform {
  FakeScanner(this.values);

  final List<String> values;
  String? path;
  List<int>? bytesOnDisk;
  List<BarcodeFormat>? formats;

  @override
  Future<BarcodeCapture?> analyzeImage(String path, {List<BarcodeFormat> formats = const []}) async {
    this.path = path;
    bytesOnDisk = File(path).readAsBytesSync();
    this.formats = formats;
    return BarcodeCapture(barcodes: [for (final value in values) Barcode(rawValue: value)]);
  }
}

void main() {
  late FakeBarcodes barcodes;
  late FakeText text;
  late PhotoReader reader;

  setUp(() {
    barcodes = FakeBarcodes();
    text = FakeText();
    reader = PhotoReader(barcodes: barcodes, text: text);
  });

  group('decodeTagNumber', () {
    test('reads the 10-digit number from a barcode on the photo', () async {
      barcodes.values = ['12345', '0220123456'];
      expect(await reader.decodeTagNumber(photo), '0220123456');
    });

    test('gives null without a usable barcode or decoder', () async {
      expect(await reader.decodeTagNumber(photo), isNull);
      barcodes.error = UnsupportedError('not an image');
      expect(await reader.decodeTagNumber(photo), isNull);
    });

    test("asks the phone's decoder for bag tag barcodes in the photo", () async {
      final cache = Directory.systemTemp.createTempSync('barcodes');
      addTearDown(() => cache.deleteSync(recursive: true));
      final original = MobileScannerPlatform.instance;
      addTearDown(() => MobileScannerPlatform.instance = original);
      final scanner = FakeScanner(['0220123456']);
      MobileScannerPlatform.instance = scanner;

      final values = await ScannerBarcodeReader(AppStorage.memory(cacheDir: cache)).readTagBarcodes(photo);

      expect(values, ['0220123456']);
      expect(scanner.bytesOnDisk, photo);
      expect(scanner.formats, [BarcodeFormat.itf2of5, BarcodeFormat.itf14, BarcodeFormat.code128]);
      expect(File(scanner.path!).existsSync(), isFalse);
    });
  });

  group('readScale', () {
    test("reads the display with the phone's own text recognition, sending nothing anywhere", () async {
      text.lines = const [OcrLine('23.4 kg', confidence: 0.9)];

      expect(
        await reader.readScale(photo),
        const ScaleReading(weightKg: 23.4, reading: '23.4 kg', unit: WeightUnit.kg, confidence: ReadingConfidence.high),
      );
      expect(text.seen.single, photo);
    });

    test('gives null where the phone has no text recognition, or no weight is on the photo', () async {
      expect(await reader.readScale(photo), isNull);
      text.lines = const [OcrLine('CHECK-IN', confidence: 0.9)];
      expect(await reader.readScale(photo), isNull);
    });
  });

  group('readTag', () {
    test('prefers the barcode, then the printed digits', () async {
      barcodes.values = ['0220123456'];
      expect(await reader.readTag(photo), '0220123456');
      expect(text.seen, isEmpty);

      barcodes.values = [];
      text.lines = const [OcrLine('TK 1883 FRA', confidence: 0.9), OcrLine('0 220 654321', confidence: 0.8)];
      expect(await reader.readTag(photo), '0220654321');
    });

    test('gives null when neither works', () async {
      expect(await reader.readTag(photo), isNull);
    });
  });
}
