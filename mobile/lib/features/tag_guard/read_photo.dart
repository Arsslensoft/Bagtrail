import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/ids.dart';
import '../../core/providers.dart';
import '../../core/storage/app_storage.dart';
import 'ocr.dart';

export 'ocr.dart' show ReadingConfidence, ScaleReading, WeightUnit;

/// Reads the barcodes on a photo. Tests replace it.
abstract interface class BarcodeReader {
  /// The raw values of the bag-tag barcodes on the JPEG [bytes]. Throws when the phone can't decode it.
  Future<List<String>> readTagBarcodes(Uint8List bytes);
}

/// Reads barcodes with the phone's own decoder, through mobile_scanner:
/// ML Kit on Android, Vision on iOS.
class ScannerBarcodeReader implements BarcodeReader {
  ScannerBarcodeReader(this._storage);

  final AppStorage _storage;

  /// What bag tags are printed in: Interleaved 2 of 5 (ten digits, which
  /// iOS reads as `itf2of5` and Android as ITF) or Code 128.
  static const formats = [BarcodeFormat.itf2of5, BarcodeFormat.itf14, BarcodeFormat.code128];

  @override
  Future<List<String>> readTagBarcodes(Uint8List bytes) async {
    // The decoder reads images only from a file.
    final dir = await _storage.shareFolder('tag-guard-ocr');
    final file = File('${dir.path}${Platform.pathSeparator}${generateId()}.jpg');
    try {
      await file.writeAsBytes(bytes, flush: true);
      final capture = await MobileScannerPlatform.instance.analyzeImage(file.path, formats: formats);
      return [for (final barcode in capture?.barcodes ?? const <Barcode>[]) ?barcode.rawValue];
    } finally {
      try {
        await file.delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }
}

final barcodeReaderProvider = Provider<BarcodeReader>((ref) => ScannerBarcodeReader(ref.watch(appStorageProvider)));

/// Reads tag numbers and scale weights off photos, all on the phone: nothing is sent anywhere.
class PhotoReader {
  const PhotoReader({required this.barcodes, required this.text});

  final BarcodeReader barcodes;
  final TextReader text;

  /// The 10-digit tag number in a barcode on the photo, decoded on the phone, or null.
  Future<String?> decodeTagNumber(Uint8List bytes) async {
    try {
      for (final raw in await barcodes.readTagBarcodes(bytes)) {
        final digits = raw.replaceAll(RegExp(r'\D'), '');
        if (digits.length == 10) return digits;
      }
    } on Object catch (err) {
      // No decoder, or not an image it can read: the printed number may still be read.
      debugPrint('Could not decode a barcode on the photo: $err');
    }
    return null;
  }

  /// The weight on a photo of the check-in scale, read with the phone's own text recognition, or null.
  Future<ScaleReading?> readScale(Uint8List bytes) async {
    final lines = await text.recognizeText(bytes);
    return lines == null ? null : weightFromText(lines);
  }

  /// The tag number on a photo of the airline tag: from its barcode, else from the printed digits.
  Future<String?> readTag(Uint8List bytes) async {
    final decoded = await decodeTagNumber(bytes);
    if (decoded != null) return decoded;
    final lines = await text.recognizeText(bytes);
    return lines == null ? null : tagFromText(lines);
  }
}

final photoReaderProvider = Provider<PhotoReader>(
  (ref) => PhotoReader(barcodes: ref.watch(barcodeReaderProvider), text: ref.watch(textReaderProvider)),
);
