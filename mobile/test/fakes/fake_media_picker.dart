import 'dart:typed_data';

import 'package:bagtrail/utils/pick_media.dart';
import 'package:flutter_riverpod/misc.dart';

/// Stands in for the phone's pickers: each call takes the next file queued
/// with [queue] (or [queueFile]), or resolves to null, as when the traveller
/// cancels. Records what was asked for in [calls].
///
/// ```dart
/// final picker = FakeMediaPicker()..queueFile('IMG_0042.jpg', jpegBytes);
/// await pumpScreen(tester, screen, overrides: [picker.asOverride]);
/// await tester.tap(find.text('Use a saved photo'));
/// expect(picker.calls, ['pickPhoto']);
/// ```
class FakeMediaPicker implements MediaPicker {
  final List<PickedMedia?> _queue = [];

  /// `takePhoto`, `pickPhoto`, `pickVideo` or `pickFile`, per call.
  final List<String> calls = [];

  /// The extensions each `pickFile` asked for.
  final List<List<String>?> extensions = [];

  Override get asOverride => mediaPickerProvider.overrideWithValue(this);

  /// Queues [file] (or a cancel, for null) for the next pick.
  void queue(PickedMedia? file) => _queue.add(file);

  /// Queues a file called [name] holding [bytes]; its type comes from the name unless given.
  void queueFile(String name, List<int> bytes, {String? mimeType}) {
    final data = Uint8List.fromList(bytes);
    queue(
      PickedMedia(
        bytes: data,
        name: name,
        mimeType: mimeType ?? mimeTypeOf(name, bytes: data),
        path: '/picked/$name',
      ),
    );
  }

  PickedMedia? _next(String call) {
    calls.add(call);
    return _queue.isEmpty ? null : _queue.removeAt(0);
  }

  @override
  Future<PickedMedia?> takePhoto() async => _next('takePhoto');

  @override
  Future<PickedMedia?> pickPhoto() async => _next('pickPhoto');

  /// The largest video each `pickVideo` would take.
  final List<int?> maxBytes = [];

  @override
  Future<PickedMedia?> pickVideo({int? maxBytes}) async {
    this.maxBytes.add(maxBytes);
    final file = _next('pickVideo');
    if (file != null && maxBytes != null && file.bytes.length > maxBytes) {
      throw PickedTooLarge(bytes: file.bytes.length, maxBytes: maxBytes);
    }
    return file;
  }

  @override
  Future<PickedMedia?> pickFile({List<String>? extensions}) async {
    this.extensions.add(extensions);
    return _next('pickFile');
  }
}
