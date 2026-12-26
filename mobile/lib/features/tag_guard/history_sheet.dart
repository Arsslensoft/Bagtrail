import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/time.dart';
import '../../ui/ui.dart';
import 'events.dart';
import 'models.dart';
import 'seal.dart';
import 'sign.dart';
import 'store.dart';

/// What each kind of change is called in the history (`WHAT`).
const _what = {
  'bags': 'Picked bags',
  'desk': 'Desk or location',
  'details': 'Changed details',
  'photo-added': 'Photo added',
  'photo-removed': 'Photo removed',
  'video-added': 'Video added',
  'video-removed': 'Video removed',
  'sealed': 'Sealed',
  'unsealed': 'Unsealed',
  'signed': 'Signed',
  'shared': 'Sent',
  'arrival': 'Carousel check',
  'arrival-sealed': 'Carousel checks sealed',
  'arrival-photo-added': 'Photo after the airport',
  'cctv-requested': 'CCTV request',
};

/// Each kind of change's icon on the timeline.
IconData _icon(String type) => switch (type) {
  'bags' => Icons.luggage_outlined,
  'desk' => Icons.location_on_outlined,
  'details' => Icons.edit_note_rounded,
  'photo-added' || 'photo-removed' => Icons.photo_camera_outlined,
  'video-added' || 'video-removed' => Icons.videocam_outlined,
  'sealed' || 'arrival-sealed' => Icons.lock_outline_rounded,
  'unsealed' => Icons.lock_open_rounded,
  'signed' => Icons.verified_outlined,
  'shared' => Icons.send_rounded,
  'arrival' => Icons.qr_code_scanner_rounded,
  'arrival-photo-added' => Icons.photo_camera_outlined,
  'cctv-requested' => Icons.videocam_outlined,
  _ => Icons.history_rounded,
};

/// `13 Oct, 08:12:03` in the phone's locale and time zone.
String _when(String iso) {
  final time = parseIso(iso)?.toLocal();
  if (time == null) return iso;
  return '${DateFormat.MMMd().format(time)}, ${DateFormat('HH:mm:ss').format(time)}';
}

/// Every seal and every change, so the traveller sees what the record will
/// show anyone else: the seals, newest first, then the event chain as a
/// timeline, checked link by link.
class HistorySheet extends ConsumerWidget {
  const HistorySheet({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final record = ref.watch(guardRecordProvider(tripId));
    final chain = verifyChain(record.events);
    final c = context.c;
    final t = context.t;
    return AppSheet(
      title: 'History',
      subtitle: 'Nothing is ever taken out: every seal and change stays, linked to the one before.',
      icon: Icons.history_rounded,
      children: [
        Semantics(header: true, child: Text('Seals', style: t.section)),
        const SizedBox(height: 10),
        if (record.seals.isEmpty)
          Text('Not sealed yet.', style: t.small.copyWith(color: c.text3))
        else
          for (final seal in record.seals.reversed) ...[_SealRow(seal: seal), const SizedBox(height: 8)],
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: Semantics(header: true, child: Text('Changes', style: t.section)),
            ),
            if (record.events.isNotEmpty)
              Pill(
                label: chain.ok ? 'Chain intact' : 'Broken at ${chain.brokenAt}',
                icon: chain.ok ? Icons.link_rounded : Icons.link_off_rounded,
                color: chain.ok ? c.success : c.danger,
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (record.events.isEmpty)
          Text('No changes yet.', style: t.small.copyWith(color: c.text3))
        else
          _Timeline(events: record.events, brokenAt: chain.brokenAt),
      ],
    );
  }
}

class _SealRow extends StatelessWidget {
  const _SealRow({required this.seal});

  final Seal seal;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final current = seal.supersededAt == null;
    final signed = isSigned(seal) ? ' · signed' : ' · not signed';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: current ? c.tintOver(c.success, 0.06) : c.surface2,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: current ? c.success.withValues(alpha: 0.3) : c.line),
      ),
      child: Row(
        children: [
          Icon(current ? Icons.lock_outline_rounded : Icons.lock_open_rounded, size: 22, color: current ? c.success : c.text3),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Version ${seal.version}${isHomeSeal(seal) ? ' · at home' : ''}', style: t.bodyStrong)),
                    Pill(label: current ? 'Current' : 'Replaced', color: current ? c.success : c.text3),
                  ],
                ),
                const SizedBox(height: 2),
                Text('Sealed ${_when(seal.sealedAt)}$signed', style: t.caption.copyWith(color: c.text2)),
                const SizedBox(height: 4),
                Text(
                  shortFingerprint(seal.sha256),
                  style: t.mono(size: 13, weight: FontWeight.w500, color: c.text),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The event chain, newest first: each change a dot on a line, the line
/// unbroken while every link holds, and red from the first that doesn't.
class _Timeline extends StatelessWidget {
  const _Timeline({required this.events, required this.brokenAt});

  final List<GuardEvent> events;
  final int? brokenAt;

  @override
  Widget build(BuildContext context) {
    final newestFirst = events.reversed.toList();
    return Column(
      children: [
        for (final (i, event) in newestFirst.indexed)
          _EventRow(event: event, first: i == 0, last: i == newestFirst.length - 1, broken: brokenAt != null && event.seq >= brokenAt!),
      ],
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event, required this.first, required this.last, required this.broken});

  final GuardEvent event;
  final bool first;
  final bool last;

  /// At or after the first link that doesn't hold.
  final bool broken;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final tone = broken ? c.danger : c.accent;
    final label = switch (event.data['for']) {
      'desk' when event.type == 'unsealed' => 'On to the desk',
      'later' when event.type == 'unsealed' => 'Opened for a later photo',
      _ => _what[event.type] ?? event.type,
    };
    final seq = event.seq.toInt();
    final hash = event.hash.length > 8 ? event.hash.substring(0, 8) : event.hash;
    return Semantics(
      container: true,
      label: '$seq. $label, ${_when(event.at)}',
      excludeSemantics: true,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '$seq',
                textAlign: TextAlign.right,
                style: t.mono(size: 12, weight: FontWeight.w500, color: c.text3),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 30,
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  Positioned(
                    top: first ? 15 : 0,
                    bottom: last ? null : 0,
                    height: last ? 15 : null,
                    child: Container(width: 2, color: tone.withValues(alpha: broken ? 0.5 : 0.28)),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: c.tintOver(tone, 0.16),
                        shape: BoxShape.circle,
                        border: Border.all(color: tone.withValues(alpha: 0.4)),
                      ),
                      child: Icon(_icon(event.type), size: 15, color: tone),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 3, bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: t.smallStrong),
                    Text(_when(event.at), style: t.caption.copyWith(color: c.text3, fontSize: 12)),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                hash,
                style: t.mono(size: 11, weight: FontWeight.w500, color: c.text3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
