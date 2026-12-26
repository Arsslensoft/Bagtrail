import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/theme/app_theme.dart';
import '../settings/appearance.dart';
import 'app_lock.dart';
import 'lock_screen.dart';

/// The root of the app. With the lock off it starts the app at once. With
/// the lock on, the records are still sealed, so it shows only the lock
/// screen, in the traveller's colours, and starts the app once it opens:
/// nothing that reads the trips runs before then.
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.lock, required this.appearance, required this.start, required this.app});

  final AppLock lock;

  /// How the app looks, which stays readable while locked.
  final Appearance appearance;

  /// Starts the app: `main`'s steps after the records are read. Called once.
  final ProviderContainer Function() start;

  /// The app, shown under the container [start] made.
  final Widget app;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  ProviderContainer? _container;

  bool get _shut => widget.lock.locked || widget.lock.damaged;

  @override
  void initState() {
    super.initState();
    if (_shut) {
      widget.lock.addListener(_changed);
    } else {
      _container = widget.start();
    }
  }

  void _changed() {
    if (_shut || _container != null) return;
    widget.lock.removeListener(_changed);
    setState(() => _container = widget.start());
  }

  @override
  void dispose() {
    widget.lock.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final container = _container;
    if (container != null) return UncontrolledProviderScope(container: container, child: widget.app);
    final accent = widget.appearance.accent;
    return MaterialApp(
      title: 'Bagtrail',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light, accent),
      darkTheme: buildAppTheme(Brightness.dark, accent),
      themeMode: widget.appearance.scheme.themeMode,
      home: LockScreen(lock: widget.lock),
    );
  }
}

/// Covers the app with the lock screen whenever the lock is up, and tells
/// the lock when the app goes to the background and comes back, for
/// auto-lock. The app underneath keeps its screens and what was typed, but
/// isn't painted, can't be focused or tapped, and screen readers skip it.
/// Its snackbars go as the lock comes up, and none it shows later reach
/// the lock screen, so an Undo can't be pressed past the PIN; the back
/// button doesn't reach it either.
class LockCover extends ConsumerStatefulWidget {
  const LockCover({super.key, required this.child, this.onErased});

  final Widget child;

  /// Called after everything was erased from the lock screen.
  final VoidCallback? onErased;

  @override
  ConsumerState<LockCover> createState() => _LockCoverState();
}

class _LockCoverState extends ConsumerState<LockCover> with WidgetsBindingObserver {
  late final AppLock _lock = ref.read(appLockProvider);
  late bool _shut = _lock.locked;
  final _lockNavigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lock.addListener(_changed);
  }

  @override
  void dispose() {
    _lock.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _changed() {
    final shut = _lock.locked;
    if (shut == _shut) return;
    if (shut) {
      // Closes the keyboard, and keeps what was typed out of reach.
      FocusManager.instance.primaryFocus?.unfocus();
      // The app's snackbars, which would show over the lock screen too, with their Undo.
      ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    }
    setState(() => _shut = shut);
  }

  /// While locked, the back button closes the lock screen's own sheets,
  /// then leaves the app as it would, but never goes back in the app
  /// underneath. This observer is added before the router's, which is
  /// below it, so it is asked first.
  @override
  Future<bool> didPopRoute() async {
    if (!_shut) return false;
    if (await _lockNavigator.currentState?.maybePop() ?? false) return true;
    await SystemNavigator.pop().catchError((Object err) => debugPrint('Could not leave the app: $err'));
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
        _lock.wentToBackground();
      case AppLifecycleState.resumed:
        _lock.returnedToForeground();
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ExcludeFocus(
        excluding: _shut,
        child: TickerMode(
          enabled: !_shut,
          child: Offstage(offstage: _shut, child: widget.child),
        ),
      ),
      if (_shut)
        // A messenger of its own, so the app's snackbars don't show on the lock screen's scaffold.
        ScaffoldMessenger(
          // A navigator of its own, for the lock screen's sheets and its text field's overlay.
          child: Navigator(
            key: _lockNavigator,
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => LockScreen(lock: _lock, onErased: widget.onErased),
            ),
          ),
        ),
    ],
  );
}
