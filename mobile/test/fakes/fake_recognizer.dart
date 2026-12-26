import 'dart:typed_data';

import 'package:bagtrail/features/snap_to_add/recognizer.dart';
import 'package:flutter_riverpod/misc.dart';

/// Stands in for the on-device model, as the Capacitor tests mocked
/// `recognizeItem`: answers every photo with [suggestions], or fails with
/// [error], and keeps the photos it was given.
///
/// ```dart
/// final recognizer = FakeRecognizer([const Suggestion('Sunglasses', 0.9), const Suggestion('Glasses', 0.06)]);
/// await pumpScreen(tester, const SnapSheet(...), overrides: [recognizer.asOverride]);
/// expect(recognizer.photos.single, photoBytes);
/// ```
class FakeRecognizer implements ItemRecognizer {
  FakeRecognizer([this.suggestions = const []]);

  List<Suggestion> suggestions;

  /// Thrown instead of answering, like a phone that can't run the model.
  Object? error;

  final List<Uint8List> photos = [];
  int warmUps = 0;

  Override get asOverride => itemRecognizerProvider.overrideWithValue(this);

  @override
  void warmUp() => warmUps++;

  @override
  Future<List<Suggestion>> recognizeItem(Uint8List photo) async {
    photos.add(photo);
    final failure = error;
    if (failure != null) throw failure;
    return suggestions;
  }

  @override
  Future<void> dispose() async {}
}
