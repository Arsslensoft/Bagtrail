import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/luggage.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../trips/trip_actions.dart';

/// A bag in its trip's grid: the suitcase in its colour, settling in with a
/// wobble, what is in it, and whether it has a tag yet. Swipe or long-press
/// it for its options; tap it to open it.
///
/// It fills the height it is given, so give it a bounded one, like a row
/// of the grid in an [IntrinsicHeight].
class LuggageCard extends StatelessWidget {
  const LuggageCard({
    super.key,
    required this.luggage,
    required this.onDelete,
    required this.onEdit,
    this.onExport,
    this.declareCount = 0,
    this.index = 0,
  });

  final Luggage luggage;
  final void Function(String id) onDelete;
  final void Function(Luggage luggage) onEdit;
  final void Function(Luggage luggage)? onExport;

  /// Items flagged "Declare" for the trip's destination.
  final int declareCount;

  /// Position in the grid, for the staggered entrance.
  final int index;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final products = luggage.products.length;
    final tagged = luggage.baggageTag != null && luggage.baggageTag!.isNotEmpty;
    final delay = Duration(milliseconds: 380 + index * 55);

    return Rise(
      index: index,
      delay: const Duration(milliseconds: 380),
      child: SwipeActions(
        label: luggage.name,
        layout: SwipeLayout.column,
        actions: luggageActions(luggage, onDelete: onDelete, onEdit: onEdit, onExport: onExport),
        child: AppCard(
          padding: const EdgeInsets.all(14),
          onTap: () => context.push(Routes.luggage(luggage.tripId, luggage.id)),
          // Read out as one button; a finder's messages keep their own chip.
          semanticLabel: [
            luggage.name,
            if (luggage.description case final description? when description.isNotEmpty) description,
            '${luggage.itemCount} ${luggage.itemCount == 1 ? 'item' : 'items'}',
            '$products product${products == 1 ? '' : 's'}',
            if (declareCount > 0) '$declareCount to declare',
            tagged ? 'Tagged' : 'No tag yet',
          ].join(', '),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 160),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              // Fills the height it is given, with the name and counts at the
              // bottom, so the cards in a row of the grid stand level.
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Flies into the bag page's header, which carries the same tag.
                    Hero(
                      tag: 'bag-${luggage.id}',
                      child: BagGlyph(
                        color: hexColor(luggage.color),
                        size: 52,
                        wobble: true,
                        delay: delay + const Duration(milliseconds: 80),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        alignment: WrapAlignment.end,
                        children: [if (declareCount > 0) ExcludeSemantics(child: _DeclareChip(count: declareCount))],
                      ),
                    ),
                  ],
                ),
                ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          luggage.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodyStrong.copyWith(fontSize: 15, height: 1.3),
                        ),
                        if (luggage.description case final description? when description.isNotEmpty)
                          Text(
                            description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.caption.copyWith(color: c.text3, fontSize: 12),
                          ),
                        const SizedBox(height: 3),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${luggage.itemCount}',
                                style: t.mono(size: 14, weight: FontWeight.w500),
                              ),
                              TextSpan(text: ' ${luggage.itemCount == 1 ? 'item' : 'items'} · '),
                              TextSpan(text: '$products product${products == 1 ? '' : 's'}'),
                            ],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.small.copyWith(color: c.text2),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.local_offer_outlined, size: 14, color: tagged ? c.text2 : c.warn),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                tagged ? 'Tagged' : 'No tag yet',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: tagged ? c.text2 : c.warn),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "2 declare", in red.
class _DeclareChip extends StatelessWidget {
  const _DeclareChip({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(color: c.tintOver(c.dangerSolid, 0.13), borderRadius: BorderRadius.circular(7)),
      child: Center(
        widthFactor: 1,
        child: Text(
          '$count declare',
          maxLines: 1,
          softWrap: false,
          style: TextStyle(fontFamily: uiFont, fontSize: 11, fontWeight: FontWeight.w700, color: c.danger, height: 1),
        ),
      ),
    );
  }
}
