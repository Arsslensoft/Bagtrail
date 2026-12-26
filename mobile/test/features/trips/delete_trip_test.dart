import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/features/trips/delete_trip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../tag_guard/guard_test_kit.dart';

void main() {
  testWidgets('deletes the trip with its tag guard record', (tester) async {
    final container = await pumpScreen(
      tester,
      Consumer(
        builder: (context, ref, _) => TextButton(onPressed: () => deleteTrip(ref, 'trip-1'), child: const Text('Delete')),
      ),
      storage: guardStorage(
        trips: [makeTrip()],
        luggages: [makeLuggage(id: 'bag-1')],
        record: guardRecordJson(),
      ),
      overrides: GuardFakes().overrides,
    );

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(container.read(tripsRepositoryProvider).trips(), isEmpty);
    expect(container.read(guardStoreProvider).guardRecordTripIds(), isEmpty);
  });
}
