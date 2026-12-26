import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../data/trips_repository.dart';
import '../../router.dart';
import '../../ui/ui.dart';
import '../app_lock/lock_settings.dart';
import '../backup/backup_sheet.dart';
import '../departure_board/settings_section.dart';
import '../luggage/product_credit.dart';
import '../tag_guard/tag_guard_page.dart' show KeptGuardRecords;
import '../trips/reveal.dart';
import 'appearance.dart';
import 'delete_data.dart';

/// The app's version and build, like `1.4.0 (52)`. Tests override it.
final appVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return info.buildNumber.isEmpty ? info.version : '${info.version} (${info.buildNumber})';
});

String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

/// What the app does with the traveller's data, which is nothing.
@visibleForTesting
const privacyNote =
    'Bagtrail has no account and no server, and never uses the internet. Everything you add stays on this phone until you share it '
    'yourself. Links to official pages open in your browser.';

/// How the app looks, the departure board, the app lock, and the data it keeps.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Settings',
    onBack: () => context.canPop() ? context.pop() : context.go(Routes.home),
    backLabel: 'Back to trips',
    children: [
      const _Section(title: 'Appearance', index: 2, child: _AppearanceSection()),
      const _Section(title: 'Departure board', index: 4, child: DepartureBoardSection()),
      _Section(
        title: 'Privacy',
        index: 5,
        child: AppLockSection(onErased: () => restartApp(context)),
      ),
      const _Section(title: 'Your data', index: 6, child: _DataSection()),
      const _About(),
    ],
  );
}

/// A titled card of settings, rising in after the ones above it.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.index, required this.child});

  final String title;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Rise(
      index: index,
      child: Padding(
        padding: const EdgeInsets.only(top: 28),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: title,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(title: title, padding: const EdgeInsets.fromLTRB(2, 0, 2, 10)),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: c.line),
                ),
                child: child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: ExcludeSemantics(
      child: Text(text, style: context.t.smallStrong.copyWith(color: context.c.textBody)),
    ),
  );
}

class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = context.t;
    final appearance = ref.watch(appearanceProvider);
    final notifier = ref.read(appearanceProvider.notifier);
    final phone = MediaQuery.platformBrightnessOf(context) == Brightness.light ? 'light' : 'dark';
    final note = appearance.scheme == SchemeChoice.system
        ? 'Follows your phone, which is $phone now.'
        : 'Always ${appearance.scheme.name}, whatever your phone is set to.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Label('Theme'),
        SegmentedControl<SchemeChoice>(
          semanticLabel: 'Theme',
          value: appearance.scheme,
          onChanged: notifier.setScheme,
          options: const [
            SegmentOption(SchemeChoice.system, 'System', icon: Icons.brightness_auto_rounded),
            SegmentOption(SchemeChoice.light, 'Light', icon: Icons.light_mode_rounded),
            SegmentOption(SchemeChoice.dark, 'Dark', icon: Icons.dark_mode_rounded),
          ],
        ),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: Motion.reduced(context) ? Duration.zero : Motion.medium,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
          child: Text(
            note,
            key: ValueKey(note),
            style: t.caption.copyWith(color: c.text3),
          ),
        ),
        const SizedBox(height: 20),
        const _Label('Accent'),
        Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Accent',
          child: LayoutBuilder(
            builder: (context, constraints) {
              const gap = 8.0;
              final width = (constraints.maxWidth - gap * 2) / 3;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final accent in Accent.values)
                    SizedBox(
                      width: width,
                      child: _AccentOption(accent: accent, selected: accent == appearance.accent, onTap: () => notifier.setAccent(accent)),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// One accent to pick: a dot in its colour for the scheme on show, with a
/// check in it once chosen, and its name.
class _AccentOption extends StatelessWidget {
  const _AccentOption({required this.accent, required this.selected, required this.onTap});

  final Accent accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final tones = c.isDark ? accent.dark : accent.light;
    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      label: accent.label,
      onTap: selected ? null : onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: selected
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap();
              },
        haptic: false,
        scale: 0.96,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: Motion.medium,
          curve: Motion.out,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: selected ? c.tintOver(tones.accent, 0.08) : c.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? tones.accent : c.line, width: 1.5),
          ),
          child: Row(
            children: [
              AnimatedScale(
                scale: selected ? 1.12 : 1,
                duration: const Duration(milliseconds: 320),
                curve: Motion.pop,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(color: tones.accent, shape: BoxShape.circle),
                  child: AnimatedScale(
                    scale: selected ? 1 : 0,
                    duration: const Duration(milliseconds: 320),
                    curve: Motion.pop,
                    child: Icon(Icons.check_rounded, size: 15, color: tones.onAccent),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(accent.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.t.smallStrong),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DataSection extends ConsumerWidget {
  const _DataSection();

  Future<void> _confirm(BuildContext context) async {
    final deleted = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      // Closed with its buttons only, so a delete under way can't be swiped away.
      isDismissible: false,
      enableDrag: false,
      builder: (_) => const _DeleteDataSheet(),
    );
    if (deleted == true && context.mounted) restartApp(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = context.t;
    final trips = ref.watch(tripsProvider);
    final luggages = ref.watch(luggagesProvider);
    final items = luggages.fold(0, (sum, bag) => sum + bag.itemCount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Kept on this phone: ${_count(trips.length, 'trip')}, ${_count(luggages.length, 'bag')} and ${_count(items, 'item')}.',
          style: t.small.copyWith(color: c.text2),
        ),
        const SizedBox(height: 16),
        // Sealed records whose trip was deleted, here or by someone it was
        // shared with, which no trip leads to any more.
        const KeptGuardRecords(bottom: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            AppButton.secondary(label: 'Save a backup', icon: Icons.save_alt_rounded, onPressed: () => saveBackupFile(context)),
            AppButton.quiet(
              label: 'Restore a backup',
              icon: Icons.settings_backup_restore_rounded,
              onPressed: () => restoreBackupFile(context, ref),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(privacyNote, style: t.caption.copyWith(color: c.text3)),
        const SizedBox(height: 16),
        _DangerButton(label: 'Delete all data', icon: Icons.delete_forever_rounded, onPressed: () => _confirm(context)),
      ],
    );
  }
}

/// Outlined in red: a way into something destructive, short of doing it.
class _DangerButton extends StatelessWidget {
  const _DangerButton({required this.label, required this.icon, required this.onPressed});

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: Pressable(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.dangerSolid.withValues(alpha: 0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: c.danger),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(fontFamily: uiFont, fontSize: 15, fontWeight: FontWeight.w600, color: c.danger),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks before deleting everything, then deletes it.
class _DeleteDataSheet extends ConsumerStatefulWidget {
  const _DeleteDataSheet();

  @override
  ConsumerState<_DeleteDataSheet> createState() => _DeleteDataSheetState();
}

class _DeleteDataSheetState extends ConsumerState<_DeleteDataSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _run() async {
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await ref.read(dataDeleterProvider).deleteLocalData();
      unawaited(HapticFeedback.heavyImpact());
      if (mounted) Navigator.of(context).pop(true);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = err is DeleteDataError ? err.message : 'Something went wrong. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return PopScope(
      canPop: !_busy,
      child: Semantics(
        container: true,
        label: 'Delete all data?',
        explicitChildNodes: true,
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 28, 24, 20 + MediaQuery.paddingOf(context).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconTile(icon: Icons.delete_forever_rounded, size: 52, color: c.danger),
              ),
              const SizedBox(height: 16),
              Semantics(header: true, child: Text('Delete all data?', style: t.headline)),
              const SizedBox(height: 8),
              Text(
                'Every trip and bag is deleted from this phone, with their items, photos, packing lists, claim packs, “if found” tags '
                'and tag guard records. No copy is kept anywhere else.',
                style: t.body.copyWith(color: c.textBody, fontSize: 15),
              ),
              const SizedBox(height: 10),
              Text(
                'Your theme stays. This can’t be undone, so save a backup first if you want to keep a copy.',
                style: t.body.copyWith(color: c.textBody, fontSize: 15),
              ),
              Reveal(
                alignment: Alignment.topCenter,
                child: _error == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Notice(message: _error!, tone: NoticeTone.error),
                      ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: AppButton.secondary(
                      label: 'Cancel',
                      large: true,
                      expand: true,
                      onPressed: _busy ? null : () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppButton.danger(
                      label: _busy ? 'Deleting…' : 'Delete all',
                      large: true,
                      expand: true,
                      busy: _busy,
                      onPressed: _run,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The app's name and version, and where product details come from, at the
/// foot of the page.
class _About extends ConsumerWidget {
  const _About();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = context.t;
    final version = ref.watch(appVersionProvider).value;
    return Rise(
      index: 6,
      child: Padding(
        padding: const EdgeInsets.only(top: 36),
        child: Column(
          children: [
            const Illustration(Ill.settings, height: 120, animate: false),
            const SizedBox(height: 12),
            Text('Bagtrail', style: t.smallStrong.copyWith(color: c.text2)),
            const SizedBox(height: 2),
            AnimatedOpacity(
              opacity: version == null ? 0 : 1,
              duration: Motion.medium,
              child: Text(
                version == null ? ' ' : 'Version $version',
                style: t.mono(size: 12, weight: FontWeight.w500, color: c.text3),
              ),
            ),
            const SizedBox(height: 8),
            const ProductCredit(textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
