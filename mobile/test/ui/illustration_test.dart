import 'dart:io';

import 'package:bagtrail/ui/illustrations/illustration.dart';
import 'package:bagtrail/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

const _dir = 'assets/illustrations';
const _viewBox = 'viewBox="0 0 320 240"';

/// What flutter_svg draws. Anything else (styles, classes, filters, masks,
/// text, images, `<use>`) it ignores or gets wrong.
const _allowedTags = {
  'svg',
  'defs',
  'g',
  'path',
  'rect',
  'circle',
  'ellipse',
  'line',
  'polyline',
  'polygon',
  'linearGradient',
  'radialGradient',
  'stop',
  'clipPath',
};

String _read(String path) => File(path).readAsStringSync();

final _placeholders = [
  IllPalette.accent,
  IllPalette.accentDeep,
  IllPalette.accentSoft,
  IllPalette.surface,
  IllPalette.surface2,
  IllPalette.line,
  IllPalette.ink,
  IllPalette.bg,
  IllPalette.onAccent,
];

void main() {
  group('the scene files', () {
    for (final scene in Ill.values) {
      test('${scene.name} has a scene drawn with what flutter_svg supports', () {
        final file = File(scene.asset);
        expect(file.existsSync(), isTrue, reason: '${scene.asset} is missing');
        final svg = file.readAsStringSync();
        expect(svg, contains(_viewBox));
        final tags = RegExp(r'<([a-zA-Z]+)').allMatches(svg).map((m) => m[1]!).toSet();
        expect(tags.difference(_allowedTags), isEmpty);
        expect(svg, isNot(contains('style=')));
        expect(svg, isNot(contains('class=')));
        expect(svg, contains(IllPalette.accent), reason: 'every scene shows the accent');

        // The backdrop splits off as its own layer.
        final layers = IllLayers.split(svg);
        expect(layers.backdrop, isNotNull);
        expect(RegExp(r'<g[\s>]').allMatches(layers.backdrop!), hasLength(1), reason: 'the backdrop group holds no groups');
        expect(layers.scene, isNot(contains(IllLayers.backdropGroup)));
        expect(layers.scene, contains('<g id="scene">'));
      });
    }

    test('every float layer belongs to a scene and shares its canvas', () {
      final files = Directory(_dir).listSync().whereType<File>().map((f) => f.uri.pathSegments.last).toList();
      final known = {
        for (final scene in Ill.values) ...['${scene.file}.svg', '${scene.file}.float.svg'],
      };
      expect(files.where((name) => !known.contains(name)), isEmpty, reason: 'files that no scene uses');
      for (final scene in Ill.values) {
        final float = File(scene.floatAsset);
        if (!float.existsSync()) continue;
        final svg = float.readAsStringSync();
        expect(svg, contains(_viewBox), reason: scene.floatAsset);
        final tags = RegExp(r'<([a-zA-Z]+)').allMatches(svg).map((m) => m[1]!).toSet();
        expect(tags.difference(_allowedTags), isEmpty, reason: scene.floatAsset);
      }
    });

    testWidgets('every layer parses', (tester) async {
      await tester.runAsync(() async {
        for (final scene in Ill.values) {
          final layers = IllLayers.split(_read(scene.asset), float: File(scene.floatAsset).existsSync() ? _read(scene.floatAsset) : null);
          for (final svg in [layers.backdrop!, layers.scene, ?layers.float]) {
            final info = await vg.loadPicture(SvgStringLoader(svg), null);
            expect(info.size, const Size(320, 240), reason: scene.name);
            info.picture.dispose();
          }
        }
      });
    });
  });

  group('IllPalette', () {
    for (final brightness in Brightness.values) {
      test('swaps every placeholder for a colour of the ${brightness.name} scheme', () {
        final c = AppColors.of(brightness, Accent.teal);
        final painted = IllPalette.apply(_placeholders.join(' ').toLowerCase(), c);
        final colours = IllPalette.resolve(c).values.map(colorHex).toList();
        expect(painted.split(' '), colours);
        expect(colorHex(c.accent), colours.first);
      });
    }

    test('leaves fixed colours alone', () {
      final c = AppColors.of(Brightness.dark, Accent.violet);
      expect(IllPalette.apply('<path fill="#E8C77E"/>', c), '<path fill="#E8C77E"/>');
    });

    test('paints every scene without a placeholder left', () {
      final c = AppColors.of(Brightness.light, Accent.pink);
      // Light lines are drawn in their own placeholder colour.
      final changed = _placeholders.where((placeholder) => IllPalette.resolve(c)[placeholder] != hexColor(placeholder));
      for (final scene in Ill.values) {
        final painted = IllPalette.apply(_read(scene.asset), c).toUpperCase();
        for (final placeholder in changed) {
          expect(painted, isNot(contains(placeholder)), reason: '${scene.name}: $placeholder');
        }
      }
    });
  });

  group('IllLayers.split', () {
    const main =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 320 240">\n<defs><linearGradient id="g1"/></defs>\n'
        '<g id="backdrop"><path d="M0 0" fill="url(#g1)"/></g>\n<g id="scene"><g><circle r="2"/></g></g>\n</svg>\n';

    test('gives the backdrop its own picture with the same root and definitions', () {
      final layers = IllLayers.split(main, float: '<svg/>');
      expect(
        layers.backdrop,
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 320 240">\n<defs><linearGradient id="g1"/></defs>\n'
        '<g id="backdrop"><path d="M0 0" fill="url(#g1)"/></g>\n</svg>\n',
      );
      expect(layers.scene, contains('<defs><linearGradient id="g1"/></defs>'));
      expect(layers.scene, contains('<g id="scene"><g><circle r="2"/></g></g>'));
      expect(layers.scene, isNot(contains('backdrop')));
      expect(layers.float, '<svg/>');
    });

    test('keeps a file without a backdrop whole', () {
      final layers = IllLayers.split('<svg><g id="scene"/></svg>');
      expect(layers.backdrop, isNull);
      expect(layers.scene, '<svg><g id="scene"/></svg>');
    });
  });

  group('Illustration', () {
    testWidgets('draws the backdrop, scene and float layers, hidden from screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpScreen(tester, const Center(child: Illustration(Ill.tripsEmpty, height: 150)));
      await tester.pumpAndSettle();
      expect(find.byType(SvgPicture), findsNWidgets(3));
      expect(tester.getSize(find.byType(Illustration)), const Size(200, 150));
      expect(find.bySemanticsLabel(RegExp('.')), findsNothing);
      handle.dispose();
    });

    testWidgets('breathes for a while once shown, then rests until the scene changes', (tester) async {
      await pumpScreen(tester, const Center(child: Illustration(Ill.packingList)), reducedMotion: false);
      await tester.pump(const Duration(seconds: 3));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);

      // Rebuilding it doesn't start it again (the second of pumping lets the
      // new theme's cross-fade finish); a new scene does.
      await pumpScreen(tester, const Center(child: Illustration(Ill.packingList, height: 180)), reducedMotion: false);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.hasRunningAnimations, isFalse);
      await pumpScreen(tester, const Center(child: Illustration(Ill.success, height: 180)), reducedMotion: false);
      await tester.pump(const Duration(seconds: 3));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('keeps still when the phone asks for less motion', (tester) async {
      await pumpScreen(
        tester,
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Center(child: Illustration(Ill.success)),
        ),
      );
      await tester.pump();
      expect(find.byType(SvgPicture), findsNWidgets(3));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('keeps still after its entrance when animate is off', (tester) async {
      await pumpScreen(tester, const Center(child: Illustration(Ill.camera, animate: false)));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SvgPicture), findsNWidgets(3));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
