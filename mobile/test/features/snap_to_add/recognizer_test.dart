import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bagtrail/features/snap_to_add/labels.dart';
import 'package:bagtrail/features/snap_to_add/recognizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../fakes/fake_recognizer.dart';

/// The model as bundled, read the way the app reads it.
Uint8List _model() => File(recognizerModelAsset).readAsBytesSync();

void main() {
  group('the model', () {
    test('carries its labels, in output order: each thing once, and last, nothing', () {
      final labels = modelLabels(_model());
      expect(labels, hasLength(287));
      expect(labels.toSet(), hasLength(287));
      expect(labels.take(2), ['T-shirt', 'Shirt']);
      expect(labels.last, nothingLabel);
    });

    test('knows the common items, spelled the same', () {
      final labels = modelLabels(_model()).toSet();
      expect(commonItems.where((name) => !labels.contains(name)), isEmpty);
    });

    test('has no label file to read in something else', () {
      expect(() => modelLabels(Uint8List.fromList(List.filled(64, 7))), throwsFormatException);
    });
  });

  group('modelInput', () {
    test('takes the middle square of the photo and scales it to the model input, as RGB', () {
      // Red, then green past both sides of the middle square, then blue.
      final photo = img.Image(width: 300, height: 200);
      for (final pixel in photo) {
        final x = pixel.x;
        pixel
          ..r = x < 40 ? 255 : 0
          ..g = x >= 40 && x < 260 ? 255 : 0
          ..b = x >= 260 ? 255 : 0;
      }

      final input = modelInput(img.encodePng(photo))!;

      expect(input, hasLength(224 * 224 * 3));
      for (var i = 0; i < input.length; i += 3) {
        expect([input[i], input[i + 1], input[i + 2]], [0, 255, 0], reason: 'pixel ${i ~/ 3}');
      }
    });

    test('reads a JPEG at a fraction of its size and still fills the input', () {
      final photo = img.Image(width: 1600, height: 1200);
      img.fill(photo, color: img.ColorRgb8(200, 120, 40));

      final input = modelInput(img.encodeJpg(photo, quality: 90))!;

      expect(input, hasLength(224 * 224 * 3));
      final middle = (112 * 224 + 112) * 3;
      expect((input[middle] - 200).abs(), lessThan(6));
      expect((input[middle + 1] - 120).abs(), lessThan(6));
      expect((input[middle + 2] - 40).abs(), lessThan(6));
    });

    test('gives nothing for bytes that are not a photo', () {
      expect(modelInput(Uint8List.fromList([1, 2, 3, 4])), isNull);
    });
  });

  group('scores', () {
    test('reads a quantized softmax as probabilities', () {
      final scores = dequantize([128, 64, 64, 0], scale: 1 / 256, zeroPoint: 0);
      expect(scores, [0.5, 0.25, 0.25, 0]);
    });

    test('turns logits into probabilities', () {
      final scores = dequantize([10, 12, 14], scale: 1, zeroPoint: 12);
      expect(scores.reduce((a, b) => a + b), closeTo(1, 1e-6));
      expect(scores[2], greaterThan(scores[1]));
      expect(scores[1], greaterThan(scores[0]));
      expect(scores[2] / scores[1], closeTo(math.exp(2), 1e-3));
    });

    test('ranks the classes, best first, keeping as many as asked', () {
      final top = topCategories([0.1, 0.6, 0.05, 0.25], ['a', 'b', 'c', 'd'], max: 3);
      expect([for (final c in top) c.categoryName], ['b', 'd', 'a']);
      expect(top.first.score, 0.6);
    });
  });

  group('TfliteItemRecognizer', () {
    test('tries loading the model again after a failed load', () async {
      var loads = 0;
      final recognizer = TfliteItemRecognizer(
        loadModel: () async {
          loads++;
          throw StateError('no model');
        },
      );

      await expectLater(recognizer.recognizeItem(Uint8List(1)), throwsStateError);
      await expectLater(recognizer.recognizeItem(Uint8List(1)), throwsStateError);
      expect(loads, 2);
      await recognizer.dispose();
    });

    test('warming up never throws', () async {
      final recognizer = TfliteItemRecognizer(loadModel: () async => throw StateError('no model'));
      recognizer.warmUp();
      await pumpEventQueue();
      await recognizer.dispose();
    });
  });

  group('FakeRecognizer', () {
    test('answers with what it was given, and keeps the photos', () async {
      final recognizer = FakeRecognizer(const [Suggestion('Sunglasses', 0.9), Suggestion('Glasses', 0.06)]);
      final photo = Uint8List.fromList([1, 2, 3]);

      expect(await recognizer.recognizeItem(photo), const [Suggestion('Sunglasses', 0.9), Suggestion('Glasses', 0.06)]);
      expect(recognizer.photos.single, photo);

      recognizer.error = StateError('no SIMD');
      await expectLater(recognizer.recognizeItem(photo), throwsStateError);
    });
  });
}
