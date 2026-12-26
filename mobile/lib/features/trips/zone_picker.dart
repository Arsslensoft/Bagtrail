import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/time_zones.dart';
import '../../ui/ui.dart';

/// `Tokyo · UTC+9`: the zone a flight time is typed in, by its city and
/// its offset at [at], or the phone's time while its zone isn't known.
String zoneLabel(String? zone, DateTime at) {
  final offset = utcOffsetLabel(offsetAt(at, zone));
  return zoneNamed(zone) == null ? "This phone's time · $offset" : '${zoneCity(zone!)} · $offset';
}

/// The time zone a date and time field's time is on the clock of, under
/// the date and time: the city and its offset from UTC at [at], since
/// summer time moves it. A tap opens [showZonePicker]; without [onChanged]
/// it only says which clock the time reads on, as for a delay, which goes
/// by the departure's.
class ZoneButton extends StatelessWidget {
  const ZoneButton({super.key, required this.label, required this.zone, required this.at, this.onChanged, this.phone, this.airport});

  /// The field's label, like `Departure`, which names the button.
  final String label;

  /// The zone shown, by its IANA name; null for the phone's time, while
  /// the phone's zone isn't known.
  final String? zone;

  /// The moment the offset is told at: the field's time, or now.
  final DateTime at;
  final ValueChanged<String>? onChanged;

  /// The phone's zone, offered first in the picker.
  final String? phone;

  /// The airport at this end of the flight, by its code and city, whose
  /// zone the picker offers first when it is named after the same city.
  final ({String code, String city})? airport;

  Future<void> _pick(BuildContext context) async {
    final picked = await showZonePicker(context, current: zone, at: at, phone: phone, airport: airport);
    if (picked != null) onChanged?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final text = zoneLabel(zone, at);
    final onTap = onChanged == null ? null : () => _pick(context);
    final pill = Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: onTap == null ? null : c.surface2,
        borderRadius: BorderRadius.circular(10),
        border: onTap == null ? Border.all(color: c.line) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.public_rounded, size: 15, color: c.text3),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.caption.copyWith(color: c.text2),
            ),
          ),
          if (onTap != null) ...[const SizedBox(width: 2), Icon(Icons.expand_more_rounded, size: 17, color: c.text3)],
        ],
      ),
    );
    return Semantics(
      container: true,
      button: onTap != null,
      label: '$label time zone',
      value: text.replaceAll(' · ', ', '),
      onTap: onTap,
      excludeSemantics: true,
      child: onTap == null ? pill : Pressable(onTap: onTap, scale: 0.97, borderRadius: BorderRadius.circular(10), child: pill),
    );
  }
}

/// Opens the list of time zones, to search by city or region. Resolves to
/// the IANA name of the one picked, or null when closed. The airport's
/// zone, when one is named after its city, and the phone's come first;
/// [current] is ticked.
Future<String?> showZonePicker(
  BuildContext context, {
  required String? current,
  required DateTime at,
  String? phone,
  ({String code, String city})? airport,
}) => showModalBottomSheet<String>(
  context: context,
  useSafeArea: true,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _ZonePicker(current: current, at: at, phone: phone, airport: airport),
);

/// A zone the picker lists, with what it is searched by.
typedef _Zone = ({String name, String city, String region, String offset, String words});

_Zone _zone(String name, DateTime at) {
  final city = zoneCity(name);
  final region = zoneRegion(name);
  final offset = utcOffsetLabel(offsetAt(at, name));
  return (name: name, city: city, region: region, offset: offset, words: '$city $region $name $offset'.replaceAll('_', ' ').toLowerCase());
}

class _ZonePicker extends StatefulWidget {
  const _ZonePicker({required this.current, required this.at, required this.phone, required this.airport});

  final String? current;
  final DateTime at;
  final String? phone;
  final ({String code, String city})? airport;

  @override
  State<_ZonePicker> createState() => _ZonePickerState();
}

class _ZonePickerState extends State<_ZonePicker> {
  late final List<_Zone> _all = [
    for (final name in {...pickableZones(), ?_known(widget.current)}) _zone(name, widget.at),
  ]..sort((a, b) => a.city.toLowerCase().compareTo(b.city.toLowerCase()));

  /// Offered above the list before anything is typed: the airport's zone,
  /// then the phone's, with what each is.
  late final List<({_Zone zone, IconData icon, String why})> _suggested = [
    if (_airportZone() case final zone?) (zone: _zone(zone, widget.at), icon: Icons.local_airport_rounded, why: widget.airport!.code),
    if (_known(widget.phone) case final phone? when phone != _airportZone())
      (zone: _zone(phone, widget.at), icon: Icons.smartphone_rounded, why: 'This phone'),
  ];

  String _query = '';

  static String? _known(String? zone) => zoneNamed(zone) == null ? null : zone;

  /// The zone named after the airport's city, like Asia/Tokyo for Narita's Tokyo.
  String? _airportZone() {
    final city = widget.airport?.city.trim().toLowerCase();
    if (city == null || city.isEmpty) return null;
    for (final name in pickableZones()) {
      if (zoneCity(name).toLowerCase() == city) return name;
    }
    return null;
  }

  List<_Zone> get _matches {
    final words = _query.trim().toLowerCase().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).toList();
    if (words.isEmpty) return _all;
    return [
      for (final zone in _all)
        if (words.every(zone.words.contains)) zone,
    ];
  }

  void _pick(String name) {
    unawaited(HapticFeedback.selectionClick());
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final matches = _matches;
    final suggested = _query.trim().isEmpty ? _suggested : const <({_Zone zone, IconData icon, String why})>[];
    // The suggestions between their two headings, then every match.
    final head = suggested.isEmpty ? 0 : suggested.length + 2;
    Widget item(BuildContext context, int i) {
      if (i >= head) return _row(matches[i - head]);
      if (i == 0) return _heading('Suggested');
      if (i == head - 1) return _heading('All time zones');
      final entry = suggested[i - 1];
      return _row(entry.zone, icon: entry.icon, why: entry.why);
    }

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.85,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
              child: Semantics(header: true, child: Text('Time zone', style: t.section)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
              child: Text("Pick the airport's time zone, so times read as on your ticket.", style: t.small.copyWith(color: c.text2)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SearchField(hint: 'Search cities or regions...', onChanged: (text) => setState(() => _query = text)),
            ),
            Expanded(
              child: matches.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                      child: Text(
                        'No time zone matches “${_query.trim()}”. Try the nearest big city, or the region, like Europe.',
                        style: t.small.copyWith(color: c.text2),
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.only(bottom: 12 + MediaQuery.paddingOf(context).bottom),
                      itemCount: head + matches.length,
                      itemBuilder: item,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 14, 24, 4),
    child: Semantics(
      header: true,
      child: Text(text.toUpperCase(), style: context.t.eyebrow(color: context.c.text3)),
    ),
  );

  Widget _row(_Zone zone, {IconData? icon, String? why}) {
    final c = context.c;
    final t = context.t;
    final selected = zone.name == widget.current;
    final detail = [if (zone.region.isNotEmpty) zone.region, ?why].join(' · ');
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: [zone.city, if (detail.isNotEmpty) detail, zone.offset].join(', '),
      onTap: () => _pick(zone.name),
      excludeSemantics: true,
      child: ListTile(
        key: ValueKey('zone-${zone.name}${why == null ? '' : '-suggested'}'),
        minTileHeight: 56,
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        leading: icon == null ? null : Icon(icon, size: 20, color: c.text2),
        title: Text(zone.city, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(fontSize: 15)),
        subtitle: detail.isEmpty ? null : Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.caption),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              zone.offset,
              style: t.mono(size: 13, weight: FontWeight.w500, color: c.text3),
            ),
            if (selected) ...[const SizedBox(width: 10), Icon(Icons.check_rounded, size: 20, color: c.accentText)],
          ],
        ),
        onTap: () => _pick(zone.name),
      ),
    );
  }
}
