import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/blob_store.dart';
import 'package:bagtrail/features/tag_guard/video_store.dart';
import 'package:flutter_test/flutter_test.dart';

final clip = Uint8List.fromList([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70]);
const clipBase64 = 'AAAAGGZ0eXA=';

void main() {
  late Directory root;
  late GuardVideoStore store;

  /// The files in the store's folder, by name.
  List<String> files() {
    final dir = Directory('${root.path}${Platform.pathSeparator}tag-guard-video');
    if (!dir.existsSync()) return [];
    return [for (final file in dir.listSync()) file.uri.pathSegments.last]..sort();
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('videos');
    store = GuardVideoStore(BlobStore(root, 'tag-guard-video', defaultExtension: 'mp4'));
  });

  tearDown(() => root.deleteSync(recursive: true));

  group('tag guard videos in the native app', () {
    test('keeps one file per clip, named for its type', () async {
      await store.saveVideo('v1', clip, 'video/mp4;codecs=avc1');
      await store.saveVideo('v2', utf8.encode('webm'), 'video/webm');
      await store.saveVideo('v3', utf8.encode('mov'), 'video/quicktime');

      expect(files(), ['v1.mp4', 'v2.webm', 'v3.mov']);
      expect(File('${root.path}/tag-guard-video/v1.mp4').readAsBytesSync(), clip);
    });

    test('gives a clip back as bytes or a data URL, byte for byte', () async {
      await store.saveVideo('v1', clip, 'video/mp4');

      expect(await store.loadVideo('v1', 'video/mp4'), clip);
      expect(await store.loadVideoDataUrl('v1', 'video/mp4'), 'data:video/mp4;base64,$clipBase64');
      expect(store.videoFile('v1', 'video/mp4')?.existsSync(), isTrue);
    });

    test('keeps a recorded file as it is', () async {
      final recorded = File('${root.path}${Platform.pathSeparator}recording.mp4')..writeAsBytesSync(clip);

      await store.saveVideoFile('v1', recorded.path, 'video/mp4');

      expect(await store.loadVideo('v1', 'video/mp4'), clip);
    });

    test('gives null for a clip that is gone', () async {
      expect(await store.loadVideo('nope', 'video/webm'), isNull);
      expect(await store.loadVideoDataUrl('nope', 'video/webm'), isNull);
    });

    test('deletes clips, skipping any already gone', () async {
      await store.saveVideo('v1', clip, 'video/mp4');
      await store.saveVideo('v2', utf8.encode('webm'), 'video/webm');

      await store.deleteVideos([(id: 'v1', mimeType: 'video/mp4'), (id: 'gone', mimeType: 'video/webm')]);

      expect(files(), ['v2.webm']);
      expect(await store.loadVideo('v1', 'video/mp4'), isNull);
    });
  });
}
