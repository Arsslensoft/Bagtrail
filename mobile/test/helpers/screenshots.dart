import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Screenshots run only with `--dart-define=SCREENSHOTS=true`, together
/// with `--update-goldens`, which writes the PNGs. They are for looking at
/// the design without a phone, not for comparing in CI.
const screenshotsEnabled = bool.fromEnvironment('SCREENSHOTS');

bool _fontsLoaded = false;

/// Loads Geist, Geist Mono and the Material icons, so screenshots show real
/// text and icons instead of the test font's boxes.
Future<void> loadAppFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  Future<ByteData> load(String asset) => rootBundle.load(asset);
  final geist = FontLoader('Geist');
  final mono = FontLoader('GeistMono');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    geist.addFont(load('assets/fonts/Geist-$weight.ttf'));
    mono.addFont(load('assets/fonts/GeistMono-$weight.ttf'));
  }
  final icons = FontLoader('MaterialIcons')..addFont(load('fonts/MaterialIcons-Regular.otf'));
  await Future.wait([geist.load(), mono.load(), icons.load()]);
}

/// A phone screen: 393 by 852 points at 3x, with a notch and a home bar.
/// Shadows are drawn for real, which tests otherwise draw as solid blocks,
/// until [takeScreenshot] has taken the picture.
void usePhoneScreen(WidgetTester tester, {Size size = const Size(393, 852)}) {
  debugDisableShadows = false;
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
  tester.view.viewPadding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
  addTearDown(tester.view.reset);
}

/// Lets images and SVGs decode, which happens outside the fake clock, then
/// settles the animations.
Future<void> settleForScreenshot(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 400));
  }
  await tester.pump(const Duration(seconds: 2));
}

/// Writes the screen to `test/screenshots/goldens/<name>.png`.
Future<void> takeScreenshot(WidgetTester tester, String name) async {
  await settleForScreenshot(tester);
  try {
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/$name.png'));
  } finally {
    // Back before the test ends: Flutter checks the painting flags before tear-downs run.
    debugDisableShadows = true;
  }
}
