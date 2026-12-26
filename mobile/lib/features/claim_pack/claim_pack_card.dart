import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/time_zones.dart';
import '../../data/trips_repository.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import 'claim.dart';
import 'store.dart';

/// Shared by [ClaimPackCard] and the claim pack page's header, so the icon
/// flies from one to the other.
String claimPackHeroTag(String luggageId) => 'claim-pack-$luggageId';

/// Way into the bag's claim pack, with where it stands.
class ClaimPackCard extends ConsumerWidget {
  const ClaimPackCard({super.key, required this.luggageId});

  final String luggageId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final luggage = ref.watch(luggageProvider(luggageId));
    if (luggage == null) return const SizedBox.shrink();
    final c = context.c;
    final t = context.t;
    final trip = ref.watch(tripProvider(luggage.tripId));
    final record = ref.watch(claimRecordProvider(luggageId));
    final today = localDate(ref.watch(clockProvider)());
    final valued = valueItems(luggage.products).valued.length;
    final total = luggage.products.length;
    final next = claimDeadlines(record, trip, today: today, phone: ref.watch(phoneZoneProvider)).firstWhereOrNull((d) => d.date != null);
    final status = record.status;

    final String line;
    if (status != null) {
      line = [statusLabels[status]!, if (next?.date case final date?) '${next!.title.toLowerCase()} by $date'].join(' · ');
    } else if (total > 0) {
      line = '$valued of $total item${total == 1 ? '' : 's'} valued';
    } else {
      line = 'If this bag goes missing';
    }

    final warn = status != null;
    void open() => context.push(Routes.claim(luggage.tripId, luggage.id));

    final tile = Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(13)),
      child: Icon(Icons.receipt_long_outlined, size: 22, color: c.accent),
    );
    return Semantics(
      container: true,
      button: true,
      enabled: true,
      label: 'Claim pack, $line',
      onTap: open,
      excludeSemantics: true,
      child: Pressable(
        onTap: open,
        scale: 0.985,
        borderRadius: BorderRadius.circular(24),
        child: AnimatedContainer(
          duration: Motion.medium,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: warn ? c.tintOver(c.warnSolid, c.isDark ? 0.06 : 0.08) : c.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: warn ? c.warnSolid.withValues(alpha: 0.4) : c.line),
          ),
          child: Row(
            children: [
              Hero(tag: claimPackHeroTag(luggageId), child: tile),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Claim pack', style: t.bodyStrong),
                    AnimatedSwitcher(
                      duration: Motion.medium,
                      child: Text(
                        line,
                        key: ValueKey(line),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.small.copyWith(color: warn ? c.warn : c.text2),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.arrow_forward_rounded, size: 19, color: c.text2),
            ],
          ),
        ),
      ),
    );
  }
}
