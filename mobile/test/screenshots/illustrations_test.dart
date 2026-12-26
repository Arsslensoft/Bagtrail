import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';

/// Every scene through the real [Illustration] widget, in both schemes and
/// two accents, to check flutter_svg draws them as designed:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/illustrations_test.dart
void main() {
  setUpAll(loadAppFonts);

  const columns = 4;
  const cell = Size(240, 196);

  for (final (brightness, accent) in [
    (Brightness.dark, Accent.violet),
    (Brightness.light, Accent.violet),
    (Brightness.dark, Accent.teal),
    (Brightness.light, Accent.teal),
  ]) {
    testWidgets('illustrations, ${brightness.name} ${accent.name}', skip: !screenshotsEnabled, (tester) async {
      final rows = (Ill.values.length / columns).ceil();
      tester.view.physicalSize = Size(cell.width * columns, cell.height * rows) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await pumpScreen(
        tester,
        brightness: brightness,
        accent: accent,
        const _Sheet(columns: columns, cell: cell),
      );
      await takeScreenshot(tester, 'illustrations_${brightness.name}_${accent.name}');
    });
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.columns, required this.cell});

  final int columns;
  final Size cell;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.c.bg,
      child: Wrap(
        children: [
          for (final scene in Ill.values)
            SizedBox.fromSize(
              size: cell,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Illustration(scene, height: 165, animate: false),
                  Text(scene.name, style: context.t.caption),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
