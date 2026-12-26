import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/ui.dart';
import '../../utils/share_file.dart';
import 'tag_art.dart';
import 'tag_output.dart';

/// The printable tag, with ways to get it onto paper: printed at its real
/// size, or saved as an image to print elsewhere.
class FoundTagQrSheet extends ConsumerStatefulWidget {
  const FoundTagQrSheet({super.key, required this.code, required this.bagName});

  /// What the QR code holds ([foundTagCode]).
  final String code;
  final String bagName;

  @override
  ConsumerState<FoundTagQrSheet> createState() => _FoundTagQrSheetState();
}

class _FoundTagQrSheetState extends ConsumerState<FoundTagQrSheet> {
  final _saveButton = GlobalKey();
  bool _saving = false;
  bool _printing = false;
  String? _error;

  Future<void> _print() async {
    setState(() {
      _printing = true;
      _error = null;
    });
    try {
      await ref.read(tagPrinterProvider).printTag(widget.code);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't print the tag.");
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _save() async {
    final origin = _saveButton.currentContext == null ? null : shareOrigin(_saveButton.currentContext!);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await shareTagImage(ref.read(fileSharerProvider), widget.code, widget.bagName, origin: origin);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't save the tag.");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return AppSheet(
      title: 'If found tag',
      subtitle: 'Print it, cut it out and put it in the luggage tag holder or inside the lid',
      icon: Icons.qr_code_2_rounded,
      actions: [AppButton.secondary(label: 'Done', large: true, expand: true, onPressed: () => Navigator.pop(context))],
      children: [
        _Stage(code: widget.code),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.out,
          child: _error == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Notice(message: _error!, tone: NoticeTone.error, onClose: () => setState(() => _error = null)),
                ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: _OutputTile(icon: Icons.print_outlined, label: 'Print', busy: _printing, onTap: _printing ? null : _print),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _OutputTile(
                key: _saveButton,
                icon: Icons.ios_share_rounded,
                label: _saving ? 'Saving…' : 'Save image',
                busy: _saving,
                onTap: _saving ? null : _save,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          "Scan it with your phone's camera to see what a finder sees.",
          textAlign: TextAlign.center,
          style: t.small.copyWith(color: c.text3),
        ),
      ],
    );
  }
}

/// The tag hung on a soft spotlight, swinging into place as the sheet opens.
class _Stage extends StatelessWidget {
  const _Stage({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 28),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: RadialGradient(
          center: const Alignment(0, -0.35),
          radius: 0.9,
          colors: [
            c.accent.withValues(alpha: c.isDark ? 0.22 : 0.14),
            c.surface2.withValues(alpha: 0),
          ],
        ),
        border: Border.all(color: c.line),
      ),
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 1, end: 0),
          duration: Motion.reduced(context) ? Duration.zero : const Duration(milliseconds: 1100),
          curve: Curves.elasticOut,
          builder: (context, swing, child) =>
              Transform.rotate(angle: swing * -6 * math.pi / 180, alignment: Alignment.topCenter, child: child),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: c.shadow.withValues(alpha: c.isDark ? 0.5 : 0.18),
                  blurRadius: 32,
                  spreadRadius: -8,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            child: TagArt(code: code, width: 220),
          ),
        ),
      ),
    );
  }
}

/// A square button with its icon over its label, one of the two ways out.
class _OutputTile extends StatelessWidget {
  const _OutputTile({super.key, required this.icon, required this.label, required this.onTap, this.busy = false});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ink = onTap == null && !busy ? c.textMuted : c.text;
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.95,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: Motion.medium,
          constraints: const BoxConstraints(minHeight: 78),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.lineStrong),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 24,
                child: AnimatedSwitcher(
                  duration: Motion.fast,
                  transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                  child: busy
                      ? Padding(
                          key: const ValueKey('busy'),
                          padding: const EdgeInsets.all(2),
                          child: CircularProgressIndicator(strokeWidth: 2.2, color: ink),
                        )
                      : Icon(icon, key: ValueKey(icon), size: 22, color: ink),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: uiFont, fontSize: 13, fontWeight: FontWeight.w600, color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
