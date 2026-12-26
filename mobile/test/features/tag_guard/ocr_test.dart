import 'dart:io';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/tag_guard/ocr.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

List<OcrLine> lines(List<String> texts) => [for (final text in texts) OcrLine(text, confidence: 0.9)];

const channel = MethodChannel('com.arsslensoft.bagtrail/text_reader');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('recognizeText', () {
    late Directory cache;
    late PhoneTextReader reader;
    final calls = <MethodCall>[];

    setUp(() {
      cache = Directory.systemTemp.createTempSync('ocr');
      reader = PhoneTextReader(AppStorage.memory(cacheDir: cache));
      calls.clear();
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      cache.deleteSync(recursive: true);
    });

    test("uses the phone's recogniser, and cleans up after it", () async {
      String? path;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        path = (call.arguments as Map)['path'] as String;
        expect(File(path!).readAsBytesSync(), [0xff, 0xd8, 0xff, 0xd9]);
        return [
          {'text': '23.4', 'confidence': 0.97},
          {'text': 'kg', 'confidence': null},
        ];
      });

      expect(await reader.recognizeText(Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9])), const [
        OcrLine('23.4', confidence: 0.97),
        OcrLine('kg'),
      ]);
      expect(calls.map((call) => call.method), ['readText']);
      expect(File(path!).existsSync(), isFalse);
    });

    test('gives null when the recogniser fails', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'unreadable');
      });

      expect(await reader.recognizeText(Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9])), isNull);
    });
  });

  group('weightFromText', () {
    test('reads the weight off a scale display', () {
      expect(
        weightFromText(lines(['23.4'])),
        const ScaleReading(weightKg: 23.4, reading: '23.4', unit: WeightUnit.kg, confidence: ReadingConfidence.high),
      );
      expect(
        weightFromText(lines(['NET', '23.4 kg'])),
        isA<ScaleReading>().having((r) => r.weightKg, 'kg', 23.4).having((r) => r.unit, 'unit', WeightUnit.kg),
      );
      expect(weightFromText(lines(['19,85kg']))?.weightKg, 19.9);
    });

    test('converts pounds', () {
      expect(
        weightFromText(lines(['50.0 lb'])),
        const ScaleReading(weightKg: 22.7, reading: '50.0 lb', unit: WeightUnit.lb, confidence: ReadingConfidence.high),
      );
    });

    test('fixes letters a display is often misread as', () {
      expect(weightFromText(lines(['2O.5']))?.weightKg, 20.5);
      expect(weightFromText(lines(['1S.B']))?.weightKg, 15.8);
      expect(weightFromText(lines(['23 . 4']))?.weightKg, 23.4);
      final k9 = weightFromText(lines(['23.4 k9']));
      expect((k9?.weightKg, k9?.unit), (23.4, WeightUnit.kg));
    });

    test('guesses a missed decimal point, and says it is unsure', () {
      expect(
        weightFromText(lines(['234'])),
        const ScaleReading(weightKg: 23.4, reading: '234', unit: WeightUnit.kg, confidence: ReadingConfidence.low),
      );
      final whole = weightFromText(lines(['23']));
      expect((whole?.weightKg, whole?.confidence), (23, ReadingConfidence.low));
    });

    test('prefers a figure with a unit or decimal over other numbers on the photo', () {
      expect(weightFromText(lines(['DESK 12', 'MAX 32 KG', '18.6']))?.weightKg, 32);
      expect(weightFromText(lines(['DESK 12', '18.6']))?.weightKg, 18.6);
    });

    test('ignores times, flight numbers, long numbers and impossible weights', () {
      expect(weightFromText(lines(['08:12', 'TK1883', '0220123456', '0.2', '999 kg'])), isNull);
      expect(weightFromText([]), isNull);
    });
  });

  group('tagFromText', () {
    test('finds a 10-digit tag number, with or without spaces', () {
      expect(tagFromText(lines(['TK 1883 FRA', '0 220 123456'])), '0220123456');
      expect(tagFromText(lines(['0220123456'])), '0220123456');
      expect(tagFromText(lines(['O220I23456'])), '0220123456');
    });

    test('ignores other numbers', () {
      expect(tagFromText(lines(['TK1883', '23.4', '12345678901'])), isNull);
    });
  });
}
