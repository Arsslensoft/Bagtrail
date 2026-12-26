import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'actions.dart';

/// How a [SwipeActions] row lays out its buttons.
enum SwipeLayout {
  /// Side by side, 72px each: for list rows.
  row,

  /// Stacked in one 72px column: for cards taller than they are wide.
  column,
}

/// Width of one action in a row of them, and of a column of them.
const _buttonWidth = 72.0;

/// The air between the row and its buttons, and between the buttons.
const _gap = 6.0;

/// A flick this fast, in px per second, opens or shuts the row however far it went.
const _flick = 400.0;

/// The settle after a swipe: quick, with the slightest overshoot.
final _spring = SpringDescription.withDampingRatio(mass: 1, stiffness: 520, ratio: 0.86);

/// Past either end, the row follows the finger only a quarter of the way.
double _resist(double offset, double width) {
  if (offset > 0) return offset / 4;
  if (offset < -width) return -width + (offset + width) / 4;
  return offset;
}

/// A row that slides left under the finger to show its actions, as on
/// phones. The buttons are reachable without swiping too: a long press or
/// right click opens the row, tabbing to them slides it open, and screen
/// readers offer them as the row's custom actions.
///
/// Past three actions, the first ones and "More" share the room; the
/// destructive ones always show, last and red. While open, a tap on the row
/// or anywhere else shuts it rather than opening what it shows.
///
/// ```dart
/// SwipeActions(
///   label: trip.name,
///   actions: [
///     AppAction(label: 'Edit', icon: Icons.edit_outlined, onSelect: edit),
///     AppAction(label: 'Delete', icon: Icons.delete_outline_rounded, onSelect: delete, confirm: ...),
///   ],
///   child: TripCard(trip: trip),
/// )
/// ```
class SwipeActions extends StatefulWidget {
  const SwipeActions({
    super.key,
    required this.actions,
    required this.label,
    required this.child,
    this.layout = SwipeLayout.row,
    this.radius = 22,
  });

  final List<AppAction> actions;

  /// Names the row for screen readers, such as the trip's name.
  final String label;
  final Widget child;
  final SwipeLayout layout;

  /// The corner radius of the card inside, which the buttons share.
  final double radius;

  @override
  State<SwipeActions> createState() => _SwipeActionsState();
}

class _SwipeActionsState extends State<SwipeActions> with SingleTickerProviderStateMixin {
  /// How far the row has slid, in px: 0 shut, minus [_width] open.
  late final AnimationController _offset = AnimationController.unbounded(vsync: this);
  bool _open = false;
  bool _menuOpen = false;

  /// Where the row sat when the finger came down, and how far the finger has gone since.
  double _base = 0;
  double _dx = 0;
  bool _pastHalf = false;

  List<AppAction> get _safe => widget.actions.where((a) => !a.isDestructive).toList();
  List<AppAction> get _destructive => widget.actions.where((a) => a.isDestructive).toList();
  bool get _overflow => widget.actions.length > maxShownActions;

  int get _room => _overflow ? math.max(0, maxShownActions - 1 - _destructive.length) : _safe.length;

  /// The buttons that show, in order: the first safe ones, then the destructive ones.
  List<AppAction> get _shown => [..._safe.take(_room), ..._destructive];

  /// The safe actions behind "More".
  List<AppAction> get _more => _safe.skip(_room).toList();

  double get _width => widget.layout == SwipeLayout.row ? (_shown.length + (_overflow ? 1 : 0)) * _buttonWidth : _buttonWidth;

  @override
  void didUpdateWidget(SwipeActions old) {
    super.didUpdateWidget(old);
    if (_open && !_offset.isAnimating) _offset.value = -_width;
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _settle(bool open, {double velocity = 0}) {
    final target = open ? -_width : 0.0;
    if (open && !_open) HapticFeedback.lightImpact();
    if (open != _open) setState(() => _open = open);
    _pastHalf = open;
    if (Motion.reduced(context)) {
      _offset.value = target;
      return;
    }
    unawaited(
      _offset.animateWith(SpringSimulation(_spring, _offset.value, target, velocity)).then((_) {
        if (mounted) _offset.value = target;
      }),
    );
  }

  void _toggle() => _settle(!_open);

  void _onDragStart(DragStartDetails details) {
    _offset.stop();
    _base = _offset.value;
    _dx = 0;
    _pastHalf = _base < -_width / 2;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _dx += details.primaryDelta ?? 0;
    _offset.value = _resist(_base + _dx, _width);
    final past = _offset.value < -_width / 2;
    if (past != _pastHalf) {
      _pastHalf = past;
      HapticFeedback.selectionClick();
    }
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final open = velocity.abs() > _flick ? velocity < 0 : _base + _dx < -_width / 2;
    _settle(open, velocity: velocity);
  }

  Future<void> _run(AppAction action) async {
    _settle(false);
    if (action.danger) unawaited(HapticFeedback.lightImpact());
    await runAction(context, action);
  }

  Future<void> _openMore(BuildContext anchor) async {
    setState(() => _menuOpen = true);
    final picked = await showActionMenu(context, anchor: anchor, actions: _more, run: false);
    if (!mounted) return;
    setState(() => _menuOpen = false);
    _settle(false);
    if (picked != null) await runAction(context, picked);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) return widget.child;
    final radius = BorderRadius.circular(widget.radius);
    return TapRegion(
      onTapOutside: (_) {
        if (_open && !_menuOpen) _settle(false);
      },
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: widget.label,
        customSemanticsActions: {for (final action in widget.actions) CustomSemanticsAction(label: action.label): () => _run(action)},
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape && _open) {
              _settle(false);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: ClipRRect(
              borderRadius: radius,
              child: GestureDetector(
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragStart: _onDragStart,
                onHorizontalDragUpdate: _onDragUpdate,
                onHorizontalDragEnd: _onDragEnd,
                onHorizontalDragCancel: () => _settle(_open),
                onLongPress: () {
                  HapticFeedback.mediumImpact();
                  _toggle();
                },
                onSecondaryTap: _toggle,
                child: AnimatedBuilder(
                  animation: _offset,
                  child: widget.child,
                  builder: (context, child) {
                    final offset = _offset.value;
                    // The buttons ride in with the row, and the last one stretches when pulled past the end.
                    final panelWidth = math.max(_width, -offset);
                    return Stack(
                      children: [
                        FocusTraversalOrder(
                          order: const NumericFocusOrder(0),
                          child: Transform.translate(
                            offset: Offset(offset, 0),
                            child: Stack(
                              children: [
                                child!,
                                // A tap on the open row shuts it rather than opening what it shows.
                                if (_open)
                                  Positioned.fill(
                                    child: ExcludeSemantics(
                                      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _settle(false)),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          bottom: 0,
                          right: -(offset + panelWidth),
                          width: panelWidth,
                          child: FocusTraversalOrder(
                            order: const NumericFocusOrder(1),
                            child: Focus(
                              canRequestFocus: false,
                              skipTraversal: true,
                              // Tabbing to a button slides the row open, and tabbing away shuts it.
                              onFocusChange: (focused) {
                                if (focused) {
                                  _settle(true);
                                } else if (!_menuOpen) {
                                  _settle(false);
                                }
                              },
                              child: _panel((-offset / _width).clamp(0.0, 1.0)),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The buttons, as tiles with a little air between them, which grow
  /// into place as the row reveals them ([reveal] from 0 to 1).
  Widget _panel(double reveal) {
    final buttons = <Widget>[
      if (_overflow)
        Builder(
          builder: (anchor) => _SwipeButton(icon: Icons.more_horiz_rounded, label: 'More', opensMenu: true, onTap: () => _openMore(anchor)),
        ),
      for (final action in _shown)
        _SwipeButton(icon: action.icon, label: action.label, danger: action.isDestructive, onTap: () => _run(action)),
    ];
    final row = widget.layout == SwipeLayout.row;
    final grow = Motion.out.transform(reveal);
    Widget tile(int index, Widget button) => Padding(
      padding: EdgeInsets.only(left: _gap, top: row || index == 0 ? 0 : _gap),
      child: Transform.scale(
        scale: 0.72 + 0.28 * grow,
        child: Opacity(opacity: grow, child: button),
      ),
    );
    return Flex(
      direction: row ? Axis.horizontal : Axis.vertical,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, button) in buttons.indexed)
          if (row && i < buttons.length - 1) SizedBox(width: _buttonWidth, child: tile(i, button)) else Expanded(child: tile(i, button)),
      ],
    );
  }
}

/// One button behind a swiped row, a rounded tile: an icon over a label of
/// up to two lines, which fit the 52px of a packing list row.
class _SwipeButton extends StatelessWidget {
  const _SwipeButton({required this.icon, required this.label, required this.onTap, this.danger = false, this.opensMenu = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;
  final bool opensMenu;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = danger ? c.onDanger : c.text;
    void tap() {
      HapticFeedback.selectionClick();
      onTap();
    }

    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: tap,
      onTapHint: opensMenu ? 'Show more actions' : null,
      excludeSemantics: true,
      child: Material(
        color: danger ? c.dangerSolid : (c.isDark ? c.surface2 : c.surface3),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: tap,
          focusColor: danger ? c.danger : c.ink.withValues(alpha: 0.08),
          highlightColor: danger ? c.danger.withValues(alpha: 0.3) : c.ink.withValues(alpha: 0.06),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: fg),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontFamily: uiFont, fontSize: 11, fontWeight: FontWeight.w600, height: 1.15, color: fg),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
