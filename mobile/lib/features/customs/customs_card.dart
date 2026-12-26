import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/trips_repository.dart';
import '../../ui/ui.dart';
import 'customs_flow.dart';
import 'customs_sheet.dart';

/// The trip page's way into the customs check, with a slowly orbiting rim:
/// where the trip arrives, the customs tags on its items, and the button
/// that runs the check, or reviews the one already run while the bags are
/// as they were.
class CustomsCard extends ConsumerStatefulWidget {
  const CustomsCard({super.key, required this.tripId, this.autoOpen = false});

  final String tripId;

  /// Opens the check as soon as the card shows, as the customs reminder asks.
  final bool autoOpen;

  @override
  ConsumerState<CustomsCard> createState() => _CustomsCardState();
}

class _CustomsCardState extends ConsumerState<CustomsCard> {
  CustomsCheck? _check;

  CustomsCheck get _runner =>
      _check ??= CustomsCheck(Navigator.of(context), ProviderScope.containerOf(context, listen: false), widget.tripId);

  @override
  void initState() {
    super.initState();
    if (widget.autoOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(tripLuggagesProvider(widget.tripId)).isNotEmpty) unawaited(_runner.analyze());
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final tripId = widget.tripId;
    if (ref.watch(tripProvider(tripId)) == null) return const SizedBox.shrink();
    final bags = ref.watch(tripLuggagesProvider(tripId));
    final destination = ref.watch(customsDestinationProvider(tripId));
    final summary = ref.watch(customsTagSummaryProvider(tripId));
    final cached = ref.watch(cachedCustomsAnalysisProvider(tripId));
    final analyzing = ref.watch(customsFlowProvider(tripId).select((flow) => flow.analyzing));
    final actions = cached?.recommendations.length ?? 0;
    final label = bags.isEmpty
        ? 'Add a bag to check customs'
        : cached != null
        ? 'Review $actions action${actions != 1 ? 's' : ''}'
        : 'Run customs check';

    return OrbitBorder(
      active: bags.isNotEmpty,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconTile(icon: Icons.auto_awesome_rounded, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Customs check', style: t.bodyStrong),
                    SlideSwitcher(
                      child: Text(
                        destination.arriving,
                        key: ValueKey(destination.arriving),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.small,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.out,
            alignment: Alignment.topCenter,
            child: summary.isEmpty
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final (i, entry) in summary.take(4).indexed)
                          Rise(
                            key: ValueKey(entry.tag.id),
                            index: i,
                            offset: 6,
                            child: CustomsChip(label: entry.tag.label, color: _tone(entry.tag.color.name), count: entry.count),
                          ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 14),
          _RunButton(
            label: label,
            busy: analyzing,
            onPressed: bags.isEmpty || analyzing
                ? null
                : () {
                    unawaited(HapticFeedback.lightImpact());
                    unawaited(_runner.analyze());
                  },
          ),
        ],
      ),
    );
  }
}

/// The tone [CustomsChip] takes: the tag's colour, `neutral` being the Capacitor app's `default`.
String _tone(String color) => color == 'neutral' ? 'default' : color;

/// The card's full-width button, with an arrow that nudges forward.
class _RunButton extends StatelessWidget {
  const _RunButton({required this.label, required this.onPressed, required this.busy});

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final enabled = onPressed != null;
    final ink = enabled ? c.text : c.textMuted;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: Pressable(
        onTap: onPressed,
        haptic: false,
        scale: 0.98,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: Motion.medium,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: c.surface2,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.line),
          ),
          child: Row(
            children: [
              Expanded(
                child: SlideSwitcher(
                  child: Text(
                    label,
                    key: ValueKey(label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: uiFont, fontSize: 15, fontWeight: FontWeight.w600, color: ink),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedSwitcher(
                duration: Motion.fast,
                child: busy
                    ? SizedBox.square(
                        key: const ValueKey('busy'),
                        dimension: 17,
                        child: CircularProgressIndicator(strokeWidth: 2, color: c.text2),
                      )
                    : Icon(Icons.arrow_forward_rounded, key: const ValueKey('go'), size: 19, color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Runs a trip's customs check: shows a stored result, or runs the check in
/// [CustomsSheet]. It holds the navigator and the container rather than a
/// widget's context, so the sheet's buttons keep working however the page
/// rebuilds.
class CustomsCheck {
  CustomsCheck(this._navigator, this._container, this.tripId);

  final NavigatorState _navigator;
  final ProviderContainer _container;
  final String tripId;
  Route<void>? _sheet;

  /// Runs the check, or opens the stored result; [forceRefresh] runs it again.
  Future<void> analyze({bool forceRefresh = false}) async {
    final running = _container.read(customsFlowProvider(tripId).notifier).run(forceRefresh: forceRefresh);
    _openSheet();
    try {
      await running;
    } catch (err) {
      debugPrint('The customs check failed: $err');
      _closeSheet();
      if (_navigator.mounted) showAppSnack(_navigator.context, 'Failed to analyze customs actions');
    }
  }

  void _openSheet() {
    if (_sheet?.isActive ?? false) return;
    final sheet = MaterialPageRoute<void>(
      builder: (_) => CustomsSheet(tripId: tripId, onRerun: () => unawaited(analyze(forceRefresh: true))),
    );
    _sheet = sheet;
    unawaited(_navigator.push(sheet));
  }

  void _closeSheet() {
    final sheet = _sheet;
    if (sheet != null && sheet.isActive && _navigator.mounted) {
      if (sheet.isCurrent) {
        _navigator.pop();
      } else {
        _navigator.removeRoute(sheet);
      }
    }
    _sheet = null;
  }
}
