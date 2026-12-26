import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/screenshots.dart';
import '../helpers/test_app.dart';

/// Renders screens to PNG for looking at the design:
///
///     flutter test --dart-define=SCREENSHOTS=true --update-goldens test/screenshots
void main() {
  setUpAll(loadAppFonts);

  for (final brightness in Brightness.values) {
    testWidgets('design system, ${brightness.name}', skip: !screenshotsEnabled, (tester) async {
      usePhoneScreen(tester);
      await pumpScreen(
        tester,
        brightness: brightness,
        AppPage(
          title: 'Trips',
          eyebrow: Text('THURSDAY 15 OCTOBER', style: TextStyle(fontFamily: monoFont, fontSize: 12, letterSpacing: 1.6)),
          subtitle: const Text('2 upcoming · 3 bags · 41 items'),
          glow: const Color(0xFFB9A6FF),
          actions: [
            CircleButton(icon: Icons.search_rounded, label: 'Search', onPressed: () {}),
            CircleButton(icon: Icons.settings_outlined, label: 'Settings', onPressed: () {}),
          ],
          dock: Dock(
            children: [
              Expanded(
                child: AppButton(label: 'New trip', icon: Icons.add_rounded, large: true, expand: true, onPressed: () {}),
              ),
              DockIconButton(icon: Icons.confirmation_number_outlined, label: 'From a boarding pass', onPressed: () {}),
            ],
          ),
          children: [
            const SizedBox(height: 20),
            SegmentedControl<int>(options: const [SegmentOption(0, 'Upcoming'), SegmentOption(1, 'Past')], value: 0, onChanged: (_) {}),
            const SizedBox(height: 20),
            AppCard(
              elevated: true,
              onTap: () {},
              child: Row(
                children: [
                  const IconTile(icon: Icons.luggage_rounded),
                  const SizedBox(width: 14),
                  const Expanded(child: Text('Lisbon in October')),
                  Pill(label: 'Outgoing', icon: Icons.flight_takeoff_rounded),
                ],
              ),
            ),
            const SectionHeader(title: 'Later', trailing: Text('2 trips')),
            AppCard(
              child: Text('A card', style: TextStyle(fontFamily: uiFont)),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: AppButton.secondary(label: 'Secondary', expand: true, onPressed: () {}),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AppButton.danger(label: 'Delete', expand: true, onPressed: () {}),
                ),
              ],
            ),
            const EmptyState(
              scene: Ill.tripsEmpty,
              title: 'No trips yet',
              body: 'Create a trip, or scan a boarding pass to fill one in for you.',
            ),
          ],
        ),
      );
      await takeScreenshot(tester, 'design_system_${brightness.name}');
    });
  }
}
