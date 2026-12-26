/// SHA-256 for photos, videos and seals, which can be large: inputs past a
/// few hundred kilobytes are hashed on a background isolate, so the UI
/// keeps drawing while a long clip is fingerprinted.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart' as crypto;

import 'sha256.dart';

/// Inputs up to this size are hashed where they are; hashing them takes
/// less time than starting an isolate.
const _inlineLimit = 512 * 1024;

/// SHA-256 of [data] as lower-case hex: a [String] is hashed as UTF-8, a
/// list of bytes as it is.
Future<String> sha256Hex(Object data) async {
  final size = switch (data) {
    final String text => text.length,
    final List<int> bytes => bytes.length,
    _ => throw ArgumentError.value(data, 'data', 'Expected text or bytes'),
  };
  if (size <= _inlineLimit) return sha256HexSync(data);
  return Isolate.run(() => sha256HexSync(data is String ? utf8.encode(data) : data));
}

/// SHA-256 of the file at [path] as lower-case hex, read in chunks on a
/// background isolate, so a video never has to fit in memory at once.
Future<String> sha256HexOfFile(String path) => Isolate.run(() async => (await crypto.sha256.bind(File(path).openRead()).first).toString());
