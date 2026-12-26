import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/data/trips_repository.dart';
import 'package:bagtrail/features/return_check/return_check_card.dart';
import 'package:bagtrail/features/return_check/store.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/router.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../packing/screen_helpers.dart';

final _out = makeTrip(
  id: 'out',
  name: 'Lisbon',
  change: (t) => t.copyWith(fromAirportCode: 'CDG', toAirportCode: 'LIS', departureAt: '2026-11-02T08:00:00Z'),
);
final _back = makeTrip(
  id: 'back',
  name: 'Lisbon home',
  change: (t) =>
      t.copyWith(direction: TripDirection.incoming, fromAirportCode: 'LIS', toAirportCode: 'CDG', departureAt: '2026-11-09T18:00:00Z'),
);

final _outBag = makeLuggage(
  id: 'out-bag',
  tripId: 'out',
  name: 'Suitcase',
  products: [
    makeProduct(id: 'charger', barcode: 'item:phone charger', name: 'Phone charger'),
    makeProduct(id: 'socks', barcode: 'item:socks', name: 'Socks', quantity: 4),
    makeProduct(id: 'cream', barcode: '400', name: 'Sun cream'),
  ],
);
final _backBag = makeLuggage(
  id: 'back-bag',
  tripId: 'back',
  name: 'Suitcase home',
  products: [
    makeProduct(id: 'b-charger', barcode: 'item:phone charger', name: 'Phone charger'),
    makeProduct(id: 'b-socks', barcode: 'item:socks', name: 'Socks', quantity: 3),
    makeProduct(id: 'b-wine', barcode: '560', name: 'Port wine'),
  ],
);

AppStorage _storage({List<Trip>? trips, List<Luggage>? luggages}) => seededStorage(
  trips: trips ?? [_out, _back],
  luggages: luggages ?? [_outBag, _backBag],
  records: {StorageKeys.returnChecks: <String, Object?>{}},
);

void main() {
  Future<ProviderContainer> open(WidgetTester tester, {AppStorage? storage}) async {
    useTallWindow(tester);
    final (container, _) = await pumpApp(tester, location: Routes.returnCheck('back'), storage: storage ?? _storage());
    await tester.pumpAndSettle();
    return container;
  }

  Finder heading(String text) =>
      find.byWidgetPredicate((w) => w is Semantics && (w.properties.header ?? false) && w.child is Text && (w.child! as Text).data == text);

  group('return check page', () {
    testWidgets('shows what is not packed yet and lets the traveller tick items off or leave them', (tester) async {
      final container = await open(tester);

      expect(heading('Return check'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('2 not packed yet'), findsOneWidget);
      final missing = labelled('Not packed yet');
      expect(inside(missing, find.text('3 of 4 packed')), findsOneWidget);
      expect(inside(labelled('Packed'), find.text('In Suitcase home')), findsOneWidget);

      await tapAndSettle(tester, inside(missing, find.bySemanticsLabel('Packed Sun cream')));
      await tapAndSettle(tester, inside(missing, find.bySemanticsLabel('Leaving Socks behind')));

      expect(find.text('3/3'), findsOneWidget);
      expect(find.text('Nothing left behind'), findsOneWidget);
      expect(inside(labelled('Packed'), find.text('Ticked off by hand')), findsOneWidget);
      final marks = container.read(returnCheckStoreProvider).getReturnMarks('back');
      expect(marks.ticked, ['sun cream']);
      expect(marks.leaving, ['sock']);

      await tapAndSettle(tester, inside(labelled('Staying behind'), find.bySemanticsLabel('Undo leaving Socks behind')));
      expect(inside(labelled('Not packed yet'), find.text('Socks ×4')), findsOneWidget);
      expect(container.read(returnCheckStoreProvider).getReturnMarks('back').leaving, isEmpty);
    });

    testWidgets('lists what is new on the way back and marks it as bought on the trip', (tester) async {
      final container = await open(tester);

      final extra = labelled('New on the way back');
      expect(inside(extra, find.text('Port wine')), findsOneWidget);
      ToggleChip chip() => tester.widget<ToggleChip>(inside(extra, find.byType(ToggleChip)));
      expect(chip().semanticLabel, 'Port wine bought on this trip');
      expect(chip().selected, isFalse);

      await tapAndSettle(tester, inside(extra, find.bySemanticsLabel('Port wine bought on this trip')));

      expect(chip().selected, isTrue);
      final wine = container.read(tripsRepositoryProvider).luggageById('back-bag')!.products.firstWhere((p) => p.id == 'b-wine');
      expect(wine.boughtOnTrip, isTrue);
    });

    testWidgets('lets the traveller compare with another outgoing trip', (tester) async {
      final porto = makeTrip(
        id: 'porto',
        name: 'Porto weekend',
        change: (t) => t.copyWith(fromAirportCode: 'CDG', toAirportCode: 'OPO', departureAt: '2026-10-01T08:00:00Z'),
      );
      final container = await open(tester, storage: _storage(trips: [_out, porto, _back]));

      expect(find.textContaining('went out on Lisbon,', findRichText: true), findsOneWidget);
      await tapAndSettle(tester, find.bySemanticsLabel('Change'));
      expect(find.text('Which trip did you fly out on?'), findsOneWidget);
      final lisbon = tester.getSemantics(find.bySemanticsLabel(RegExp('^Lisbon, ')));
      expect(lisbon, isSemantics(isButton: true, hasToggledState: true, isToggled: true));
      await tapAndSettle(tester, find.bySemanticsLabel(RegExp('^Porto weekend')));

      expect(find.textContaining('went out on Porto weekend,', findRichText: true), findsOneWidget);
      expect(container.read(tripsRepositoryProvider).tripById('back')!.outboundTripId, 'porto');
      expect(find.text('Nothing to check'), findsOneWidget);
    });

    testWidgets('runs on return trips only', (tester) async {
      useTallWindow(tester);
      await pumpApp(tester, location: Routes.returnCheck('out'), storage: _storage());
      await tester.pumpAndSettle();

      expect(find.text('The return check runs on a return trip.'), findsOneWidget);
    });
  });

  group('return check card', () {
    Future<(ProviderContainer, GoRouter)> host(WidgetTester tester, String tripId, {AppStorage? storage}) => pumpCardHost(
      tester,
      location: Routes.trip(tripId),
      storage: storage ?? _storage(),
      host: (state) => ReturnCheckCard(tripId: state.pathParameters['tripId']!),
    );

    testWidgets('shows on a return trip with what is still missing', (tester) async {
      await host(tester, 'back');

      expect(find.text('2 items not packed yet'), findsOneWidget);
      await tapAndSettle(tester, find.bySemanticsLabel(RegExp('^Return check')));

      expect(heading('Return check'), findsOneWidget);
    });

    testWidgets('shows on the outgoing trip, leading to its return trip', (tester) async {
      final (_, router) = await host(tester, 'out');

      expect(find.text('Lisbon home: 2 items not packed yet'), findsOneWidget);
      await tapAndSettle(tester, find.bySemanticsLabel(RegExp('^Return check')));

      expect(heading('Return check'), findsOneWidget);
      expect(currentPath(router), '/trips/back/return');
    });

    testWidgets('plans the way back from an outgoing trip with no return trip yet', (tester) async {
      final (container, router) = await host(
        tester,
        'out',
        storage: _storage(trips: [_out], luggages: [_outBag]),
      );

      await tapAndSettle(tester, find.bySemanticsLabel(RegExp('Plan the way back')));

      expect(heading('Return check'), findsOneWidget);
      final repository = container.read(tripsRepositoryProvider);
      final created = repository.trips().firstWhere((t) => t.id != 'out');
      expect((created.name, created.direction, created.outboundTripId), ('Lisbon (return)', TripDirection.incoming, 'out'));
      expect(currentPath(router), '/trips/${created.id}/return');
      expect(find.text('0/3'), findsOneWidget);
      expect(repository.luggagesByTrip(created.id).map((l) => l.name), ['Suitcase']);
    });

    testWidgets('stays away from trips with nothing to compare', (tester) async {
      await host(
        tester,
        'back',
        storage: _storage(trips: [_back], luggages: [_backBag]),
      );

      expect(find.byType(LinkCard), findsNothing);
      expect(find.textContaining('Return check'), findsNothing);
    });
  });
}
