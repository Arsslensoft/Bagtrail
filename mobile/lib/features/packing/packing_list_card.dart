import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/trips_repository.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import 'packing.dart';
import 'store.dart';

/// Shared by [PackingListCard] and the packing page's header, so the icon
/// flies from one to the other.
String packingHeroTag(String tripId) => 'packing-list-$tripId';

/// Way into the trip's packing list, with how much of it is packed
/// (`PackingListCard.tsx`). A small ring fills as the list does.
class PackingListCard extends ConsumerWidget {
  const PackingListCard({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(packingListProvider(tripId)).items;
    final bags = ref.watch(tripLuggagesProvider(tripId));
    final packed = items.isEmpty ? 0 : packingStatus(items, bags).where((s) => s.packed).length;
    final status = items.isEmpty
        ? 'Start from a template or a past trip'
        : packed == items.length
        ? 'All $packed packed'
        : '$packed of ${items.length} packed';
    return LinkCard(
      icon: Icons.checklist_rounded,
      title: 'Packing list',
      status: status,
      heroTag: packingHeroTag(tripId),
      trailing: items.isEmpty ? null : ProgressRing(value: packed / items.length, size: 30, strokeWidth: 3.5),
      onTap: () => context.push(Routes.packing(tripId)),
    );
  }
}
