import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'blob_store.dart';
import 'cipher.dart';
import 'keys.dart';
import 'record_store.dart';

/// Thrown when turning the lock off leaves files still encrypted, as when
/// the disk is full or a file can't be read: only the key opens them, so it
/// must be kept until they are plain.
class StillEncryptedError extends StateError {
  StillEncryptedError(this.count) : super('$count of the app’s files are still encrypted.');

  final int count;
}

/// Thrown when turning the lock on leaves files plain, as when the disk is
/// full or a file can't be read: the lock is on, but they can still be read
/// without it, so the switch isn't over until they are encrypted too.
class StillPlainError extends StateError {
  StillPlainError(this.count) : super('$count of the app’s files are still not encrypted.');

  final int count;
}

/// Cache folders the app writes files to before sharing or reading them:
/// trips, claim packs, tags, records, and photos handed to the text reader.
const sharedFileFolders = ['exports', 'claim-pack-exports', 'found-tags', 'tag-guard-exports', 'tag-guard-ocr'];

/// Cache folders plugins copy files to, plain, and leave behind: what
/// share_plus hands the share sheet on Android, and what file_picker picked.
const pluginCacheFolders = ['share_plus', 'file_picker'];

/// The names of the files the image picker and the camera leave in the
/// cache, or in the temp folder on iOS: `image_picker…` for photos taken or
/// picked, and CameraX's `CAP….jpg`.
final _pluginCacheFile = RegExp(r'^(image_picker.*|CAP.*\.jpg)$');

/// A folder the image picker copies a picked photo into on Android, named
/// with a random UUID.
final _pluginCacheUuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);

/// Everything the app keeps on the phone:
///
/// - records under `Library/bagtrail-data` on iOS and
///   `files/bagtrail-data` on Android;
/// - photos and videos in folders under `Documents` on iOS and `files` on
///   Android;
/// - files made for sharing in the cache;
/// - the app lock's settings beside the records folder, in
///   `bagtrail-lock.json`.
class AppStorage {
  AppStorage({
    required this.records,
    required this.itemPhotos,
    required this.claimPhotos,
    required this.guardPhotos,
    required this.guardVideos,
    required this.cacheDir,
    this.pluginCacheDirs = const [],
    this.lockFile,
  });

  static Future<AppStorage> open() async {
    final Directory library;
    final Directory data;
    if (Platform.isIOS) {
      library = await getLibraryDirectory();
      data = await getApplicationDocumentsDirectory();
    } else {
      // Android's files directory serves as both.
      library = await getApplicationSupportDirectory();
      data = library;
    }
    final records = await RecordStore.open(
      Directory('${library.path}${Platform.pathSeparator}$storageDirName'),
      plainKeys: StorageKeys.plainWhenLocked,
    );
    final cache = await getApplicationCacheDirectory();
    return AppStorage(
      records: records,
      itemPhotos: BlobStore(data, 'item-photos'),
      claimPhotos: BlobStore(data, 'claim-pack'),
      guardPhotos: BlobStore(data, 'tag-guard'),
      guardVideos: BlobStore(data, 'tag-guard-video', defaultExtension: 'mp4'),
      cacheDir: cache,
      // The same folder on Android; on iOS the image picker writes to the temp folder.
      pluginCacheDirs: {cache.path, (await getTemporaryDirectory()).path}.map(Directory.new).toList(),
      lockFile: File('${library.path}${Platform.pathSeparator}bagtrail-lock.json'),
    );
  }

  /// Everything in memory, for tests.
  factory AppStorage.memory({Map<String, String> records = const {}, Directory? cacheDir}) => AppStorage(
    records: RecordStore.memory(records),
    itemPhotos: BlobStore.memory('item-photos'),
    claimPhotos: BlobStore.memory('claim-pack'),
    guardPhotos: BlobStore.memory('tag-guard'),
    guardVideos: BlobStore.memory('tag-guard-video', defaultExtension: 'mp4'),
    cacheDir: cacheDir ?? Directory.systemTemp,
  );

  final RecordStore records;

  /// Photos of packed items, from snap to add or a claim: `Product.photoId` points here.
  final BlobStore itemPhotos;

  /// The claim pack's photos of damage and receipts.
  final BlobStore claimPhotos;

  /// Tag guard's photos.
  final BlobStore guardPhotos;

  /// Tag guard's video clips: `.mp4` as recorded, `.mov` for picked iPhone clips, `.webm` from the web build.
  final BlobStore guardVideos;

  /// Where files made for sharing are written, in folders like `exports`.
  final Directory cacheDir;

  /// Where plugins leave plain copies of files ([deletePluginCaches]): the
  /// cache, and the temp folder, where the image picker writes on iOS.
  /// None in memory, whose [cacheDir] is the system's temp folder, shared
  /// with everything else that runs.
  final List<Directory> pluginCacheDirs;

  /// The app lock's settings, which say whether it is on. Null in memory.
  final File? lockFile;

  List<BlobStore> get _blobStores => [itemPhotos, claimPhotos, guardPhotos, guardVideos];

  /// Opens the encrypted records, and the photos and videos, with [cipher].
  Future<void> unlock(StorageCipher cipher) async {
    for (final store in _blobStores) {
      store.cipher = cipher;
    }
    await records.unlock(cipher);
  }

  /// Stops encrypting what is saved, once the encrypted data is deleted.
  void forgetKey() {
    for (final store in _blobStores) {
      store.cipher = null;
    }
    records.forgetKey();
  }

  /// Encrypts every record but the plain ones, and every photo and video,
  /// with [cipher], which from then on encrypts what is saved. Files
  /// already encrypted are left as they are, so a switch cut off part way
  /// can run again. One that can't be encrypted stays plain, and readable:
  /// then it throws a [StillPlainError] at the end, so the switch isn't
  /// taken for done, and runs again. Calls [onProgress] with how many of
  /// the files are done.
  Future<void> encryptAll(StorageCipher cipher, {void Function(int done, int total)? onProgress}) async {
    final left = await _convertAll(cipher, encrypt: true, onProgress: onProgress) + (await records.plainOnDisk()).length;
    if (left > 0) throw StillPlainError(left);
  }

  /// The reverse of [encryptAll], with the [cipher] that encrypted them.
  /// What is saved afterwards is plain. Throws a [StillEncryptedError] when
  /// a file is still encrypted at the end, which only [cipher] opens.
  Future<void> decryptAll(StorageCipher cipher, {void Function(int done, int total)? onProgress}) async {
    final left = await _convertAll(cipher, encrypt: false, onProgress: onProgress) + (await records.encryptedOnDisk()).length;
    if (left > 0) throw StillEncryptedError(left);
  }

  /// Returns how many photos and videos it left as they were.
  Future<int> _convertAll(StorageCipher cipher, {required bool encrypt, void Function(int done, int total)? onProgress}) async {
    await unlock(cipher);
    final total = 1 + (await Future.wait([for (final store in _blobStores) store.countFiles()])).fold<int>(0, (a, b) => a + b);
    var done = 0;
    onProgress?.call(done, total);
    await records.rewriteAll(encrypt ? cipher : null);
    onProgress?.call(++done, total);
    var left = 0;
    for (final store in _blobStores) {
      final failed = await store.convertAll(encrypt: encrypt, onFile: () => onProgress?.call(++done, total));
      left += failed;
      // Plain from now on, once none of its files needs the key.
      if (!encrypt && failed == 0) store.cipher = null;
    }
    return left;
  }

  /// Deletes the files made for sharing, which are never encrypted.
  Future<void> deleteSharedFiles() async {
    for (final name in sharedFileFolders) {
      final dir = Directory('${cacheDir.path}${Platform.pathSeparator}$name');
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } on FileSystemException {
        // Fails only for a folder that was never made, or is already gone.
      }
    }
  }

  /// Deletes the plain copies plugins leave in [pluginCacheDirs]: files
  /// handed to the share sheet, and photos and files picked or taken, once
  /// the app has read them. Only when the lock is turned on and when
  /// everything is deleted, never on coming back to the app, when a photo
  /// just picked may still be on its way to it.
  Future<void> deletePluginCaches() async {
    for (final dir in pluginCacheDirs) {
      final List<FileSystemEntity> entries;
      try {
        entries = await dir.list().toList();
      } on FileSystemException {
        continue; // Not there yet.
      }
      for (final entry in entries) {
        final name = entry.path.substring(entry.path.lastIndexOf(Platform.pathSeparator) + 1);
        final ours = entry is Directory
            ? pluginCacheFolders.contains(name) || _pluginCacheUuid.hasMatch(name)
            : entry is File && _pluginCacheFile.hasMatch(name);
        if (!ours) continue;
        try {
          await entry.delete(recursive: true);
        } on FileSystemException catch (err) {
          debugPrint('Could not delete $name from the cache: $err');
        }
      }
    }
  }

  /// A folder in the cache for files made for sharing, created if missing.
  Future<Directory> shareFolder(String name) async {
    final dir = Directory('${cacheDir.path}${Platform.pathSeparator}$name');
    await dir.create(recursive: true);
    return dir;
  }
}
