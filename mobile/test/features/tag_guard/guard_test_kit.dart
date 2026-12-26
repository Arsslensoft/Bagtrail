/// What tag guard's tests share: records to start from, and fakes for the
/// phone's signing key, links, share sheet, location and text recognition.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:bagtrail/core/json.dart';
import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/features/tag_guard/camera/capture.dart';
import 'package:bagtrail/features/tag_guard/cctv_sheet.dart';
import 'package:bagtrail/features/tag_guard/compose.dart';
import 'package:bagtrail/features/tag_guard/events.dart';
import 'package:bagtrail/features/tag_guard/location.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/ocr.dart';
import 'package:bagtrail/features/tag_guard/read_photo.dart';
import 'package:bagtrail/features/tag_guard/share.dart';
import 'package:bagtrail/features/tag_guard/sign.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/utils/airports.dart';
import 'package:bagtrail/utils/share_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

const guardStamp = '2026-10-13T08:00:00.000Z';

/// A phone's signature as a seal holds it, for tests that only show it: it
/// checks nothing.
final phoneSignature = SealSignature(signature: base64Encode(List.filled(64, 1)), publicKey: publicKeyPem(List.filled(32, 7)));

/// Links handed to the phone, which all open.
class FakeLinks extends ExternalLinks {
  final opened = <String>[];
  bool opens = true;

  @override
  Future<bool> openExternal(String url) async {
    opened.add(url);
    return opens;
  }
}

/// The share sheet, answering with [result]. Nothing is written to disk.
class FakeSharer extends FileSharer {
  FakeSharer() : super(AppStorage.memory());

  ShareResult result = ShareResult.shared;
  final shared = <({ShareableFile file, ShareCopy copy})>[];

  /// The trips whose report files were deleted, with their record.
  final deletedReports = <String>[];

  @override
  Future<ShareResult> shareFile(ShareableFile file, ShareCopy copy, {Rect? origin}) async {
    shared.add((file: file, copy: copy));
    return result;
  }
}

/// Text handed to the share sheet.
class FakeTextSharer {
  final shared = <({String title, String text})>[];
  bool sends = true;

  Override get asOverride => textSharerProvider.overrideWithValue((title, text, {origin}) async {
    shared.add((title: title, text: text));
    return sends;
  });
}

/// The barcodes the tag photo's decoder finds, one photo at a time.
class QueuedBarcodes implements BarcodeReader {
  final values = <String>[];

  @override
  Future<List<String>> readTagBarcodes(Uint8List bytes) async => values.isEmpty ? const [] : [values.removeAt(0)];
}

/// A phone that reads no text off photos.
class NoText implements TextReader {
  @override
  Future<List<OcrLine>?> recognizeText(Uint8List bytes) async => null;
}

/// Where the fake phone is: at Johannesburg airport, as the Playwright spec put it.
final airportPosition = (latitude: -26.1392, longitude: 28.246, accuracy: 20.0, timestamp: DateTime.utc(2026, 10, 15, 7, 59));

/// Everything a tag guard screen needs faked, in one place.
class GuardFakes {
  GuardFakes({this.position});

  /// Where the phone keeps its signing key: empty at first.
  final keys = MemorySigningKeyStore();
  final links = FakeLinks();
  final sharer = FakeSharer();
  final textSharer = FakeTextSharer();
  final barcodes = QueuedBarcodes();

  /// The airports the phone knows: none, unless a test adds some.
  AirportTable airports = AirportTable.parse('');

  /// Where the phone is; null for location off.
  final RawPosition? position;

  List<Override> get overrides => [
    signingKeyStoreProvider.overrideWithValue(keys),
    externalLinksProvider.overrideWithValue(links),
    fileSharerProvider.overrideWithValue(sharer),
    reportFileDeleterProvider.overrideWithValue((tripId) async => sharer.deletedReports.add(tripId)),
    textSharer.asOverride,
    photoReaderProvider.overrideWithValue(PhotoReader(barcodes: barcodes, text: NoText())),
    guardLocatorProvider.overrideWithValue(GuardLocator(airports: () async => airports, readPosition: (_) async => position)),
    photoPreparerProvider.overrideWithValue((bytes) async => bytes),
    videoLengthReaderProvider.overrideWithValue((_) async => null),
  ];
}

/// A tag guard record as JSON, as it is stored, with [extra] over an empty one.
JsonMap guardRecordJson([JsonMap extra = const {}]) => {
  'tripId': 'trip-1',
  'bags': <Object?>[],
  'seals': <Object?>[],
  'arrivals': <Object?>[],
  'events': <Object?>[],
  'updatedAt': '',
  ...extra,
};

/// A photo of [kind] as the record lists it.
JsonMap photoJson(String id, [String kind = 'bag']) => {'id': id, 'kind': kind, 'takenAt': guardStamp, 'sha256': 'ab' * 32};

/// The chain of a record whose bags were picked and then sealed.
List<JsonMap> sealedChain() => [
  for (final event in appendEvent(
    appendEvent(const [], GuardEventType.bags, {
      'selected': ['bag-1'],
    }, guardStamp),
    GuardEventType.sealed,
    {'version': 1},
    guardStamp,
  ))
    event.toJson(),
];

/// Storage in memory holding [trips], [luggages], trip-1's tag guard
/// [record] (none when null) and the tag guard [settings].
AppStorage guardStorage({required List<Trip> trips, required List<Luggage> luggages, JsonMap? record, JsonMap settings = const {}}) =>
    memoryStorage({
      StorageKeys.trips: jsonEncode([for (final trip in trips) trip.toJson()]),
      StorageKeys.luggages: jsonEncode([for (final luggage in luggages) luggage.toJson()]),
      StorageKeys.tagGuard: jsonEncode(record == null ? <String, Object?>{} : {'trip-1': record}),
      StorageKeys.tagGuardSettings: jsonEncode(settings),
    });

/// The text field labelled [label].
Finder fieldLabelled(String label) => find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.labelText == label);

/// A phone-sized screen, 393 points wide and [height] tall, for the test.
void usePhoneSize(WidgetTester tester, {double height = 852}) {
  tester.view.physicalSize = Size(393, height) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Brings [finder] into the middle of the screen it scrolls in, building it first if the list hasn't yet.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) await tester.scrollUntilVisible(finder, 300, scrollable: find.byType(Scrollable).first);
  await Scrollable.ensureVisible(tester.element(finder.first), alignment: 0.5);
  await tester.pumpAndSettle();
}

/// Scrolls to [finder], taps it and lets what it opens settle.
Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await reveal(tester, finder);
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

/// Scrolls to the text [text], taps it and lets what it opens settle.
Future<void> tapText(WidgetTester tester, String text) => tapOn(tester, find.text(text));
