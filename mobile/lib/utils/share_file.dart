import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../core/providers.dart';
import '../core/storage/app_storage.dart';
import '../core/time.dart';

/// How a file left the app: handed to an app the traveller picked in the
/// share sheet, not at all, or [unknown] where the phone doesn't say
/// which. Only [shared] counts as sent.
enum ShareResult { shared, cancelled, unknown }

/// What goes with a shared file. [text] goes in the message body, so the
/// essentials arrive even if the file does not.
class ShareCopy {
  const ShareCopy({required this.title, required this.text});

  final String title;
  final String text;
}

/// A file to share: written to [folder] in the cache, then handed to the share sheet.
class ShareableFile {
  const ShareableFile({required this.fileName, required this.mimeType, required this.bytes, required this.folder, this.tidy});

  /// Text, written as UTF-8.
  ShareableFile.text({required this.fileName, required this.mimeType, required String text, required this.folder, this.tidy})
    : bytes = Uint8List.fromList(utf8.encode(text));

  final String fileName;
  final String mimeType;
  final Uint8List bytes;

  /// The cache folder the file is written to before sharing, like `exports`.
  final String folder;

  /// A cache folder whose files older than `age` are deleted before this one
  /// is written ([deleteOldShareFiles]). Files handed to the share sheet are
  /// left for the app they went to, which may read them a while later, so
  /// they can't go as soon as the sheet closes; they go here instead.
  final ({String folder, Duration age})? tidy;
}

/// The cache folder [folder] in [cacheDir], not created when missing.
Directory _shareFolder(Directory cacheDir, String folder) => Directory('${cacheDir.path}${Platform.pathSeparator}$folder');

/// Deletes the files in the cache folder [folder], and in the folders in it,
/// last changed longer than [age] ago.
Future<void> deleteOldShareFiles(Directory cacheDir, String folder, Duration age, {DateTime? now}) async {
  final dir = _shareFolder(cacheDir, folder);
  final before = (now ?? DateTime.now()).subtract(age);
  try {
    if (!await dir.exists()) return;
    await for (final entity in dir.list(recursive: true)) {
      if (entity is File && (await entity.lastModified()).isBefore(before)) await entity.delete();
    }
  } on FileSystemException catch (err) {
    debugPrint('Could not tidy the $folder folder: ${err.osError?.message ?? err.message}');
  }
}

/// Deletes the cache folder [folder] in [cacheDir], with everything in it.
Future<void> deleteShareFolder(Directory cacheDir, String folder) async {
  try {
    final dir = _shareFolder(cacheDir, folder);
    if (await dir.exists()) await dir.delete(recursive: true);
  } on FileSystemException catch (err) {
    debugPrint('Could not delete the $folder folder: ${err.osError?.message ?? err.message}');
  }
}

/// Sends files to the share sheet. Tests replace it to see what was shared.
class FileSharer {
  const FileSharer(this._storage);

  final AppStorage _storage;

  /// Writes [file] to the cache, after tidying the folder it names, and
  /// opens the share sheet with it. [origin] is where the sheet points from
  /// on iPad.
  Future<ShareResult> shareFile(ShareableFile file, ShareCopy copy, {Rect? origin}) async {
    if (file.tidy case (:final folder, :final age)) await deleteOldShareFiles(_storage.cacheDir, folder, age);
    final dir = await _storage.shareFolder(file.folder);
    final path = '${dir.path}${Platform.pathSeparator}${file.fileName}';
    await File(path).writeAsBytes(file.bytes, flush: true);
    final result = await SharePlus.instance.share(
      ShareParams(
        title: copy.title,
        subject: copy.title,
        text: copy.text,
        files: [XFile(path, mimeType: file.mimeType, name: file.fileName)],
        sharePositionOrigin: origin,
      ),
    );
    return switch (result.status) {
      ShareResultStatus.success => ShareResult.shared,
      ShareResultStatus.dismissed => ShareResult.cancelled,
      ShareResultStatus.unavailable => ShareResult.unknown,
    };
  }

  /// Hands a JSON document to the share sheet, from the `exports` cache folder.
  Future<ShareResult> saveJsonFile(String fileName, String json, ShareCopy copy, {Rect? origin}) => shareFile(
    ShareableFile.text(fileName: fileName, mimeType: 'application/json', text: json, folder: 'exports'),
    copy,
    origin: origin,
  );
}

/// `Tokyo & Kyoto` → `Tokyo_Kyoto`: the name's letters and digits only, for
/// the start of a file's name, or [fallback] when it has none. A slash or
/// `..` in a name, which can come from another phone's trip file, never
/// reaches the path.
String fileNameStem(String name, String fallback) {
  final safe = name.replaceAll(RegExp('[^a-z0-9]+', caseSensitive: false), '_').replaceAll(RegExp(r'^_+|_+$'), '');
  return safe.isEmpty ? fallback : safe;
}

/// `Tokyo & Kyoto` → `Tokyo_Kyoto_2026-10-12.json`, dated today in UTC.
String exportFileName(String name, String fallback, {DateTime? now}) {
  final date = isoString(now ?? DateTime.now()).substring(0, 10);
  return '${fileNameStem(name, fallback)}_$date.json';
}

/// Where a share sheet should point from on iPad: the widget that opened it.
Rect? shareOrigin(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

final fileSharerProvider = Provider<FileSharer>((ref) => FileSharer(ref.watch(appStorageProvider)));
