import 'dart:io';

import 'package:bagtrail/core/storage/record_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('records'));
  tearDown(() async => dir.delete(recursive: true));

  File file(String name) => File('${dir.path}${Platform.pathSeparator}$name');

  test('reads one file per key, named with the key encoded as in a URL', () async {
    await file('trips_data.json').writeAsString('[{"id":"t1"}]');
    await file('a%20b.json').writeAsString('"spaced"');
    final store = await RecordStore.open(dir);
    expect(store.get('trips_data'), '[{"id":"t1"}]');
    expect(store.get('a b'), '"spaced"');
  });

  test('writes through a temp file and leaves no temp file behind', () async {
    final store = await RecordStore.open(dir);
    store.set('trips_data', '[1]');
    store.set('trips_data', '[1,2]');
    expect(store.get('trips_data'), '[1,2]');
    await store.flush();
    expect(await file('trips_data.json').readAsString(), '[1,2]');
    expect(await file('trips_data.json.tmp').exists(), isFalse);
  });

  test('recovers a complete temp file left by a write cut off after the old file went', () async {
    await file('luggages_data.json.tmp').writeAsString('[{"id":"l1"}]');
    final store = await RecordStore.open(dir);
    expect(store.get('luggages_data'), '[{"id":"l1"}]');
    await store.flush();
    expect(await file('luggages_data.json').readAsString(), '[{"id":"l1"}]');
  });

  test('prefers the record over a stale temp file', () async {
    await file('k.json').writeAsString('"new"');
    await file('k.json.tmp').writeAsString('"old"');
    final store = await RecordStore.open(dir);
    expect(store.get('k'), '"new"');
  });

  test('tells listeners about writes to their key', () {
    final store = RecordStore.memory();
    var calls = 0;
    final stop = store.listen('a', () => calls++);
    store.set('a', '1');
    store.set('b', '1');
    expect(calls, 1);
    stop();
    store.set('a', '2');
    expect(calls, 1);
  });

  test('clear deletes everything but the kept keys, on disk too', () async {
    await file('trips_data.json').writeAsString('[]');
    await file('app_appearance.json').writeAsString('{}');
    final store = await RecordStore.open(dir);
    store.set('luggages_data', '[]');
    await store.clear(keep: {'app_appearance'});
    expect(store.get('trips_data'), isNull);
    expect(store.get('luggages_data'), isNull);
    expect(store.get('app_appearance'), '{}');
    expect(await file('trips_data.json').exists(), isFalse);
    expect(await file('luggages_data.json').exists(), isFalse);
    expect(await file('app_appearance.json').exists(), isTrue);
    // Writes go to disk again once it is done.
    store.set('trips_data', '[1]');
    await store.flush();
    expect(await file('trips_data.json').readAsString(), '[1]');
  });
}
