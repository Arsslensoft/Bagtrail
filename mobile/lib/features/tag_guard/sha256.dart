/// SHA-256 that runs synchronously, for the record's event chain: every
/// store change hashes one small event, and the store's calls stay
/// synchronous. Photos, videos and anything else large go through
/// `sha256Hex` in `hash.dart`, which moves big inputs off the UI isolate.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;

/// SHA-256 of [data] as lower-case hex. [data] is a [String], hashed as
/// UTF-8 (a lone surrogate becomes U+FFFD, as `TextEncoder` writes it), or
/// a list of bytes.
String sha256HexSync(Object data) => crypto.sha256.convert(_bytesOf(data)).toString();

List<int> _bytesOf(Object data) => switch (data) {
  final String text => utf8.encode(text),
  final List<int> bytes => bytes,
  _ => throw ArgumentError.value(data, 'data', 'Expected text or bytes'),
};
