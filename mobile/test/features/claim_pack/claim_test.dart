import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bagtrail/core/storage/blob_store.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/core/storage/record_store.dart';
import 'package:bagtrail/features/claim_pack/claim.dart';
import 'package:bagtrail/features/claim_pack/claim_pdf.dart';
import 'package:bagtrail/features/claim_pack/store.dart';
import 'package:bagtrail/features/claim_pack/types.dart';
import 'package:bagtrail/models/product.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/utils/pdf.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/pdf_reader.dart';
import '../../helpers/test_app.dart';

ClaimRecord _record({
  ClaimStatus? status,
  String? fileReference,
  String? receivedOn,
  List<String> packedPhotoIds = const [],
  List<Expense> expenses = const [],
  String luggageId = 'bag-1',
}) => ClaimRecord(
  luggageId: luggageId,
  updatedAt: '',
  status: status,
  fileReference: fileReference,
  receivedOn: receivedOn,
  packedPhotoIds: packedPhotoIds,
  expenses: expenses,
);

Expense _expense({String id = 'e1', String date = '2026-10-11', double amount = 4.5, String? receiptPhotoId}) => Expense(
  id: id,
  date: date,
  description: 'Toothbrush',
  category: ExpenseCategory.toiletries,
  amount: amount,
  currency: 'EUR',
  receiptPhotoId: receiptPhotoId,
);

Product _valued(String id, {double? value, String? currency, int quantity = 1, String? photoId}) => makeProduct(
  id: id,
  quantity: quantity,
  change: (p) => p.copyWith(value: value, currency: currency, photoId: photoId),
);

void main() {
  group('addDays', () {
    test('counts calendar days across month ends', () {
      expect(addDays('2026-10-13', 21), '2026-11-03');
      expect(addDays('2026-10-13T22:00:00Z', 7), '2026-10-20');
    });
  });

  group('valueItems', () {
    test('totals per currency and lists the items still without a value', () {
      final products = [
        _valued('a', value: 10, currency: 'EUR', quantity: 3),
        _valued('b', value: 120, currency: 'USD'),
        _valued('c', value: 5),
        _valued('d'),
      ];
      final valuation = valueItems(products);
      expect(valuation.totals, [(currency: 'USD', amount: 120.0), (currency: 'EUR', amount: 30.0)]);
      expect([for (final p in valuation.valued) p.id], ['a', 'b']);
      expect([for (final p in valuation.unvalued) p.id], ['c', 'd']);
    });
  });

  group('claimDeadlines', () {
    final trip = makeTrip(
      change: (t) => t.copyWith(departureAt: '2026-10-10T09:00:00Z', arrivalAt: '2026-10-10T20:00:00Z'),
    );

    test('has nothing to do while all is fine', () {
      expect(claimDeadlines(_record(), trip), isEmpty);
    });

    test('asks for a report first, then counts 21 days for a delayed bag', () {
      final deadlines = claimDeadlines(_record(status: ClaimStatus.delayed), trip, today: '2026-10-12');
      expect(
        [for (final d in deadlines) (d.title, d.date, d.urgent)],
        [('Report it to the airline', null, true), ('Claim it as lost if still missing', '2026-10-31', false)],
      );
    });

    test('counts 21 days from getting a delayed bag back', () {
      final deadlines = claimDeadlines(
        _record(status: ClaimStatus.delayed, fileReference: 'HNDLH12345', receivedOn: '2026-10-14'),
        trip,
        today: '2026-11-05',
      );
      expect([for (final d in deadlines) (d.title, d.date, d.urgent)], [('Claim your costs', '2026-11-04', true)]);
    });

    test('gives 7 days to complain about damage', () {
      final deadlines = claimDeadlines(
        _record(status: ClaimStatus.damaged, fileReference: 'X', receivedOn: '2026-10-10'),
        trip,
        today: '2026-10-12',
      );
      expect([for (final d in deadlines) (d.title, d.date)], [('Complain in writing', '2026-10-17')]);
    });

    test('notes the two years for a court claim on a lost bag', () {
      final deadline = claimDeadlines(_record(status: ClaimStatus.lost, fileReference: 'X'), trip).first;
      expect((deadline.title, deadline.date), ('Claim for the bag and its contents', '2028-10-09'));
    });

    test('counts from the day the flight landed on the clock where it landed, wherever the phone is', () {
      // Landing in Tokyo at 06:00 on the 11th, Tokyo time, still the 10th on a phone in Paris.
      final landed = makeTrip(
        change: (t) => t.copyWith(departureAt: '2026-10-10T09:00:00Z', arrivalAt: '2026-10-10T21:00:00Z', arrivalZone: 'Asia/Tokyo'),
      );
      final record = _record(status: ClaimStatus.delayed);
      String? lostOn(Trip trip) => claimDeadlines(record, trip, today: '2026-10-12', phone: 'Europe/Paris').last.date;
      expect(lostOn(landed), '2026-11-01');
      // Without a zone, on the phone's clock, as before.
      expect(lostOn(landed.copyWith(arrivalZone: null)), '2026-10-31');
      // Without an arrival, from the day it left, on the clock where it left.
      expect(lostOn(landed.copyWith(arrivalAt: null, departureAt: '2026-10-10T16:00:00Z', departureZone: 'Asia/Tokyo')), '2026-11-01');
    });
  });

  group('claimReadiness', () {
    test('says what the pack still lacks', () {
      final luggage = makeLuggage(
        products: [
          _valued('a', value: 10, currency: 'EUR', photoId: 'p'),
          _valued('b'),
        ],
        change: (l) => l.copyWith(baggageTag: '0017123456'),
      );
      expect(claimReadiness(luggage, _record(packedPhotoIds: ['x']), hasTag: true), const [
        Readiness(label: '1 of 2 items have a value', done: false),
        Readiness(label: '1 of 2 have a photo or receipt', done: false),
        Readiness(label: 'Photo of the packed bag', done: true),
        Readiness(label: 'Bag tag number', done: true),
        Readiness(label: 'Boarding pass', done: false),
      ]);
    });
  });

  group('claim store', () {
    late RecordStore records;
    late BlobStore photos;
    late ClaimPackStore store;

    setUp(() {
      records = RecordStore.memory({StorageKeys.claimPack: '{}'});
      photos = BlobStore.memory('claim-pack');
      store = ClaimPackStore(records, photos, now: () => testNow);
    });

    test('starts empty and keeps what happened', () {
      final empty = store.getClaimRecord('bag-1');
      expect(empty.packedPhotoIds, isEmpty);
      expect(empty.expenses, isEmpty);
      store.updateClaim('bag-1', status: ClaimStatus.delayed, fileReference: 'HNDLH12345');
      final saved = store.getClaimRecord('bag-1');
      expect((saved.status, saved.fileReference, saved.updatedAt), (ClaimStatus.delayed, 'HNDLH12345', '2026-10-15T08:00:00.000Z'));

      // Leaving a field out keeps it; null clears it.
      store.updateClaim('bag-1', notes: 'Wheel broken', fileReference: null);
      final updated = store.getClaimRecord('bag-1');
      expect((updated.status, updated.fileReference, updated.notes), (ClaimStatus.delayed, null, 'Wheel broken'));
      expect(jsonDecode(records.get(StorageKeys.claimPack)!), {
        'bag-1': {
          'luggageId': 'bag-1',
          'status': 'delayed',
          'notes': 'Wheel broken',
          'packedPhotoIds': <Object?>[],
          'expenses': <Object?>[],
          'updatedAt': '2026-10-15T08:00:00.000Z',
        },
      });
    });

    test('adds and removes packed-bag photos', () {
      store
        ..addPackedPhoto('bag-1', 'a')
        ..addPackedPhoto('bag-1', 'b');
      expect(store.removePackedPhoto('bag-1', 'a').packedPhotoIds, ['b']);
    });

    test('keeps costs newest first, edits them in place and removes them', () {
      store
        ..saveExpense('bag-1', _expense(id: 'e1', date: '2026-10-11'))
        ..saveExpense('bag-1', _expense(id: 'e2', date: '2026-10-12'));
      expect(
        [for (final e in store.saveExpense('bag-1', _expense(id: 'e1', date: '2026-10-11', amount: 6)).expenses) (e.id, e.amount)],
        [('e2', 4.5), ('e1', 6.0)],
      );
      expect([for (final e in store.removeExpense('bag-1', 'e2').expenses) e.id], ['e1']);
    });

    test('drops the claims of deleted bags and the photos nothing points to', () async {
      records.writeJson(StorageKeys.claimPack, {
        'bag-1': _record(
          packedPhotoIds: ['packed'],
          expenses: [_expense(receiptPhotoId: 'receipt')],
        ).toJson(),
        'gone': _record(luggageId: 'gone', packedPhotoIds: ['old']).toJson(),
      });
      for (final id in ['packed', 'receipt', 'old', 'unsaved']) {
        await photos.save(id, Uint8List.fromList([1]));
      }

      await store.sweepClaimPack(['bag-1']);

      expect((jsonDecode(records.get(StorageKeys.claimPack)!) as Map).keys, ['bag-1']);
      expect(await photos.listIds(), unorderedEquals(['packed', 'receipt']));
    });

    test('sweeps nothing while the claims can’t be read, which would read as none', () async {
      for (final id in ['packed', 'receipt']) {
        await photos.save(id, Uint8List.fromList([1]));
      }
      records.set(StorageKeys.claimPack, '{"bag-1": {"packedPhotoIds": ["packed"]');
      await store.sweepClaimPack(['bag-1']);
      expect(await photos.listIds(), unorderedEquals(['packed', 'receipt']));
      expect(records.get(StorageKeys.claimPack), '{"bag-1": {"packedPhotoIds": ["packed"]', reason: 'nor rewritten');

      // A file on disk that can't be read, as when it can't be decrypted.
      final dir = await Directory.systemTemp.createTemp('claim-pack');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/claim_pack.json').writeAsBytes([0xff, 0xfe]);
      final onDisk = ClaimPackStore(await RecordStore.open(dir), photos, now: () => testNow);
      await onDisk.sweepClaimPack(['bag-1']);
      expect(await photos.listIds(), unorderedEquals(['packed', 'receipt']));
    });

    test('the record provider rebuilds after a write', () {
      final storage = memoryStorage();
      final container = ProviderContainer(overrides: testOverrides(storage: storage));
      addTearDown(container.dispose);

      expect(container.read(claimRecordProvider('bag-1')).status, isNull);
      container.read(claimPackStoreProvider).updateClaim('bag-1', status: ClaimStatus.lost);
      expect(container.read(claimRecordProvider('bag-1')).status, ClaimStatus.lost);
    });
  });

  group('buildClaimPdf', () {
    final fonts = testPdfFonts();

    test('lays out the passenger, the bag, its contents, costs and photos', () async {
      final luggage = makeLuggage(
        name: 'Blue suitcase',
        products: [
          makeProduct(
            id: 'a',
            name: 'Camera',
            barcode: 'item:camera',
            change: (p) => p.copyWith(value: 649.9, currency: 'EUR', purchasedAt: '2025-06-14', photoId: 'cam'),
          ),
          makeProduct(id: 'b', name: 'T-shirt', barcode: 'item:t-shirt', quantity: 3),
        ],
        change: (l) => l.copyWith(
          boardingPass: buildBoardingPass(name: 'MULLER/ANA', carrier: 'LH', flight: '0714', pnr: 'XYZ789'),
        ),
      );
      final bytes = await buildClaimPdf(
        ClaimPdfInput(
          trip: makeTrip(
            name: 'Tokyo',
            change: (t) => t.copyWith(departureAt: '2026-10-10T09:00:00Z'),
          ),
          luggage: luggage,
          record: _record(
            status: ClaimStatus.delayed,
            fileReference: 'HNDLH12345',
            packedPhotoIds: ['packed'],
            expenses: [_expense(receiptPhotoId: 'r')],
          ),
          tagNumber: '0017123456',
          checkIn: ClaimCheckIn(
            weightKg: 22.4,
            marks: 'Yellow ribbon',
            photos: [PdfImage(jpeg: testJpeg(64, 48), caption: 'At check-in')],
          ),
          photos: {'cam': testJpeg(40, 40), 'packed': testJpeg(80, 60), 'r': testJpeg(30, 50)},
          now: DateTime.utc(2026, 10, 13, 10),
        ),
        fonts,
        compress: false,
      );
      final pdf = PdfReader(bytes);

      for (final text in [
        'Baggage claim: delayed bag',
        'ANA MULLER',
        'XYZ789',
        'LH714',
        '0 017 123456',
        'Lufthansa (LH)',
        'HNDLH12345',
        '22.4 kg',
        'Yellow ribbon',
        'Camera',
        '€649.90',
        'Total EUR: €649.90',
        '1 of 2 items have no value given.',
        'Costs while the bag was missing',
        'Toothbrush',
        "Baggage claim · Blue suitcase · prepared 2026-10-13 from the passenger's own records  ·  Page 1 of",
      ]) {
        expect(pdf.text, contains(text));
      }
      // Items added by photo show no barcode.
      expect(pdf.text, isNot(contains('item:camera')));
      // Not recorded at home, so nothing about airport photos.
      expect(pdf.text, isNot(contains('No photos were taken')));
      // Packed bag, check-in, item photo and receipt.
      expect(pdf.imageCount, 4);
      pdf.expectValidXref();
    });

    test('leaves the booking reference out when asked, and keeps the name and seat', () async {
      final luggage = makeLuggage(
        name: 'Blue suitcase',
        change: (l) => l.copyWith(
          boardingPass: buildBoardingPass(name: 'MULLER/ANA', carrier: 'LH', flight: '0714', pnr: 'XYZ789', seat: '014C'),
        ),
      );
      expect(claimPassenger(luggage), (name: 'ANA MULLER', bookingReference: 'XYZ789', seat: '14C'));
      expect(claimPassenger(makeLuggage()), isNull);

      final pdf = PdfReader(
        await buildClaimPdf(
          ClaimPdfInput(
            luggage: luggage,
            record: _record(),
            photos: const {},
            bookingReference: false,
            now: DateTime.utc(2026, 10, 13, 10),
          ),
          fonts,
          compress: false,
        ),
      );

      expect(pdf.text, isNot(contains('XYZ789')));
      expect(pdf.text, isNot(contains('Booking reference')));
      expect(pdf.text, contains('ANA MULLER'));
      expect(pdf.text, contains('14C'));
    });

    test('prints names in any of the bundled scripts', () async {
      final luggage = makeLuggage(
        name: 'Βαλίτσα',
        products: [
          makeProduct(name: 'Шапка', barcode: 'item:шапка'),
          makeProduct(id: 'p2', name: 'ผ้าพันคอ', barcode: 'item:scarf'),
        ],
      );
      final pdf = PdfReader(
        await buildClaimPdf(
          ClaimPdfInput(luggage: luggage, record: _record(), photos: const {}, now: DateTime.utc(2026, 10, 13, 10)),
          fonts,
          compress: false,
        ),
      );
      for (final text in ['Βαλίτσα', 'Шапка', 'ผ้าพันคอ']) {
        expect(pdf.text, contains(text));
      }
    });

    test('dates the flight on the clock of the airport it left from', () async {
      // 00:30 on the 11th in Tokyo, still the 10th on a phone in Paris.
      Future<String> dateOf(String? zone) async => PdfReader(
        await buildClaimPdf(
          ClaimPdfInput(
            trip: makeTrip(
              change: (t) => t.copyWith(departureAt: '2026-10-10T15:30:00Z', departureZone: zone),
            ),
            luggage: makeLuggage(),
            record: _record(),
            photos: const {},
            now: DateTime.utc(2026, 10, 13, 10),
            phone: 'Europe/Paris',
          ),
          fonts,
          compress: false,
        ),
      ).text;
      expect(await dateOf('Asia/Tokyo'), contains('2026-10-11'));
      expect(await dateOf(null), contains('2026-10-10'));
    });

    test('names the file after the bag and the day', () {
      expect(claimFileName('Blue suitcase!', now: DateTime(2026, 10, 13, 12)), 'Baggage_claim_Blue_suitcase_2026-10-13.pdf');
      expect(claimFileName('Βαλίτσα', now: DateTime(2026, 10, 13, 12)), 'Baggage_claim_2026-10-13.pdf');
    });
  });
}
