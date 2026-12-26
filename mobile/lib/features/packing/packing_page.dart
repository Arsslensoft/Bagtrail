import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/time_zones.dart';
import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../return_check/return_check.dart';
import 'item_sheet.dart';
import 'packing.dart';
import 'packing_list_card.dart';
import 'store.dart';
import 'suggest.dart';
import 'suggest_sheet.dart';
import 'template_sheet.dart';
import 'templates.dart';
import 'types.dart';

/// Nights a suggested list plans for when the trip doesn't say.
const _defaultNights = 7;

String _plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

/// The line under an item: which bags hold it, or why it is on the list.
String _detailFor(PackingItem item, ItemStatus status) {
  final bags = status.bags.join(', ');
  if (status.inBags >= item.quantity) return 'In $bags';
  if (status.inBags > 0) return '${status.inBags} of ${item.quantity} in $bags';
  if (item.ticked ?? false) return 'Ticked off';
  return item.reason ?? '';
}

typedef _Row = ({PackingItem item, ItemStatus status});

/// The list's items with their status, by section in the order sections
/// are shown, leaving out the empty ones.
List<({PackingCategory category, List<_Row> rows})> _sections(List<PackingItem> items, List<ItemStatus> statuses) => [
  for (final category in packingCategories)
    (
      category: category,
      rows: [
        for (final (i, item) in items.indexed)
          if (item.category == category) (item: item, status: statuses[i]),
      ],
    ),
].where((section) => section.rows.isNotEmpty).toList();

/// The trip's packing list: items by section, ticked off by hand or as
/// they go into the trip's bags, from templates, past trips or a list
/// suggested for the trip.
class PackingPage extends ConsumerStatefulWidget {
  const PackingPage({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<PackingPage> createState() => _PackingPageState();
}

class _PackingPageState extends ConsumerState<PackingPage> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();

  String get _tripId => widget.tripId;
  PackingStore get _store => ref.read(packingStoreProvider);

  /// Puts the list back as it was in [before]. The store and the trip are
  /// read now, since Undo stays on screen after the page is left, when ref
  /// can no longer be read.
  VoidCallback _restore(List<PackingItem> before) {
    final store = _store;
    final tripId = _tripId;
    return () => store.setPackingItems(tripId, before);
  }

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.trip(_tripId));
    }
  }

  void _snack(String message, {VoidCallback? undo}) {
    if (!mounted) return;
    if (undo != null) {
      showUndoSnack(context, message, onUndo: undo);
    } else {
      showAppSnack(context, message);
    }
  }

  /// Adds items, offering to undo when more than one came in at once.
  void _addItems(List<NewPackingItem> items, {String? from}) {
    final before = _store.getPackingList(_tripId).items;
    final (list: _, :added) = _store.addPackingItems(_tripId, items);
    if (added > 0) unawaited(HapticFeedback.lightImpact());
    if (items.length == 1 && from == null) {
      if (added == 0) _snack('${items[0].name.trim()} is already on the list');
      return;
    }
    _snack(
      added == 0 ? 'Everything is already on the list' : 'Added ${_plural(added, 'item')}${from != null ? ' from $from' : ''}',
      undo: added > 0 ? _restore(before) : null,
    );
  }

  void _addTyped() {
    final parsed = parseItemInput(_input.text);
    if (parsed == null) return;
    _addItems([NewPackingItem(name: parsed.name, quantity: parsed.quantity, category: guessCategory(parsed.name))]);
    _input.clear();
    // Ready for the next one, as a form keeps its field.
    _inputFocus.requestFocus();
  }

  Future<void> _openTemplates() async {
    final template = await showTemplateSheet(context, tripId: _tripId);
    if (template != null && mounted) _addItems(template.items, from: template.name);
  }

  Future<void> _openSuggest(Trip trip, List<Trip> trips, List<PackingItem> items) async {
    final back = returnTripFor(trip, trips);
    final defaultNights =
        nightsBetween(
          trip.departureAt,
          back?.departureAt,
          fromZone: trip.departureZone,
          toZone: back?.departureZone,
          phone: ref.read(phoneZoneProvider),
        ) ??
        _defaultNights;
    final picked = await showSuggestSheet(context, trip: trip, defaultNights: defaultNights, listed: [for (final item in items) item.name]);
    if (picked != null && picked.isNotEmpty && mounted) _addItems(picked, from: 'the suggested list');
  }

  Future<void> _saveAsTemplate(Trip trip, List<PackingItem> items) async {
    final name = await showAppSheet<String>(context, (_) => _SaveTemplateSheet(initialName: trip.name, count: items.length));
    if (name == null || name.trim().isEmpty || !mounted) return;
    _store.saveTemplate(name, items);
    unawaited(HapticFeedback.mediumImpact());
    _snack('Saved ${name.trim()} as a template');
  }

  void _put(Luggage bag, PackingItem item, ItemStatus status) {
    putInBag(ref.read(tripsRepositoryProvider), bag, item.name, math.max(1, item.quantity - status.inBags));
    _snack('Put ${item.name} in ${bag.name}');
  }

  void _remove(PackingItem item) {
    final before = _store.getPackingList(_tripId).items;
    _store.removePackingItem(_tripId, item.id);
    _snack('Removed ${item.name}', undo: _restore(before));
  }

  void _clearList() {
    final before = _store.getPackingList(_tripId).items;
    _store.setPackingItems(_tripId, const []);
    _snack('Cleared the list', undo: _restore(before));
  }

  void _clearSection(PackingCategory category) {
    final before = _store.getPackingList(_tripId).items;
    _store.setPackingItems(_tripId, before.where((item) => item.category != category).toList());
    _snack('Cleared ${category.label}', undo: _restore(before));
  }

  void _toggle(PackingItem item) =>
      _store.updatePackingItem(_tripId, item.id, (current) => current.copyWith(ticked: (current.ticked ?? false) ? null : true));

  Future<void> _edit(PackingItem item) async {
    final result = await showItemSheet(context, item: item);
    if (!mounted) return;
    switch (result) {
      case ItemSaved(:final name, :final quantity, :final category):
        _store.updatePackingItem(_tripId, item.id, (current) => current.copyWith(name: name, quantity: quantity, category: category));
      case ItemRemoved():
        _remove(item);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = ref.watch(tripProvider(_tripId));
    if (trip == null) return _NotFound(onBack: _back);

    final trips = ref.watch(tripsProvider);
    final bags = ref.watch(tripLuggagesProvider(_tripId));
    final items = ref.watch(packingListProvider(_tripId)).items;
    final statuses = packingStatus(items, bags);
    final packed = statuses.where((s) => s.packed).length;

    final listActions = [
      AppAction(label: 'Save as template', icon: Icons.bookmark_add_outlined, onSelect: () => _saveAsTemplate(trip, items)),
      AppAction(
        label: 'Clear the list',
        icon: Icons.delete_outline_rounded,
        onSelect: _clearList,
        confirm: const ActionConfirm(
          title: 'Clear the list?',
          message: 'Every item comes off this packing list. Your bags stay as they are.',
          confirmLabel: 'Clear',
        ),
      ),
    ];

    return AppPage(
      onBack: _back,
      glow: hexColor(trip.color),
      actions: [
        AnimatedSwitcher(
          duration: Motion.medium,
          child: items.isEmpty
              ? const SizedBox(key: ValueKey('none'), width: 44)
              : ActionButtons(key: const ValueKey('actions'), framed: true, semanticLabel: 'List options', actions: listActions),
        ),
      ],
      children: [
        ToolHeader(icon: Icons.checklist_rounded, title: 'Packing list', subtitle: trip.name, heroTag: packingHeroTag(_tripId)),
        const SizedBox(height: 20),
        Rise(
          index: 2,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AppButton.secondary(label: 'Templates', icon: Icons.bookmarks_outlined, onPressed: _openTemplates),
              AppButton.secondary(
                label: 'Suggest a list',
                icon: Icons.auto_awesome_rounded,
                onPressed: () => unawaited(_openSuggest(trip, trips, items)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Rise(
          index: 2,
          child: _AddField(controller: _input, focusNode: _inputFocus, onAdd: _addTyped),
        ),
        AnimatedSwitcher(
          duration: Motion.reduced(context) ? Duration.zero : Motion.slow,
          switchInCurve: Motion.out,
          switchOutCurve: Motion.exit,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(animation),
              child: child,
            ),
          ),
          child: items.isEmpty
              ? Rise(
                  key: const ValueKey('empty'),
                  index: 3,
                  child: EmptyState(
                    scene: Ill.packingList,
                    title: 'Nothing on the list yet',
                    body:
                        'Add items one by one, start from a template or a past trip, or get a list suggested for the usual weather there. '
                        "Items tick themselves off as they go into this trip's bags.",
                  ),
                )
              : Column(
                  key: const ValueKey('list'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 20),
                    Rise(
                      index: 3,
                      child: _Summary(packed: packed, total: items.length),
                    ),
                    const SizedBox(height: 14),
                    _Grow(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, (:category, :rows)) in _sections(items, statuses).indexed)
                            Padding(
                              key: ValueKey(category),
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Rise(
                                index: 4 + i,
                                child: _Section(
                                  category: category,
                                  onClear: () => _clearSection(category),
                                  children: [
                                    for (final (:item, :status) in rows)
                                      _ItemRow(
                                        key: ValueKey(item.id),
                                        item: item,
                                        status: status,
                                        bags: bags,
                                        onToggle: () => _toggle(item),
                                        onEdit: () => _edit(item),
                                        onPut: (bag) => _put(bag, item, status),
                                        onRemove: () => _remove(item),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Eases its height as sections come and go; at once when the phone asks for less motion.
class _Grow extends StatelessWidget {
  const _Grow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Motion.reduced(context)
      ? child
      : AnimatedSize(duration: Motion.medium, curve: Motion.out, alignment: Alignment.topCenter, child: child);
}

/// Shown in place of the list when the trip is gone.
class _NotFound extends StatelessWidget {
  const _NotFound({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => AppPage(
    onBack: onBack,
    children: [
      const SizedBox(height: 16),
      Notice(message: 'Trip not found.', tone: NoticeTone.error, actionLabel: 'Go back', onAction: onBack),
    ],
  );
}

/// The field items are typed into, with its round add button.
class _AddField extends StatelessWidget {
  const _AddField({required this.controller, required this.focusNode, required this.onAdd});

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      label: 'Add an item',
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => onAdd(),
        decoration: InputDecoration(
          hintText: 'Add an item, e.g. 3 T-shirts',
          prefixIcon: const Icon(Icons.edit_note_rounded),
          suffixIcon: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                final enabled = value.text.trim().isNotEmpty;
                return Semantics(
                  container: true,
                  button: true,
                  enabled: enabled,
                  label: 'Add',
                  onTap: enabled ? onAdd : null,
                  excludeSemantics: true,
                  child: Pressable(
                    onTap: enabled ? onAdd : null,
                    scale: 0.9,
                    borderRadius: BorderRadius.circular(20),
                    child: AnimatedContainer(
                      duration: Motion.medium,
                      curve: Motion.out,
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: enabled ? c.accent : c.surface3),
                      child: Icon(Icons.add_rounded, color: enabled ? c.onAccent : c.textMuted),
                    ),
                  ),
                );
              },
            ),
          ),
          suffixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        ),
      ),
    );
  }
}

/// How much of the list is packed: a ring, the count, and what is left.
/// Packing the last item sets off confetti.
class _Summary extends StatefulWidget {
  const _Summary({required this.packed, required this.total});

  final int packed;
  final int total;

  bool get done => total > 0 && packed == total;

  @override
  State<_Summary> createState() => _SummaryState();
}

class _SummaryState extends State<_Summary> {
  final _ring = GlobalKey();

  @override
  void didUpdateWidget(_Summary old) {
    super.didUpdateWidget(old);
    // Only packing the last item celebrates, not taking an unpacked one off the list.
    if (widget.done && !old.done && widget.packed > old.packed) {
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
    final packed = widget.packed;
    final total = widget.total;
    final percent = total == 0 ? 0 : (packed * 100 / total).round();
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          ProgressRing(
            key: _ring,
            value: total == 0 ? 0 : packed / total,
            size: 64,
            semanticLabel: 'Items packed',
            semanticValue: '$packed of $total',
            child: AnimatedSwitcher(
              duration: Motion.medium,
              switchInCurve: Motion.pop,
              transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
              child: widget.done
                  ? AnimatedCheck(key: const ValueKey('done'), checked: true, size: 28, color: c.success, strokeWidth: 3.4)
                  : Text(
                      '$percent%',
                      key: const ValueKey('percent'),
                      style: t.mono(size: 13, weight: FontWeight.w600, color: c.text2),
                    ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$packed/$total', style: t.mono(size: 26).copyWith(letterSpacing: -0.5, height: 1.15)),
                const SizedBox(height: 2),
                AnimatedSwitcher(
                  duration: Motion.medium,
                  child: Text(
                    widget.done ? 'All packed' : '${total - packed} to pack',
                    key: ValueKey(widget.done),
                    style: t.small.copyWith(color: widget.done ? c.success : c.text2, fontWeight: widget.done ? FontWeight.w600 : null),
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

/// One section of the list, like "Clothes", with a way to clear it.
class _Section extends StatelessWidget {
  const _Section({required this.category, required this.onClear, required this.children});

  final PackingCategory category;
  final VoidCallback onClear;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final label = category.label;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: label,
      child: Container(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: c.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Semantics(header: true, child: Text(label, style: t.section)),
                  ),
                ),
                ActionButtons(
                  semanticLabel: '$label options',
                  actions: [
                    AppAction(
                      label: 'Clear $label',
                      icon: Icons.delete_outline_rounded,
                      onSelect: onClear,
                      confirm: ActionConfirm(
                        title: 'Clear $label?',
                        message: 'Every item in $label comes off this packing list. Your bags stay as they are.',
                        confirmLabel: 'Clear',
                      ),
                    ),
                  ],
                ),
              ],
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// An item on the list: its tick, its name and where it is, swiped for
/// putting it in a bag or taking it off the list.
class _ItemRow extends StatelessWidget {
  const _ItemRow({
    super.key,
    required this.item,
    required this.status,
    required this.bags,
    required this.onToggle,
    required this.onEdit,
    required this.onPut,
    required this.onRemove,
  });

  final PackingItem item;
  final ItemStatus status;
  final List<Luggage> bags;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final ValueChanged<Luggage> onPut;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final detail = _detailFor(item, status);
    final ticked = item.ticked ?? false;
    final quantity = item.quantity > 1 ? ' ×${item.quantity}' : '';
    return Rise(
      offset: 8,
      child: SwipeActions(
        label: item.name,
        radius: 14,
        actions: [
          if (!status.packed)
            for (final bag in bags) AppAction(label: 'Put in ${bag.name}', icon: Icons.luggage_outlined, onSelect: () => onPut(bag)),
          AppAction(label: 'Remove from list', icon: Icons.delete_outline_rounded, onSelect: onRemove, danger: true),
        ],
        child: ColoredBox(
          color: c.surface,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(
              children: [
                AnimatedCheckbox(
                  value: status.packed,
                  semanticLabel: 'Packed ${item.name}',
                  // Packed by the bags themselves: unticking would change nothing.
                  onChanged: status.packed && !ticked ? null : (_) => onToggle(),
                ),
                Expanded(
                  child: Semantics(
                    container: true,
                    button: true,
                    label: 'Edit ${item.name}',
                    value: [if (item.quantity > 1) '${item.quantity}', if (detail.isNotEmpty) detail].join(', '),
                    onTap: onEdit,
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: onEdit,
                      scale: 0.98,
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 7, 10, 7),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AnimatedDefaultTextStyle(
                              duration: Motion.medium,
                              style: t.body.copyWith(fontSize: 15, height: 1.3, color: status.packed ? c.text3 : c.text),
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(text: item.name),
                                    if (quantity.isNotEmpty)
                                      TextSpan(
                                        text: quantity,
                                        style: TextStyle(color: c.text3),
                                      ),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (detail.isNotEmpty)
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

/// Names the list before it is kept as a template. Pops with the name.
class _SaveTemplateSheet extends StatefulWidget {
  const _SaveTemplateSheet({required this.initialName, required this.count});

  final String initialName;
  final int count;

  @override
  State<_SaveTemplateSheet> createState() => _SaveTemplateSheetState();
}

class _SaveTemplateSheetState extends State<_SaveTemplateSheet> {
  late final _name = TextEditingController(text: widget.initialName)..addListener(() => setState(() {}));

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (_name.text.trim().isEmpty) return;
    Navigator.pop(context, _name.text);
  }

  @override
  Widget build(BuildContext context) => AppSheet(
    title: 'Save as template',
    subtitle: '${_plural(widget.count, 'item')}, ready for your next trip.',
    icon: Icons.bookmark_add_outlined,
    actions: [
      AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: () => Navigator.pop(context)),
      AppButton(label: 'Save', large: true, expand: true, onPressed: _name.text.trim().isEmpty ? null : _save),
    ],
    children: [
      TextField(
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _save(),
        decoration: const InputDecoration(labelText: 'Template name'),
      ),
    ],
  );
}
