import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'rise.dart';
import 'top_bar.dart';

/// Side padding that keeps content in a 560px column, centred on wide screens.
double columnGutter(double width) => math.max(20, (width - 560) / 2);

/// The frame of every screen: a top bar that frosts over as the page
/// scrolls under it, a large title that folds into the bar, content in the
/// app's column, and an optional dock floating at the bottom.
class AppPage extends StatefulWidget {
  const AppPage({
    super.key,
    this.title,
    this.subtitle,
    this.eyebrow,
    this.onBack,
    this.backLabel = 'Go back',
    this.leading,
    this.actions = const [],
    this.children = const [],
    this.slivers,
    this.dock,
    this.glow,
    this.controller,
    this.onRefresh,
  });

  /// The large title, which shrinks into the top bar once scrolled past.
  final String? title;

  /// Shown under the title.
  final Widget? subtitle;

  /// Shown over the title, like a date or a trip's route.
  final Widget? eyebrow;

  /// Shows a back button that calls this.
  final VoidCallback? onBack;
  final String backLabel;

  /// Shown on the left of the top bar when there is no back button.
  final Widget? leading;
  final List<Widget> actions;

  /// The page's content, under the title, in a list.
  final List<Widget> children;

  /// The content as slivers, for long lists, in place of [children]. Each is
  /// padded into the column.
  final List<Widget>? slivers;

  /// Floats at the bottom; usually a [Dock].
  final Widget? dock;

  /// A soft glow of this colour behind the top of the page.
  final Color? glow;

  final ScrollController? controller;

  /// Pull to refresh.
  final Future<void> Function()? onRefresh;

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  late final ScrollController _controller = widget.controller ?? ScrollController();
  final ValueNotifier<double> _offset = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
  }

  void _onScroll() => _offset.value = _controller.hasClients ? _controller.offset : 0;

  @override
  void dispose() {
    _controller.removeListener(_onScroll);
    if (widget.controller == null) _controller.dispose();
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final padding = MediaQuery.paddingOf(context);
    final barHeight = padding.top + 16 + 44 + 10;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (c.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: c.bg,
      ),
      child: Scaffold(
        backgroundColor: c.bg,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final gutter = columnGutter(constraints.maxWidth);
            final content = <Widget>[
              SliverToBoxAdapter(child: SizedBox(height: barHeight)),
              if (widget.title != null || widget.eyebrow != null)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 0),
                  sliver: SliverToBoxAdapter(
                    child: Rise(
                      index: 1,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (widget.eyebrow != null) ...[widget.eyebrow!, const SizedBox(height: 10)],
                          if (widget.title != null) Semantics(header: true, container: true, child: Text(widget.title!, style: t.display)),
                          if (widget.subtitle != null) ...[
                            const SizedBox(height: 6),
                            DefaultTextStyle.merge(
                              style: t.body.copyWith(color: c.text2),
                              child: widget.subtitle!,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              if (widget.slivers case final slivers?)
                for (final sliver in slivers)
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    sliver: sliver,
                  )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 0),
                  sliver: SliverList.list(children: widget.children),
                ),
              SliverToBoxAdapter(child: SizedBox(height: padding.bottom + (widget.dock != null ? 120 : 40))),
            ];

            Widget scroll = CustomScrollView(
              controller: _controller,
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              slivers: content,
            );
            if (widget.onRefresh case final onRefresh?) {
              scroll = RefreshIndicator(
                onRefresh: onRefresh,
                edgeOffset: barHeight,
                color: c.accent,
                backgroundColor: c.surface2,
                child: scroll,
              );
            }

            return Stack(
              children: [
                if (widget.glow != null) _Glow(color: widget.glow!, offset: _offset),
                scroll,
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: _Bar(
                    offset: _offset,
                    height: barHeight,
                    gutter: gutter,
                    title: widget.title,
                    child: TopBar(
                      onBack: widget.onBack,
                      backLabel: widget.backLabel,
                      start: widget.leading,
                      actions: widget.actions,
                      center: widget.title == null ? null : _FoldedTitle(title: widget.title!, offset: _offset),
                    ),
                  ),
                ),
                if (widget.dock != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _DockFrame(gutter: gutter, bottom: padding.bottom, child: widget.dock!),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The pinned top bar. It is clear at the top of the page and frosts over,
/// with a hairline under it, once content scrolls beneath.
class _Bar extends StatelessWidget {
  const _Bar({required this.offset, required this.height, required this.gutter, required this.title, required this.child});

  final ValueListenable<double> offset;
  final double height;
  final double gutter;
  final String? title;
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

/// The page title, small in the bar, fading in once the large one has scrolled away.
class _FoldedTitle extends StatelessWidget {
  const _FoldedTitle({required this.title, required this.offset});

  final String title;
  final ValueListenable<double> offset;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: offset,
    builder: (context, value, _) {
      final shown = ((value - 30) / 30).clamp(0.0, 1.0);
      return ExcludeSemantics(
        child: Opacity(
          opacity: shown,
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - shown)),
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.bodyStrong),
          ),
        ),
      );
    },
  );
}

/// A soft wash of colour behind the top of the page, which drifts up as it scrolls.
class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.offset});

  final Color color;
  final ValueListenable<double> offset;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: offset,
    builder: (context, value, _) => Positioned(
      left: -120,
      right: -120,
      top: -260 - value * 0.4,
      height: 560,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: [
                color.withValues(alpha: context.c.isDark ? 0.22 : 0.16),
                color.withValues(alpha: 0),
              ],
              stops: const [0, 1],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Fades the page out under the dock, so content never ends hidden behind it.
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
                  stops: const [0, 0.45, 1],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(gutter, 36, gutter, bottom + 16),
          child: Rise(delay: const Duration(milliseconds: 240), child: child),
        ),
      ],
    );
  }
}
