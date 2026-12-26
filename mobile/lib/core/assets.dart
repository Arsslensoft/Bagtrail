import 'dart:convert';

import 'package:flutter/services.dart';

/// Reads a text file shipped with the app, such as `assets/rates.json`.
///
/// Not `loadString`, which decodes larger files on another isolate and
/// keeps every one it has read in memory. It is async, never already done,
/// because `Future.wait` drops futures that are.
Future<String> readAsset(String path) async => utf8.decode(Uint8List.sublistView(await rootBundle.load(path)));
