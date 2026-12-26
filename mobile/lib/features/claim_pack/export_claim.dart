import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/storage/blob_store.dart';
import '../../core/time.dart';
import '../../core/time_zones.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../utils/baggage_tag.dart';
import '../../utils/pdf.dart';
import '../../utils/share_file.dart';
import '../tag_guard/checks.dart';
import '../tag_guard/models.dart';
import '../tag_guard/seal.dart' show homeSeal;
import '../tag_guard/store.dart';
import 'claim_pdf.dart';
import 'types.dart';

const _checkInCaptions = {
  PhotoKind.bag: 'The whole bag, before the trip',
  PhotoKind.tag: 'Airline tag on the bag',
  PhotoKind.scale: 'Check-in scale',
  PhotoKind.packed: 'Packed, before closing',
  PhotoKind.closure: 'Seal on the zips',
  PhotoKind.stub: 'Claim stub',
};

/// `2026-10-10T09:41:07.000Z` → `2026-10-10 09:41 UTC`.
String _utc(String iso) {
  final time = parseIso(iso);
  return time == null ? iso : '${isoString(time).substring(0, 16).replaceFirst('T', ' ')} UTC';
}

/// Photo bytes by id; photos that are gone are left out.
Future<Map<String, Uint8List>> _loadAll(Iterable<String> ids, BlobStore store) async => {for (final id in ids) id: ?await store.load(id)};

/// Builds the claim PDF from the bag, its claim, its item photos and its tag
/// guard record, and hands it to the share sheet (`exportClaim.ts`).
class ClaimExporter {
  const ClaimExporter({
    required this.guards,
    required this.guardPhotos,
    required this.itemPhotos,
    required this.claimPhotos,
    required this.sharer,
    required this.fonts,
    this.phone = _unknown,
  });

  final GuardStore guards;
  final BlobStore guardPhotos;
  final BlobStore itemPhotos;
  final BlobStore claimPhotos;
  final FileSharer sharer;

  /// The fonts the PDF is written in, loaded when first needed.
  final Future<PdfFonts> Function() fonts;

  /// The phone's time zone now, for a trip that keeps none of its own.
  final String? Function() phone;

  static String? _unknown() => null;

  /// Everything the claim PDF needs, from the bag, its claim, its item photos and its tag guard record.
  /// [bookingReference] false leaves the boarding pass's booking reference out.
  Future<ClaimPdfInput> gatherClaim(Trip? trip, Luggage luggage, ClaimRecord record, {bool bookingReference = true}) async {
    final guard = trip == null ? null : guards.getGuardRecord(trip.id);
    final evidence = guard == null ? null : evidenceFor(guard, luggage.id);
    final itemPhotoIds = [for (final p in luggage.products) ?p.photoId];
    final claimPhotoIds = [...record.packedPhotoIds, for (final e in record.expenses) ?e.receiptPhotoId];
    final checkInPhotos = <PdfImage>[];
    for (final photo in evidence?.photos ?? const <GuardPhoto>[]) {
      final jpeg = await guardPhotos.load(photo.id);
      if (jpeg != null) checkInPhotos.add(PdfImage(jpeg: jpeg, caption: '${_checkInCaptions[photo.kind]} · ${_utc(photo.takenAt)}'));
    }
    final baggageTag = luggage.baggageTag;
    return ClaimPdfInput(
      trip: trip,
      luggage: luggage,
      record: record,
      tagNumber: baggageTag != null && baggageTag.isNotEmpty ? baggageTag : evidence?.tagNumber,
      checkIn: evidence == null
          ? null
          : ClaimCheckIn(
              weightKg: evidence.weightKg,
              marks: evidence.marks,
              photos: checkInPhotos,
              recordedAtHome: homeSeal(guard!) != null && !evidence.photos.any((p) => p.kind == PhotoKind.scale || p.kind == PhotoKind.tag),
            ),
      photos: {...await _loadAll(itemPhotoIds, itemPhotos), ...await _loadAll(claimPhotoIds, claimPhotos)},
      bookingReference: bookingReference,
      phone: phone(),
    );
  }

  /// Builds the claim PDF and hands it to the share sheet. [origin] is where the sheet points from on iPad.
  Future<ShareResult> exportClaim(Trip? trip, Luggage luggage, ClaimRecord record, {Rect? origin, bool bookingReference = true}) async {
    final input = await gatherClaim(trip, luggage, record, bookingReference: bookingReference);
    final bytes = await buildClaimPdf(input, await fonts());
    final tagNumber = input.tagNumber;
    final tag = tagNumber != null && tagNumber.isNotEmpty ? ', tag ${formatBaggageTag(tagNumber)}' : '';
    final reference = record.fileReference;
    return sharer.shareFile(
      ShareableFile(fileName: claimFileName(luggage.name), mimeType: 'application/pdf', bytes: bytes, folder: 'claim-pack-exports'),
      ShareCopy(
        title: 'Baggage claim: ${luggage.name}',
        text: 'Baggage claim for ${luggage.name}$tag${reference != null && reference.isNotEmpty ? ', file reference $reference' : ''}.',
      ),
      origin: origin,
    );
  }
}

final claimExporterProvider = Provider<ClaimExporter>((ref) {
  final storage = ref.watch(appStorageProvider);
  return ClaimExporter(
    guards: ref.watch(guardStoreProvider),
    guardPhotos: storage.guardPhotos,
    itemPhotos: storage.itemPhotos,
    claimPhotos: storage.claimPhotos,
    sharer: ref.watch(fileSharerProvider),
    fonts: PdfFonts.load,
    phone: () => ref.read(phoneZoneProvider),
  );
});
