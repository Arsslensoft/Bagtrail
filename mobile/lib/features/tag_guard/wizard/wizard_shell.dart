import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../ui/ui.dart';

/// The frame every wizard step sits in (`WizardShell.tsx`): a back button,
/// the wizard's name, a close button, the progress, the step sliding in from
/// the side it comes from, and its actions floating at the bottom.
///
/// The phone's back gesture goes a step back through [onBack] rather than
/// leaving the wizard. Each view needs its own [viewKey]: when it changes,
/// the new view slides in and the page scrolls back to the top.
class WizardShell extends StatefulWidget {
  const WizardShell({
    super.key,
    required this.viewKey,
    required this.child,
    required this.onBack,
    this.title,
    this.subtitle,
    this.steps,
    this.current = 0,
    this.direction = 1,
    this.onExit,
    this.dock = const [],
  });

  /// Names the view shown, like `photos`, or `compare:bag-1`.
  final Object viewKey;
  final Widget child;
  final VoidCallback onBack;

  /// What the wizard is for, like "Check-in", in the middle of the top bar.
  final String? title;
  final String? subtitle;

  /// Each step's name, for the progress; none shows no progress.
  final List<String>? steps;

  /// The step shown, from 0.
  final int current;

  /// 1 when moving forward, -1 when going back: which way the step slides in.
  final int direction;

  /// Shows a close button that calls this.
  final VoidCallback? onExit;

  /// The step's actions, side by side in the floating bar at the bottom.
  final List<Widget> dock;

  @override
  State<WizardShell> createState() => _WizardShellState();
}

class _WizardShellState extends State<WizardShell> {
  final _controller = ScrollController();
  final _offset = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => _offset.value = _controller.hasClients ? _controller.offset : 0);
  }

  @override
  void didUpdateWidget(WizardShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewKey != widget.viewKey && _controller.hasClients) _controller.jumpTo(0);
  }

  @override
  void dispose() {
    _controller.dispose();
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final padding = MediaQuery.paddingOf(context);
    final barHeight = padding.top + 16 + 44 + 10;
    final steps = widget.steps;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onBack();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (c.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: c.bg,
        ),
        child: Scaffold(
          backgroundColor: c.bg,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final gutter = columnGutter(constraints.maxWidth);
              return Stack(
                children: [
                  CustomScrollView(
                    controller: _controller,
                    physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                    slivers: [
                      SliverToBoxAdapter(child: SizedBox(height: barHeight)),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(gutter, steps == null ? 4 : 10, gutter, 0),
                        sliver: SliverList.list(
                          children: [
                            if (steps != null) ...[
                              Rise(
                                index: 1,
                                child: StepProgress(labels: steps, current: widget.current),
                              ),
                              const SizedBox(height: 22),
                            ],
                            SlideSwitcher(
                              direction: widget.direction,
                              child: KeyedSubtree(key: ValueKey(widget.viewKey), child: widget.child),
                            ),
                          ],
                        ),
                      ),
                      SliverToBoxAdapter(child: SizedBox(height: padding.bottom + (widget.dock.isEmpty ? 40 : 128))),
                    ],
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: _Bar(
                      offset: _offset,
                      height: barHeight,
                      gutter: gutter,
                      child: TopBar(
                        onBack: widget.onBack,
                        center: widget.title == null
                            ? null
                            // The bar is 44 high: its two lines grow with the text only so far.
                            : MediaQuery.withClampedTextScaling(
                                maxScaleFactor: 1.15,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Semantics(
                                      header: true,
                                      child: Text(
                                        widget.title!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: t.bodyStrong.copyWith(fontSize: 15),
                                      ),
                                    ),
                                    if (widget.subtitle case final subtitle?)
                                      Text(
                                        subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: t.caption.copyWith(fontSize: 12, color: c.text3, height: 1.3),
                                      ),
                                  ],
                                ),
                              ),
                        actions: [
                          if (widget.onExit != null) CircleButton(icon: Icons.close_rounded, label: 'Close', onPressed: widget.onExit),
                        ],
                      ),
                    ),
                  ),
                  if (widget.dock.isNotEmpty)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _DockFrame(
                        gutter: gutter,
                        bottom: padding.bottom,
                        child: Dock(children: widget.dock),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The pinned top bar: clear over the top of the page, frosting over once content scrolls under it.
class _Bar extends StatelessWidget {
  const _Bar({required this.offset, required this.height, required this.gutter, required this.child});

  final ValueNotifier<double> offset;
  final double height;
  final double gutter;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final top = MediaQuery.paddingOf(context).top;
    return ValueListenableBuilder<double>(
      valueListenable: offset,
      child: Padding(
        padding: EdgeInsets.fromLTRB(gutter, top + 16, gutter, 10),
        child: Rise(child: child),
      ),
      builder: (context, value, child) {
        final frost = (value / 24).clamp(0.0, 1.0);
        return ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24 * frost, sigmaY: 24 * frost),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.bg.withValues(alpha: 0.72 * frost),
                border: Border(
                  bottom: BorderSide(color: c.line.withValues(alpha: c.line.a * frost)),
                ),
              ),
              child: SizedBox(height: height, child: child),
            ),
          ),
        );
      },
    );
  }
}

/// Fades the page out under the dock, so nothing ends up hidden behind it.
class _DockFrame extends StatelessWidget {
  const _DockFrame({required this.gutter, required this.bottom, required this.child});

  final double gutter;
  final double bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [c.bg, c.bg, c.bg.withValues(alpha: 0)],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(gutter, 36, gutter, bottom + 16),
          child: Rise(delay: const Duration(milliseconds: 200), child: child),
        ),
      ],
    );
  }
}

/// A step's heading and the sentence under it.
class StepIntro extends StatelessWidget {
  const StepIntro({super.key, required this.title, this.body});

  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(title, style: t.title.copyWith(fontSize: 26))),
          if (body != null) ...[const SizedBox(height: 8), Text(body!, style: t.small.copyWith(color: c.text2))],
        ],
      ),
    );
  }
}

/// A card for one bag, or one part of a step: the surface with a hairline
/// and generous corners. [label] names it for screen readers, like a region.
class StepCard extends StatelessWidget {
  const StepCard({super.key, required this.child, this.label, this.padding = const EdgeInsets.all(16), this.borderColor, this.color});

  final Widget child;
  final String? label;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      label: label,
      explicitChildNodes: true,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: color ?? c.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: borderColor ?? c.line),
        ),
        child: child,
      ),
    );
  }
}
