import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'storage/app_storage.dart';
import 'storage/record_store.dart';

/// The app's storage, opened in `main` and passed in with an override.
final appStorageProvider = Provider<AppStorage>(
  (ref) => throw UnimplementedError('appStorageProvider is overridden in main and in tests.'),
);

final recordStoreProvider = Provider<RecordStore>((ref) => ref.watch(appStorageProvider).records);

/// The app's version, like `1.4.0`, read in `main` and passed in with an
/// override. Null in tests.
final appReleaseProvider = Provider<String?>((ref) => null);

/// The time now. Tests override it to fix the clock.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Rebuilds the calling provider whenever any of [keys] is written.
///
/// ```dart
/// final tripsProvider = Provider<List<Trip>>((ref) {
///   watchRecords(ref, [StorageKeys.trips]);
///   return ref.watch(tripsRepositoryProvider).trips();
/// });
/// ```
void watchRecords(Ref ref, Iterable<String> keys) {
  final store = ref.watch(recordStoreProvider);
  for (final key in keys) {
    ref.onDispose(store.listen(key, ref.invalidateSelf));
  }
}
