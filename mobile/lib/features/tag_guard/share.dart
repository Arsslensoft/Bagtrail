import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/time.dart';
import '../../utils/share_file.dart';

export '../../utils/share_file.dart' show ShareCopy, ShareResult;

/// The cache folder report files go in before the share sheet takes them.
const reportFolder = 'tag-guard-exports';

/// How long a report file handed to the share sheet stays in the cache: long
/// enough for the app it went to to read it, and no longer, since it is the
/// whole record in plain text, photos and all.
const reportFileAge = Duration(days: 1);

/// The folder [tripId]'s report files go in, inside [reportFolder], so they
/// can go with the record. Only letters, digits and hyphens of the id are
/// kept: an id from another phone's shared trip never leads out of it.
String tripReportFolder(String tripId) {
  final safe = tripId.replaceAll(RegExp('[^A-Za-z0-9-]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  return '$reportFolder/${safe.isEmpty ? 'trip' : safe}';
}

/// `Tokyo & Kyoto` → `Bag_record_Tokyo_Kyoto_2026-10-13.html`, dated today in UTC.
String reportFileName(String tripName, {DateTime? now}) {
  final safe = tripName.replaceAll(RegExp('[^a-z0-9]+', caseSensitive: false), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  return 'Bag_record_${safe.isEmpty ? '' : '${safe}_'}${isoString(now ?? DateTime.now()).substring(0, 10)}.html';
}

/// Hands [tripId]'s record to the share sheet, from its folder in
/// [reportFolder]. Report files older than [reportFileAge] are deleted
/// first, for every trip. [origin] is where the sheet points from on iPad.
Future<ShareResult> shareReport(FileSharer sharer, String fileName, String html, ShareCopy copy, {required String tripId, Rect? origin}) =>
    sharer.shareFile(
      ShareableFile.text(
        fileName: fileName,
        mimeType: 'text/html',
        text: html,
        folder: tripReportFolder(tripId),
        tidy: (folder: reportFolder, age: reportFileAge),
      ),
      copy,
      origin: origin,
    );

/// Deletes the report files of the trip with the id it is given, which go
/// with its record. Tests replace it.
typedef ReportFileDeleter = Future<void> Function(String tripId);

final reportFileDeleterProvider = Provider<ReportFileDeleter>((ref) {
  final cacheDir = ref.watch(appStorageProvider).cacheDir;
  return (tripId) => deleteShareFolder(cacheDir, tripReportFolder(tripId));
});
