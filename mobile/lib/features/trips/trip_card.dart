import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/time_zones.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../../utils/trip_time.dart';
import 'delete_trip.dart';
import 'trip_actions.dart';

/// The hero tag of a trip's name, shared by its cards and its page, so the
/// name flies from the list into the page's header and back.
Object tripNameHeroTag(String tripId) => 'trip-name-$tripId';

/// The hero tag of a trip's direction badge, on its card and its page.
Object tripBadgeHeroTag(String tripId) => 'trip-badge-$tripId';

/// `1 bag`, `2 bags`.
String countOf(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

/// A trip's name, which flies between its card and its page, its size and
/// weight easing from the one to the other on the way.
class TripNameHero extends StatelessWidget {
  const TripNameHero({super.key, required this.trip, required this.style, this.maxLines = 1});

  final Trip trip;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Hero(
    tag: tripNameHeroTag(trip.id),
    flightShuttleBuilder: _shuttle,
    child: Material(
      type: MaterialType.transparency,
      child: _Name(name: trip.name, style: style, maxLines: maxLines),
    ),
  );

  static Widget _shuttle(
    BuildContext context,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext from,
    BuildContext to,
  ) {
    final fromName = ((from.widget as Hero).child as Material).child! as _Name;
    final toName = ((to.widget as Hero).child as Material).child! as _Name;
    // Pops run the animation backwards, from the page to the card.
    final (card, page) = direction == HeroFlightDirection.push ? (fromName, toName) : (toName, fromName);
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) => Material(
        type: MaterialType.transparency,
        child: Align(
          alignment: Alignment.topLeft,
          child: Text(
            page.name,
            maxLines: page.maxLines,
            overflow: TextOverflow.fade,
            softWrap: page.maxLines > 1,
            style: TextStyle.lerp(card.style, page.style, Motion.out.transform(animation.value)),
          ),
        ),
      ),
    );
  }
}

class _Name extends StatelessWidget {
  const _Name({required this.name, required this.style, required this.maxLines});

  final String name;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Text(name, maxLines: maxLines, overflow: TextOverflow.ellipsis, style: style);
}

/// The tile in a trip's colour with a plane taking off or landing; a quiet
/// check once the trip is over. It flies between the card and the page.
class TripBadge extends StatelessWidget {
  const TripBadge({super.key, required this.trip, this.size = 46, this.past = false});

  final Trip trip;
  final double size;
  final bool past;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final hue = hexColor(trip.color);
    final icon = past
        ? Icons.check_rounded
        : (trip.direction == TripDirection.incoming ? Icons.flight_land_rounded : Icons.flight_takeoff_rounded);
    return Hero(
      tag: tripBadgeHeroTag(trip.id),
      child: AnimatedContainer(
        duration: Motion.medium,
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: past ? c.surface2 : c.tintOver(hue, c.isDark ? 0.16 : 0.2),
          borderRadius: BorderRadius.circular(size * 0.3),
          border: Border.all(color: past ? c.line : hue.withValues(alpha: 0.22)),
        ),
        child: Icon(icon, size: size * 0.48, color: past ? c.text3 : c.hueInk(hue)),
      ),
    );
  }
}

/// A trip in the list: its badge, name, route and date, and how many bags
/// it has. Swipe it for its options; tap it to open it.
class TripCard extends ConsumerWidget {
  const TripCard({
    super.key,
    required this.trip,
    required this.bagCount,
    required this.onDelete,
    required this.onEdit,
    required this.onExport,
    this.past = false,
    this.index = 0,
  });

  final Trip trip;
  final int bagCount;
  final void Function(String id) onDelete;
  final void Function(Trip trip) onEdit;
  final void Function(Trip trip) onExport;

  /// Completed trips are drawn quieter, with a check instead of a plane.
  final bool past;

  /// Position in its list, for the staggered entrance.
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = context.t;
    final fromCode = (trip.fromAirportCode ?? '').toUpperCase();
    final toCode = (trip.toAirportCode ?? '').toUpperCase();
    final hasRoute = fromCode.isNotEmpty && toCode.isNotEmpty;
    final departure = trip.departureAt;
    final dateLabel = departure == null
        ? null
        : formatTripDate(departure, now: ref.watch(clockProvider)(), zone: trip.departureZone, phone: ref.watch(phoneZoneProvider));

    final line = Text.rich(
      TextSpan(
        children: [
          if (hasRoute)
            TextSpan(
              text: '$fromCode → $toCode',
              style: t.mono(size: 13.5, weight: FontWeight.w500, color: past ? c.text2 : c.text),
            ),
          if (hasRoute && dateLabel != null) const TextSpan(text: ' · '),
          if (dateLabel != null) TextSpan(text: dateLabel),
          if (!hasRoute && dateLabel == null) TextSpan(text: trip.description ?? 'No route or date yet'),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: t.small.copyWith(color: c.text2),
    );

    return Rise(
      index: index,
      delay: const Duration(milliseconds: 200),
      child: SwipeActions(
        label: trip.name,
        radius: 18,
        actions: tripActions(trip, onDelete: onDelete, onEdit: onEdit, onExport: onExport, deleteNote: tripDeleteNote(ref, trip.id)),
        child: AppCard(
          radius: 18,
          color: past ? c.surfaceSunken : c.surface,
          padding: const EdgeInsets.all(14),
          onTap: () => context.push(Routes.trip(trip.id)),
          // Read out as one button, as the card is one.
          semanticLabel: [
            trip.name,
            if (hasRoute) '$fromCode to $toCode',
            ?dateLabel,
            if (!hasRoute && dateLabel == null) trip.description ?? 'No route or date yet',
            countOf(bagCount, 'bag'),
          ].join(', '),
          child: ExcludeSemantics(
            child: Row(
              children: [
                TripBadge(trip: trip, past: past),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TripNameHero(
                        trip: trip,
                        style: t.bodyStrong.copyWith(color: past ? c.textBody : c.text, height: 1.3),
                      ),
                      const SizedBox(height: 2),
                      line,
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(countOf(bagCount, 'bag'), style: t.small.copyWith(color: c.text3)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
