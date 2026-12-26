import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'labels.dart';

export 'labels.dart' show Suggestion;

/// Our own model, trained on photos of things people pack (`ml/photos/`). It
/// ships with the app, so recognition works offline and no photo ever leaves
/// the device.
const recognizerModelAsset = 'assets/models/things.tflite';

/// How many of the model's guesses are looked at.
const recognizerMaxResults = 15;

/// Names what is in a photo, on the device, as travel items.
abstract interface class ItemRecognizer {
  /// Starts loading the model early, so the first photo is named faster.
  void warmUp();

  /// What [photo] (JPEG or PNG bytes) shows, as item names, most likely
  /// first. Throws when this phone can't run the model; the item can still
  /// be added by name.
  Future<List<Suggestion>> recognizeItem(Uint8List photo);

  Future<void> dispose();
}

/// The recogniser. Screens and tests swap it for a fake
/// (`test/fakes/fake_recognizer.dart`): the model needs the TensorFlow Lite
/// library, which only the phone has.
final itemRecognizerProvider = Provider<ItemRecognizer>((ref) {
  final recognizer = TfliteItemRecognizer();
  ref.onDispose(() => unawaited(recognizer.dispose()));
  return recognizer;
});

/// [ItemRecognizer] running [recognizerModelAsset] with TensorFlow Lite. The
/// photo is decoded, cropped and scaled, and the model run, in a background
/// isolate, one photo at a time.
class TfliteItemRecognizer implements ItemRecognizer {
  TfliteItemRecognizer({Future<Uint8List> Function()? loadModel}) : _loadModel = loadModel ?? _loadAsset;

  final Future<Uint8List> Function() _loadModel;
  Future<_Model>? _model;
  Future<void> _queue = Future.value();
  bool _disposed = false;

  static Future<Uint8List> _loadAsset() async => (await rootBundle.load(recognizerModelAsset)).buffer.asUint8List();

  /// Loads the model the first time it is needed; a failed load is retried next time.
  Future<_Model> _load() => _model ??= _open().catchError((Object error, StackTrace stack) {
    _model = null;
    Error.throwWithStackTrace(error, stack);
  });

  Future<_Model> _open() async {
    final bytes = await _loadModel();
    final labels = modelLabels(bytes);
    final interpreter = Interpreter.fromBuffer(bytes, options: InterpreterOptions()..threads = 2);
    final input = interpreter.getInputTensor(0);
    final output = interpreter.getOutputTensor(0);
    final shape = input.shape;
    if (shape.length != 4 || shape[3] != 3) {
      interpreter.close();
      throw StateError('Unexpected model input $shape');
    }
    if (output.numElements() != labels.length) {
      interpreter.close();
      throw StateError('The model has ${output.numElements()} classes but ${labels.length} labels');
    }
    final params = output.params;
    return _Model(
      interpreter,
      labels,
      _Spec(
        height: shape[1],
        width: shape[2],
        input: input.type,
        output: output.type,
        // A uint8 softmax is scaled by 1/256 when the model doesn't say.
        scale: params.scale == 0 ? 1 / 256 : params.scale,
        zeroPoint: params.zeroPoint,
      ),
    );
  }

  @override
  void warmUp() => unawaited(_load().then((_) {}, onError: (Object _) {}));

  @override
  Future<List<Suggestion>> recognizeItem(Uint8List photo) {
    if (_disposed) return Future.error(StateError('The recogniser was closed'));
    final run = _queue.then((_) => _recognize(photo));
    _queue = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  Future<List<Suggestion>> _recognize(Uint8List photo) async {
    final model = await _load();
    final address = model.interpreter.address;
    final spec = model.spec;
    final scores = await Isolate.run(() => _classify(address, photo, spec));
    return toSuggestions(topCategories(scores, model.labels, max: recognizerMaxResults));
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final model = _model;
    _model = null;
    if (model == null) return;
    await _queue;
    try {
      (await model).interpreter.close();
    } catch (_) {
      // Never loaded.
    }
  }
}

class _Model {
  const _Model(this.interpreter, this.labels, this.spec);

  final Interpreter interpreter;
  final List<String> labels;
  final _Spec spec;
}

/// The model's input size and tensor types, as the background isolate needs them.
class _Spec {
  const _Spec({
    required this.height,
    required this.width,
    required this.input,
    required this.output,
    required this.scale,
    required this.zeroPoint,
  });

  final int height;
  final int width;
  final TensorType input;
  final TensorType output;
  final double scale;
  final int zeroPoint;
}

/// Runs in the background isolate: the photo in, one score per class out.
Float32List _classify(int address, Uint8List photo, _Spec spec) {
  final rgb = modelInput(photo, width: spec.width, height: spec.height);
  if (rgb == null) throw const FormatException("That photo couldn't be opened.");
  final interpreter = Interpreter.fromAddress(address, allocated: true);
  interpreter.getInputTensor(0).data = switch (spec.input) {
    TensorType.uint8 => rgb,
    TensorType.int8 => Uint8List.fromList([for (final v in rgb) (v - 128) & 0xff]),
    // Float models take [-1, 1]; ml/photos/train.py makes ours so.
    TensorType.float32 => Float32List.fromList([for (final v in rgb) (v - 127.5) / 127.5]).buffer.asUint8List(),
    final type => throw UnsupportedError('Model input $type'),
  };
  interpreter.invoke();
  final raw = interpreter.getOutputTensor(0).data;
  return switch (spec.output) {
    TensorType.uint8 => dequantize(raw, scale: spec.scale, zeroPoint: spec.zeroPoint),
    TensorType.int8 => dequantize(Int8List.sublistView(raw), scale: spec.scale, zeroPoint: spec.zeroPoint),
    TensorType.float32 => Float32List.fromList(Float32List.sublistView(raw)),
    final type => throw UnsupportedError('Model output $type'),
  };
}

/// [photo] as the model sees it: upright, the middle square, scaled to
/// [width] by [height], as RGB bytes. Null when it can't be decoded.
Uint8List? modelInput(Uint8List photo, {int width = 224, int height = 224}) {
  final decoded = _decode(photo, math.max(width, height));
  if (decoded == null) return null;
  final upright = img.bakeOrientation(decoded);
  final square = img.copyResizeCropSquare(upright, size: math.max(width, height), interpolation: img.Interpolation.average);
  final sized = square.width == width && square.height == height
      ? square
      : img.copyResize(square, width: width, height: height, interpolation: img.Interpolation.average);
  return sized.getBytes(order: img.ChannelOrder.rgb);
}

/// Decodes [bytes], a JPEG at a fraction of its size when that still
/// leaves [atLeast] pixels on the short side: much faster on a phone photo.
img.Image? _decode(Uint8List bytes, int atLeast) {
  try {
    final isJpeg = bytes.length > 3 && bytes[0] == 0xff && bytes[1] == 0xd8;
    if (isJpeg) {
      final probe = img.JpegDecoder().startDecode(bytes);
      if (probe != null) {
        final short = math.min(probe.width, probe.height);
        var scale = 8;
        while (scale > 1 && short / scale < atLeast) {
          scale ~/= 2;
        }
        return img.decodeJpg(bytes, scale: scale);
      }
    }
    return img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
}

/// A quantized output as scores: `(q - zeroPoint) * scale`. Values outside
/// [0, 1], or that don't add up to about 1, are logits and get a softmax.
Float32List dequantize(List<int> raw, {required double scale, required int zeroPoint}) {
  final scores = Float32List.fromList([for (final q in raw) (q - zeroPoint) * scale]);
  final sum = scores.fold<double>(0, (a, b) => a + b);
  final probabilities = scores.every((s) => s >= 0 && s <= 1) && sum > 0.5 && sum < 1.5;
  return probabilities ? scores : softmax(scores);
}

Float32List softmax(Float32List logits) {
  if (logits.isEmpty) return logits;
  final top = logits.reduce(math.max);
  final exps = [for (final v in logits) math.exp(v - top)];
  final sum = exps.fold<double>(0, (a, b) => a + b);
  return Float32List.fromList([for (final e in exps) e / sum]);
}

/// The [max] most likely classes, best first.
List<Category> topCategories(List<double> scores, List<String> labels, {int max = recognizerMaxResults}) {
  final order = List<int>.generate(math.min(scores.length, labels.length), (i) => i)..sort((a, b) => scores[b].compareTo(scores[a]));
  return [for (final i in order.take(max)) Category(labels[i], scores[i])];
}

/// The model's class names, in the order of its outputs. They are inside
/// the model file: TFLite metadata appends a zip holding
/// `labels_without_background.txt`, stored without compression.
List<String> modelLabels(Uint8List model) {
  final view = ByteData.sublistView(model);
  // The end of the central directory: the last "PK\x05\x06".
  var end = -1;
  for (var i = model.length - 22; i >= math.max(0, model.length - 22 - 0xffff); i--) {
    if (view.getUint32(i, Endian.little) == 0x06054b50) {
      end = i;
      break;
    }
  }
  if (end < 0) throw const FormatException('The model has no label file');
  final count = view.getUint16(end + 10, Endian.little);
  final directorySize = view.getUint32(end + 12, Endian.little);
  // Offsets in the zip count from its own start, which is this far into the model.
  final zipStart = end - directorySize - view.getUint32(end + 16, Endian.little);
  var entry = end - directorySize;
  for (var n = 0; n < count && entry + 46 <= end; n++) {
    if (view.getUint32(entry, Endian.little) != 0x02014b50) break;
    final method = view.getUint16(entry + 10, Endian.little);
    final size = view.getUint32(entry + 20, Endian.little);
    final nameLength = view.getUint16(entry + 28, Endian.little);
    final extraLength = view.getUint16(entry + 30, Endian.little);
    final commentLength = view.getUint16(entry + 32, Endian.little);
    final local = zipStart + view.getUint32(entry + 42, Endian.little);
    final name = utf8.decode(model.sublist(entry + 46, entry + 46 + nameLength));
    if (name.endsWith('.txt') && method == 0 && local + 30 <= model.length) {
      final dataAt = local + 30 + view.getUint16(local + 26, Endian.little) + view.getUint16(local + 28, Endian.little);
      final text = utf8.decode(model.sublist(dataAt, dataAt + size));
      return const LineSplitter().convert(text).where((line) => line.trim().isNotEmpty).toList();
    }
    entry += 46 + nameLength + extraLength + commentLength;
  }
  throw const FormatException('The model has no label file');
}
