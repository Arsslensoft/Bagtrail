import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/app_theme.dart';

/// The app's scenes: flat, faceless people with their bags, drawn as SVG in
/// `assets/illustrations/<file>.svg` on a 320 by 240 canvas. Each may have a
/// `<file>.float.svg` layer, with the same view box, of things that drift:
/// clouds, sparkles, a plane.
enum Ill {
  /// No trips yet: a traveller walking off with a rolling suitcase, a plane
  /// climbing along a dotted route above.
  tripsEmpty('trips_empty'),

  /// A trip without bags: a traveller beside a row of suitcases and a dotted
  /// space for the next one.
  bagsEmpty('bags_empty'),

  /// An empty bag: someone kneeling to fold clothes into an open suitcase.
  packingEmpty('packing_empty'),

  /// Scanning: a hand holding a phone up to the barcode on a bag tag, a beam
  /// between them.
  scan('scan'),

  /// A boarding pass held up, for filling a trip in from one.
  boardingPass('boarding_pass'),

  /// Tag guard: a traveller at the check-in desk photographing the bag on
  /// the belt, a shield above it.
  tagGuard('tag_guard'),

  /// Arrival: a traveller with a coffee, waiting at the baggage carousel.
  arrival('arrival'),

  /// Found tag: someone handing a lost bag back, a heart on its tag.
  foundTag('found_tag'),

  /// Customs: a traveller handing a passport to an officer at the desk.
  customs('customs'),

  /// Packing list: someone ticking off a clipboard beside a suitcase.
  packingList('packing_list'),

  /// Return check: a traveller between two suitcases, comparing them.
  returnCheck('return_check'),

  /// Claim pack: a traveller with a folder of papers beside a cracked
  /// suitcase that lost a wheel.
  claimPack('claim_pack'),

  /// Done: someone jumping for joy, confetti around.
  success('success'),

  /// Nothing found: someone looking into an empty box through a magnifier.
  noResults('no_results'),

  /// Camera access: a hand holding a phone, a camera lens on its screen.
  camera('camera'),

  /// Something went wrong: someone holding an unplugged cable by the socket.
  error('error'),

  /// Snap to add: someone photographing a trainer on a stool with a phone.
  snap('snap'),

  /// Settings and data: someone tidying boxes onto a shelf.
  settings('settings');

  const Ill(this.file);

  final String file;

  String get asset => 'assets/illustrations/$file.svg';
  String get floatAsset => 'assets/illustrations/$file.float.svg';
}

/// The colours the SVGs are drawn in, each replaced at runtime by the
/// matching token of the current scheme and accent, so every scene follows
/// the theme. Anything else in a file (skin, hair, clothes, bag hues) stays
/// as drawn.
abstract final class IllPalette {
  /// Clothes, tags, shields, hearts: the theme's accent.
  static const accent = '#8B6CFF';

  /// The shaded side of anything in [accent].
  static const accentDeep = '#5B3FD9';

  /// The backdrop behind each scene.
  static const accentSoft = '#DCD3FF';

  /// Paper, screens, desks and clouds.
  static const surface = '#FDFDFE';

  /// The shaded side of anything in [surface].
  static const surface2 = '#E9EBF1';

  /// Lines of text on paper, belt slats, small details.
  static const line = '#C9CDD8';

  /// Phones, wheels, handles and barcodes.
  static const ink = '#262A35';
  static const bg = '#F4F5F8';

  /// Ticks, hearts and marks drawn on [accent] or [accentDeep].
  static const onAccent = '#FAF8FF';

  /// The colour each placeholder becomes in [c]. On dark, paper and desks
  /// are drawn in the light text tones, so they read against the dark
  /// backdrop the way paper does in daylight; ink stays near black on both.
  static Map<String, Color> resolve(AppColors c) => {
    accent: c.accent,
    accentDeep: c.accentDeep,
    accentSoft: Color.alphaBlend(c.accent.withValues(alpha: c.isDark ? 0.26 : 0.2), c.surface),
    surface: c.isDark ? c.textBody : c.surface,
    surface2: c.isDark ? c.text2 : c.surface3,
    line: c.isDark ? c.textMuted : const Color(0xFFC9CDD8),
    ink: c.isDark ? c.surfaceSunken : const Color(0xFF262A35),
    bg: c.bg,
    onAccent: c.onAccent,
  };

  /// [svg] with every placeholder swapped for its colour in [c], in one pass.
  static String apply(String svg, AppColors c) {
    final colours = {for (final MapEntry(:key, :value) in resolve(c).entries) key.toUpperCase(): colorHex(value)};
    return svg.replaceAllMapped(_placeholders, (match) => colours[match[0]!.toUpperCase()]!);
  }

  static final _placeholders = RegExp(
    [accent, accentDeep, accentSoft, surface, surface2, line, ink, bg, onAccent].map(RegExp.escape).join('|'),
    caseSensitive: false,
  );
}

/// A scene as the pictures that move on their own: the backdrop, which
/// breathes; the scene, which bobs; and the float layer, which drifts.
@immutable
class IllLayers {
  const IllLayers({required this.scene, this.backdrop, this.float});

  /// Splits the main file's `<g id="backdrop">` group off into a picture of
  /// its own, with the same root element and definitions. The group must
  /// not hold groups of its own, so its first `</g>` closes it.
  factory IllLayers.split(String main, {String? float}) {
    final start = main.indexOf(backdropGroup);
    final end = start < 0 ? -1 : main.indexOf('</g>', start);
    if (end < 0) return IllLayers(scene: main, float: float);
    final group = main.substring(start, end + 4);
    return IllLayers(backdrop: '${main.substring(0, start)}$group\n</svg>\n', scene: main.replaceRange(start, end + 4, ''), float: float);
  }

  static const backdropGroup = '<g id="backdrop">';

  final String scene;
  final String? backdrop;
  final String? float;

  /// Every layer in [c]'s colours.
  IllLayers paint(AppColors c) {
    String? apply(String? svg) => svg == null ? null : IllPalette.apply(svg, c);
    return IllLayers(scene: IllPalette.apply(scene, c), backdrop: apply(backdrop), float: apply(float));
  }
}

/// Scenes already loaded, as drawn. Only finished loads are kept, never
/// their futures: each widget test runs in a zone of its own, and a future
/// begun in an earlier one never completes in the next.
final Map<Ill, IllLayers?> _loaded = {};

Future<IllLayers?> _load(Ill scene) async {
  Future<String?> read(String asset) async {
    try {
      return await rootBundle.loadString(asset, cache: false);
    } catch (_) {
      return null;
    }
  }

  final main = await read(scene.asset);
  return _loaded[scene] = main == null ? null : IllLayers.split(main, float: await read(scene.floatAsset));
}

/// Painted layers by scene and colours. A theme change lerps the colours
/// for a few frames, so only the last few are kept.
final Map<(Ill, int, int, Brightness), IllLayers> _painted = {};

IllLayers _paint(Ill scene, IllLayers layers, AppColors c) {
  final key = (scene, c.accent.toARGB32(), c.bg.toARGB32(), c.brightness);
  final painted = _painted.remove(key) ?? layers.paint(c);
  _painted[key] = painted;
  if (_painted.length > 24) _painted.remove(_painted.keys.first);
  return painted;
}

/// A scene, painted in the current theme's colours. It assembles itself as
/// it appears: the backdrop swells in, the scene rises, the float layer
/// fades in last. Then it breathes for a few slow cycles: the backdrop
/// swells and settles, the scene bobs, and the float layer drifts in a
/// figure of eight, so the layers part a little, like parallax. After that
/// it rests, so an idle screen stops drawing frames (and widget tests can
/// settle). Decorative, so screen readers skip it.
class Illustration extends StatefulWidget {
  const Illustration(this.scene, {super.key, this.height = 200, this.animate = true});

  final Ill scene;
  final double height;

  /// Off for small placements, where motion would distract.
  final bool animate;

  @override
  State<Illustration> createState() => _IllustrationState();
}

class _IllustrationState extends State<Illustration> with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  /// How many breaths it takes before resting.
  static const _breaths = 4;

  /// Whether this scene has had its breaths, so rebuilds don't start them again.
  bool _rested = false;

  /// The scene's layers once loaded. The loop waits for them, so nothing
  /// ticks behind an empty box.
  IllLayers? _source;

  bool get _moving => widget.animate && _source != null && !Motion.reduced(context);

  void _syncLoop() {
    if (_moving && !_rested && !_loop.isAnimating) {
      _loop.repeat(count: _breaths).then((_) => _rested = true);
    }
    if (!_moving && _loop.isAnimating) _loop.stop();
  }

  void _fetch() {
    final scene = widget.scene;
    _source = _loaded[scene];
    if (_source != null || _loaded.containsKey(scene)) return;
    _load(scene).then((layers) {
      if (!mounted || widget.scene != scene) return;
      setState(() => _source = layers);
      _syncLoop();
    });
  }

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didUpdateWidget(Illustration old) {
    super.didUpdateWidget(old);
    if (old.scene != widget.scene) {
      _rested = false;
      _fetch();
    }
    _syncLoop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncLoop();
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final source = _source;
    final Widget content;
    if (source == null) {
      content = const SizedBox.expand();
    } else {
      final layers = _paint(widget.scene, source, context.c);
      Widget? picture(String? svg) => svg == null ? null : SvgPicture.string(svg, fit: BoxFit.contain);
      final backdrop = picture(layers.backdrop);
      final scene = picture(layers.scene)!;
      final float = picture(layers.float);
      // Keyed by scene, so a new scene assembles itself again.
      content = TweenAnimationBuilder<double>(
        key: ValueKey(widget.scene),
        tween: Tween(begin: Motion.reduced(context) ? 1 : 0, end: 1),
        duration: const Duration(milliseconds: 900),
        builder: (context, shown, _) => AnimatedBuilder(
          animation: _loop,
          builder: (context, _) => _Layers(
            backdrop: backdrop,
            scene: scene,
            float: float,
            shown: shown,
            // At rest (stopped, or done breathing) every layer sits in place.
            phase: _loop.isAnimating ? _loop.value * 2 * math.pi : 0,
            unit: widget.height / 200,
          ),
        ),
      );
    }
    return ExcludeSemantics(
      child: SizedBox(height: widget.height, width: widget.height * 4 / 3, child: content),
    );
  }
}

/// The three layers stacked, at [shown] of the way through their entrance
/// and [phase] radians round the breathing loop. [unit] scales the motion
/// with the illustration's size.
class _Layers extends StatelessWidget {
  const _Layers({required this.scene, required this.shown, required this.phase, required this.unit, this.backdrop, this.float});

  final Widget? backdrop;
  final Widget scene;
  final Widget? float;
  final double shown;
  final double phase;
  final double unit;

  /// How far into its own part of the entrance a layer is, from [from] to [to].
  double _stage(double from, double to) => Motion.out.transform(((shown - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final back = _stage(0, 0.6);
    final rise = _stage(0.12, 0.8);
    final drift = _stage(0.4, 1);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (backdrop != null)
          Opacity(
            opacity: back,
            child: Transform.scale(scale: (0.86 + 0.14 * back) * (1 + 0.012 * math.sin(phase)), child: backdrop),
          ),
        Opacity(
          opacity: rise,
          child: Transform.translate(offset: Offset(0, (14 * (1 - rise) + 2 * math.sin(phase)) * unit), child: scene),
        ),
        if (float != null)
          Opacity(
            opacity: drift,
            child: Transform.translate(
              offset: Offset(5 * math.sin(phase) * unit, (-3.5 * math.sin(2 * phase) + 10 * (1 - drift)) * unit),
              child: float,
            ),
          ),
      ],
    );
  }
}
