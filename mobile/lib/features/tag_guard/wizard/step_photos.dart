import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/ui.dart';
import '../../../utils/baggage_tag.dart';
import '../camera/camera_capture.dart';
import '../checks.dart';
import '../events.dart' show jsNumberString;
import '../guard_photos.dart';
import '../models.dart';
import '../photo_store.dart';
import '../read_photo.dart';
import '../store.dart';
import '../video_store.dart';
import 'media.dart';
import 'shots.dart';
import 'wizard_shell.dart';

/// How far reading a weight or tag number off a photo has got.
enum _Reading { reading, done, none }

/// Which shot the camera is on, and whether it walks on to the next one by itself.
typedef _CameraAt = ({String bagId, Shot shot, bool session});

/// Photos and video of every bag at once: at home in step 2, and at the
/// desk when the traveller chooses to. One camera session walks through
/// [order] bag by bag; the phone reads the weight off a scale photo and the
/// tag number off a tag photo.
class StepPhotos extends ConsumerStatefulWidget {
  const StepPhotos({
    super.key,
    required this.tripId,
    required this.bags,
    required this.fix,
    this.shots = homeShots,
    this.order = homeSession,
    this.intro = true,
  });

  final String tripId;
  final List<RecordedBag> bags;

  /// Where the phone is, kept with each shot while it is fresh. Null at
  /// home, so a photo never gives away where the traveller lives.
  final GeoFix? fix;

  /// The slots on each bag's card, and the shots the camera offers.
  final List<ShotInfo> shots;

  /// The shots a camera session walks through.
  final List<Shot> order;

  /// Whether to open with the step's title, as a step of its own.
  final bool intro;

  @override
  ConsumerState<StepPhotos> createState() => _StepPhotosState();
}

class _StepPhotosState extends ConsumerState<StepPhotos> {
  _CameraAt? _camera;
  bool _cameraOpen = false;
  final _readings = <String, _Reading>{};
  String? _error;

  GuardStore get _store => ref.read(guardStoreProvider);

  void _setReading(String bagId, Shot shot, _Reading value) {
    if (mounted) setState(() => _readings['$bagId:${shot.name}'] = value);
  }

  _Reading? _readingOf(String bagId, Shot shot) => _readings['$bagId:${shot.name}'];

  Future<void> _readScale(String bagId, Uint8List bytes) async {
    _setReading(bagId, Shot.scale, _Reading.reading);
    ScaleReading? reading;
    try {
      reading = await ref.read(photoReaderProvider).readScale(bytes);
    } on Object catch (err) {
      debugPrint('Could not read the scale: $err');
    }
    if (!mounted) return;
    // Read from the store: the bags given may not have caught up with the last shot yet.
    if (reading != null && evidenceFor(_store.getGuardRecord(widget.tripId), bagId).weightFrom != ValueFrom.typed) {
      _store.updateBagEvidence(widget.tripId, bagId, BagDetails(weightKg: reading.weightKg, weightFrom: ValueFrom.photo));
    }
    _setReading(bagId, Shot.scale, reading != null ? _Reading.done : _Reading.none);
  }

  Future<void> _readTag(String bagId, Uint8List bytes) async {
    _setReading(bagId, Shot.tag, _Reading.reading);
    String? number;
    try {
      number = await ref.read(photoReaderProvider).readTag(bytes);
    } on Object catch (err) {
      debugPrint('Could not read the tag: $err');
    }
    if (!mounted) return;
    if (number != null && (evidenceFor(_store.getGuardRecord(widget.tripId), bagId).tagNumber ?? '').isEmpty) {
      _store.updateBagEvidence(widget.tripId, bagId, BagDetails(tagNumber: number, tagFrom: ValueFrom.photo));
    }
    _setReading(bagId, Shot.tag, number != null ? _Reading.done : _Reading.none);
  }

  void _open(String bagId, Shot shot, {bool session = false}) => setState(() {
    _error = null;
    _camera = (bagId: bagId, shot: shot, session: session);
    _cameraOpen = true;
  });

  Future<void> _handleCapture(CapturedMedia media) async {
    final camera = _camera;
    if (camera == null) return;
    final (:bagId, :shot, :session) = camera;
    final keeper = ref.read(guardMediaProvider);
    try {
      if (shot == Shot.video) {
        await keeper.keepBagVideo(widget.tripId, bagId, media, widget.fix);
      } else {
        await keeper.keepBagPhoto(widget.tripId, bagId, shot.photoKind!, media, widget.fix);
        if (shot == Shot.scale) unawaited(_readScale(bagId, media.bytes));
        if (shot == Shot.tag) unawaited(_readTag(bagId, media.bytes));
      }
    } on Object catch (err) {
      final message = err is GuardRecordError ? err.message : null;
      if (mounted) setState(() => _error = message ?? 'Could not keep that shot.');
      return;
    }
    if (!mounted || !session || shot == Shot.video) return;
    // The record as the store has it now, with this shot: the bags given catch up a frame later.
    final fresh = _store.getGuardRecord(widget.tripId);
    final next = nextShot(
      [for (final bag in widget.bags) RecordedBag(luggage: bag.luggage, evidence: evidenceFor(fresh, bag.luggage.id))],
      bagId,
      shot,
      order: widget.order,
    );
    setState(() {
      if (next != null) {
        _camera = (bagId: next.bagId, shot: next.shot, session: true);
      } else {
        _cameraOpen = false;
      }
    });
  }

  void _removePhoto(String bagId, GuardPhoto photo) {
    _store.removeBagPhoto(widget.tripId, bagId, photo.id);
    unawaited(ref.read(guardPhotoStoreProvider).deletePhotos([photo.id]));
  }

  void _removeVideo(String bagId, GuardVideo video) {
    _store.removeBagVideo(widget.tripId, bagId, video.id);
    unawaited(ref.read(guardVideoStoreProvider).deleteVideos([(id: video.id, mimeType: video.mimeType)]));
  }

  @override
  Widget build(BuildContext context) {
    final bags = widget.bags;
    final camera = _camera;
    final cameraBag = camera == null ? null : bags.where((b) => b.luggage.id == camera.bagId).firstOrNull;
    final info = camera == null ? null : shotInfo(camera.shot);
    final firstMissing = bags.isEmpty ? null : nextShot(bags, bags.first.luggage.id, Shot.video, order: widget.order);

    final cameraView = CameraCapture(
      open: _cameraOpen && camera != null,
      onClose: () => setState(() => _cameraOpen = false),
      mode: camera?.shot == Shot.video ? CameraMode.video : CameraMode.photo,
      title: camera == null ? '' : '${cameraBag?.luggage.name ?? ''} · ${info!.label}',
      hint: info?.hint,
      stayOpen: camera?.session ?? false,
      onCapture: _handleCapture,
      toolbar: camera == null
          ? null
          : _CameraToolbar(bags: bags, shots: widget.shots, camera: camera, onChanged: (next) => setState(() => _camera = next)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.intro)
          const StepIntro(
            title: 'Photograph each bag at home',
            body: 'Before you leave: each bag open and packed, then closed with a numbered seal, then the whole bag. Their fingerprints go into the seal. Keep people out of the frame.',
          ),
        if (_error case final error?) ...[
          Notice(message: error, tone: NoticeTone.error, onClose: () => setState(() => _error = null)),
          const SizedBox(height: 16),
        ],
        if (bags.isNotEmpty) ...[
          Rise(
            child: firstMissing != null
                ? AppButton(
                    label: 'Open the camera',
                    icon: Icons.add_a_photo_outlined,
                    large: true,
                    expand: true,
                    onPressed: () => _open(firstMissing.bagId, firstMissing.shot, session: true),
                  )
                : AppButton.secondary(
                    label: 'Take more photos',
                    icon: Icons.add_a_photo_outlined,
                    large: true,
                    expand: true,
                    onPressed: () => _open(bags.first.luggage.id, widget.order.first, session: true),
                  ),
          ),
          const SizedBox(height: 16),
        ],
        for (final (i, bag) in bags.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          Rise(
            index: i + 1,
            child: _BagShots(
              bag: bag,
              shots: widget.shots,
              reading: (shot) => _readingOf(bag.luggage.id, shot),
              onOpen: (shot) => _open(bag.luggage.id, shot),
              onRemovePhoto: (photo) => _removePhoto(bag.luggage.id, photo),
              onRemoveVideo: (video) => _removeVideo(bag.luggage.id, video),
            ),
          ),
        ],
        cameraView,
      ],
    );
  }
}

/// Chips over the shutter to move the camera to another bag or shot.
class _CameraToolbar extends StatelessWidget {
  const _CameraToolbar({required this.bags, required this.shots, required this.camera, required this.onChanged});

  final List<RecordedBag> bags;
  final List<ShotInfo> shots;
  final _CameraAt camera;
  final ValueChanged<_CameraAt> onChanged;

  @override
  Widget build(BuildContext context) {
    final bag = bags.where((b) => b.luggage.id == camera.bagId).firstOrNull;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (bags.length > 1) ...[
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final other in bags)
                ToggleChip(
                  selected: other.luggage.id == camera.bagId,
                  label: other.luggage.name,
                  onTap: () => onChanged((bagId: other.luggage.id, shot: camera.shot, session: camera.session)),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final info in shots)
              ToggleChip(
                selected: info.shot == camera.shot,
                icon: bag != null && hasShot(bag, info.shot) ? Icons.check_rounded : null,
                label: info.label,
                onTap: () => onChanged((bagId: camera.bagId, shot: info.shot, session: camera.session)),
              ),
          ],
        ),
      ],
    );
  }
}

/// One bag's card: a slot per shot, filled with the latest one taken.
class _BagShots extends StatelessWidget {
  const _BagShots({
    required this.bag,
    required this.shots,
    required this.reading,
    required this.onOpen,
    required this.onRemovePhoto,
    required this.onRemoveVideo,
  });

  final RecordedBag bag;
  final List<ShotInfo> shots;
  final _Reading? Function(Shot shot) reading;
  final ValueChanged<Shot> onOpen;
  final ValueChanged<GuardPhoto> onRemovePhoto;
  final ValueChanged<GuardVideo> onRemoveVideo;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final evidence = bag.evidence;
    final name = bag.luggage.name;
    GuardPhoto? latest(Shot shot) => evidence.photos.reversed.where((p) => p.kind == shot.photoKind).firstOrNull;
    final video = evidence.videos?.lastOrNull;

    Widget? statusFor(Shot shot) {
      Widget spinner(String label) => Semantics(
        label: label,
        child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: c.accent)),
      );
      Widget value(String text) => Text(
        text,
        maxLines: 1,
        style: t.mono(size: 11, weight: FontWeight.w600, color: c.text),
      );
      switch (shot) {
        case Shot.scale:
          if (reading(Shot.scale) == _Reading.reading) return spinner('Reading the scale');
          if (evidence.weightKg case final kg?) return value('${jsNumberString(kg)} kg');
          if (reading(Shot.scale) == _Reading.none) return null;
        case Shot.tag:
          if (reading(Shot.tag) == _Reading.reading) return spinner('Reading the tag');
          if ((evidence.tagNumber ?? '').isNotEmpty) return value(formatBaggageTag(evidence.tagNumber!));
        case Shot.video:
          if (video != null) return null;
        case Shot.bag || Shot.packed || Shot.closure:
      }
      return null;
    }

    String statusText(Shot shot, bool done) {
      if (shot == Shot.scale && reading(Shot.scale) == _Reading.none && evidence.weightKg == null) return 'Not read';
      if (shot == Shot.tag && reading(Shot.tag) == _Reading.none && (evidence.tagNumber ?? '').isEmpty) return 'Not read';
      if (shot == Shot.video && video != null) {
        final length = video.durationS;
        return length != null ? '${length.round()} s' : 'Recorded';
      }
      return done ? 'Taken' : (shot == Shot.bag ? 'Needed' : 'Optional');
    }

    return StepCard(
      label: name,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(fontSize: 15)),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              // Room between the slots for each one's remove button.
              final size = ((constraints.maxWidth - 3 * 14) / 4).clamp(54.0, 76.0);
              return Row(
                mainAxisAlignment: shots.length < 4 ? MainAxisAlignment.start : MainAxisAlignment.spaceBetween,
                spacing: shots.length < 4 ? 14 : 0,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final info in shots)
                    () {
                      final photo = info.shot == Shot.video ? null : latest(info.shot);
                      final done = hasShot(bag, info.shot);
                      final label = info.label.toLowerCase();
                      return _Slot(
                        size: size,
                        label: info.label,
                        icon: info.icon,
                        required: info.shot == Shot.bag,
                        done: done,
                        status: statusFor(info.shot),
                        statusText: statusText(info.shot, done),
                        thumb: photo != null
                            ? PhotoThumb(photo: photo, alt: '$name: $label photo', size: size)
                            : (info.shot == Shot.video && video != null ? Icon(Icons.videocam_outlined, size: 26, color: c.text) : null),
                        onOpen: () => onOpen(info.shot),
                        onRemove: photo != null
                            ? () => onRemovePhoto(photo)
                            : (info.shot == Shot.video && video != null ? () => onRemoveVideo(video) : null),
                      );
                    }(),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// A place for one shot: dashed while it is missing, the photo once taken,
/// with a check that pops in and a way to remove it.
class _Slot extends StatelessWidget {
  const _Slot({
    required this.size,
    required this.label,
    required this.icon,
    required this.required,
    required this.done,
    required this.statusText,
    required this.onOpen,
    this.status,
    this.thumb,
    this.onRemove,
  });

  final double size;
  final String label;
  final IconData icon;
  final bool required;
  final bool done;
  final Widget? status;
  final String statusText;
  final Widget? thumb;
  final VoidCallback onOpen;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final name = label.toLowerCase();
    final radius = BorderRadius.circular(18);
    final face = done
        ? Container(
            width: size,
            height: size,
            clipBehavior: Clip.antiAlias,
            foregroundDecoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: c.success.withValues(alpha: 0.6), width: 1.5),
            ),
            decoration: BoxDecoration(color: c.surface2, borderRadius: radius),
            child: Center(
              child: ExcludeSemantics(child: thumb ?? Icon(icon, size: 26, color: c.text)),
            ),
          )
        // The tint under the dashes, which are drawn over it.
        : DecoratedBox(
            decoration: BoxDecoration(color: c.tintOver(c.accent, required ? 0.1 : 0.05), borderRadius: radius),
            child: DashedBox(
              radius: 18,
              padding: EdgeInsets.zero,
              color: required ? c.accent.withValues(alpha: 0.75) : c.lineStrong,
              child: SizedBox(
                width: size,
                height: size,
                child: Icon(icon, size: 26, color: required ? c.accentText : c.text3),
              ),
            ),
          );

    return SizedBox(
      width: size,
      child: Column(
        children: [
          SizedBox(
            width: size,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Semantics(
                  container: true,
                  button: true,
                  label: done ? 'Add another $name shot' : 'Take the $name shot',
                  onTap: onOpen,
                  excludeSemantics: true,
                  child: Pressable(onTap: onOpen, scale: 0.94, borderRadius: radius, child: face),
                ),
                Positioned(
                  left: 5,
                  bottom: 5,
                  child: IgnorePointer(
                    child: AnimatedScale(
                      scale: done ? 1 : 0,
                      duration: Motion.slow,
                      curve: Motion.pop,
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: c.success,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.surface, width: 1.5),
                        ),
                        child: Icon(Icons.check_rounded, size: 13, color: c.onSuccess),
                      ),
                    ),
                  ),
                ),
                if (onRemove != null)
                  Positioned(
                    top: -16,
                    right: -16,
                    child: RemoveBadge(label: 'Remove the $name shot', onPressed: onRemove!, size: 26),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          Text(label, style: t.smallStrong.copyWith(fontSize: 12)),
          SizedBox(
            height: 18,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: status ?? Text(statusText, maxLines: 1, style: t.caption.copyWith(fontSize: 11, color: c.text3)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
