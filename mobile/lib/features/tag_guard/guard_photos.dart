/// Tag guard's photo thumbnails, and the button that takes a photo with the
/// phone's own camera app (`GuardPhotos.tsx`).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../ui/ui.dart';
import '../../utils/pick_media.dart';
import 'camera/capture.dart' show discardPickedCopy;
import 'models.dart';
import 'photo_store.dart';

/// A tag guard photo, square and cropped to fill, read from the photo store.
/// Shows a crossed-out picture when the photo is no longer on the phone.
/// With [onRemove], a small round button on its corner removes it.
class PhotoThumb extends ConsumerWidget {
  const PhotoThumb({super.key, required this.photo, required this.alt, this.size = 76, this.onRemove});

  final GuardPhoto photo;

  /// What the photo shows, read out by screen readers, like "Big suitcase at check-in".
  final String alt;
  final double size;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final bytes = ref.watch(guardPhotoProvider(photo.id));
    final radius = BorderRadius.circular(size >= 120 ? 20 : 14);
    final missing = Semantics(
      label: '$alt is missing',
      image: true,
      child: Icon(Icons.image_not_supported_outlined, color: c.textMuted, size: size >= 56 ? 24 : 18),
    );
    final picture = switch (bytes) {
      AsyncData(value: final data?) => Semantics(
        label: alt,
        image: true,
        child: Image.memory(
          data,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => Center(child: missing),
        ),
      ),
      AsyncData() || AsyncError() => Center(child: missing),
      _ => const SizedBox.shrink(),
    };
    final thumb = Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: radius,
        border: Border.all(color: c.line),
      ),
      child: AnimatedSwitcher(
        duration: Motion.medium,
        child: KeyedSubtree(key: ValueKey(bytes.hasValue), child: picture),
      ),
    );
    if (onRemove == null) return thumb;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          thumb,
          Positioned(
            top: -16,
            right: -16,
            child: RemoveBadge(label: 'Remove ${alt.toLowerCase()}', onPressed: onRemove!),
          ),
        ],
      ),
    );
  }
}

/// The small round × on a thumbnail's corner: 28px to see, 44px to tap.
class RemoveBadge extends StatelessWidget {
  const RemoveBadge({super.key, required this.label, required this.onPressed, this.size = 28});

  final String label;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: Pressable(
        onTap: onPressed,
        scale: 0.88,
        borderRadius: BorderRadius.circular(22),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: c.surface3,
                shape: BoxShape.circle,
                border: Border.all(color: c.lineStrong),
                boxShadow: [BoxShadow(color: c.shadowSoft, blurRadius: 10, spreadRadius: -4, offset: const Offset(0, 3))],
              ),
              child: Icon(Icons.close_rounded, size: size * 0.57, color: c.text),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the phone's own camera app and hands over the photo taken. The
/// button shows it is busy until [onFile] has finished with the photo.
class TakePhotoButton extends ConsumerStatefulWidget {
  const TakePhotoButton({super.key, required this.label, required this.onFile, this.disabled = false});

  final String label;
  final Future<void> Function(PickedMedia file) onFile;
  final bool disabled;

  @override
  ConsumerState<TakePhotoButton> createState() => _TakePhotoButtonState();
}

class _TakePhotoButtonState extends ConsumerState<TakePhotoButton> {
  bool _busy = false;

  Future<void> _take() async {
    setState(() => _busy = true);
    // Where the camera app leaves its photo: the cache on Android, the temp folder on iOS.
    final ownFolders = [ref.read(appStorageProvider).cacheDir, Directory.systemTemp];
    PickedMedia? file;
    try {
      file = await ref.read(mediaPickerProvider).takePhoto();
      if (file != null) await widget.onFile(file);
    } finally {
      if (file != null) await discardPickedCopy(file, ownFolders);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      AppButton.secondary(label: widget.label, icon: Icons.add_a_photo_outlined, busy: _busy, onPressed: widget.disabled ? null : _take);
}
