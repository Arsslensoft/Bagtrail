import 'dart:io';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/tag_guard/share.dart';
import 'package:bagtrail/utils/share_file.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const copy = ShareCopy(title: 'My checked baggage record', text: 'Fingerprint: abc');
const channel = MethodChannel('dev.fluttercommunity.plus/share');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('reportFileName', () {
    test('names the file after the trip and the day', () {
      final now = DateTime.utc(2026, 10, 13, 8);
      expect(reportFileName('Tokyo & Kyoto', now: now), 'Bag_record_Tokyo_Kyoto_2026-10-13.html');
      expect(reportFileName('???', now: now), 'Bag_record_2026-10-13.html');
    });
  });

  group('shareReport', () {
    late Directory cache;
    late FileSharer sharer;
    final calls = <MethodCall>[];

    setUp(() {
      cache = Directory.systemTemp.createTempSync('share');
      sharer = FileSharer(AppStorage.memory(cacheDir: cache));
      calls.clear();
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      cache.deleteSync(recursive: true);
    });

    void answer(String result) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return result;
        });

    test('uses the share sheet with the file', () async {
      answer('com.google.android.gm');

      expect(await shareReport(sharer, 'record.html', '<p>hi</p>', copy, tripId: 'trip-1'), ShareResult.shared);
      final arguments = calls.single.arguments as Map;
      expect(arguments['title'], copy.title);
      expect(arguments['text'], copy.text);
      final path = (arguments['paths'] as List).single as String;
      expect(path, endsWith('${Platform.pathSeparator}tag-guard-exports/trip-1${Platform.pathSeparator}record.html'));
      expect(File(path).readAsStringSync(), '<p>hi</p>');
      expect(arguments['mimeTypes'], ['text/html']);
    });

    test('reports a dismissed share sheet as cancelled, and one the phone says nothing about as unknown', () async {
      answer('');
      expect(await shareReport(sharer, 'record.html', '<p>hi</p>', copy, tripId: 'trip-1'), ShareResult.cancelled);

      answer('dev.fluttercommunity.plus/share/unavailable');
      expect(await shareReport(sharer, 'record.html', '<p>hi</p>', copy, tripId: 'trip-1'), ShareResult.unknown);
    });

    test('deletes report files older than a day before writing the next, for every trip', () async {
      answer('com.google.android.gm');
      final now = DateTime.now();
      File write(String path, Duration age) => File('${cache.path}/tag-guard-exports/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync('<p>old</p>')
        ..setLastModifiedSync(now.subtract(age));
      final old = write('trip-2/Bag_record_old.html', const Duration(days: 2));
      final fromBefore = write('Bag_record_from_before_folders.html', const Duration(days: 3));
      final recent = write('trip-2/Bag_record_recent.html', const Duration(hours: 2));

      await shareReport(sharer, 'record.html', '<p>hi</p>', copy, tripId: 'trip-1');

      expect(old.existsSync(), isFalse);
      expect(fromBefore.existsSync(), isFalse);
      expect(recent.existsSync(), isTrue);
      expect(File('${cache.path}/tag-guard-exports/trip-1/record.html').existsSync(), isTrue);
    });

    test("deletes a trip's report folder, and only that one", () async {
      answer('com.google.android.gm');
      await shareReport(sharer, 'record.html', '<p>hi</p>', copy, tripId: 'trip-1');
      await shareReport(sharer, 'record.html', '<p>hi</p>', copy, tripId: 'trip-2');

      await deleteShareFolder(cache, tripReportFolder('trip-1'));

      expect(Directory('${cache.path}/tag-guard-exports/trip-1').existsSync(), isFalse);
      expect(File('${cache.path}/tag-guard-exports/trip-2/record.html').existsSync(), isTrue);
      // A trip id from another phone never leads out of the folder.
      expect(tripReportFolder('../../etc'), 'tag-guard-exports/etc');
    });
  });
}
