import 'dart:io';

import 'package:flutter/foundation.dart';

import 'cipher.dart';

/// The shape of an id that may name a file: letters, digits, `-` and `_`,
/// as the UUIDs `generateId` makes, up to 128 of them. Ids reach the store
/// from records other phones send, so one like `../lock` must never become
/// a path: nothing with a `/`, a `\` or a dot gets through.
final _safeId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

/// Whether [id] can name a file in a [BlobStore].
bool isSafeBlobId(String id) => _safeId.hasMatch(id);

/// Photos and videos, kept outside the JSON records: one file per id in a
/// folder named after the store.
///
/// With the app lock on, files are encrypted with [cipher] under the same
/// names. Encrypted files are told apart by their header, so a folder that
/// is half encrypted still reads.
class BlobStore {
  /// A store in the folder [name] under [root].
  BlobStore(Directory root, this.name, {this.defaultExtension = 'jpg'}) : _dir = Directory('${root.path}${Platform.pathSeparator}$name');

  /// A store that keeps its files in memory, for widget tests, where file
  /// access doesn't run.
  BlobStore.memory(this.name, {this.defaultExtension = 'jpg'}) : _dir = null;

  final String name;

  /// The extension files get when none is given, without the dot.
  final String defaultExtension;

  final Directory? _dir;
  final Map<String, Uint8List> _memory = {};

  /// Encrypts what is saved, and decrypts what is loaded. Null while the
  /// lock is off, or still locked.
  StorageCipher? cipher;

  /// Whether files are saved encrypted. A store in memory never is.
  bool get encrypts => cipher != null && _dir != null;

  /// Throws an [ArgumentError] for an id or extension that isn't safe to
  /// name a file with ([isSafeBlobId]).
  String _fileName(String id, String? extension) {
    final ext = extension ?? defaultExtension;
    if (!isSafeBlobId(id)) throw ArgumentError.value(id, 'id', 'not a photo or video id');
    if (!isSafeBlobId(ext)) throw ArgumentError.value(ext, 'extension', 'not a file extension');
    return '$id.$ext';
  }

  /// What a file's encryption is bound to: the store and the file's name.
  String _label(String fileName) => '$name/$fileName';

  /// Where the file for [id] is, or would be. Null for a store in memory.
  /// Throws an [ArgumentError] for an id that can't name a file.
  File? fileFor(String id, {String? extension}) {
    final dir = _dir;
    final fileName = _fileName(id, extension);
    return dir == null ? null : File('${dir.path}${Platform.pathSeparator}$fileName');
  }

  /// Throws an [ArgumentError] for an id that can't name a file.
  Future<void> save(String id, Uint8List bytes, {String? extension}) async {
    final file = fileFor(id, extension: extension);
    if (file == null) {
      _memory[_fileName(id, extension)] = bytes;
      return;
    }
    final cipher = this.cipher;
    final stored = cipher == null ? bytes : await cipher.sealAsync(bytes, _label(_fileName(id, extension)));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(stored, flush: true);
  }

  /// The bytes stored for [id], or null when they are gone, or encrypted
  /// and the store has no key to open them, or [id] can't name a file, as
  /// none was ever saved under it.
  Future<Uint8List?> load(String id, {String? extension}) async {
    if (!isSafeBlobId(id)) return null;
    final file = fileFor(id, extension: extension);
    if (file == null) return _memory[_fileName(id, extension)];
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on FileSystemException {
      return null;
    }
    if (!isSealed(bytes)) return bytes;
    final cipher = this.cipher;
    if (cipher == null) return null;
    try {
      return await cipher.openAsync(bytes, _label(_fileName(id, extension)));
    } catch (err) {
      debugPrint('Could not decrypt $name/${_fileName(id, extension)}: $err');
      return null;
    }
  }

  /// Every file in the store, of any type, without temp files.
  Future<List<File>> _files() async {
    final dir = _dir;
    if (dir == null || !await dir.exists()) return [];
    return [
      await for (final entity in dir.list())
        if (entity is File && !entity.path.endsWith('.tmp')) entity,
    ];
  }

  /// How many files the store holds, of any type.
  Future<int> countFiles() async => (await _files()).length;

  /// Encrypts every plain file with [cipher], or with [encrypt] false,
  /// decrypts every encrypted one, each through a temp file renamed over
  /// it. Calls [onFile] after each file, changed or not. A file that can't
  /// be read, opened or written is left as it is; returns how many were.
  Future<int> convertAll({required bool encrypt, void Function()? onFile}) async {
    final cipher = this.cipher;
    if (cipher == null) throw StateError('$name has no key to convert its files with.');
    final dir = _dir;
    if (dir == null || !await dir.exists()) return 0;
    // Left by a conversion cut off before its rename: the file it was for is still whole.
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.tmp')) await entity.delete();
    }
    var left = 0;
    for (final file in await _files()) {
      try {
        final bytes = await file.readAsBytes();
        if (isSealed(bytes) != encrypt) {
          final label = _label(file.path.substring(dir.path.length + 1));
          final converted = encrypt ? await cipher.sealAsync(bytes, label) : await cipher.openAsync(bytes, label);
          final temp = File('${file.path}.tmp');
          await temp.writeAsBytes(converted, flush: true);
          await temp.rename(file.path);
        }
      } catch (err) {
        left++;
        debugPrint('Could not ${encrypt ? 'encrypt' : 'decrypt'} ${file.path}: $err');
      }
      onFile?.call();
    }
    return left;
  }

  /// Deletes the files for [ids], skipping ids that can't name a file.
  Future<void> delete(Iterable<String> ids, {String? extension}) async {
    for (final id in ids) {
      if (!isSafeBlobId(id)) continue;
      final file = fileFor(id, extension: extension);
      if (file == null) {
        _memory.remove(_fileName(id, extension));
        continue;
      }
      try {
        await file.delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }

  /// The ids of every file with [extension] in the store, leaving out
  /// files whose name isn't an id this store could have saved.
  Future<List<String>> listIds({String? extension}) async {
    final suffix = '.${extension ?? defaultExtension}';
    final dir = _dir;
    final Iterable<String> names;
    if (dir == null) {
      names = _memory.keys;
    } else {
      if (!await dir.exists()) return [];
      names = [
        await for (final entity in dir.list())
          if (entity is File) entity.path.substring(dir.path.length + 1),
      ];
    }
    return [
      for (final name in names)
        if (name.endsWith(suffix) && isSafeBlobId(name.substring(0, name.length - suffix.length)))
          name.substring(0, name.length - suffix.length),
    ];
  }

  /// Deletes every file, with the folder that held them.
  Future<void> deleteAll() async {
    final dir = _dir;
    if (dir == null) {
      _memory.clear();
      return;
    }
    try {
      await dir.delete(recursive: true);
    } on FileSystemException catch (err) {
      // Fails only when the folder isn't there, as before the first photo.
      if (await dir.exists()) debugPrint('Could not delete $name: $err');
    }
  }
}
