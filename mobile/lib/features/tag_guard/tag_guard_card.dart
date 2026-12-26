import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/trips_repository.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import 'checks.dart';
import 'seal.dart';
import 'send.dart';
import 'store.dart';

/// The hero tag shared by [TagGuardCard]'s icon and the tag guard page's header.
Object tagGuardHeroTag(String tripId) => 'tag-guard-$tripId';

/// Way into tag guard from a trip, with where the record stands.
class TagGuardCard extends ConsumerWidget {
  const TagGuardCard({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final luggages = ref.watch(tripLuggagesProvider(tripId));
    final record = ref.watch(guardRecordProvider(tripId));
    final recorded = checkedBags(luggages, record).length;
    final bags = '$recorded bag${recorded == 1 ? '' : 's'}';
    final seal = currentSeal(record);
    final sent = (seal?.sharedAt ?? '').isNotEmpty;
    final behind = changedSinceSent(record);

    final home = seal != null && isHomeSeal(seal);
    final status = home
        ? 'Sealed at home · the desk is next'
        : seal != null
        ? (behind ? 'Checked at the carousel · send it again' : (sent ? 'Sealed and sent · $bags' : 'Sealed, not sent yet'))
        : recorded > 0
        ? '$bags recorded, not sealed'
        : 'Record your checked bags at home, then at the desk';

    return LinkCard(
      icon: Icons.verified_user_outlined,
      title: 'Tag guard',
      status: status,
      warn: seal != null && !home && (!sent || behind),
      heroTag: tagGuardHeroTag(tripId),
      onTap: () => context.push(Routes.guard(tripId)),
    );
  }
}
