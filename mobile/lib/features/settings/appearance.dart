import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../core/storage/keys.dart';
import '../../ui/theme/tokens.dart';

/// Light, dark, or whatever the phone is set to. The names are what
/// `app_appearance` stores.
enum SchemeChoice {
  system,
  light,
  dark;

  static SchemeChoice? fromName(Object? name) => switch (name) {
    'system' => system,
    'light' => light,
    'dark' => dark,
    _ => null,
  };

  ThemeMode get themeMode => switch (this) {
    system => ThemeMode.system,
    light => ThemeMode.light,
    dark => ThemeMode.dark,
  };
}

/// How the app looks, as the `app_appearance` record keeps it.
class Appearance {
  const Appearance({this.scheme = SchemeChoice.dark, this.accent = Accent.fallback});

  factory Appearance.fromJson(Object? json) {
    final map = asMap(json) ?? const {};
    return Appearance(
      scheme: SchemeChoice.fromName(map['scheme']) ?? defaults.scheme,
      accent: Accent.fromName(map['accent']) ?? defaults.accent,
    );
  }

  /// Dark, as the app always was, until the traveller picks something else.
  static const defaults = Appearance();

  final SchemeChoice scheme;
  final Accent accent;

  JsonMap toJson() => {'scheme': scheme.name, 'accent': accent.name};

  Appearance copyWith({SchemeChoice? scheme, Accent? accent}) => Appearance(scheme: scheme ?? this.scheme, accent: accent ?? this.accent);
}

class AppearanceNotifier extends Notifier<Appearance> {
  @override
  Appearance build() {
    watchRecords(ref, [StorageKeys.appearance]);
    return Appearance.fromJson(ref.watch(recordStoreProvider).readJson(StorageKeys.appearance));
  }

  void setScheme(SchemeChoice scheme) => _save(state.copyWith(scheme: scheme));

  void setAccent(Accent accent) => _save(state.copyWith(accent: accent));

  void _save(Appearance next) => ref.read(recordStoreProvider).writeJson(StorageKeys.appearance, next.toJson());
}

final appearanceProvider = NotifierProvider<AppearanceNotifier, Appearance>(AppearanceNotifier.new);
