import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ids.dart';
import '../../ui/ui.dart';
import '../../utils/pick_media.dart';
import '../tag_guard/camera/capture.dart';
import '../tag_guard/photo.dart';
import 'store.dart';

/// A packed-bag photo or a receipt, from the claim photo store
/// (`ClaimPhotos.tsx`), with a button to remove it when [onRemove] is given.
class ClaimPhoto extends ConsumerWidget {
  const ClaimPhoto({super.key, required this.id, required this.alt, this.size = 76, this.onRemove});

  final String id;

  /// Read out for the photo, like "Packed bag photo".
  final String alt;
  final double size;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final photo = ref.watch(claimPhotoProvider(id));
    Widget missing() => Icon(Icons.image_not_supported_outlined, color: c.textMuted, semanticLabel: '$alt is missing');
    final Widget content = switch (photo) {
      AsyncData(value: final Uint8List bytes) => Image.memory(
        bytes,
        fit: BoxFit.cover,
        width: size,
        height: size,
        gaplessPlayback: true,
        semanticLabel: alt,
        errorBuilder: (context, error, stack) => Semantics(label: alt, image: true, child: missing()),
      ),
      AsyncData() || AsyncError() => missing(),
      _ => const SizedBox.shrink(),
    };
    return SizedBox(
      width: size + 10,
      height: size + 10,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            bottom: 0,
            child: Rise(
              offset: 6,
              child: Container(
                width: size,
                height: size,
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.surface2,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: c.line),
                ),
                child: content,
              ),
            ),
          ),
          if (onRemove != null)
            Positioned(
              top: -12,
              right: -12,
              child: Semantics(
                container: true,
                button: true,
                label: 'Remove ${alt.toLowerCase()}',
                onTap: onRemove,
                excludeSemantics: true,
                child: Pressable(
                  onTap: onRemove,
                  scale: 0.88,
                  borderRadius: BorderRadius.circular(22),
                  child: SizedBox.square(
                    dimension: 44,
                    child: Center(
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: c.surface3,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.lineStrong),
                        ),
                        child: Icon(Icons.close_rounded, size: 15, color: c.text),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Asks whether to take a photo with the camera or use a saved one; null
/// when the traveller closes the choice.
Future<bool?> chooseCamera(BuildContext context, {String? title}) => showChoiceSheet<bool>(
  context,
  title: title,
  choices: const [
    SheetChoice(true, 'Take a photo', icon: Icons.photo_camera_outlined),
    SheetChoice(false, 'Use a saved photo', icon: Icons.photo_library_outlined),
  ],
);

/// Takes a photo for the claim with the phone's camera, or picks a saved
/// one, and keeps it in the claim photo store, scaled and re-encoded like
/// tag guard's. Resolves to the new photo's id, or null when the traveller
/// cancels. Throws [PhotoError] when the photo can't be read.
Future<String?> takeClaimPhoto(WidgetRef ref, {required bool camera}) async {
  final picker = ref.read(mediaPickerProvider);
  final picked = camera ? await picker.takePhoto() : await picker.pickPhoto();
  if (picked == null) return null;
  final jpeg = await ref.read(photoPreparerProvider)(picked.bytes);
  final id = generateId();
  await ref.read(claimPackStoreProvider).photos.save(id, jpeg);
  return id;
}

/// Opens the camera or the photos and hands over the photo kept, as the
/// Capacitor app's `TakePhotoButton` did; busy while the photo is prepared.
/// A failure goes to [onError] with a message to show.
class TakeClaimPhotoButton extends ConsumerStatefulWidget {
  const TakeClaimPhotoButton({super.key, required this.label, required this.onPhoto, required this.onError});

  final String label;
  final FutureOr<void> Function(String photoId) onPhoto;
  final ValueChanged<String> onError;

  @override
  ConsumerState<TakeClaimPhotoButton> createState() => _TakeClaimPhotoButtonState();
}

class _TakeClaimPhotoButtonState extends ConsumerState<TakeClaimPhotoButton> {
  bool _busy = false;

  Future<void> _take() async {
    final camera = await chooseCamera(context, title: widget.label);
    if (camera == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final id = await takeClaimPhoto(ref, camera: camera);
      // Closed while the photo was prepared, with its sheet: no claim points
      // to the photo, so the sweep at the next start deletes it.
      if (id == null || !mounted) return;
      unawaited(HapticFeedback.lightImpact());
      await widget.onPhoto(id);
    } on PhotoError catch (err) {
      if (mounted) widget.onError(err.message);
    } catch (_) {
      if (mounted) widget.onError('Could not save that photo.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      AppButton.secondary(label: widget.label, icon: Icons.add_a_photo_outlined, busy: _busy, onPressed: _take);
}
