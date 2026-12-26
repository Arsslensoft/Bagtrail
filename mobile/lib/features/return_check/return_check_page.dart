import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/time_zones.dart';
import '../../data/trips_repository.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../../utils/trip_time.dart';
import 'return_check.dart';
import 'return_check_card.dart';
import 'store.dart';

String _list(List<String> names) => names.join(', ');

/// Where a line not packed yet stands.
String _missingDetail(ReturnLine line) =>
    line.packed > 0 ? '${line.packed} of ${line.item.quantity} packed' : 'Went out in ${_list(line.item.bags)}';

/// `CDG → LIS · Mon 2 Nov`, or as much of it as the trip has, dated on
/// the departure airport's clock.
String _route(Trip trip, DateTime now, {String? phone}) {
  final from = trip.fromAirportCode ?? '';
  final to = trip.toAirportCode ?? '';
  final departure = trip.departureAt ?? '';
  return [
    if (from.isNotEmpty && to.isNotEmpty) '$from → $to',
    if (departure.isNotEmpty) formatTripDate(departure, now: now, zone: trip.departureZone, phone: phone),
  ].where((part) => part.isNotEmpty).join(' · ');
}

/// The return check: everything that went out on the outgoing trip, against
/// what is in this return trip's bags, so nothing is left at the hotel
/// (`ReturnCheckPage.tsx`). Items can be ticked by hand or marked as staying
/// behind, and what is new on the way back can be marked as bought there.
class ReturnCheckPage extends ConsumerWidget {
  const ReturnCheckPage({super.key, required this.tripId});

  final String tripId;

  void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.trip(tripId));
    }
  }

  void _mark(WidgetRef ref, String key, ReturnMark? mark) {
    unawaited(mark == null ? HapticFeedback.selectionClick() : HapticFeedback.lightImpact());
    ref.read(returnCheckStoreProvider).setReturnMark(tripId, key, mark);
  }

  void _setBought(WidgetRef ref, String luggageId, String productId, bool bought) =>
      ref.read(tripsRepositoryProvider).updateProduct(luggageId, productId, (p) => p.copyWith(boughtOnTrip: bought ? true : null));

  Future<void> _pick(BuildContext context, WidgetRef ref, List<Trip> candidates, Trip? outbound) async {
    final now = ref.read(clockProvider)();
    final phone = ref.read(phoneZoneProvider);
    final picked = await showAppSheet<String>(
      context,
      (_) => _OutboundPicker(candidates: candidates, selectedId: outbound?.id, now: now, phone: phone),
    );
    if (picked == null) return;
    ref.read(tripsRepositoryProvider).updateTrip(tripId, (t) => t.copyWith(outboundTripId: picked));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(tripProvider(tripId));
    if (trip == null || trip.direction != TripDirection.incoming) {
      return AppPage(
        onBack: () => _back(context),
        children: [
          const SizedBox(height: 16),
          Notice(
            message: trip != null ? 'The return check runs on a return trip.' : 'Trip not found.',
            tone: NoticeTone.error,
            actionLabel: 'Go back',
            onAction: () => _back(context),
          ),
        ],
      );
    }

    final c = context.c;
    final t = context.t;
    final trips = ref.watch(tripsProvider);
    final luggages = ref.watch(luggagesProvider);
    final marks = ref.watch(returnMarksProvider(tripId));

    final outbound = outboundFor(trip, trips);
    final candidates = outboundCandidates(trip, trips);
    final backBags = luggages.where((l) => l.tripId == tripId).toList();
    final check = outbound == null ? null : compareTrips(luggages.where((l) => l.tripId == outbound.id).toList(), backBags, marks);
    final lines = check?.lines ?? const <ReturnLine>[];
    final missing = lines.where((l) => l.status == ReturnStatus.missing).toList();
    final leaving = lines.where((l) => l.status == ReturnStatus.leaving).toList();
    final packed = lines.where((l) => l.status == ReturnStatus.packed || l.status == ReturnStatus.ticked).toList();
    final scanTarget = ([...backBags]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt))).firstOrNull;
    final canPick = candidates.length > (outbound != null ? 1 : 0);

    final intro = outbound != null
        ? Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Everything that went out on '),
                TextSpan(
                  text: outbound.name,
                  style: TextStyle(fontWeight: FontWeight.w600, color: c.text),
                ),
                const TextSpan(text: ", against what is in this trip's bags. Scan items into the bags as you pack, or tick them off here."),
              ],
            ),
            style: t.small.copyWith(color: c.text2),
          )
        : Text(
            candidates.isNotEmpty
                ? 'Pick the trip you flew out on to see what went with you.'
                : 'There is no outgoing trip to compare with. Add the trip you flew out on, with what was in its bags.',
            style: t.small.copyWith(color: c.text2),
          );

    return AppPage(
      onBack: () => _back(context),
      glow: hexColor(trip.color),
      dock: scanTarget == null
          ? null
          : Dock(
              children: [
                Expanded(
                  child: AppButton(
                    label: 'Scan items',
                    icon: Icons.qr_code_scanner_rounded,
                    large: true,
                    expand: true,
                    onPressed: () => context.push(Routes.scan(tripId, scanTarget.id)),
                  ),
                ),
              ],
            ),
      children: [
        ToolHeader(icon: Icons.fact_check_outlined, title: 'Return check', subtitle: trip.name, heroTag: returnCheckHeroTag(tripId)),
        const SizedBox(height: 16),
        Rise(
          index: 2,
          child: Row(
            children: [
              Expanded(child: intro),
              if (canPick) ...[
                const SizedBox(width: 8),
                AppButton.secondary(
                  label: outbound != null ? 'Change' : 'Pick trip',
                  icon: Icons.swap_horiz_rounded,
                  onPressed: () => _pick(context, ref, candidates, outbound),
                ),
              ],
            ],
          ),
        ),
        if (outbound == null)
          const Rise(
            index: 3,
            child: Padding(padding: EdgeInsets.only(top: 28), child: Illustration(Ill.returnCheck, height: 210)),
          ),
        if (outbound != null && lines.isEmpty)
          Rise(
            index: 3,
            child: EmptyState(
              scene: Ill.returnCheck,
              title: 'Nothing to check',
              body: 'No items were packed in the bags of ${outbound.name}.',
            ),
          ),
        if (lines.isNotEmpty) ...[
          const SizedBox(height: 20),
          Rise(
            index: 3,
            child: _Summary(done: lines.length - missing.length, total: lines.length, missing: missing.length),
          ),
        ],
        const SizedBox(height: 12),
        if (missing.isNotEmpty)
          _Section(
            index: 4,
            title: 'Not packed yet',
            children: [
              for (final line in missing)
                _Row(
                  key: ValueKey(line.item.key),
                  glyph: _Glyph.missing,
                  name: line.item.name,
                  quantity: line.item.quantity,
                  detail: _missingDetail(line),
                  trailing: [
                    _TextAction(
                      label: 'Leaving it',
                      semanticLabel: 'Leaving ${line.item.name} behind',
                      onTap: () => _mark(ref, line.item.key, ReturnMark.leaving),
                    ),
                    CircleButton(
                      icon: Icons.check_rounded,
                      label: 'Packed ${line.item.name}',
                      color: c.success,
                      onPressed: () => _mark(ref, line.item.key, ReturnMark.ticked),
                    ),
                  ],
                ),
            ],
          ),
        if (leaving.isNotEmpty)
          _Section(
            index: 5,
            title: 'Staying behind',
            hint: 'Used up, given away or left on purpose.',
            children: [
              for (final line in leaving)
                _Row(
                  key: ValueKey(line.item.key),
                  glyph: _Glyph.leaving,
                  name: line.item.name,
                  quantity: line.item.quantity,
                  detail: 'Went out in ${_list(line.item.bags)}',
                  trailing: [
                    CircleButton(
                      icon: Icons.undo_rounded,
                      label: 'Undo leaving ${line.item.name} behind',
                      flat: true,
                      color: c.text2,
                      onPressed: () => _mark(ref, line.item.key, null),
                    ),
                  ],
                ),
            ],
          ),
        if (packed.isNotEmpty)
          _Section(
            index: 6,
            title: 'Packed',
            children: [
              for (final line in packed)
                if (line.status == ReturnStatus.packed)
                  _Row(
                    key: ValueKey(line.item.key),
                    glyph: _Glyph.packed,
                    name: line.item.name,
                    quantity: line.item.quantity,
                    detail: 'In ${_list(line.packedIn)}',
                  )
                else
                  _Row(
                    key: ValueKey(line.item.key),
                    glyph: _Glyph.packed,
                    name: line.item.name,
                    quantity: line.item.quantity,
                    detail: 'Ticked off by hand',
                    trailing: [
                      CircleButton(
                        icon: Icons.undo_rounded,
                        label: 'Untick ${line.item.name}',
                        flat: true,
                        color: c.text2,
                        onPressed: () => _mark(ref, line.item.key, null),
                      ),
                    ],
                  ),
            ],
          ),
        if (check != null && check.extra.isNotEmpty)
          _Section(
            index: 7,
            title: 'New on the way back',
            hint: 'Things you buy abroad count towards the duty-free limits in the customs check.',
            children: [
              for (final (:luggage, :product) in check.extra)
                _Row(
                  key: ValueKey(product.id),
                  glyph: _Glyph.extra,
                  name: product.name,
                  quantity: product.quantity,
                  detail: 'In ${luggage.name}',
                  trailing: [
                    ToggleChip(
                      selected: product.boughtOnTrip ?? false,
                      label: 'Bought here',
                      icon: Icons.shopping_bag_outlined,
                      semanticLabel: '${product.name} bought on this trip',
                      onTap: () => _setBought(ref, luggage.id, product.id, !(product.boughtOnTrip ?? false)),
                    ),
                  ],
                ),
            ],
          ),
      ],
    );
  }
}

/// How much of the way out is accounted for: a ring, the count, and how
/// many are not packed yet. Accounting for the last one sets off confetti.
class _Summary extends StatefulWidget {
  const _Summary({required this.done, required this.total, required this.missing});

  final int done;
  final int total;
  final int missing;

  @override
  State<_Summary> createState() => _SummaryState();
}

class _SummaryState extends State<_Summary> {
  final _ring = GlobalKey();

  @override
  void didUpdateWidget(_Summary old) {
    super.didUpdateWidget(old);
    if (widget.missing == 0 && old.missing > 0 && widget.done > old.done) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final box = _ring.currentContext?.findRenderObject() as RenderBox?;
        celebrate(context, origin: box?.localToGlobal(box.size.center(Offset.zero)));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final done = widget.done;
    final total = widget.total;
    final missing = widget.missing;
    final complete = missing == 0;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          ProgressRing(
            key: _ring,
            value: total == 0 ? 0 : done / total,
            size: 64,
            color: complete ? null : c.warnSolid,
            semanticLabel: 'Items accounted for',
            semanticValue: '$done of $total',
            child: AnimatedSwitcher(
              duration: Motion.medium,
              switchInCurve: Motion.pop,
              transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
              child: complete
                  ? AnimatedCheck(key: const ValueKey('done'), checked: true, size: 28, color: c.success, strokeWidth: 3.4)
                  : Icon(Icons.luggage_outlined, key: const ValueKey('bag'), size: 24, color: c.text2),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$done/$total', style: t.mono(size: 26).copyWith(letterSpacing: -0.5, height: 1.15)),
                const SizedBox(height: 2),
                AnimatedSwitcher(
                  duration: Motion.medium,
                  child: Text(
                    complete ? 'Nothing left behind' : '$missing not packed yet',
                    key: ValueKey(complete),
                    style: t.small.copyWith(color: complete ? c.success : c.warn, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A group of lines, like "Not packed yet", in a card.
class _Section extends StatelessWidget {
  const _Section({required this.index, required this.title, required this.children, this.hint});

  final int index;
  final String title;
  final String? hint;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Rise(
        index: index,
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: title,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 6),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: c.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(header: true, child: Text(title, style: t.section)),
                if (hint != null) ...[
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(hint!, style: t.caption.copyWith(color: c.text2)),
                  ),
                ],
                const SizedBox(height: 6),
                for (final (i, child) in children.indexed)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: i == 0 ? null : Border(top: BorderSide(color: c.line)),
                    ),
                    child: child,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What the small mark at the start of a line shows.
enum _Glyph { missing, leaving, packed, extra }

/// One item: a mark for where it stands, its name and quantity, a line on
/// where it is, and what can be done with it.
class _Row extends StatelessWidget {
  const _Row({super.key, required this.glyph, required this.name, required this.quantity, required this.detail, this.trailing = const []});

  final _Glyph glyph;
  final String name;
  final int quantity;
  final String detail;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final mark = switch (glyph) {
      _Glyph.missing => Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: c.warnSolid, width: 1.6),
        ),
      ),
      _Glyph.leaving => Icon(Icons.remove_circle_outline_rounded, size: 22, color: c.text3),
      _Glyph.packed => Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(shape: BoxShape.circle, color: c.success.withValues(alpha: 0.16)),
        child: AnimatedCheck(checked: true, size: 22, color: c.success, strokeWidth: 2.2),
      ),
      _Glyph.extra => Icon(Icons.add_circle_outline_rounded, size: 22, color: c.info),
    };
    return Rise(
      offset: 8,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Row(
          children: [
            ExcludeSemantics(child: mark),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: name),
                          if (quantity > 1)
                            TextSpan(
                              text: ' ×$quantity',
                              style: TextStyle(color: c.text3),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.body.copyWith(fontSize: 15, height: 1.3),
                    ),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.caption.copyWith(color: c.text3),
                    ),
                  ],
                ),
              ),
            ),
            for (final (i, action) in trailing.indexed) ...[if (i > 0) const SizedBox(width: 4) else const SizedBox(width: 6), action],
          ],
        ),
      ),
    );
  }
}

/// A short action in the accent, like "Leaving it", read out as [semanticLabel].
class _TextAction extends StatelessWidget {
  const _TextAction({required this.label, required this.semanticLabel, required this.onTap});

  final String label;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: semanticLabel,
    onTap: onTap,
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      scale: 0.94,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: TextStyle(fontFamily: uiFont, fontSize: 14, fontWeight: FontWeight.w600, color: context.c.accentText),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The outgoing trips a return trip could be checked against; pops with
/// the id of the one picked.
class _OutboundPicker extends StatelessWidget {
  const _OutboundPicker({required this.candidates, required this.selectedId, required this.now, required this.phone});

  final List<Trip> candidates;
  final String? selectedId;
  final DateTime now;
  final String? phone;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return AppSheet(
      title: 'Which trip did you fly out on?',
      icon: Icons.flight_land_rounded,
      children: [
        for (final trip in candidates)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Builder(
              builder: (context) {
                final selected = trip.id == selectedId;
                final route = _route(trip, now, phone: phone);
                final hue = hexColor(trip.color);
                void pick() => Navigator.pop(context, trip.id);
                return Semantics(
                  container: true,
                  button: true,
                  toggled: selected,
                  label: route.isEmpty ? trip.name : '${trip.name}, $route',
                  onTap: pick,
                  excludeSemantics: true,
                  child: Pressable(
                    onTap: pick,
                    scale: 0.98,
                    borderRadius: BorderRadius.circular(18),
                    child: AnimatedContainer(
                      duration: Motion.medium,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: selected ? c.tintOver(hue, 0.12) : c.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: selected ? hue.withValues(alpha: 0.5) : c.line),
                      ),
                      child: Row(
                        children: [
                          BagGlyph(color: hue, size: 34),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(trip.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(fontSize: 15)),
                                if (route.isNotEmpty)
                                  Text(
                                    route,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.mono(size: 12, weight: FontWeight.w500, color: c.text3),
                                  ),
                              ],
                            ),
                          ),
                          if (selected) Icon(Icons.check_rounded, color: c.accentText),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
