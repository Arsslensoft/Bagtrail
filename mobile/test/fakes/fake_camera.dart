import 'dart:typed_data';

import 'package:bagtrail/core/providers.dart';
import 'package:bagtrail/core/time.dart';
import 'package:bagtrail/features/tag_guard/camera/camera_capture.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_scanner.dart';

/// A JPEG's start and end markers around an APP0 header: enough to look like a photo.
final fakePhotoBytes = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0xff, 0xd9]);

/// The start of an MP4: a `ftyp` box with the `isom` brand.
final fakeVideoBytes = Uint8List.fromList([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6f, 0x6d]);

/// Stands in for the phone's camera behind every [CameraCapture], as
/// `app/src/test/fakeCameraCapture.tsx` did for the Capacitor app. The
/// real camera screen is shown, with its title, hint, toolbar, close
/// button, shutter and "Use a saved photo"; only the camera is fake. It
/// opens at once, takes [photo] and records [clip].
///
/// ```dart
/// final camera = FakeCamera();
/// await pumpScreen(tester, screen, overrides: [camera.asOverride]);
/// await tester.tap(find.text('Take photos'));            // the screen opens CameraCapture
/// await tester.pump();
/// final media = await emitCapture(tester);              // a photo or clip, by the camera's mode
/// ```
///
/// Or tap the real shutter: `await tester.tap(find.bySemanticsLabel('Take photo'))`.
/// [deny] and [failWith] make the next opening fail; [canRecord] false is
/// a phone that can't record video.
class FakeCamera {
  FakeCamera({
    this.canRecord = true,
    this.torch = true,
    this.cameras = 1,
    Uint8List? photo,
    Uint8List? clip,
    this.clipMimeType = 'video/mp4',
  }) : photo = photo ?? fakePhotoBytes,
       clip = clip ?? fakeVideoBytes;

  bool canRecord;
  bool torch;
  int cameras;

  /// What every photo is.
  Uint8List photo;

  /// What every clip is, as [clipMimeType].
  Uint8List clip;
  String clipMimeType;

  /// Every camera the screens made, oldest first, and what they asked for.
  final List<FakeCaptureCamera> sessions = [];
  final List<CameraRequest> requests = [];
  final List<CameraFailure> _failures = [];

  Override get asOverride => captureCameraProvider.overrideWithValue(_create);

  CaptureCamera _create(CameraRequest request) {
    requests.add(request);
    final session = FakeCaptureCamera._(this);
    sessions.add(session);
    return session;
  }

  /// Makes the next opening fail as a refused camera permission does.
  void deny() => failWith(const CameraFailure(CameraFailureKind.denied));

  /// Makes the next opening fail with [failure].
  void failWith(CameraFailure failure) => _failures.add(failure);

  /// How many times a camera was turned on.
  int get opens => sessions.where((s) => s.opened).length;

  /// Whether a camera is on now.
  bool get isOn => sessions.any((s) => s.opened && !s.closed);

  /// The camera turned on most recently.
  FakeCaptureCamera get current => sessions.lastWhere((s) => s.opened, orElse: () => throw StateError('No camera was turned on'));
}

/// One camera session.
class FakeCaptureCamera implements CaptureCamera {
  FakeCaptureCamera._(this._owner);

  final FakeCamera _owner;
  bool opened = false;
  bool closed = false;
  bool recording = false;

  /// Whether a clip was being recorded when the camera was turned off.
  bool discardedClip = false;
  int photosTaken = 0;
  int clipsRecorded = 0;
  int switches = 0;
  final List<bool> torchCalls = [];

  @override
  Future<void> open() async {
    if (_owner._failures.isNotEmpty) throw _owner._failures.removeAt(0);
    opened = true;
  }

  @override
  Widget buildPreview(BuildContext context) => const FakeCameraPreview();

  @override
  bool get hasTorch => _owner.torch;

  @override
  int get cameraCount => _owner.cameras;

  @override
  bool get canRecord => _owner.canRecord;

  @override
  Future<bool> setTorch(bool on) async {
    torchCalls.add(on);
    return _owner.torch;
  }

  @override
  Future<void> switchCamera() async => switches++;

  @override
  Future<Uint8List> takePhoto() async {
    photosTaken++;
    return _owner.photo;
  }

  @override
  Future<void> startRecording() async => recording = true;

  @override
  Future<RecordedClip> stopRecording() async {
    recording = false;
    clipsRecorded++;
    return RecordedClip(_owner.clip, _owner.clipMimeType);
  }

  @override
  Future<void> close() async {
    if (recording) discardedClip = true;
    recording = false;
    closed = true;
  }
}

/// Hands the open camera a photo or video, as if it had just been taken:
/// a photo or a clip to match the camera's mode, fingerprinted like the
/// real one, through the same path a real shot takes (the shutter is busy
/// until `onCapture` finishes; the camera closes afterwards unless it was
/// opened with `stayOpen`). Resolves to what was handed over.
Future<CapturedMedia> emitCapture(
  WidgetTester tester, {
  Uint8List? bytes,
  String? mimeType,
  MediaSource source = MediaSource.camera,
  String? takenAt,
  double? durationS,
  String? originalSha256,
  String? exifTakenAt,
  String? exifCamera,
}) async {
  final cameras = find.byType(CameraCaptureView);
  if (cameras.evaluate().isEmpty) throw StateError('No camera is open');
  final camera = tester.state<CameraCaptureViewState>(cameras.last);
  final photo = camera.mode == CameraMode.photo;
  final data = bytes ?? (photo ? fakePhotoBytes : fakeVideoBytes);
  final media = CapturedMedia(
    kind: photo ? MediaKind.photo : MediaKind.video,
    bytes: data,
    mimeType: mimeType ?? (photo ? 'image/jpeg' : 'video/mp4'),
    sha256: crypto.sha256.convert(data).toString(),
    takenAt: takenAt ?? isoString(camera.ref.read(clockProvider)()),
    source: source,
    width: photo ? 1920 : null,
    height: photo ? 1080 : null,
    durationS: photo ? null : durationS ?? 12.3,
    originalSha256: originalSha256,
    exifTakenAt: exifTakenAt,
    exifCamera: exifCamera,
  );
  await camera.deliverForTest(media);
  await tester.pump();
  return media;
}
