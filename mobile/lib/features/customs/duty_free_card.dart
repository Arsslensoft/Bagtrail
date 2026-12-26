import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../ui/ui.dart';
import 'duty_free.dart';

/// `3`, `2.25`, `1,000`: up to two decimals, as the Capacitor app's `Intl.NumberFormat` wrote them.
String _number(double n) => NumberFormat('#,##0.##').format(n);

/// `€430`, or `AED 430` for a currency whose symbol is only letters; whole
/// units, or the currency's own decimals, `€430.40`, with [cents].
String _money(double amount, String currency, {bool cents = false}) {
  if (!RegExp(r'^[A-Za-z]{3}$').hasMatch(currency)) return '${_number(amount)} $currency';
  final code = currency.toUpperCase();
  final digits = cents ? null : 0;
  try {
    final simple = NumberFormat.simpleCurrency(name: code, decimalDigits: digits);
    if (!RegExp(r'^[A-Za-z.]+$').hasMatch(simple.currencySymbol)) return simple.format(amount);
    return NumberFormat.currency(name: code, symbol: '$code ', decimalDigits: digits).format(amount);
  } catch (_) {
    return '${_number(amount)} $currency';
  }
}

/// `€300 of €430`, in whole units unless they would read the same while the
/// amounts differ: `€430.40 of €430.00`, not `€430 of €430` beside "Over".
String _moneyOf(double amount, double limit, String currency) {
  final cents = amount != limit && _money(amount, currency) == _money(limit, currency);
  return '${_money(amount, currency, cents: cents)} of ${_money(limit, currency, cents: cents)}';
}

String _quantity(double amount, String unit) => unit == 'items' ? _number(amount) : '${_number(amount)} $unit';

String _list(List<String> names) => names.join(', ');

/// The duty-free allowance part of the check: whether the traveller
/// is within the limits for alcohol, tobacco and shopping, and by how much.
/// Nothing for a domestic trip.
class DutyFreeCard extends StatelessWidget {
  const DutyFreeCard({super.key, required this.allowance, this.country});

  final AllowanceCheck allowance;

  /// The destination, named where its limits aren't known.
  final String? country;

  String get _title => switch (allowance.status) {
    'exempt' => 'No duty-free limits on this route',
    'unsupported' => 'Duty-free limits not checked',
    'over' => 'Over the duty-free allowance',
    _ => 'Within the duty-free allowance',
  };

  @override
  Widget build(BuildContext context) {
    if (allowance.status == 'domestic') return const SizedBox.shrink();
    final c = context.c;
    final t = context.t;
    final over = allowance.status == 'over';
    final checked = allowance.status == 'within' || over;
    return Semantics(
      container: true,
      label: 'Duty-free allowance',
      explicitChildNodes: true,
      child: AnimatedContainer(
        duration: Motion.medium,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: over ? c.dangerSolid.withValues(alpha: 0.28) : c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(over ? Icons.warning_amber_rounded : Icons.local_bar_outlined, size: 20, color: over ? c.danger : c.text2),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(_title, style: t.bodyStrong.copyWith(color: over ? c.danger : c.text)),
                  ),
                ),
              ],
            ),
            if (allowance.status == 'exempt')
              _Hint(
                "You're travelling within ${allowance.regionName ?? 'one customs area'}, so there are no duty-free quantity or value limits.",
              ),
            if (allowance.status == 'unsupported')
              _Hint("We don't have verified duty-free limits for ${country ?? 'this destination'} yet. Check its customs website."),
            if (checked) ...[
              if (allowance.regionName case final region?) _Hint('Limits for $region, per person.'),
              if (allowance.goods case final goods?) _GoodsRow(goods: goods),
              for (final group in allowance.groups ?? const <AllowanceGroup>[]) _GroupRow(group: group),
              if (allowance.uncovered case final uncovered? when uncovered.isNotEmpty)
                _Hint('No duty-free allowance is listed for: ${_list(uncovered)}. Declare them.'),
              if (allowance.assumptions case final assumptions? when assumptions.isNotEmpty)
                _Hint('Assumes: ${assumptions.map((a) => a.replaceFirst(RegExp(r'\.$'), '')).join('; ')}.'),
            ],
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(text, style: context.t.caption.copyWith(color: context.c.text2)),
  );
}

/// "Over" or "Within", tinted.
class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.over});

  final bool over;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ink = over ? c.danger : c.accentText;
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: over ? c.tintOver(c.dangerSolid, 0.16, on: c.surfaceRaised) : c.tintOver(c.accent, 0.14, on: c.surfaceRaised),
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: Text(
        over ? 'Over' : 'Within',
        style: TextStyle(fontFamily: uiFont, fontSize: 12, fontWeight: FontWeight.w600, color: ink, height: 1),
      ),
    );
  }
}

/// A part of the allowance under a hairline: its title and status, then [children].
class _Row extends StatelessWidget {
  const _Row({required this.title, this.over, required this.children});

  final String title;

  /// Null to leave out the status tag.
  final bool? over;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.only(top: 12),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: context.c.line)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: context.t.smallStrong)),
            if (over != null) ...[const SizedBox(width: 8), _StatusTag(over: over!)],
          ],
        ),
        ...children,
      ],
    ),
  );
}

class _Amount extends StatelessWidget {
  const _Amount(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      text,
      style: context.t.mono(size: 13, weight: FontWeight.w500, color: context.c.text2),
    ),
  );
}

/// How much of an allowance is used; full when its limit is zero.
class _Meter extends StatelessWidget {
  const _Meter({required this.used, required this.over, required this.label});

  final double? used;
  final bool over;
  final String label;

  @override
  Widget build(BuildContext context) {
    final share = used;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ProgressBar(
        value: share == null ? 1 : math.min(share, 1),
        color: over ? context.c.dangerSolid : null,
        semanticLabel: label,
        semanticValue: '${share == null ? 100 : (share * 100).round()}%',
      ),
    );
  }
}

class _GoodsRow extends StatelessWidget {
  const _GoodsRow({required this.goods});

  final GoodsCheck goods;

  @override
  Widget build(BuildContext context) {
    if (goods.status == 'nothing_counted') {
      return _Row(
        title: 'Goods bought on this trip',
        children: [
          _Hint('The limit is ${_money(goods.limit, goods.currency)}. Mark the items you bought abroad, with their price, to check it.'),
        ],
      );
    }
    final over = goods.status == 'over';
    return _Row(
      title: 'Goods bought on this trip',
      over: over,
      children: [
        _Amount(_moneyOf(goods.total, goods.limit, goods.currency)),
        _Meter(used: goods.limit > 0 ? goods.total / goods.limit : null, over: over, label: 'Goods allowance used'),
        if (goods.unpriced.isNotEmpty) _Hint('No price yet, so not counted: ${_list(goods.unpriced)}.'),
        if (goods.unconverted.isNotEmpty) _Hint("Couldn't convert the currency of: ${_list(goods.unconverted)}."),
      ],
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.group});

  final AllowanceGroup group;

  @override
  Widget build(BuildContext context) {
    final over = group.status == 'over';
    final single = group.lines.length == 1 ? group.lines.single : null;
    final items = [for (final line in group.lines) ...line.items];
    return _Row(
      title: group.label,
      over: over,
      children: [
        if (single != null)
          _Amount(
            '${_quantity(single.amount, single.unit)} of ${_quantity(single.limit, single.unit)}'
            '${single.limit == 0 ? ' (no duty-free allowance)' : ''}',
          )
        else
          for (final line in group.lines)
            _Amount('${_quantity(line.amount, line.unit)} ${line.label} · limit ${_quantity(line.limit, line.unit)}'),
        if (group.mixed != true) _Meter(used: group.used, over: over, label: '${group.label} allowance used'),
        if (items.isNotEmpty) _Hint(_list(items)),
        if (group.lines.length > 1 && group.exclusive != true) const _Hint('These share one allowance: the parts add up.'),
        if (group.mixed == true) const _Hint("You can use only one of these allowances, and this mix doesn't fit any single one."),
        if (group.unmeasured case final unmeasured? when unmeasured.isNotEmpty)
          _Hint('Size unknown, so not counted: ${_list(unmeasured)}. Add the bottle size, or the tobacco weight, to the item.'),
      ],
    );
  }
}
