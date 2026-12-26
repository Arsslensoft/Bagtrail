import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/backup/records.dart';
import 'package:bagtrail/features/backup/replica.dart';

/// A phone for merge tests: its own records in memory, its own clock, and
/// the repository the screens save through.
class TestPhone {
  TestPhone(this.node, {RecordStore? store, DateTime Function()? wall})
    : store = store ?? RecordStore.memory(),
      _wall = wall ?? (() => DateTime.utc(2026, 10, 15, 8)) {
    repo = TripsRepository(this.store, now: () => now);
    replica = Replica(this.store, node: node, wall: () => now);
  }

  final String node;
  final RecordStore store;
  final DateTime Function() _wall;

  /// Moves this phone's clock on by [skew] from the wall clock.
  Duration skew = Duration.zero;
  late final TripsRepository repo;
  late final Replica replica;

  DateTime get now => _wall().add(skew);

  /// Everything the records hold, in one text that is the same on two
  /// phones with the same data.
  String get snapshot => canonicalJson(LocalRecords(store).read());
}

/// Restores everything on [from] onto [to], as a backup file of it does.
void send(TestPhone from, TestPhone to) => to.replica.receive(from.replica.records());

/// Both ways.
void meet(TestPhone a, TestPhone b) {
  send(a, b);
  send(b, a);
}
