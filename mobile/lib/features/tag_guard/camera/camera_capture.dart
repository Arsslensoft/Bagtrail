import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/time.dart';
import '../../../ui/ui.dart';
import '../../../utils/pick_media.dart';
import '../../scan/scanner_overlay.dart';
import '../../settings/appearance.dart';
import 'capture.dart';
import 'types.dart';

export 'types.dart';

/// Whether the camera takes stills or records a clip.
enum CameraMode { photo, video }

/// What the camera screen asks of the camera.
@immutable
class CameraRequest {
  const CameraRequest({this.audio = false, this.width = 1920, this.height = 1080});

  /// Never sound: recording people's voices is against the law in some countries.
  final bool audio;
  final int width;
  final int height;
}

enum CameraFailureKind { denied, noCamera, inUse, other }

/// Why the camera couldn't start or do what it was asked.
class CameraFailure implements Exception {
  const CameraFailure(this.kind, [this.detail]);

  final CameraFailureKind kind;

  /// What the platform said, for [CameraFailureKind.other].
  final String? detail;

  String get message => switch (kind) {
    CameraFailureKind.denied => 'Camera access is off. Allow it in Settings, then retry.',
    CameraFailureKind.noCamera => 'No camera found on this device.',
    CameraFailureKind.inUse => 'The camera is in use by another app. Close it and retry.',
    CameraFailureKind.other => detail?.isNotEmpty == true ? detail! : "The camera couldn't start.",
  };

  @override
  String toString() => message;
}

/// A clip the camera recorded.
class RecordedClip {
  const RecordedClip(this.bytes, this.mimeType);

  final Uint8List bytes;
  final String mimeType;
}

/// The camera behind [CameraCapture]: a live preview that takes photos and
/// records clips. The real one is [PluginCaptureCamera]; widget tests use
/// `FakeCamera` (`test/fakes/fake_camera.dart`).
abstract class CaptureCamera {
  /// Turns the back camera on, asking for permission the first time.
  /// Throws a [CameraFailure].
  Future<void> open();

  /// The live preview, covering the box it is given.
  Widget buildPreview(BuildContext context);

  /// Whether the camera on now has a torch. Known once [open] returns.
  bool get hasTorch;

  /// How many cameras there are to switch between.
  int get cameraCount;

  /// Whether this phone can record video in the app.
  bool get canRecord;

  /// Turns the torch on or off; false when it couldn't.
  Future<bool> setTorch(bool on);

  /// Moves to the next camera. Throws a [CameraFailure].
  Future<void> switchCamera();

  /// A JPEG of what the camera sees now.
  Future<Uint8List> takePhoto();

  Future<void> startRecording();

  /// Ends the clip and hands it over.
  Future<RecordedClip> stopRecording();

  /// Turns the camera off. A clip being recorded is thrown away.
  Future<void> close();
}

/// Makes the camera each [CameraCapture] uses. Tests override it with
/// `FakeCamera.override`.
final captureCameraProvider = Provider<CaptureCamera Function(CameraRequest request)>((ref) => PluginCaptureCamera.new);

/// The failure a `camera` plugin error means.
CameraFailure cameraFailureOf(Object error) {
  if (error is CameraFailure) return error;
  if (error is CameraException) {
    final text = '${error.code} ${error.description ?? ''}';
    if (RegExp('denied|permission|restricted', caseSensitive: false).hasMatch(text)) {
      return const CameraFailure(CameraFailureKind.denied);
    }
    if (RegExp(r'in.?use|busy|max.?cameras|disabled', caseSensitive: false).hasMatch(text)) {
      return const CameraFailure(CameraFailureKind.inUse);
    }
    if (RegExp(r'no.?camera|not.?found|unavailable', caseSensitive: false).hasMatch(text)) {
      return const CameraFailure(CameraFailureKind.noCamera);
    }
    return CameraFailure(CameraFailureKind.other, error.description);
  }
  return const CameraFailure(CameraFailureKind.other);
}

/// The phone's camera through the `camera` plugin: 1080p, without sound,
/// the flash off for photos and the torch on demand.
class PluginCaptureCamera implements CaptureCamera {
  PluginCaptureCamera(this.request);

  final CameraRequest request;
  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  int _index = 0;
  bool _hasTorch = false;
  bool _recording = false;

  @override
  bool get hasTorch => _hasTorch;

  @override
  int get cameraCount => _cameras.length;

  @override
  bool get canRecord => true;

  @override
  Future<void> open() async {
    try {
      _cameras = await availableCameras();
    } catch (error) {
      throw cameraFailureOf(error);
    }
    if (_cameras.isEmpty) throw const CameraFailure(CameraFailureKind.noCamera);
    final back = _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.back);
    _index = back < 0 ? 0 : back;
    final controller = CameraController(
      _cameras[_index],
      request.width >= 1920 ? ResolutionPreset.veryHigh : ResolutionPreset.high,
      enableAudio: request.audio,
    );
    try {
      await controller.initialize();
    } catch (error) {
      await controller.dispose().catchError((_) {});
      throw cameraFailureOf(error);
    }
    _controller = controller;
    await _flashOff();
  }

  /// Photos never fire the flash; the torch is the traveller's to switch on.
  Future<void> _flashOff() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.setFlashMode(FlashMode.off);
      _hasTorch = controller.description.lensDirection == CameraLensDirection.back;
    } catch (_) {
      _hasTorch = false;
    }
  }

  @override
  Widget buildPreview(BuildContext context) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return const ColoredBox(color: Colors.black);
    return _CoverPreview(controller);
  }

  @override
  Future<bool> setTorch(bool on) async {
    final controller = _controller;
    if (controller == null || !_hasTorch) return false;
    try {
      await controller.setFlashMode(on ? FlashMode.torch : FlashMode.off);
      return true;
    } catch (_) {
      _hasTorch = false;
      return false;
    }
  }

  @override
  Future<void> switchCamera() async {
    final controller = _controller;
    if (controller == null || _cameras.length < 2) return;
    _index = (_index + 1) % _cameras.length;
    try {
      await controller.setDescription(_cameras[_index]);
    } catch (error) {
      throw cameraFailureOf(error);
    }
    await _flashOff();
  }

  @override
  Future<Uint8List> takePhoto() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      throw const CameraFailure(CameraFailureKind.other, "The camera isn't ready yet. Try again.");
    }
    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      unawaited(_delete(file.path));
      return bytes;
    } on CameraException catch (_) {
      throw const CameraFailure(CameraFailureKind.other, "Couldn't take the photo. Try again.");
    }
  }

  @override
  Future<void> startRecording() async {
    final controller = _controller;
    if (controller == null) throw const CameraFailure(CameraFailureKind.other, "Recording couldn't start.");
    try {
      await controller.prepareForVideoRecording();
      await controller.startVideoRecording();
      _recording = true;
    } on CameraException catch (error) {
      throw CameraFailure(CameraFailureKind.other, error.description ?? "Recording couldn't start.");
    }
  }

  @override
  Future<RecordedClip> stopRecording() async {
    final controller = _controller;
    if (controller == null || !_recording) throw const CameraFailure(CameraFailureKind.other, 'Nothing was recorded. Try again.');
    _recording = false;
    try {
      final file = await controller.stopVideoRecording();
      final bytes = await file.readAsBytes();
      unawaited(_delete(file.path));
      return RecordedClip(bytes, videoMimeTypeOf(file.path));
    } on CameraException catch (_) {
      throw const CameraFailure(CameraFailureKind.other, 'Nothing was recorded. Try again.');
    }
  }

  @override
  Future<void> close() async {
    final controller = _controller;
    _controller = null;
    if (controller == null) return;
    if (_recording) {
      _recording = false;
      try {
        final file = await controller.stopVideoRecording();
        unawaited(_delete(file.path));
      } catch (_) {
        // Thrown away either way.
      }
    }
    await controller.dispose().catchError((_) {});
  }

  static Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } catch (_) {
      // A temporary file; the system clears it eventually.
    }
  }
}

/// The camera preview scaled to cover its box, as `object-fit: cover`.
class _CoverPreview extends StatelessWidget {
  const _CoverPreview(this.controller);

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final size = controller.value.previewSize;
    if (size == null) return CameraPreview(controller);
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    // The plugin reports the sensor's landscape size.
    final width = portrait ? math.min(size.width, size.height) : math.max(size.width, size.height);
    final height = portrait ? math.max(size.width, size.height) : math.min(size.width, size.height);
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(width: width, height: height, child: CameraPreview(controller)),
      ),
    );
  }
}

/// The in-app camera for evidence: a full-screen live preview of the back
/// camera that takes photos and short silent videos, fingerprinting exactly
/// the bytes it hands over. Picking a saved file is offered as a fallback
/// and is marked [MediaSource.file].
///
/// Like a dialog, it is part of the page's build and covers the screen
/// while [open]; its props can change while it is open (the shot, the
/// title, photo or video) without restarting the camera. Wrap the page or
/// step it belongs to with it ([child]), or put it anywhere that is always
/// built (not deep in a lazy list): it renders in the screen's overlay.
///
/// ```dart
/// CameraCapture(
///   open: _cameraOpen,
///   onClose: () => setState(() => _cameraOpen = false),
///   mode: CameraMode.photo,
///   title: '${bag.name} · Scale',
///   hint: 'The bag on the scale, with the weight on the display readable.',
///   onCapture: (media) => keepBagPhoto(...),
///   child: page,
/// )
/// ```
///
/// Widget tests swap the camera with `FakeCamera` and take a shot with
/// `emitCapture` (`test/fakes/fake_camera.dart`).
class CameraCapture extends StatefulWidget {
  const CameraCapture({
    super.key,
    required this.open,
    required this.onClose,
    required this.mode,
    required this.title,
    required this.onCapture,
    this.hint,
    this.toolbar,
    this.stayOpen = false,
    this.maxVideoSeconds = 20,
    this.child,
  });

  final bool open;
  final VoidCallback onClose;

  /// Can change while open without restarting the camera. Switching to
  /// photos mid-clip ends the clip and keeps it.
  final CameraMode mode;

  /// Big label over the preview, e.g. "Big suitcase · Scale".
  final String title;

  /// Smaller line under it, e.g. "The bag on the scale, with the display readable".
  final String? hint;

  /// Shown above the shutter, e.g. chips to switch bag and shot.
  final Widget? toolbar;

  /// Gets each photo or clip. While it runs the shutter shows it is busy and
  /// ignores taps; if it throws, its message is shown and the camera stays.
  final FutureOr<void> Function(CapturedMedia media) onCapture;

  /// Keep the camera open after a capture, for several shots in a row.
  /// Default false: close after one.
  final bool stayOpen;
  final double maxVideoSeconds;

  /// The page the camera opens over.
  final Widget? child;

  @override
  State<CameraCapture> createState() => _CameraCaptureState();
}

class _CameraCaptureState extends State<CameraCapture> with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  late final AnimationController _shown = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    reverseDuration: const Duration(milliseconds: 180),
  );

  /// Bumped on each opening, so every session starts afresh.
  int _session = 0;

  @override
  void initState() {
    super.initState();
    if (widget.open) _show();
  }

  void _show() {
    // The keyboard would stay up over the camera and cover its shutter.
    FocusManager.instance.primaryFocus?.unfocus();
    _session++;
    _portal.show();
    unawaited(_shown.forward());
  }

  @override
  void didUpdateWidget(CameraCapture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open && !oldWidget.open) {
      // The overlay can't be shown while the tree builds, which is when this
      // runs, so it opens as soon as the frame is done.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.open) _show();
      });
    }
    if (!widget.open && oldWidget.open) {
      unawaited(
        _shown.reverse().then((_) {
          if (mounted && !widget.open) _portal.hide();
        }),
      );
    }
  }

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: (context) => FadeTransition(
      opacity: CurvedAnimation(parent: _shown, curve: Motion.out, reverseCurve: Motion.exit),
      child: ScaleTransition(
        scale: Tween(begin: 1.03, end: 1.0).animate(CurvedAnimation(parent: _shown, curve: Motion.out)),
        child: CameraCaptureView(
          key: ValueKey(_session),
          active: widget.open,
          onClose: widget.onClose,
          mode: widget.mode,
          title: widget.title,
          hint: widget.hint,
          toolbar: widget.toolbar,
          onCapture: widget.onCapture,
          stayOpen: widget.stayOpen,
          maxVideoSeconds: widget.maxVideoSeconds,
        ),
      ),
    ),
    child: widget.child ?? const SizedBox.shrink(),
  );
}

/// The camera screen itself, as [CameraCapture] shows it; [active] is its `open`.
class CameraCaptureView extends ConsumerStatefulWidget {
  const CameraCaptureView({
    super.key,
    required this.active,
    required this.onClose,
    required this.mode,
    required this.title,
    required this.onCapture,
    this.hint,
    this.toolbar,
    this.stayOpen = false,
    this.maxVideoSeconds = 20,
  });

  final bool active;
  final VoidCallback onClose;
  final CameraMode mode;
  final String title;
  final String? hint;
  final Widget? toolbar;
  final FutureOr<void> Function(CapturedMedia media) onCapture;
  final bool stayOpen;
  final double maxVideoSeconds;

  @override
  ConsumerState<CameraCaptureView> createState() => CameraCaptureViewState();
}

enum _Phase { starting, live, error }

enum _Tone { error, info }

/// A message that thrown work is shown with.
class _Problem implements Exception {
  const _Problem(this.message);

  final String message;
}

/// Public so `emitCapture` can hand it a shot in widget tests.
class CameraCaptureViewState extends ConsumerState<CameraCaptureView> with TickerProviderStateMixin, WidgetsBindingObserver {
  CaptureCamera? _camera;
  _Phase _phase = _Phase.starting;
  String? _error;

  /// Bumped whenever the camera is turned on or off, so a slow start that
  /// lands after the camera was closed turns itself off again.
  int _attempt = 0;
  bool _hasTorch = false;
  bool _torch = false;
  int _cameras = 1;
  bool _canRecord = true;
  bool _busy = false;

  late final Ticker _recordTicker = createTicker(_onRecordTick);
  bool _recording = false;
  bool _stopping = false;
  Duration _elapsed = Duration.zero;
  String _recordTakenAt = '';

  late final AnimationController _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: 1);
  Uint8List? _thumb;
  int _thumbs = 0;
  ({String text, _Tone tone, int n})? _notice;
  Timer? _noticeTimer;

  bool get _live => _phase == _Phase.live && widget.active && _camera != null;
  bool get _videoMode => widget.mode == CameraMode.video;
  Duration get _maxVideo => Duration(milliseconds: (widget.maxVideoSeconds * 1000).round());

  /// Whether a capture is being kept; for tests.
  @visibleForTesting
  bool get busy => _busy;

  /// The mode the camera is in now; for `emitCapture`.
  @visibleForTesting
  CameraMode get mode => widget.mode;

  /// Whether the camera stays open after a capture; for `emitCapture`.
  @visibleForTesting
  bool get stayOpen => widget.stayOpen;

  String _now() => isoString(ref.read(clockProvider)());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.active) unawaited(_start());
  }

  @override
  void didUpdateWidget(CameraCaptureView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) unawaited(_turnOff());
    if (!oldWidget.active && widget.active) unawaited(_start());
    // Switching to photos mid-clip ends the clip and keeps it.
    if (oldWidget.mode == CameraMode.video && widget.mode != CameraMode.video) unawaited(_stopRecording());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.active) return;
    // The camera is the phone's to give back while the app is away; a clip in progress is lost.
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (_camera != null || _phase == _Phase.starting) {
        unawaited(_turnOff());
        setState(() => _phase = _Phase.starting);
      }
    } else if (state == AppLifecycleState.resumed && _camera == null && _phase != _Phase.error) {
      unawaited(_start());
    }
  }

  Future<void> _start() async {
    final attempt = ++_attempt;
    setState(() {
      _phase = _Phase.starting;
      _error = null;
    });
    final camera = ref.read(captureCameraProvider)(const CameraRequest());
    try {
      await camera.open();
    } catch (error) {
      await camera.close().catchError((_) {});
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _phase = _Phase.error;
        _error = cameraFailureOf(error).message;
      });
      return;
    }
    if (!mounted || attempt != _attempt || !widget.active) {
      await camera.close().catchError((_) {});
      return;
    }
    setState(() {
      _camera = camera;
      _phase = _Phase.live;
      _hasTorch = camera.hasTorch;
      _torch = false;
      _cameras = camera.cameraCount;
      _canRecord = camera.canRecord;
    });
  }

  /// The camera off, and any clip in progress thrown away.
  Future<void> _turnOff() async {
    _attempt++;
    final camera = _camera;
    _camera = null;
    if (_recording) {
      _recordTicker.stop();
      _recording = false;
      _stopping = false;
    }
    if (mounted) setState(() {});
    await camera?.close().catchError((_) {});
  }

  void _retry() => unawaited(_start());

  void _showNotice(String text, _Tone tone) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    setState(() => _notice = (text: text, tone: tone, n: (_notice?.n ?? 0) + 1));
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  static String? _messageOf(Object error) => switch (error) {
    _Problem(:final message) => message,
    CameraFailure() => error.message,
    FormatException(:final message) when message.isNotEmpty => message,
    StateError(:final message) => message,
    Exception() => () {
      final text = error.toString().replaceFirst(RegExp(r'^\w*Exception:\s*'), '');
      return text.isEmpty || text == 'Exception' ? null : text;
    }(),
    _ => null,
  };

  /// Runs one capture at a time; extra taps while one is pending are ignored.
  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
    } catch (error) {
      _showNotice(_messageOf(error) ?? 'Something went wrong. Try again.', _Tone.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deliver(CapturedMedia media) async {
    await widget.onCapture(media);
    if (!mounted) return;
    if (!widget.stayOpen) {
      if (widget.active) widget.onClose();
    } else if (media.isVideo) {
      final length = media.durationS;
      _showNotice('Video kept${length != null ? ' · ${_seconds(length)} s' : ''}', _Tone.info);
    }
  }

  /// 12.3 → "12.3", 20.0 → "20", as JavaScript prints numbers.
  static String _seconds(double value) => value == value.roundToDouble() ? value.round().toString() : value.toString();

  /// Hands [media] over as if the camera had just taken it, through the
  /// same path a real shot takes. For `emitCapture` in widget tests.
  @visibleForTesting
  Future<void> deliverForTest(CapturedMedia media) => _run(() => _deliver(media));

  void _takePhoto() {
    final camera = _camera;
    if (_busy || camera == null || !_live) return;
    unawaited(HapticFeedback.lightImpact());
    if (!Motion.reduced(context)) unawaited(_flash.forward(from: 0));
    final takenAt = _now();
    unawaited(
      _run(() async {
        final media = await mediaFromPhoto(await camera.takePhoto(), takenAt: takenAt);
        if (mounted) {
          setState(() {
            _thumb = media.bytes;
            _thumbs++;
          });
        }
        await _deliver(media);
      }),
    );
  }

  Future<void> _startRecording() async {
    final camera = _camera;
    if (camera == null || !_live || _recording || _busy || !_canRecord) return;
    final takenAt = _now();
    try {
      await camera.startRecording();
    } catch (error) {
      _showNotice(_messageOf(error) ?? "Recording couldn't start.", _Tone.error);
      return;
    }
    if (!mounted || _camera != camera) return;
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _recording = true;
      _stopping = false;
      _elapsed = Duration.zero;
      _recordTakenAt = takenAt;
    });
    unawaited(_recordTicker.start());
  }

  void _onRecordTick(Duration elapsed) {
    if (!_recording) return;
    setState(() => _elapsed = elapsed);
    if (elapsed >= _maxVideo) unawaited(_stopRecording());
  }

  Future<void> _stopRecording() async {
    final camera = _camera;
    if (!_recording || _stopping || camera == null) return;
    _stopping = true;
    _recordTicker.stop();
    final durationMs = _elapsed.inMilliseconds;
    final takenAt = _recordTakenAt;
    unawaited(HapticFeedback.lightImpact());
    await _run(() async {
      try {
        final clip = await camera.stopRecording();
        if (clip.bytes.isEmpty) throw const _Problem('Nothing was recorded. Try again.');
        await _deliver(await mediaFromRecording(clip.bytes, mimeType: clip.mimeType, takenAt: takenAt, durationMs: durationMs));
      } finally {
        if (mounted) {
          setState(() {
            _recording = false;
            _stopping = false;
          });
        }
      }
    });
  }

  Future<void> _switchCamera() async {
    final camera = _camera;
    if (camera == null || _recording) return;
    try {
      await camera.switchCamera();
    } catch (error) {
      _showNotice(cameraFailureOf(error).message, _Tone.error);
    }
    if (!mounted || _camera != camera) return;
    setState(() {
      _hasTorch = camera.hasTorch;
      _torch = false;
    });
  }

  Future<void> _toggleTorch() async {
    final camera = _camera;
    if (camera == null) return;
    final on = !_torch;
    setState(() => _torch = on);
    final worked = await camera.setTorch(on);
    if (!worked && mounted) {
      setState(() {
        _torch = false;
        _hasTorch = camera.hasTorch;
      });
    }
  }

  Future<void> _chooseFile() async {
    final picker = ref.read(mediaPickerProvider);
    // Where the pickers leave their copies: the cache on Android, the temp folder on iOS.
    final ownFolders = [ref.read(appStorageProvider).cacheDir, Directory.systemTemp];
    final video = _videoMode;
    await _run(() async {
      final PickedMedia? file;
      try {
        file = video ? await picker.pickVideo(maxBytes: maxPickedVideoBytes) : await picker.pickPhoto();
      } on PickedTooLarge {
        throw const _Problem(pickedVideoTooLarge);
      }
      if (file == null) return;
      final CapturedMedia media;
      try {
        if (widget.mode == CameraMode.video && !file.isVideo) throw const _Problem("That isn't a video. Choose a video file.");
        if (widget.mode == CameraMode.photo && file.isVideo) throw const _Problem("That's a video. Choose a photo.");
        media = await mediaFromFile(
          file,
          takenAt: _now(),
          preparePhoto: ref.read(photoPreparerProvider),
          videoLength: ref.read(videoLengthReaderProvider),
        );
      } finally {
        await discardPickedCopy(file, ownFolders);
      }
      await _deliver(media);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _noticeTimer?.cancel();
    _recordTicker.dispose();
    _flash.dispose();
    final camera = _camera;
    _camera = null;
    _attempt++;
    unawaited(camera?.close().catchError((_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = ref.watch(appearanceProvider.select((a) => a.accent));
    return Theme(
      data: buildAppTheme(Brightness.dark, accent),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && widget.active) widget.onClose();
          },
          child: BlockSemantics(
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: widget.title,
              child: Material(
                color: Colors.black,
                child: Builder(builder: _screen),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _screen(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final camera = _camera;
    final problem = _phase == _Phase.error
        ? (message: _error ?? "The camera couldn't start.", retry: true)
        : _videoMode && _phase == _Phase.live && !_canRecord
        ? (message: "This device can't record video in the app.", retry: false)
        : null;
    final live = _live;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (camera != null) ExcludeSemantics(child: camera.buildPreview(context)),
        if (live && problem == null) const IgnorePointer(child: CustomPaint(painter: _GuidePainter())),
        IgnorePointer(
          child: FadeTransition(
            opacity: Tween(begin: 0.9, end: 0.0).animate(CurvedAnimation(parent: _flash, curve: Motion.out)),
            child: const ColoredBox(color: Colors.white),
          ),
        ),
        const Positioned(left: 0, right: 0, top: 0, height: 220, child: IgnorePointer(child: _Shade(top: true))),
        const Positioned(left: 0, right: 0, bottom: 0, height: 280, child: IgnorePointer(child: _Shade(top: false))),
        Center(
          child: AnimatedSwitcher(
            duration: Motion.slow,
            switchInCurve: Motion.out,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(animation),
                child: child,
              ),
            ),
            child: problem != null
                ? _ProblemCard(
                    key: ValueKey(problem.message),
                    message: problem.message,
                    retry: problem.retry,
                    video: _videoMode,
                    busy: _busy,
                    onRetry: _retry,
                    onChoose: () => unawaited(_chooseFile()),
                  )
                : _phase == _Phase.starting
                ? const _Starting()
                : const SizedBox.shrink(),
          ),
        ),
        Positioned(left: 16, right: 16, top: padding.top + 12, child: _top(context, live)),
        Positioned(left: 16, right: 16, bottom: padding.bottom + 12, child: _bottom(context, live, problem != null)),
      ],
    );
  }

  Widget _top(BuildContext context, bool live) {
    final t = context.t;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: GlassButton(icon: Icons.close_rounded, label: 'Close camera', onPressed: widget.onClose),
              ),
            ),
            const _Clock(),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (live && _hasTorch)
                    GlassButton(
                      icon: _torch ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
                      label: 'Torch',
                      selected: _torch,
                      onPressed: () => unawaited(_toggleTorch()),
                    ),
                  if (live && _cameras > 1) ...[
                    const SizedBox(width: 8),
                    GlassButton(
                      icon: Icons.cameraswitch_rounded,
                      label: 'Switch camera',
                      onPressed: _recording ? null : () => unawaited(_switchCamera()),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        AnimatedSwitcher(
          duration: Motion.medium,
          child: Column(
            key: ValueKey('${widget.title}\n${widget.hint}'),
            children: [
              Semantics(
                header: true,
                child: Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: t.headline.copyWith(color: Colors.white, fontSize: 22, letterSpacing: -0.44, shadows: cameraTextShadow),
                ),
              ),
              if (widget.hint != null) ...[
                const SizedBox(height: 4),
                Text(
                  widget.hint!,
                  textAlign: TextAlign.center,
                  style: t.small.copyWith(color: Colors.white.withValues(alpha: 0.84), shadows: cameraTextShadow),
                ),
              ],
            ],
          ),
        ),
        AnimatedSwitcher(
          duration: Motion.medium,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SizeTransition(sizeFactor: animation, child: child),
          ),
          child: _recording
              ? Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Center(
                    child: _RecordingPill(elapsed: _elapsed, max: _maxVideo),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  Widget _bottom(BuildContext context, bool live, bool problem) {
    final c = context.c;
    final notice = _notice;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          duration: Motion.medium,
          switchInCurve: Motion.out,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(animation),
              child: child,
            ),
          ),
          child: notice == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  key: ValueKey(notice.n),
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: FrostedBox(
                        radius: 18,
                        color: c.sheet.withValues(alpha: 0.88),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          child: Text(
                            notice.text,
                            textAlign: TextAlign.center,
                            style: context.t.smallStrong.copyWith(fontSize: 13, color: notice.tone == _Tone.error ? c.danger : c.text),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
        if (widget.toolbar != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: widget.toolbar),
        if (!problem)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: _Thumb(bytes: _thumb, n: _thumbs),
                    ),
                  ),
                ),
                _videoMode
                    ? _RecordButton(
                        recording: _recording,
                        busy: _busy,
                        progress: _maxVideo.inMilliseconds == 0 ? 1 : (_elapsed.inMilliseconds / _maxVideo.inMilliseconds).clamp(0.0, 1.0),
                        onPressed: live && _canRecord ? () => unawaited(_recording ? _stopRecording() : _startRecording()) : null,
                      )
                    : _PhotoButton(busy: _busy, onPressed: live ? _takePhoto : null),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
        if (live && !problem) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _busy || _recording ? null : () => unawaited(_chooseFile()),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white.withValues(alpha: 0.66),
              disabledForegroundColor: Colors.white.withValues(alpha: 0.3),
              minimumSize: const Size(44, 44),
              textStyle: const TextStyle(fontFamily: uiFont, fontSize: 14, fontWeight: FontWeight.w500),
            ),
            icon: Icon(_videoMode ? Icons.video_library_outlined : Icons.photo_library_outlined, size: 18),
            label: Text(_videoMode ? 'Use a saved video' : 'Use a saved photo'),
          ),
        ],
      ],
    );
  }
}

/// The darkening behind the top and bottom controls.
class _Shade extends StatelessWidget {
  const _Shade({required this.top});

  final bool top;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: top ? Alignment.topCenter : Alignment.bottomCenter,
        end: top ? Alignment.bottomCenter : Alignment.topCenter,
        colors: [Color(top ? 0xB8000000 : 0xC7000000), const Color(0x00000000)],
      ),
    ),
  );
}

/// Faint corner marks framing the middle of the picture, where the bag,
/// the scale or the tag should be.
class _GuidePainter extends CustomPainter {
  const _GuidePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final frame = Rect.fromCenter(center: size.center(Offset(0, -size.height * 0.02)), width: size.width * 0.8, height: size.height * 0.42);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.42);
    const arm = 26.0;
    const bend = 14.0;
    final r = frame;
    canvas.drawPath(
      Path()
        ..moveTo(r.left, r.top + arm)
        ..lineTo(r.left, r.top + bend)
        ..arcToPoint(Offset(r.left + bend, r.top), radius: const Radius.circular(bend))
        ..lineTo(r.left + arm, r.top)
        ..moveTo(r.right - arm, r.top)
        ..lineTo(r.right - bend, r.top)
        ..arcToPoint(Offset(r.right, r.top + bend), radius: const Radius.circular(bend))
        ..lineTo(r.right, r.top + arm)
        ..moveTo(r.right, r.bottom - arm)
        ..lineTo(r.right, r.bottom - bend)
        ..arcToPoint(Offset(r.right - bend, r.bottom), radius: const Radius.circular(bend))
        ..lineTo(r.right - arm, r.bottom)
        ..moveTo(r.left + arm, r.bottom)
        ..lineTo(r.left + bend, r.bottom)
        ..arcToPoint(Offset(r.left, r.bottom - bend), radius: const Radius.circular(bend))
        ..lineTo(r.left, r.bottom - arm),
      paint,
    );
  }

  @override
  bool shouldRepaint(_GuidePainter oldDelegate) => false;
}

String _two(int n) => n.toString().padLeft(2, '0');

/// 7 → `0:07`.
String clipTime(double seconds) => '${seconds ~/ 60}:${_two((seconds % 60).floor())}';

/// The device's time, on screen while shooting.
class _Clock extends StatelessWidget {
  const _Clock();

  @override
  Widget build(BuildContext context) => NowBuilder(
    interval: const Duration(milliseconds: 250),
    builder: (context, now) {
      final local = now.toLocal();
      return _GlassPill(child: Text('${_two(local.hour)}:${_two(local.minute)}:${_two(local.second)}'));
    },
  );
}

class _GlassPill extends StatelessWidget {
  const _GlassPill({required this.child, this.color = const Color(0x61000000)});

  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) => FrostedBox(
    radius: 16,
    color: color,
    child: SizedBox(
      height: 32,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Center(
          widthFactor: 1,
          child: DefaultTextStyle.merge(
            style: context.t.mono(size: 13, color: Colors.white.withValues(alpha: 0.94)).copyWith(letterSpacing: 0.26),
            child: child,
          ),
        ),
      ),
    ),
  );
}

class _RecordingPill extends StatefulWidget {
  const _RecordingPill({required this.elapsed, required this.max});

  final Duration elapsed;
  final Duration max;

  @override
  State<_RecordingPill> createState() => _RecordingPillState();
}

class _RecordingPillState extends State<_RecordingPill> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _blink.value = 0;
    } else if (!_blink.isAnimating) {
      unawaited(_blink.repeat());
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.elapsed > widget.max ? widget.max : widget.elapsed;
    return _GlassPill(
      color: const Color(0x80000000),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FadeTransition(
            opacity: TweenSequence([
              TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.25), weight: 50),
              TweenSequenceItem(tween: Tween(begin: 0.25, end: 1.0), weight: 50),
            ]).animate(CurvedAnimation(parent: _blink, curve: Curves.easeInOut)),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: context.c.dangerSolid, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 8),
          Text('${clipTime(shown.inMilliseconds / 1000)} / ${clipTime(widget.max.inMilliseconds / 1000)}'),
        ],
      ),
    );
  }
}

class _Starting extends StatelessWidget {
  const _Starting();

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3, color: context.c.accent)),
      const SizedBox(height: 12),
      Text('Starting camera…', style: context.t.small.copyWith(color: Colors.white.withValues(alpha: 0.75))),
    ],
  );
}

/// What went wrong, with a way to try again and a saved file instead.
class _ProblemCard extends StatelessWidget {
  const _ProblemCard({
    super.key,
    required this.message,
    required this.retry,
    required this.video,
    required this.busy,
    required this.onRetry,
    required this.onChoose,
  });

  final String message;
  final bool retry;
  final bool video;
  final bool busy;
  final VoidCallback onRetry;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final choose = video ? 'Choose a video instead' : 'Choose a photo instead';
    final chooseIcon = video ? Icons.video_library_outlined : Icons.photo_library_outlined;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Semantics(
          liveRegion: true,
          child: FrostedBox(
            color: c.sheet.withValues(alpha: 0.92),
            border: Border.all(color: c.line),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(retry ? Icons.camera_alt_outlined : Icons.videocam_off_outlined, size: 30, color: c.warn),
                  const SizedBox(height: 8),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: context.t.small.copyWith(color: c.textBody),
                  ),
                  const SizedBox(height: 16),
                  if (retry) ...[
                    AppButton.secondary(label: 'Retry', icon: Icons.refresh_rounded, expand: true, onPressed: onRetry),
                    const SizedBox(height: 8),
                    AppButton.quiet(label: choose, icon: chooseIcon, expand: true, busy: busy, onPressed: onChoose),
                  ] else
                    AppButton(label: choose, icon: chooseIcon, expand: true, busy: busy, onPressed: onChoose),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The last photo taken, popping in beside the shutter.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.bytes, required this.n});

  final Uint8List? bytes;
  final int n;

  @override
  Widget build(BuildContext context) {
    final image = bytes;
    if (image == null) return const SizedBox(width: 52, height: 52);
    final reduced = Motion.reduced(context);
    return TweenAnimationBuilder<double>(
      key: ValueKey(n),
      tween: Tween(begin: 0, end: 1),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 560),
      curve: Motion.pop,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.translate(
          offset: Offset(0, 24 * (1 - t)),
          child: Transform.scale(scale: 0.35 + 0.65 * t, child: child),
        ),
      ),
      child: Semantics(
        image: true,
        label: 'Last photo taken',
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 24, offset: Offset(0, 8))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(
              image,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF2A2E36)),
            ),
          ),
        ),
      ),
    );
  }
}

/// The white shutter for photos.
class _PhotoButton extends StatelessWidget {
  const _PhotoButton({required this.busy, required this.onPressed});

  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onPressed != null,
    label: 'Take photo',
    child: ExcludeSemantics(
      child: AnimatedOpacity(
        opacity: onPressed == null ? 0.45 : 1,
        duration: Motion.fast,
        child: Pressable(
          onTap: onPressed,
          scale: 0.9,
          haptic: false,
          borderRadius: BorderRadius.circular(40),
          child: Container(
            key: const ValueKey('shutter'),
            width: 80,
            height: 80,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 4),
            ),
            child: DecoratedBox(
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              child: busy
                  ? const Center(
                      child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFF0B0D10))),
                    )
                  : null,
            ),
          ),
        ),
      ),
    ),
  );
}

/// The red record button: a disc that becomes a rounded square while
/// recording, ringed by the time used.
class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.recording, required this.busy, required this.progress, required this.onPressed});

  final bool recording;
  final bool busy;
  final double progress;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final red = context.c.dangerSolid;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: recording ? 'Stop recording' : 'Start recording',
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          opacity: onPressed == null ? 0.45 : 1,
          duration: Motion.fast,
          child: Pressable(
            onTap: onPressed,
            scale: 0.92,
            haptic: false,
            borderRadius: BorderRadius.circular(40),
            child: SizedBox.square(
              key: const ValueKey('shutter'),
              dimension: 80,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: const Size.square(80),
                    painter: _RingPainter(recording: recording, progress: progress),
                  ),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Motion.out,
                    width: recording ? 30 : 62,
                    height: recording ? 30 : 62,
                    decoration: BoxDecoration(color: red, borderRadius: BorderRadius.circular(recording ? 8 : 31)),
                  ),
                  if (busy) const SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.recording, required this.progress});

  final bool recording;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    const radius = 37.0;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = recording ? Colors.white.withValues(alpha: 0.3) : Colors.white;
    canvas.drawCircle(center, radius, paint);
    if (!recording) return;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      paint
        ..color = Colors.white
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.recording != recording || old.progress != progress;
}
