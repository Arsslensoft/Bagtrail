import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/customs/advisor.dart';
import 'package:bagtrail/features/customs/customs_flow.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import 'customs_harness.dart';

void main() {
  setUpAll(TestWidgetsFlutterBinding.ensureInitialized);

  ProviderContainer launch(AppStorage storage) {
    final container = ProviderContainer(overrides: testOverrides(storage: storage));
    addTearDown(container.dispose);
    return container;
  }

  final sydney = makeTrip(
    id: 'trip-1',
    change: (t) => t.copyWith(toAirportCode: 'syd'),
  );
  final bags = [
    makeLuggage(
      products: [
        makeProduct(name: 'Vodka'),
        makeProduct(id: 'p2', name: 'Dark chocolate'),
      ],
    ),
    makeLuggage(
      id: 'bag-2',
      products: [makeProduct(id: 'p3', name: 'Socks')],
    ),
  ];

  /// Reads [provider] once the destination airport has been looked up.
  Future<T> settled<T>(ProviderContainer container, ProviderListenable<T> provider) async {
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);
    await pumpEventQueue();
    return container.read(provider);
  }

  group('the trip page customs state', () {
    test('reads where the trip arrives, or where it leaves from with one airport', () async {
      final container = launch(seedTrips(trips: [sydney]));
      final destination = await settled(container, customsDestinationProvider('trip-1'));
      expect(
        (destination.code, destination.countryCode, destination.arriving, destination.label),
        ('SYD', 'AU', 'Arriving in Sydney', 'Sydney (SYD)'),
      );

      final oneAirport = launch(
        seedTrips(
          trips: [
            makeTrip(
              id: 'trip-1',
              change: (t) => t.copyWith(fromAirportCode: 'ZZZ'),
            ),
          ],
        ),
      );
      final unknown = await settled(oneAirport, customsDestinationProvider('trip-1'));
      expect((unknown.code, unknown.arriving, unknown.label), ('ZZZ', 'Arriving at ZZZ', 'ZZZ'));

      final none = launch(seedTrips(trips: [makeTrip(id: 'trip-1')]));
      expect(none.read(customsDestinationProvider('trip-1')).arriving, 'Add a destination for local rules');
    });

    test('tags each item with the rules for the destination and counts what to declare', () async {
      final container = launch(seedTrips(trips: [sydney], luggages: bags));
      final tags = await settled(container, tripCustomsTagsProvider('trip-1'));
      expect([for (final tag in tags['p2']!) tag.id], ['declare', 'biosecurity', 'strict-quarantine']);
      expect(tags['p3'], isEmpty);
      expect(container.read(tripDeclareCountProvider('trip-1')), 2);
      expect(declareCountFor(bags[0], tags), 2);
      expect(declareCountFor(bags[1], tags), 0);
      expect(container.read(luggageCustomsTagsProvider('bag-2')), {'p3': <ProductCustomsTag>[]});
    });

    test('sums the tags, the most severe and the most common first', () async {
      final container = launch(seedTrips(trips: [sydney], luggages: bags));
      final summary = await settled(container, customsTagSummaryProvider('trip-1'));
      expect([for (final s in summary) '${s.count} ${s.tag.id}'], ['2 declare', '1 strict-quarantine', '1 duty', '1 biosecurity']);
    });

    test('runs the check again once the linked outbound trip leaves at another time', () async {
      // Home to Canada: CAD 200 after 24 hours abroad, CAD 800 after 48.
      final outbound = makeTrip(
        id: 'trip-0',
        change: (t) => t.copyWith(direction: TripDirection.outgoing, departureAt: '2026-11-01T08:00:00.000Z'),
      );
      final home = makeTrip(
        id: 'trip-1',
        change: (t) => t.copyWith(
          fromAirportCode: 'cdg',
          toAirportCode: 'yyz',
          direction: TripDirection.incoming,
          outboundTripId: 'trip-0',
          arrivalAt: '2026-11-02T14:00:00.000Z',
        ),
      );
      final container = launch(seedTrips(trips: [outbound, home], luggages: bags));
      final subscription = container.listen(customsFlowProvider('trip-1'), (_, _) {});
      addTearDown(subscription.close);
      double? limit() => container.read(cachedCustomsAnalysisProvider('trip-1'))?.allowance?.goods?.limit;

      await container.read(customsFlowProvider('trip-1').notifier).run();
      expect(limit(), 200);

      container.read(tripsRepositoryProvider).updateTrip('trip-0', (t) => t.copyWith(departureAt: '2026-10-28T08:00:00.000Z'));
      expect(limit(), isNull);

      await container.read(customsFlowProvider('trip-1').notifier).run();
      expect(limit(), 800);
    });

    test('keeps a result while the bags stay as they were', () async {
      final container = launch(seedTrips(trips: [sydney], luggages: bags));
      final subscription = container.listen(customsFlowProvider('trip-1'), (_, _) {});
      addTearDown(subscription.close);
      expect(container.read(cachedCustomsAnalysisProvider('trip-1')), isNull);

      await container.read(customsFlowProvider('trip-1').notifier).run();
      final flow = container.read(customsFlowProvider('trip-1'));
      expect(flow.analyzing, isFalse);
      expect(flow.analysis?.borderAgencyName, contains('Australian Border Force'));
      expect(container.read(cachedCustomsAnalysisProvider('trip-1'))?.summary, flow.analysis!.summary);

      container.read(tripsRepositoryProvider).updateProductQuantity('bag-2', 'p3', 3);
      expect(container.read(cachedCustomsAnalysisProvider('trip-1')), isNull);
    });
  });
}
