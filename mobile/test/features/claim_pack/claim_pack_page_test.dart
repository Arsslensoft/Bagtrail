import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/features/claim_pack/claim_pack_card.dart';
import 'package:bagtrail/features/claim_pack/claim_photos.dart';
import 'package:bagtrail/features/claim_pack/expense_sheet.dart';
import 'package:bagtrail/features/claim_pack/export_claim.dart';
import 'package:bagtrail/features/claim_pack/store.dart';
import 'package:bagtrail/features/claim_pack/types.dart';
import 'package:bagtrail/features/tag_guard/camera/capture.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/router.dart';
import 'package:bagtrail/ui/ui.dart' show undoWindow;
import 'package:bagtrail/utils/share_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_media_picker.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/pdf_reader.dart';
import '../../helpers/test_app.dart';
import '../packing/screen_helpers.dart';

/// A real JPEG, so the PDF embeds the photo.
final _jpeg = base64Decode(
  '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////'
  'wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AKp//2Q==',
);

final _trip = makeTrip(
  name: 'Tokyo',
  change: (t) => t.copyWith(arrivalAt: '2026-10-10T20:00:00Z'),
);
final _bag = makeLuggage(
  name: 'Blue suitcase',
  products: [
    makeProduct(
      id: 'cam',
      barcode: 'item:camera',
      name: 'Camera',
      change: (p) => p.copyWith(value: 649.9, currency: 'EUR', photoId: 'cam-photo'),
    ),
    makeProduct(id: 'tee', barcode: 'item:t-shirt', name: 'T-shirt', quantity: 3),
  ],
);

/// Keeps the claim each PDF is made from, and makes it as the app does.
class _Exporter extends ClaimExporter {
  _Exporter({
    required super.guards,
    required super.guardPhotos,
    required super.itemPhotos,
    required super.claimPhotos,
    required super.sharer,
    required super.fonts,
  });

  final exported = <ClaimRecord>[];
  final bookingReferences = <bool>[];

  @override
  Future<ShareResult> exportClaim(Trip? trip, Luggage luggage, ClaimRecord record, {Rect? origin, bool bookingReference = true}) {
    exported.add(record);
    bookingReferences.add(bookingReference);
    return super.exportClaim(trip, luggage, record, origin: origin, bookingReference: bookingReference);
  }
}

/// Keeps what would have gone to the share sheet.
class _Sharer extends FileSharer {
  _Sharer(super.storage);

  final shared = <(ShareableFile, ShareCopy)>[];

  @override
  Future<ShareResult> shareFile(ShareableFile file, ShareCopy copy, {Rect? origin}) async {
    shared.add((file, copy));
    return ShareResult.shared;
  }
}

void main() {
  late AppStorage storage;
  late FakeMediaPicker picker;
  late _Sharer sharer;
  late _Exporter exporter;

  /// Holds each photo while it is prepared, until it completes.
  Completer<void>? holdPhoto;

  setUp(() {
    storage = seededStorage(trips: [_trip], luggages: [_bag], records: {StorageKeys.claimPack: <String, Object?>{}});
    picker = FakeMediaPicker();
    sharer = _Sharer(storage);
    holdPhoto = null;
    exporter = _Exporter(
      guards: GuardStore(storage.records, now: () => testNow),
      guardPhotos: storage.guardPhotos,
      itemPhotos: storage.itemPhotos,
      claimPhotos: storage.claimPhotos,
      sharer: sharer,
      fonts: () async => testPdfFonts(),
    );
  });

  List<Override> overrides() => [
    picker.asOverride,
    photoPreparerProvider.overrideWithValue((picked) async {
      await holdPhoto?.future;
      return picked;
    }),
    claimExporterProvider.overrideWithValue(exporter),
  ];

  Future<ProviderContainer> open(WidgetTester tester) async {
    await storage.itemPhotos.save('cam-photo', Uint8List.fromList(_jpeg));
    useTallWindow(tester);
    final (container, _) = await pumpApp(tester, location: Routes.claim('trip-1', 'bag-1'), storage: storage, overrides: overrides());
    await tester.pumpAndSettle();
    return container;
  }

  Finder heading(String text) =>
      find.byWidgetPredicate((w) => w is Semantics && (w.properties.header ?? false) && w.child is Text && (w.child! as Text).data == text);

  /// Picks [bytes] as a saved photo through the camera-or-photos choice.
  Future<void> pickPhoto(WidgetTester tester, String button) async {
    picker.queueFile('photo.jpg', _jpeg);
    await tapAndSettle(tester, find.byWidgetPredicate((w) => w is TakeClaimPhotoButton && w.label == button));
    await tapAndSettle(tester, find.text('Use a saved photo'));
  }

  group('claim pack', () {
    testWidgets('opens from the bag page and shows what a claim still lacks', (tester) async {
      await storage.itemPhotos.save('cam-photo', Uint8List.fromList(_jpeg));
      await pumpCardHost(
        tester,
        location: Routes.luggage('trip-1', 'bag-1'),
        storage: storage,
        overrides: overrides(),
        host: (state) => ClaimPackCard(luggageId: state.pathParameters['luggageId']!),
      );

      await tapAndSettle(tester, find.bySemanticsLabel(RegExp('^Claim pack')));

      expect(heading('Claim pack'), findsOneWidget);
      final ready = labelled('Ready for a claim');
      expect(inside(ready, find.text('1 of 2 items have a value')), findsOneWidget);
      expect(inside(ready, find.text('Photo of the packed bag')), findsOneWidget);
      final contents = labelled('Contents');
      expect(inside(contents, find.bySemanticsLabel('T-shirt, no value yet')), findsOneWidget);
      expect(inside(contents, find.text('Total €649.90')), findsOneWidget);
    });

    testWidgets('adds a value from the contents list', (tester) async {
      await open(tester);

      await tapAndSettle(tester, find.bySemanticsLabel('T-shirt, no value yet'));
      final field = find.widgetWithText(TextField, 'Value of one');
      expect(field, findsOneWidget);
      await tester.enterText(field, '20');
      await tapAndSettle(tester, find.bySemanticsLabel('Done'));

      expect(find.bySemanticsLabel(RegExp(r'^T-shirt, .*60')), findsOneWidget);
    });

    testWidgets('records a delayed bag and says what to do by when', (tester) async {
      final container = await open(tester);

      await tapAndSettle(tester, find.bySemanticsLabel('Delayed'));
      expect(find.text('Report it to the airline'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Airline file reference'), 'hndlh12345');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final record = container.read(claimPackStoreProvider).getClaimRecord('bag-1');
      expect((record.status?.name, record.fileReference), ('delayed', 'HNDLH12345'));
      expect(find.text('Report it to the airline'), findsNothing);
      expect(find.text('Claim it as lost if still missing by 2026-10-31'), findsOneWidget);
    });

    testWidgets('saves what is typed once the typing pauses, without leaving the field', (tester) async {
      final container = await open(tester);
      ClaimRecord saved() => container.read(claimPackStoreProvider).getClaimRecord('bag-1');

      await tapAndSettle(tester, find.bySemanticsLabel('Delayed'));
      await tester.enterText(find.widgetWithText(TextField, 'Notes'), 'Handle torn off');
      expect(saved().notes, isNull);

      await tester.pump(const Duration(milliseconds: 500));
      expect(saved().notes, 'Handle torn off');
      expect(tester.testTextInput.hasAnyClients, isTrue);
    });

    testWidgets('saves what is typed at once when the app goes to the background', (tester) async {
      final container = await open(tester);

      await tapAndSettle(tester, find.bySemanticsLabel('Delayed'));
      await tester.enterText(find.widgetWithText(TextField, 'Deliver to / contact'), 'Hotel Gracery, Shinjuku');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);

      expect(container.read(claimPackStoreProvider).getClaimRecord('bag-1').deliveryAddress, 'Hotel Gracery, Shinjuku');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    testWidgets('saves what is typed when its fields go away', (tester) async {
      final container = await open(tester);

      await tapAndSettle(tester, find.bySemanticsLabel('Delayed'));
      await tester.enterText(find.widgetWithText(TextField, 'Notes'), 'Turned up after all');
      await tapAndSettle(tester, find.bySemanticsLabel('All fine'));

      expect(find.widgetWithText(TextField, 'Notes'), findsNothing);
      expect(container.read(claimPackStoreProvider).getClaimRecord('bag-1').notes, 'Turned up after all');
    });

    testWidgets('puts what is still being typed in the claim PDF', (tester) async {
      await open(tester);

      await tapAndSettle(tester, find.bySemanticsLabel('Delayed'));
      await tester.enterText(find.widgetWithText(TextField, 'Deliver to / contact'), 'Hotel Gracery, Shinjuku');
      await tester.tap(find.bySemanticsLabel('Create claim PDF'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await tester.pumpAndSettle();

      expect(exporter.exported.single.deliveryAddress, 'Hotel Gracery, Shinjuku');
      expect(sharer.shared, hasLength(1));
      expect(tester.testTextInput.hasAnyClients, isFalse);
    });

    testWidgets('logs a cost with its receipt', (tester) async {
      final container = await open(tester);

      await tapAndSettle(tester, find.bySemanticsLabel('Delayed'));
      await tapAndSettle(tester, find.bySemanticsLabel('Add a cost'));
      expect(find.text('Add a cost'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'What you bought'), 'Toothbrush and toothpaste');
      await tester.enterText(find.widgetWithText(TextField, 'Amount'), '7,40');
      await pickPhoto(tester, 'Photo of the receipt');
      expect(find.bySemanticsLabel('Receipt'), findsOneWidget);
      await tapAndSettle(tester, find.bySemanticsLabel('Save'));

      final saved = container.read(claimPackStoreProvider).getClaimRecord('bag-1').expenses.single;
      expect((saved.description, saved.amount, saved.category.name), ('Toothbrush and toothpaste', 7.4, 'toiletries'));
      expect(await storage.claimPhotos.load(saved.receiptPhotoId!), _jpeg);
      expect(find.text('Toothbrush and toothpaste'), findsOneWidget);
      expect(picker.calls, ['pickPhoto']);
    });

    testWidgets('lets go of a receipt still being prepared when its sheet is closed', (tester) async {
      final container = await open(tester);

      await tapAndSettle(tester, find.bySemanticsLabel('Delayed'));
      await tapAndSettle(tester, find.bySemanticsLabel('Add a cost'));
      holdPhoto = Completer<void>();
      picker.queueFile('photo.jpg', _jpeg);
      await tapAndSettle(tester, find.byWidgetPredicate((w) => w is TakeClaimPhotoButton && w.label == 'Photo of the receipt'));
      // Not settled: the button spins while the photo is held.
      await tester.tap(find.text('Use a saved photo'));
      await tester.pump(const Duration(seconds: 1));
      Navigator.of(tester.element(find.byType(ExpenseSheet))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(ExpenseSheet), findsNothing);

      holdPhoto!.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(container.read(claimPackStoreProvider).getClaimRecord('bag-1').expenses, isEmpty);
    });

    testWidgets('keeps photos of the packed bag', (tester) async {
      final container = await open(tester);
      List<String> photoIds() => container.read(claimPackStoreProvider).getClaimRecord('bag-1').packedPhotoIds;

      await pickPhoto(tester, 'Photo of the packed bag');

      expect(photoIds(), hasLength(1));
      expect(find.bySemanticsLabel('Packed bag photo'), findsOneWidget);
      expect(inside(labelled('Ready for a claim'), find.text('Photo of the packed bag')), findsOneWidget);
      final id = photoIds().single;

      await tapAndSettle(tester, find.bySemanticsLabel('Remove packed bag photo'));
      expect(photoIds(), isEmpty);
      expect(find.text('Removed the packed bag photo'), findsOneWidget);
      await tapAndSettle(tester, find.text('Undo'));
      expect(photoIds(), [id]);
      expect(find.bySemanticsLabel('Packed bag photo'), findsOneWidget);
      expect(await storage.claimPhotos.load(id), isNotNull);
    });

    testWidgets('deletes a packed bag photo for good once Undo has run out', (tester) async {
      final container = await open(tester);
      await pickPhoto(tester, 'Photo of the packed bag');
      final id = container.read(claimPackStoreProvider).getClaimRecord('bag-1').packedPhotoIds.single;

      await tapAndSettle(tester, find.bySemanticsLabel('Remove packed bag photo'));
      expect(await storage.claimPhotos.load(id), isNotNull, reason: 'Undo is still on offer');

      await tester.pump(undoWindow + const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Removed the packed bag photo'), findsNothing);
      expect(await storage.claimPhotos.load(id), isNull);
    });

    testWidgets('deletes a cost with an Undo, and its receipt once Undo has run out', (tester) async {
      final container = await open(tester);
      List<Expense> expenses() => container.read(claimPackStoreProvider).getClaimRecord('bag-1').expenses;
      await tapAndSettle(tester, find.bySemanticsLabel('Delayed'));
      await tapAndSettle(tester, find.bySemanticsLabel('Add a cost'));
      await tester.enterText(find.widgetWithText(TextField, 'What you bought'), 'Phone charger');
      await tester.enterText(find.widgetWithText(TextField, 'Amount'), '19');
      await pickPhoto(tester, 'Photo of the receipt');
      await tapAndSettle(tester, find.bySemanticsLabel('Save'));
      final receipt = expenses().single.receiptPhotoId!;

      await tapAndSettle(tester, find.text('Phone charger'));
      await tapAndSettle(tester, find.bySemanticsLabel('Delete'));
      expect(expenses(), isEmpty);
      expect(find.text('Deleted Phone charger'), findsOneWidget);
      await tapAndSettle(tester, find.text('Undo'));
      expect(expenses().single.receiptPhotoId, receipt);
      expect(find.text('Phone charger'), findsOneWidget);

      await tapAndSettle(tester, find.text('Phone charger'));
      await tapAndSettle(tester, find.bySemanticsLabel('Delete'));
      expect(await storage.claimPhotos.load(receipt), isNotNull, reason: 'Undo is still on offer');
      await tester.pump(undoWindow + const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(expenses(), isEmpty);
      expect(await storage.claimPhotos.load(receipt), isNull);
    });

    testWidgets('says which of the passenger\'s details go in the PDF, and leaves the booking reference out on request', (tester) async {
      storage = seededStorage(
        trips: [_trip],
        luggages: [
          _bag.copyWith(
            boardingPass: buildBoardingPass(name: 'MULLER/ANA', carrier: 'LH', flight: '0714', pnr: 'XYZ789', seat: '014C'),
          ),
        ],
        records: {StorageKeys.claimPack: <String, Object?>{}},
      );
      await open(tester);

      final details = labelled('Also in the PDF');
      expect(inside(details, find.text('Name: ANA MULLER · Seat: 14C')), findsOneWidget);
      final bookingReference = find.bySemanticsLabel(RegExp('^Booking reference XYZ789'));
      expect(tester.getSemantics(bookingReference), isSemantics(isToggled: true, hasToggledState: true));

      await tester.ensureVisible(bookingReference);
      await tapAndSettle(tester, bookingReference);
      await tester.tap(find.bySemanticsLabel('Create claim PDF'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await tester.pumpAndSettle();

      expect(exporter.bookingReferences, [false]);
      expect(sharer.shared, hasLength(1));
    });

    testWidgets('says nothing more goes in the PDF without a boarding pass', (tester) async {
      await open(tester);
      expect(labelled('Also in the PDF'), findsNothing);
    });

    testWidgets('creates the claim PDF with the item photos', (tester) async {
      await open(tester);

      await tester.tap(find.bySemanticsLabel('Create claim PDF'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await tester.pumpAndSettle();

      final (file, copy) = sharer.shared.single;
      expect((file.mimeType, file.folder), ('application/pdf', 'claim-pack-exports'));
      expect(file.fileName, matches(RegExp(r'^Baggage_claim_Blue_suitcase_\d{4}-\d{2}-\d{2}\.pdf$')));
      expect(String.fromCharCodes(file.bytes.take(8)), '%PDF-1.4');
      expect(RegExp('/Subtype ?/Image').allMatches(latin1.decode(file.bytes)), hasLength(1));
      expect(copy.title, 'Baggage claim: Blue suitcase');
    });
  });

  group('claim pack card', () {
    testWidgets('opens the claim pack', (tester) async {
      await pumpCardHost(
        tester,
        location: Routes.luggage('trip-1', 'bag-1'),
        storage: storage,
        overrides: overrides(),
        host: (state) => ClaimPackCard(luggageId: state.pathParameters['luggageId']!),
      );

      await tapAndSettle(tester, find.bySemanticsLabel(RegExp('^Claim pack')));

      expect(heading('Claim pack'), findsOneWidget);
      expect(find.bySemanticsLabel('Create claim PDF'), findsOneWidget);
    });

    testWidgets('says how many items have a value, and what is due once something went wrong', (tester) async {
      await pumpCardHost(
        tester,
        location: Routes.luggage('trip-1', 'bag-1'),
        storage: storage,
        overrides: overrides(),
        host: (state) => ClaimPackCard(luggageId: state.pathParameters['luggageId']!),
      );
      expect(find.text('1 of 2 items valued'), findsOneWidget);

      final store = ProviderScope.containerOf(tester.element(find.byType(ClaimPackCard))).read(claimPackStoreProvider);
      store.updateClaim('bag-1', status: ClaimStatus.delayed);
      await tester.pumpAndSettle();

      expect(find.text('Delayed · claim it as lost if still missing by 2026-10-31'), findsOneWidget);
    });
  });
}
