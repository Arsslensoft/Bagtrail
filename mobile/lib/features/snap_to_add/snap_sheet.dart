import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ids.dart';
import '../../core/providers.dart';
import '../../data/trips_repository.dart';
import '../../models/product.dart';
import '../../ui/ui.dart';
import '../tag_guard/camera/camera_capture.dart';
import 'labels.dart';
import 'recognizer.dart';

/// Opens snap to add for the bag. [onAdded] hears of each item once it is in
/// the bag.
Future<void> showSnapSheet(BuildContext context, {required String luggageId, ValueChanged<Product>? onAdded}) =>
    showAppSheet<void>(context, (_) => SnapSheet(luggageId: luggageId, onAdded: onAdded));

sealed class _Recognition {
  const _Recognition();
}

class _Idle extends _Recognition {
  const _Idle();
}

class _Working extends _Recognition {
  const _Working();
}

class _Done extends _Recognition {
  const _Done(this.suggestions);

  final List<Suggestion> suggestions;
}

class _Failed extends _Recognition {
  const _Failed();
}

/// `Add Sunglasses`, shortened past 18 characters, or `Add to bag` with no name yet.
String snapAddLabel(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return 'Add to bag';
  return 'Add ${trimmed.length > 18 ? '${trimmed.substring(0, 17)}…' : trimmed}';
}

/// The common items to offer: all of them, or those matching what the
/// traveller has [typed] so far (but not the very name typed), at most eight.
List<String> commonItemsFor(String name, {required bool typed}) {
  final query = name.trim().toLowerCase();
  if (!typed || query.isEmpty) return commonItems;
  return commonItems.where((item) => item.toLowerCase().contains(query) && item.toLowerCase() != query).take(8).toList();
}

/// Snap to add: a photo of an item with no barcode, named on the device, then
/// added to the bag with the photo kept for a claim. One after another: the
/// sheet stays open, ready for the next photo.
class SnapSheet extends ConsumerStatefulWidget {
  const SnapSheet({super.key, required this.luggageId, this.onAdded});

  final String luggageId;

  /// Called with the item once it is in the bag.
  final ValueChanged<Product>? onAdded;

  @override
  ConsumerState<SnapSheet> createState() => _SnapSheetState();
}

class _SnapSheetState extends ConsumerState<SnapSheet> {
  final _name = TextEditingController();
  Uint8List? _photo;
  _Recognition _recognition = const _Idle();

  // The common items narrow down only as the traveller types, not when a suggestion fills the name.
  bool _typed = false;
  String? _error;
  String? _added;
  int _adds = 0;
  bool _saving = false;
  bool _cameraOpen = false;

  /// Bumped on each opening: a fresh camera shows itself as it is first built.
  int _cameraSession = 0;

  /// Bumped for each photo, so a slow answer about an older one is dropped.
  int _shot = 0;

  @override
  void initState() {
    super.initState();
    ref.read(itemRecognizerProvider).warmUp();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _reset() {
    _photo = null;
    _recognition = const _Idle();
    _name.clear();
    _typed = false;
    _error = null;
  }

  /// Takes the photo from the camera, which closes at once, and names it in the background.
  void _onPhoto(CapturedMedia media) {
    final shot = ++_shot;
    setState(() {
      _error = null;
      _added = null;
      _photo = media.bytes;
      _recognition = const _Working();
    });
    unawaited(_recognize(media.bytes, shot));
  }

  Future<void> _recognize(Uint8List photo, int shot) async {
    try {
      final suggestions = await ref.read(itemRecognizerProvider).recognizeItem(photo);
      if (!mounted || shot != _shot) return;
      setState(() {
        _recognition = _Done(suggestions);
        // Only fill the name when the traveller has not started typing one.
        if (suggestions.isNotEmpty && _name.text.isEmpty) _name.text = suggestions.first.name;
      });
    } catch (_) {
      if (mounted && shot == _shot) setState(() => _recognition = const _Failed());
    }
  }

  void _openCamera() => setState(() {
    _cameraOpen = true;
    _cameraSession++;
  });

  void _choose(String name) {
    HapticFeedback.selectionClick();
    setState(() {
      _name.value = TextEditingValue(
        text: name,
        selection: TextSelection.collapsed(offset: name.length),
      );
      _typed = false;
    });
  }

  Future<void> _add() async {
    final name = _name.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      // Read before the photo is saved: the sheet may be closed meanwhile,
      // and the item still goes in the bag with its photo.
      final repository = ref.read(tripsRepositoryProvider);
      final photos = ref.read(appStorageProvider).itemPhotos;
      final photo = _photo;
      String? photoId;
      if (photo != null) {
        photoId = generateId();
        await photos.save(photoId, photo);
      }
      final product = repository.addProduct(
        widget.luggageId,
        Product(id: '', addedAt: '', barcode: itemCode(name), name: name, quantity: 1, resolved: true, photoId: photoId),
      );
      // Adding the same item again keeps its first photo.
      if (photoId != null && product.photoId != photoId) unawaited(photos.delete([photoId]));
      unawaited(HapticFeedback.mediumImpact());
      widget.onAdded?.call(product);
      if (!mounted) return;
      setState(() {
        _reset();
        _adds++;
        _added = product.quantity > 1 ? '${product.name}: ${product.quantity} in the bag now' : '${product.name} added';
      });
    } catch (err) {
      final message = err.toString();
      if (mounted) setState(() => _error = message.isEmpty ? 'Could not add that item.' : message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final bagName = ref.watch(luggageProvider(widget.luggageId))?.name ?? '';
    final name = _name.text.trim();
    final common = commonItemsFor(_name.text, typed: _typed);
    final recognition = _recognition;

    final sheet = AppSheet(
      title: 'Snap to add',
      icon: Icons.auto_awesome_rounded,
      subtitle: 'For things without a barcode, into $bagName',
      actions: [
        AppButton.secondary(label: 'Done', large: true, expand: true, onPressed: () => Navigator.of(context).maybePop()),
        AppButton(label: snapAddLabel(_name.text), large: true, expand: true, busy: _saving, onPressed: name.isEmpty ? null : _add),
      ],
      children: [
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.out,
          alignment: Alignment.topCenter,
          child: Column(
            children: [
              if (_error != null) ...[
                Notice(message: _error!, tone: NoticeTone.error, onClose: () => setState(() => _error = null)),
                const SizedBox(height: 14),
              ],
              AnimatedSwitcher(
                duration: Motion.medium,
                switchInCurve: Motion.spring,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(animation), child: child),
                ),
                child: _added == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        key: ValueKey(_adds),
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Notice(
                          message: '$_added. Snap the next one.',
                          tone: NoticeTone.success,
                          onClose: () => setState(() => _added = null),
                        ),
                      ),
              ),
            ],
          ),
        ),
        _PhotoBox(photo: _photo, working: recognition is _Working, onTap: _openCamera),
        const SizedBox(height: 16),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.out,
          alignment: Alignment.topCenter,
          child: switch (recognition) {
            _Done(:final suggestions) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    suggestions.isNotEmpty ? 'Looks like' : 'Not sure what this is. Pick or type its name.',
                    style: t.small.copyWith(color: c.text2),
                  ),
                  if (suggestions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Semantics(
                      container: true,
                      explicitChildNodes: true,
                      label: 'Suggestions',
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (i, s) in suggestions.indexed)
                            Rise(
                              index: i,
                              offset: 8,
                              child: _Choice(
                                label: s.name,
                                hint: '${(s.score * 100).round()}%',
                                selected: name == s.name,
                                onTap: () => _choose(s.name),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            _Failed() => const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Notice(message: "This device could not recognise the photo. Pick or type the item's name; the photo is still kept."),
            ),
            _ => const SizedBox(width: double.infinity),
          },
        ),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Name'),
          onChanged: (_) => setState(() => _typed = true),
          onSubmitted: (_) => _add(),
        ),
        if (common.isNotEmpty) ...[
          const SizedBox(height: 12),
          Semantics(
            container: true,
            explicitChildNodes: true,
            label: 'Common items',
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final item in common) _Choice(label: item, selected: name == item, onTap: () => _choose(item))],
            ),
          ),
        ],
      ],
    );

    return Stack(
      children: [
        sheet,
        Positioned(
          left: 0,
          top: 0,
          child: CameraCapture(
            key: ValueKey(_cameraSession),
            open: _cameraOpen,
            onClose: () => setState(() => _cameraOpen = false),
            mode: CameraMode.photo,
            title: 'Snap to add',
            hint: 'Fill the frame with the item.',
            onCapture: _onPhoto,
          ),
        ),
      ],
    );
  }
}

/// The photo, or the place to take one; "Recognising…" while the phone names it.
class _PhotoBox extends StatelessWidget {
  const _PhotoBox({required this.photo, required this.working, required this.onTap});

  final Uint8List? photo;
  final bool working;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final photo = this.photo;
    final Widget content = photo == null
        ? Padding(
            key: const ValueKey('empty'),
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.16), shape: BoxShape.circle),
                  child: Icon(Icons.photo_camera_rounded, color: c.accent),
                ),
                const SizedBox(height: 10),
                Text('Take a photo', style: t.bodyStrong.copyWith(fontSize: 15)),
                const SizedBox(height: 2),
                Text(
                  'Recognised on this phone. The photo stays with the item, for a claim if the bag goes missing.',
                  textAlign: TextAlign.center,
                  style: t.small.copyWith(color: c.text3),
                ),
              ],
            ),
          )
        : Stack(
            key: ValueKey(photo),
            fit: StackFit.expand,
            children: [
              Image.memory(
                photo,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (context, error, stack) => ColoredBox(
                  color: c.surface3,
                  child: Icon(Icons.image_outlined, color: c.text3, size: 36),
                ),
              ),
              if (working)
                Shimmer(
                  semanticLabel: 'Recognising',
                  child: ColoredBox(color: Colors.white.withValues(alpha: 0.04)),
                ),
            ],
          );

    final box = ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: c.surface2,
        child: AnimatedSwitcher(duration: Motion.medium, child: content),
      ),
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 260),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              container: true,
              button: true,
              label: photo == null ? 'Take a photo of the item' : 'Take another photo',
              onTap: onTap,
              excludeSemantics: true,
              child: Pressable(
                onTap: onTap,
                scale: 0.985,
                borderRadius: BorderRadius.circular(20),
                child: photo == null
                    ? DashedBox(radius: 20, padding: EdgeInsets.zero, color: c.lineStrong, child: box)
                    : DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: c.line),
                        ),
                        child: box,
                      ),
              ),
            ),
            Positioned(
              left: 12,
              bottom: 12,
              child: IgnorePointer(
                child: AnimatedSwitcher(
                  duration: Motion.medium,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(animation),
                      child: child,
                    ),
                  ),
                  child: working ? const _Recognising() : const SizedBox.shrink(),
                ),
              ),
            ),
            // Another photo is a tap away.
            Positioned(
              right: 12,
              bottom: 12,
              child: IgnorePointer(
                child: AnimatedSwitcher(
                  duration: Motion.medium,
                  transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                  child: photo != null && !working
                      ? Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: c.sheet.withValues(alpha: 0.85),
                            shape: BoxShape.circle,
                            border: Border.all(color: c.line),
                          ),
                          child: Icon(Icons.photo_camera_rounded, size: 20, color: c.text),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Recognising extends StatelessWidget {
  const _Recognising();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      liveRegion: true,
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: c.sheet.withValues(alpha: 0.88), borderRadius: BorderRadius.circular(17)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2.2, color: c.accent)),
            const SizedBox(width: 8),
            Text(
              'Recognising…',
              style: TextStyle(fontFamily: uiFont, fontSize: 13, fontWeight: FontWeight.w600, color: c.accentText),
            ),
          ],
        ),
      ),
    );
  }
}

/// A name to pick, filled with the text colour while it is the name chosen.
/// [hint] follows the label a step softer, like the model's confidence.
class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.selected, required this.onTap, this.hint});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = selected ? c.onText : c.textBody;
    return Semantics(
      container: true,
      button: true,
      toggled: selected,
      // A space separates the label and the hint for screen readers.
      label: hint == null ? label : '$label $hint',
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        scale: 0.94,
        borderRadius: BorderRadius.circular(11),
        child: AnimatedContainer(
          duration: Motion.medium,
          curve: Motion.out,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? c.text : c.surface2,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: selected ? c.text : c.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedDefaultTextStyle(
                duration: Motion.medium,
                style: TextStyle(fontFamily: uiFont, fontSize: 13, fontWeight: FontWeight.w600, color: fg, height: 1.2),
                child: Text(label, maxLines: 1),
              ),
              if (hint != null) ...[
                const SizedBox(width: 6),
                AnimatedDefaultTextStyle(
                  duration: Motion.medium,
                  style: TextStyle(
                    fontFamily: uiFont,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: fg.withValues(alpha: 0.7),
                    height: 1.2,
                  ),
                  child: Text(hint!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
