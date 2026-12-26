import 'dart:async';
import 'dart:typed_data';

import 'package:bagtrail/core/time.dart';
import 'package:bagtrail/features/tag_guard/camera/camera_capture.dart';
import 'package:bagtrail/features/tag_guard/camera/capture.dart';
import 'package:bagtrail/features/tag_guard/hash.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_camera.dart';
import '../../../fakes/fake_media_picker.dart';
import '../../../helpers/test_app.dart';

const _title = 'Big suitcase · Scale';
const _hint = 'The bag on the scale, with the display readable';

/// What the photo preparer makes of any picked photo: the start of a JPEG.
final _jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10]);

/// The props a test changes while the camera is on screen, as `rerender` did.
class _Props {
  const _Props({this.open = true, this.mode = CameraMode.photo, this.stayOpen = false, this.maxVideoSeconds = 20});

  final bool open;
  final CameraMode mode;
  final bool stayOpen;
  final double maxVideoSeconds;

  _Props copyWith({bool? open, CameraMode? mode}) =>
      _Props(open: open ?? this.open, mode: mode ?? this.mode, stayOpen: stayOpen, maxVideoSeconds: maxVideoSeconds);
}

class _Harness {
  _Harness({_Props props = const _Props(), FakeCamera? camera}) : props = ValueNotifier(props), camera = camera ?? FakeCamera();

  final ValueNotifier<_Props> props;
  final FakeCamera camera;
  final picker = FakeMediaPicker();
  final captures = <CapturedMedia>[];
  final prepared = <Uint8List>[];
  int closes = 0;

  /// Runs after each capture is recorded; may wait or throw.
  FutureOr<void> Function(CapturedMedia media)? onCapture;

  Future<void> pump(WidgetTester tester) async {
    await pumpScreen(
      tester,
      ValueListenableBuilder<_Props>(
        valueListenable: props,
        builder: (context, p, _) => CameraCapture(
          open: p.open,
          onClose: () => closes++,
          mode: p.mode,
          title: _title,
          hint: _hint,
          stayOpen: p.stayOpen,
          maxVideoSeconds: p.maxVideoSeconds,
          toolbar: TextButton(onPressed: () {}, child: const Text('Tag photo')),
          onCapture: (media) {
            captures.add(media);
            return onCapture?.call(media);
          },
          child: const Scaffold(body: Text('The page')),
        ),
      ),
      overrides: [
        camera.asOverride,
        picker.asOverride,
        photoPreparerProvider.overrideWithValue((bytes) async {
          prepared.add(bytes);
          return _jpeg;
        }),
        videoLengthReaderProvider.overrideWithValue((_) async => null),
      ],
    );
    // The camera fades in; until it has, screen readers (and the semantics finders) don't see it.
    await tester.pumpAndSettle();
  }

  void rerender(_Props Function(_Props props) change) => props.value = change(props.value);
}

Finder _shutter(String name) => find.bySemanticsLabel(name);

/// Whether the shutter called [name] is on screen and takes taps.
bool _enabled(WidgetTester tester, String name) {
  if (_shutter(name).evaluate().isEmpty) return false;
  final button = find.ancestor(of: find.byKey(const ValueKey('shutter')), matching: find.byType(Pressable));
  return tester.widget<Pressable>(button.first).onTap != null;
}

void main() {
  group('CameraCapture without a camera', () {
    testWidgets('says so and offers a saved photo instead', (tester) async {
      final h = _Harness(camera: FakeCamera()..failWith(const CameraFailure(CameraFailureKind.noCamera)));
      await h.pump(tester);

      expect(find.text(_title), findsOneWidget);
      expect(find.text(_hint), findsOneWidget);
      expect(find.text('No camera found on this device.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Choose a photo instead'), findsOneWidget);
      expect(find.text('Tag photo'), findsOneWidget);
      expect(_shutter('Take photo'), findsNothing);
    });

    testWidgets('keeps a chosen photo, marked as picked, and closes', (tester) async {
      final h = _Harness(camera: FakeCamera()..failWith(const CameraFailure(CameraFailureKind.noCamera)));
      final picked = [0xff, 0xd8, 1, 2, 3, 0xff, 0xd9];
      h.picker.queueFile('IMG_0042.jpg', picked);
      await h.pump(tester);

      await tester.tap(find.text('Choose a photo instead'));
      await tester.pump();

      // From the gallery, not the camera.
      expect(h.picker.calls, ['pickPhoto']);
      expect(h.closes, 1);
      final media = h.captures.single;
      expect(media.kind, MediaKind.photo);
      expect(media.source, MediaSource.file);
      expect(media.mimeType, 'image/jpeg');
      expect(media.originalSha256, await sha256Hex(picked));
      expect(media.bytes, _jpeg);
      expect(media.sha256, await sha256Hex(_jpeg));
      expect(media.takenAt, isoString(testNow));
    });

    testWidgets('offers a saved video in video mode', (tester) async {
      final h = _Harness(
        props: const _Props(mode: CameraMode.video),
        camera: FakeCamera()..failWith(const CameraFailure(CameraFailureKind.noCamera)),
      );
      h.picker.queueFile('clip.webm', [1, 2, 3]);
      await h.pump(tester);

      await tester.tap(find.text('Choose a video instead'));
      await tester.pump();

      expect(h.picker.calls, ['pickVideo']);
      expect(h.closes, 1);
      expect(h.captures.single.kind, MediaKind.video);
      expect(h.captures.single.source, MediaSource.file);
      expect(h.captures.single.mimeType, 'video/webm');
      expect(h.prepared, isEmpty);
    });

    testWidgets('turns away a saved video too large to send, before reading it', (tester) async {
      final h = _Harness(
        props: const _Props(mode: CameraMode.video),
        camera: FakeCamera()..failWith(const CameraFailure(CameraFailureKind.noCamera)),
      );
      h.picker.queueFile('long.mp4', Uint8List(maxPickedVideoBytes + 1));
      await h.pump(tester);

      await tester.tap(find.text('Choose a video instead'));
      await tester.pump();

      expect(h.picker.maxBytes, [maxPickedVideoBytes]);
      expect(find.text(pickedVideoTooLarge), findsOneWidget);
      expect(h.captures, isEmpty);
      expect(h.closes, 0);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets("says when the picked file isn't what was asked for", (tester) async {
      final h = _Harness(camera: FakeCamera()..failWith(const CameraFailure(CameraFailureKind.noCamera)));
      h.picker.queueFile('clip.mp4', [1, 2, 3]);
      await h.pump(tester);

      await tester.tap(find.text('Choose a photo instead'));
      await tester.pump();

      expect(find.text("That's a video. Choose a photo."), findsOneWidget);
      expect(h.captures, isEmpty);
      expect(h.closes, 0);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text("That's a video. Choose a photo."), findsNothing);
    });

    testWidgets('explains a refused permission and tries again on Retry', (tester) async {
      final h = _Harness(camera: FakeCamera()..deny());
      await h.pump(tester);

      expect(find.textContaining('Camera access is off.'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(_enabled(tester, 'Take photo'), isTrue);
      expect(h.camera.requests, hasLength(2));
      expect(find.textContaining('Camera access is off.'), findsNothing);
    });
  });

  group('CameraCapture with a camera', () {
    testWidgets('shows the back camera, without sound, and turns it off when closed', (tester) async {
      final h = _Harness();
      await h.pump(tester);

      expect(_enabled(tester, 'Take photo'), isTrue);
      expect(h.camera.opens, 1);
      final request = h.camera.requests.single;
      expect((request.audio, request.width, request.height), (false, 1920, 1080));
      expect(find.text('Use a saved photo'), findsOneWidget);
      expect(h.camera.isOn, isTrue);

      await tester.tap(find.byTooltip('Close camera'));
      expect(h.closes, 1);
      h.rerender((p) => p.copyWith(open: false));
      await tester.pumpAndSettle();
      expect(h.camera.isOn, isFalse);
      expect(find.text(_title), findsNothing);
      expect(find.text('The page'), findsOneWidget);
    });

    testWidgets('opens again on the same page once it was closed', (tester) async {
      final h = _Harness(props: const _Props(open: false));
      await h.pump(tester);
      expect(find.text(_title), findsNothing);

      // Opening a camera that is already on the page, as a wizard step does.
      h.rerender((p) => p.copyWith(open: true));
      await tester.pumpAndSettle();
      expect(_enabled(tester, 'Take photo'), isTrue);

      h.rerender((p) => p.copyWith(open: false));
      await tester.pumpAndSettle();
      expect(find.text(_title), findsNothing);
      h.rerender((p) => p.copyWith(open: true));
      await tester.pumpAndSettle();
      expect(_enabled(tester, 'Take photo'), isTrue);
      expect(h.camera.opens, 2);
    });

    testWidgets('turns the camera off when it goes away', (tester) async {
      final h = _Harness();
      await h.pump(tester);
      expect(h.camera.isOn, isTrue);

      await tester.pumpWidget(const SizedBox());
      expect(h.camera.isOn, isFalse);
    });

    testWidgets('turns the camera off while the app is in the background, and back on after', (tester) async {
      final h = _Harness();
      await h.pump(tester);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(h.camera.isOn, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(h.camera.isOn, isTrue);
      expect(h.camera.opens, 2);
    });

    testWidgets('opens the file picker from "Use a saved photo"', (tester) async {
      final h = _Harness();
      await h.pump(tester);

      await tester.tap(find.text('Use a saved photo'));
      await tester.pump();

      expect(h.picker.calls, ['pickPhoto']);
      // Cancelled: nothing kept, still open.
      expect(h.captures, isEmpty);
      expect(h.closes, 0);
    });

    testWidgets('takes a photo and closes', (tester) async {
      final h = _Harness();
      await h.pump(tester);

      await tester.tap(_shutter('Take photo'));
      await tester.pump();

      expect(h.closes, 1);
      expect(h.camera.current.photosTaken, 1);
      final media = h.captures.single;
      expect(media.kind, MediaKind.photo);
      expect(media.source, MediaSource.camera);
      expect(media.mimeType, 'image/jpeg');
      expect(media.bytes, fakePhotoBytes);
      expect(media.sha256, await sha256Hex(fakePhotoBytes));
      expect(media.takenAt, isoString(testNow));
    });

    testWidgets('stays open for more shots, and ignores taps while one is being kept', (tester) async {
      final h = _Harness(props: const _Props(stayOpen: true));
      var keep = Completer<void>();
      h.onCapture = (_) => keep.future;
      await h.pump(tester);

      await tester.tap(_shutter('Take photo'));
      await tester.pump();
      expect(h.captures, hasLength(1));
      expect(find.descendant(of: find.byKey(const ValueKey('shutter')), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      await tester.tap(_shutter('Take photo'), warnIfMissed: false);
      await tester.pump();
      expect(h.camera.current.photosTaken, 1);

      keep.complete();
      await tester.pump();
      expect(find.descendant(of: find.byKey(const ValueKey('shutter')), matching: find.byType(CircularProgressIndicator)), findsNothing);
      keep = Completer<void>()..complete();
      await tester.tap(_shutter('Take photo'));
      await tester.pump();
      expect(h.captures, hasLength(2));
      expect(h.closes, 0);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Last photo taken'), findsOneWidget);
    });

    testWidgets('says what went wrong when a photo cannot be kept', (tester) async {
      final h = _Harness();
      h.onCapture = (_) => throw Exception('Storage is full.');
      await h.pump(tester);

      await tester.tap(_shutter('Take photo'));
      await tester.pump();

      expect(find.text('Storage is full.'), findsOneWidget);
      expect(h.closes, 0);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('switches to video without restarting the camera, and records a silent clip', (tester) async {
      final h = _Harness();
      await h.pump(tester);

      h.rerender((p) => p.copyWith(mode: CameraMode.video));
      await tester.pumpAndSettle();
      expect(find.text('Use a saved video'), findsOneWidget);
      await tester.tap(_shutter('Start recording'));
      await tester.pump();

      expect(h.camera.current.recording, isTrue);
      expect(find.text('0:00 / 0:20'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.text('0:01 / 0:20'), findsOneWidget);

      await tester.tap(_shutter('Stop recording'));
      await tester.pump();

      expect(h.closes, 1);
      final clip = h.captures.single;
      expect(clip.kind, MediaKind.video);
      expect(clip.source, MediaSource.camera);
      expect(clip.mimeType, 'video/mp4');
      expect(clip.bytes, fakeVideoBytes);
      expect(clip.sha256, await sha256Hex(fakeVideoBytes));
      expect(clip.takenAt, isoString(testNow));
      expect(h.camera.requests, hasLength(1));
      expect(h.camera.requests.single.audio, isFalse);
    });

    testWidgets('ends and keeps a clip when switched to photos mid-recording', (tester) async {
      final h = _Harness(props: const _Props(mode: CameraMode.video, stayOpen: true));
      await h.pump(tester);

      await tester.tap(_shutter('Start recording'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      h.rerender((p) => p.copyWith(mode: CameraMode.photo));
      await tester.pump();
      await tester.pump();

      expect(h.captures.single.kind, MediaKind.video);
      expect(h.camera.current.recording, isFalse);
      expect(find.text('Video kept · 0.5 s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('stops recording at the time limit', (tester) async {
      final h = _Harness(props: const _Props(mode: CameraMode.video, maxVideoSeconds: 0.3));
      await h.pump(tester);

      await tester.tap(_shutter('Start recording'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(h.captures, hasLength(1));
      final durationS = h.captures.single.durationS!;
      expect(durationS, greaterThanOrEqualTo(0.3));
      expect(durationS, lessThan(2));
    });

    testWidgets('throws a clip away when the camera closes mid-recording', (tester) async {
      final h = _Harness(props: const _Props(mode: CameraMode.video));
      await h.pump(tester);

      await tester.tap(_shutter('Start recording'));
      await tester.pump();
      h.rerender((p) => p.copyWith(open: false));
      await tester.pump();

      expect(h.camera.isOn, isFalse);
      expect(h.camera.current.discardedClip, isTrue);
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpAndSettle();
      expect(h.captures, isEmpty);
    });

    testWidgets('offers a saved video where video cannot be recorded', (tester) async {
      final h = _Harness(
        props: const _Props(mode: CameraMode.video),
        camera: FakeCamera(canRecord: false),
      );
      await h.pump(tester);

      expect(find.text("This device can't record video in the app."), findsOneWidget);
      expect(find.text('Choose a video instead'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(_shutter('Start recording'), findsNothing);
    });

    testWidgets('switches the torch on and off', (tester) async {
      final h = _Harness();
      await h.pump(tester);

      await tester.tap(find.byTooltip('Torch'));
      await tester.pump();
      await tester.tap(find.byTooltip('Torch'));
      await tester.pump();

      expect(h.camera.current.torchCalls, [true, false]);
    });

    testWidgets('closes on the back button', (tester) async {
      final h = _Harness();
      await h.pump(tester);

      await tester.binding.handlePopRoute();
      await tester.pump();

      expect(h.closes, 1);
    });
  });

  group('emitCapture', () {
    testWidgets('hands the open camera a photo, and closes it', (tester) async {
      final h = _Harness();
      await h.pump(tester);

      final media = await emitCapture(tester);

      expect(h.captures.single, same(media));
      expect(media.kind, MediaKind.photo);
      expect(media.sha256, await sha256Hex(fakePhotoBytes));
      expect(media.takenAt, isoString(testNow));
      expect(h.closes, 1);
    });

    testWidgets('hands a camera in video mode a clip, and leaves it open with stayOpen', (tester) async {
      final h = _Harness(props: const _Props(mode: CameraMode.video, stayOpen: true));
      await h.pump(tester);

      final media = await emitCapture(tester);

      expect(media.kind, MediaKind.video);
      expect(media.mimeType, 'video/mp4');
      expect(media.durationS, 12.3);
      expect(h.closes, 0);
      expect(find.text('Video kept · 12.3 s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
