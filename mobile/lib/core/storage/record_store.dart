import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'cipher.dart';

/// The folder, under the app's data, that holds one JSON file per key.
const storageDirName = 'bagtrail-data';

/// The app's records: one file per key, named after it.
///
/// [open] reads every file once. After that, [get] and [set] are
/// synchronous: a write updates memory at once and reaches disk in the
/// background, through a temp file renamed over the old one, so an
/// interrupted write leaves either the old file or a complete temp file,
/// never a torn one. [flush] waits for the writes.
///
/// With the app lock on, records are encrypted with a [StorageCipher]
/// (`cipher.dart`), all but the [plainKeys]. Encrypted files are told apart
/// by their header, so a folder that is half encrypted still reads. Until
/// [unlock] gives the key, encrypted records are sealed: they have no value
/// and their files are never overwritten.
class RecordStore {
  RecordStore._(this._dir, this.plainKeys);

  /// A store that keeps everything in memory, for tests.
  factory RecordStore.memory([Map<String, String> values = const {}]) => RecordStore._(null, const {}).._cache.addAll(values);

  /// Opens the store in [dir], reading every record it can without a key.
  static Future<RecordStore> open(Directory dir, {Set<String> plainKeys = const {}}) async {
    final store = RecordStore._(dir, plainKeys);
    await store._loadAll();
    return store;
  }

  final Directory? _dir;

  /// Keys written in plain text even with a cipher, to be read while the app is locked.
  final Set<String> plainKeys;

  /// Encrypts what is written, and decrypts what is read. Null while the lock is off.
  StorageCipher? _cipher;

  final Map<String, String> _cache = {};

  /// Keys whose file exists but could not be read. Their file is never overwritten.
  final Set<String> _unreadable = {};

  /// Keys whose file is encrypted and no key was given yet, with the name
  /// of the file that holds each. Their files are never overwritten.
  final Map<String, String> _sealed = {};

  /// The latest value per key that still has to be written to disk.
  final Map<String, String> _pending = {};

  /// The running write loop per key.
  final Map<String, Future<void>> _writers = {};

  final Map<String, Set<VoidCallback>> _listeners = {};
  final Set<VoidCallback> _anyListeners = {};

  /// While [clear] runs, the only keys still saved.
  Set<String>? _keptKeys;

  /// The stored text for [key], or null when it was never set.
  String? get(String key) => _cache[key];

  /// Every key that holds a value.
  Iterable<String> get keys => _cache.keys;

  /// Whether some records are encrypted and wait for [unlock].
  bool get hasSealed => _sealed.isNotEmpty;

  /// Whether [key]'s file is there but gave no value: it couldn't be read
  /// or decrypted, or is still sealed. [get] then says null, as for a key
  /// never set, but the data may well be on disk, so nothing may be taken
  /// as gone because of it.
  bool isUnreadable(String key) => _unreadable.contains(key) || _sealed.containsKey(key);

  /// Reads the sealed records with [cipher], which from now on also
  /// encrypts what is written. A record it can't open is left untouched,
  /// as an unreadable file is.
  Future<void> unlock(StorageCipher cipher) async {
    _cipher = cipher;
    final sealed = {..._sealed};
    _sealed.clear();
    for (final MapEntry(:key, value: name) in sealed.entries) {
      try {
        final bytes = await File('${_dir!.path}${Platform.pathSeparator}$name').readAsBytes();
        _cache[key] = utf8.decode(await cipher.openAsync(bytes, key));
        // Only a temp file was left: write it back as the record.
        if (name.endsWith('.tmp')) {
          _pending[key] = _cache[key]!;
          _scheduleWrite(key);
        }
      } catch (err) {
        _unreadable.add(key);
        debugPrint('Could not decrypt "$key"; its file is left untouched: $err');
      }
      _notify(key);
    }
  }

  /// Stops encrypting what is written, once the encrypted data is deleted.
  void forgetKey() => _cipher = null;

  /// Writes every record again, encrypted with [cipher], or in plain text
  /// when it is null, and resolves once they are on disk. A record that is
  /// already as it should be is written again all the same.
  Future<void> rewriteAll(StorageCipher? cipher) async {
    _cipher = cipher;
    if (_dir == null) return;
    for (final key in _cache.keys) {
      if (plainKeys.contains(key) || _unreadable.contains(key)) continue;
      _pending[key] = _cache[key]!;
      _scheduleWrite(key);
    }
    await flush();
  }

  /// The records whose file is still encrypted, as a write that failed, or
  /// a file that couldn't be read, leaves it: none once [rewriteAll] has
  /// written every one plain. A temp file counts where it is all there is
  /// of its record, as only then is it read at the next start.
  Future<List<String>> encryptedOnDisk() => _keysOnDisk(sealed: true);

  /// The reverse of [encryptedOnDisk], for turning the lock on: the
  /// records but the [plainKeys] whose file is still plain, as a write that
  /// failed, or a file that couldn't be read, leaves it. None once
  /// [rewriteAll] has encrypted every one.
  Future<List<String>> plainOnDisk() => _keysOnDisk(sealed: false);

  /// The records whose file is encrypted, when [sealed], or else plain. A
  /// file that can't be read counts either way, as it can't be told.
  Future<List<String>> _keysOnDisk({required bool sealed}) async {
    final dir = _dir;
    if (dir == null || !await dir.exists()) return const [];
    final names = {
      await for (final entity in dir.list())
        if (entity is File) _baseName(entity.path),
    };
    final keys = <String>[];
    for (final name in names) {
      final key = _keyOfFile(name);
      if (key == null || (name.endsWith('.tmp') && names.contains(name.substring(0, name.length - '.tmp'.length)))) continue;
      if (!sealed && plainKeys.contains(key)) continue;
      try {
        if (isSealed(await File('${dir.path}${Platform.pathSeparator}$name').readAsBytes()) == sealed) keys.add(key);
      } on FileSystemException {
        // Can't tell: as good as left as it was.
        keys.add(key);
      }
    }
    return keys;
  }

  /// Stores [value] under [key] now, and on disk soon after.
  void set(String key, String value) {
    _cache[key] = value;
    _notify(key);
    // The data is being deleted: nothing written meanwhile may bring it back.
    final kept = _keptKeys;
    if (kept != null && !kept.contains(key)) return;
    if (_dir == null) return;
    _pending[key] = value;
    _scheduleWrite(key);
  }

  /// The stored JSON for [key], decoded, or null when it is missing or not JSON.
  Object? readJson(String key) {
    final raw = _cache[key];
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } on FormatException {
      return null;
    }
  }

  /// Stores [value] as JSON under [key].
  void writeJson(String key, Object? value) => set(key, jsonEncode(value));

  /// Calls [listener] after every [set] of [key]. Returns a function that stops it.
  VoidCallback listen(String key, VoidCallback listener) {
    final listeners = _listeners.putIfAbsent(key, () => {})..add(listener);
    return () => listeners.remove(listener);
  }

  /// Calls [listener] after every change to any key.
  VoidCallback listenAll(VoidCallback listener) {
    _anyListeners.add(listener);
    return () => _anyListeners.remove(listener);
  }

  void _notify(String key) {
    for (final listener in [...?_listeners[key]]) {
      listener();
    }
    for (final listener in [..._anyListeners]) {
      listener();
    }
  }

  /// Resolves once every write made so far has reached disk, or failed and been logged.
  Future<void> flush() async {
    while (_writers.isNotEmpty) {
      await Future.wait([..._writers.values]);
    }
  }

  /// Deletes every stored value except the [keep] keys, with its file.
  /// Writes already queued finish first and are deleted with the rest.
  Future<void> clear({required Set<String> keep}) async {
    _keptKeys = keep;
    try {
      await flush();
      final removed = _cache.keys.where((key) => !keep.contains(key)).toList();
      for (final key in removed) {
        _cache.remove(key);
      }
      _unreadable.removeWhere((key) => !keep.contains(key));
      _sealed.removeWhere((key, _) => !keep.contains(key));

      final dir = _dir;
      if (dir != null && await dir.exists()) {
        await for (final entity in dir.list()) {
          if (entity is! File) continue;
          final key = _keyOfFile(_baseName(entity.path));
          if (key != null && !keep.contains(key)) await entity.delete();
        }
      }
      removed.forEach(_notify);
    } finally {
      _keptKeys = null;
    }
  }

  static String _fileName(String key) => '${Uri.encodeComponent(key)}.json';

  static String _baseName(String path) => path.substring(path.lastIndexOf(Platform.pathSeparator) + 1);

  /// The key a file in the folder holds, or null for a file that is not a record.
  static String? _keyOfFile(String name) {
    final match = RegExp(r'^(.*)\.json(\.tmp)?$').firstMatch(name);
    if (match == null) return null;
    final encoded = match.group(1)!;
    try {
      return Uri.decodeComponent(encoded);
    } on ArgumentError {
      return encoded;
    }
  }

  File _fileOf(String key) => File('${_dir!.path}${Platform.pathSeparator}${_fileName(key)}');

  Future<void> _loadAll() async {
    final dir = _dir!;
    if (!await dir.exists()) return;
    final names = <String>{};
    await for (final entity in dir.list()) {
      if (entity is File) names.add(_baseName(entity.path));
    }
    for (final name in names) {
      final key = _keyOfFile(name);
      if (key == null || _cache.containsKey(key) || name.endsWith('.tmp')) continue;
      try {
        final value = await _read(key, await _fileOf(key).readAsBytes(), name);
        if (value != null) _cache[key] = value;
      } catch (err) {
        _unreadable.add(key);
        debugPrint('Could not read "$key" from disk; its file is left untouched: $err');
      }
    }
    // A write was cut off after the old file went: the temp file is complete.
    for (final name in names.where((name) => name.endsWith('.json.tmp'))) {
      final key = _keyOfFile(name);
      if (key == null || _cache.containsKey(key) || _unreadable.contains(key) || _sealed.containsKey(key)) continue;
      try {
        final value = await _read(key, await File('${dir.path}${Platform.pathSeparator}$name').readAsBytes(), name);
        if (value == null) continue;
        _cache[key] = value;
        _pending[key] = value;
        _scheduleWrite(key);
      } catch (err) {
        debugPrint('Could not recover "$key" from its temp file: $err');
      }
    }
  }

  /// The text of [key]'s file [name], or null when it is encrypted and no key was given yet.
  Future<String?> _read(String key, Uint8List bytes, String name) async {
    if (!isSealed(bytes)) return utf8.decode(bytes);
    final cipher = _cipher;
    if (cipher == null) {
      _sealed[key] = name;
      return null;
    }
    return utf8.decode(await cipher.openAsync(bytes, key));
  }

  void _scheduleWrite(String key) {
    if (_writers.containsKey(key)) return; // the running loop picks up the latest value
    final done = Completer<void>();
    _writers[key] = done.future;
    unawaited(() async {
      try {
        while (_pending.containsKey(key)) {
          final value = _pending.remove(key)!;
          if (_unreadable.contains(key) || _sealed.containsKey(key)) {
            debugPrint('Not saving "$key": its file on disk could not be read, so it is left untouched.');
            continue;
          }
          try {
            await _writeFile(key, value);
          } catch (err) {
            debugPrint('Could not save "$key" to disk: $err');
          }
        }
      } finally {
        _writers.removeWhere((other, _) => other == key);
        done.complete();
      }
    }());
  }

  /// Writes a temp file and renames it over the record, which replaces it
  /// in one step. Encrypted when there is a cipher and [key] isn't plain.
  Future<void> _writeFile(String key, String value) async {
    final file = _fileOf(key);
    final temp = File('${file.path}.tmp');
    final cipher = _cipher;
    final text = Uint8List.fromList(utf8.encode(value));
    final bytes = cipher == null || plainKeys.contains(key) ? text : await cipher.sealAsync(text, key);
    await temp.parent.create(recursive: true);
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(file.path);
  }
}
