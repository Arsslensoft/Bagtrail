/// Keeps the widgets' copy of the departure board in step with the trips.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';

import '../../core/providers.dart';
import '../../data/trips_repository.dart';
import '../app_lock/app_lock.dart';
import 'board.dart';

/// The App Group Runner and the widget extension share on iOS.
const boardAppGroup = 'group.com.arsslensoft.bagtrail';

/// The key the snapshot is kept under, in the App Group's `UserDefaults`
/// on iOS and home_widget's `SharedPreferences` on Android.
const boardDataKey = 'departure_board';

/// The iOS widget's kind, in `DepartureBoard.swift`.
const boardIOSKind = 'DepartureBoard';

/// The Android widget's provider class.
const boardAndroidProvider = 'com.arsslensoft.bagtrail.DepartureBoardWidget';

/// Where the widgets read the board. Tests replace it.
abstract interface class BoardSurface {
  /// Saves the snapshot as JSON text, or clears it when null.
  Future<void> save(String? json);

  /// Asks the widgets to draw again.
  Future<void> reload();

  /// The link of the widget whose tap opened the app, if one did.
  Future<Uri?> launchedFrom();

  /// The links of widgets tapped while the app runs.
  Stream<Uri?> get taps;
}

/// The board through home_widget.
class HomeWidgetBoardSurface implements BoardSurface {
  Future<void>? _ready;

  Future<void> _setUp() => _ready ??= HomeWidget.setAppGroupId(boardAppGroup);

  @override
  Future<void> save(String? json) async {
    await _setUp();
    await HomeWidget.saveWidgetData<String>(boardDataKey, json);
  }

  @override
  Future<void> reload() async {
    await _setUp();
    await HomeWidget.updateWidget(iOSName: boardIOSKind, qualifiedAndroidName: boardAndroidProvider);
  }

  @override
  Future<Uri?> launchedFrom() async {
    await _setUp();
    return HomeWidget.initiallyLaunchedFromHomeWidget();
  }

  @override
  Stream<Uri?> get taps => HomeWidget.widgetClicked;
}

final boardSurfaceProvider = Provider<BoardSurface>((ref) => HomeWidgetBoardSurface());

/// Writes the board for the widgets, only when it changed.
class BoardWriter {
  BoardWriter(this._surface);

  final BoardSurface _surface;

  /// What was written last; null before the first write.
  String? _written;
  bool _wroteOnce = false;

  /// Writes runs one after another, so the last one always wins.
  Future<void> _queue = Future.value();

  /// Writes [snapshot] and reloads the widgets, unless it is what they
  /// already hold. Never throws.
  Future<void> write(BoardSnapshot? snapshot) {
    final json = snapshot == null ? null : jsonEncode(snapshot.toJson());
    return _queue = _queue.then((_) async {
      if (_wroteOnce && json == _written) return;
      try {
        await _surface.save(json);
        await _surface.reload();
        _written = json;
        _wroteOnce = true;
      } on Object catch (err) {
        debugPrint('Could not update the departure board: $err');
      }
    });
  }

  /// Clears the board, for deleting the data. Never throws.
  Future<void> clear() => write(null);
}

final boardWriterProvider = Provider<BoardWriter>((ref) => BoardWriter(ref.watch(boardSurfaceProvider)));

/// Keeps the widgets' board in step: watch it once, at the root of the app.
/// It writes now, after every change to the trips and bags, when the app
/// lock is turned on or off, and when the app comes back to the
/// foreground, since the next flight changes with the time.
final departureBoardSyncProvider = Provider<void>((ref) {
  final trips = ref.watch(tripsProvider);
  final luggages = ref.watch(luggagesProvider);
  final lock = ref.watch(appLockProvider);
  final private = lock.enabled;
  void changed() {
    if (lock.enabled != private) ref.invalidateSelf();
  }

  lock.addListener(changed);
  final resumed = OnResume(ref.invalidateSelf);
  WidgetsBinding.instance.addObserver(resumed);
  ref.onDispose(() {
    lock.removeListener(changed);
    WidgetsBinding.instance.removeObserver(resumed);
  });
  final snapshot = boardSnapshot(trips, ref.read(clockProvider)(), luggages: luggages, private: private);
  unawaited(ref.read(boardWriterProvider).write(snapshot));
});

/// Calls [onResume] when the app comes back to the foreground. An observer,
/// not an [AppLifecycleListener], which asserts on every state it skips.
class OnResume with WidgetsBindingObserver {
  OnResume(this.onResume);

  final VoidCallback onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume();
  }
}
