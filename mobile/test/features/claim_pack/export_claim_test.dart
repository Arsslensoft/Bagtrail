import 'dart:ui';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/features/claim_pack/claim_pdf.dart';
import 'package:bagtrail/features/claim_pack/export_claim.dart';
import 'package:bagtrail/features/claim_pack/types.dart';
import 'package:bagtrail/features/tag_guard/models.dart';
import 'package:bagtrail/features/tag_guard/store.dart';
import 'package:bagtrail/utils/share_file.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/pdf_reader.dart';
import '../../helpers/test_app.dart';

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
  late GuardStore guards;
  late _Sharer sharer;
  late ClaimExporter exporter;

  final trip = makeTrip(change: (t) => t.copyWith(departureAt: '2026-10-10T09:00:00Z'));
  final luggage = makeLuggage(
    name: 'Blue suitcase',
    products: [
      makeProduct(
        id: 'a',
        name: 'Camera',
        barcode: 'item:camera',
        change: (p) => p.copyWith(photoId: 'cam'),
      ),
      makeProduct(
        id: 'b',
        name: 'Hat',
        barcode: 'item:hat',
        change: (p) => p.copyWith(photoId: 'gone'),
      ),
    ],
  );
  const record = ClaimRecord(
    luggageId: 'bag-1',
    updatedAt: '',
    status: ClaimStatus.delayed,
    fileReference: 'HNDLH12345',
    packedPhotoIds: ['packed'],
    expenses: [
      Expense(
        id: 'e1',
        date: '2026-10-11',
        description: 'Toothbrush',
        category: ExpenseCategory.toiletries,
        amount: 4.5,
        currency: 'EUR',
        receiptPhotoId: 'receipt',
      ),
    ],
  );

  setUp(() async {
    storage = memoryStorage();
    guards = GuardStore(storage.records, now: () => testNow);
    sharer = _Sharer(storage);
    exporter = ClaimExporter(
      guards: guards,
      guardPhotos: storage.guardPhotos,
      itemPhotos: storage.itemPhotos,
      claimPhotos: storage.claimPhotos,
      sharer: sharer,
      fonts: () async => testPdfFonts(),
    );
    await storage.itemPhotos.save('cam', testJpeg(40, 40));
    await storage.claimPhotos.save('packed', testJpeg(80, 60));
    await storage.claimPhotos.save('receipt', testJpeg(30, 50));
    await storage.guardPhotos.save('g1', testJpeg(64, 48));
  });

  group('gatherClaim', () {
    test('takes the tag, weight, marks and check-in photos from the tag guard record', () async {
      guards
        ..updateBagEvidence('trip-1', 'bag-1', BagDetails(tagNumber: '0017123456', weightKg: 22.4, marks: 'Yellow ribbon'))
        ..addBagPhoto('trip-1', 'bag-1', const GuardPhoto(id: 'g1', kind: PhotoKind.tag, takenAt: '2026-10-10T07:41:07.000Z', sha256: 'x'))
        ..addBagPhoto('trip-1', 'bag-1', const GuardPhoto(id: 'g2', kind: PhotoKind.bag, takenAt: '2026-10-10T07:42:00.000Z', sha256: 'y'));

      final input = await exporter.gatherClaim(trip, luggage, record);

      expect(input.tagNumber, '0017123456');
      expect((input.checkIn!.weightKg, input.checkIn!.marks), (22.4, 'Yellow ribbon'));
      // The second photo is gone from the phone.
      expect([for (final p in input.checkIn!.photos) p.caption], ['Airline tag on the bag · 2026-10-10 07:41 UTC']);
      expect(input.photos.keys, unorderedEquals(['cam', 'packed', 'receipt']));
    });

    test('notes a bag recorded at home with no photo from the airport', () async {
      guards
        ..addBagPhoto('trip-1', 'bag-1', const GuardPhoto(id: 'g1', kind: PhotoKind.bag, takenAt: '2026-10-09T19:00:00.000Z', sha256: 'x'))
        ..addSeal('trip-1', SealDraft(sealedAt: '2026-10-09T19:05:00.000Z', manifest: '{"stage":"home"}', sha256: 'h' * 64));
      expect((await exporter.gatherClaim(trip, luggage, record)).checkIn!.recordedAtHome, isTrue);

      final pdf = PdfReader(await buildClaimPdf(await exporter.gatherClaim(trip, luggage, record), testPdfFonts(), compress: false));
      expect(pdf.text, contains('No photos were taken inside the airport'));
    });

    test('prefers the bag’s own tag number, and does without a trip', () async {
      final tagged = luggage.copyWith(baggageTag: '0220123456');
      guards.updateBagEvidence('trip-1', 'bag-1', BagDetails(tagNumber: '0017123456'));
      expect((await exporter.gatherClaim(trip, tagged, record)).tagNumber, '0220123456');

      final alone = await exporter.gatherClaim(null, luggage, record);
      expect((alone.tagNumber, alone.checkIn), (null, null));
    });
  });

  group('exportClaim', () {
    test('shares the claim PDF named after the bag, with the essentials in the message', () async {
      guards.updateBagEvidence('trip-1', 'bag-1', BagDetails(tagNumber: '0017123456'));

      expect(await exporter.exportClaim(trip, luggage, record), ShareResult.shared);

      final (file, copy) = sharer.shared.single;
      expect((file.mimeType, file.folder), ('application/pdf', 'claim-pack-exports'));
      expect(file.fileName, matches(RegExp(r'^Baggage_claim_Blue_suitcase_\d{4}-\d{2}-\d{2}\.pdf$')));
      expect(String.fromCharCodes(file.bytes.take(8)), '%PDF-1.4');
      expect(copy.title, 'Baggage claim: Blue suitcase');
      expect(copy.text, 'Baggage claim for Blue suitcase, tag 0 017 123456, file reference HNDLH12345.');
    });
  });
}
