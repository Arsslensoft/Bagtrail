/// Sealing the record, building its report and sending it: one file, handed
/// to the phone's share sheet. Nothing is uploaded.
library;

import 'dart:convert';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../utils/share_file.dart';
import '../claim_pack/store.dart';
import 'checks.dart';
import 'compose.dart';
import 'i18n.dart';
import 'models.dart';
import 'photo_store.dart';
import 'report.dart';
import 'seal.dart';
import 'settings.dart';
import 'share.dart';
import 'sign.dart';
import 'store.dart';
import 'video_store.dart';

/// What came of handing the record to the share sheet.
class SendOutcome {
  const SendOutcome(this.record, this.result);

  /// The record after sending, marked as sent when it went out.
  final GuardRecord record;
  final ShareResult result;
}

/// Whether carousel checks, or photos added to them, came after the record
/// last went out: the file someone holds then shows less than the record.
bool changedSinceSent(GuardRecord record) {
  if ((currentSeal(record)?.sharedAt ?? '').isEmpty) return false;
  final sent = record.events.lastIndexWhere((e) => e.knownType == GuardEventType.shared);
  return record.events.skip(sent + 1).any((e) => e.knownType == GuardEventType.arrival || e.knownType == GuardEventType.arrivalPhotoAdded);
}

/// The trip's name and flight as the record's latest seal holds them, for a
/// record whose trip is gone. The name is empty when the seal can't be read.
({String name, String? flight}) sealedTrip(GuardRecord record) {
  final seal = currentSeal(record) ?? record.seals.lastOrNull;
  if (seal == null) return (name: '', flight: null);
  try {
    final trip = parseManifest(seal).trip;
    return (name: trip.name, flight: trip.flightNumber);
  } on FormatException {
    return (name: '', flight: null);
  }
}

/// The claim pack's packed-bag photos of the checked bags: their hashes for the seal, and the photos for the report.
typedef PackedPhotos = ({PackedPhotoHashes hashes, Map<String, String> media});

class GuardSender {
  GuardSender({
    required this.store,
    required this.claims,
    required this.photos,
    required this.videos,
    required this.signer,
    required this.sharer,
    this.now = DateTime.now,
  });

  final GuardStore store;
  final ClaimPackStore claims;
  final GuardPhotoStore photos;
  final GuardVideoStore videos;
  final GuardSigner signer;
  final FileSharer sharer;

  /// The clock, which tests fix.
  final DateTime Function() now;

  Future<PackedPhotos> packedPhotos(List<Luggage> luggages, GuardRecord record) async {
    final hashes = <String, List<String>>{};
    final media = <String, String>{};
    for (final RecordedBag(:luggage) in checkedBags(luggages, record)) {
      for (final id in claims.getClaimRecord(luggage.id).packedPhotoIds) {
        final bytes = await claims.photos.load(id);
        if (bytes == null) continue;
        final sha256 = await sha256Hex(bytes);
        (hashes[luggage.id] ??= []).add(sha256);
        media[sha256] = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      }
    }
    return (hashes: hashes, media: media);
  }

  /// Every photo and video the record refers to, as data URLs by hash.
  /// Those no longer on the phone are left out, and so is any whose file
  /// no longer hashes to the fingerprint the record holds: the report shows
  /// each file under its fingerprint, as proof of what was sealed.
  Future<Map<String, String>> recordMedia(List<Luggage> luggages, GuardRecord record) async {
    final media = {...(await packedPhotos(luggages, record)).media};
    final all = [
      for (final bag in record.bags) ...bag.photos,
      for (final check in record.arrivals) ...[...?check.photos, ...?check.laterPhotos],
    ];
    for (final photo in all) {
      final bytes = await photos.loadPhoto(photo.id);
      if (bytes != null && await sha256Hex(bytes) == photo.sha256) media[photo.sha256] = 'data:image/jpeg;base64,${base64Encode(bytes)}';
    }
    for (final video in [for (final bag in record.bags) ...?bag.videos]) {
      final bytes = await videos.loadVideo(video.id, video.mimeType);
      if (bytes != null && await sha256Hex(bytes) == video.sha256) media[video.sha256] = videoDataUrl(bytes, video.mimeType);
    }
    return media;
  }

  /// Seals the record as its next version and signs it, listing the claim
  /// pack's photos too. Throws a [GuardRecordError] when it is already sealed.
  Future<GuardRecord> sealAndSign(Trip trip, List<Luggage> luggages, {String? stage}) async {
    final packed = await packedPhotos(luggages, store.getGuardRecord(trip.id));
    return signer.seal(trip, luggages, packed: packed.hashes, stage: stage);
  }

  /// The report for the record's current seal (or its latest one), with everything it can show; null before the first seal.
  Future<String?> buildRecordReport(List<Luggage> luggages, GuardRecord record, {Lang lang = Lang.en}) async {
    final seal = currentSeal(record) ?? record.seals.lastOrNull;
    if (seal == null) return null;
    return buildReportHtml(
      seal: seal,
      history: record.seals,
      media: await recordMedia(luggages, record),
      arrivals: record.arrivals,
      arrivalSeal: record.arrivalSeal,
      earlierArrivalSeals: record.earlierArrivalSeals ?? const [],
      arrivalsSealed: sealsEveryCheck(record),
      events: record.events,
      lang: lang,
    );
  }

  /// Hands the sealed record's report to the share sheet, with a message for
  /// [contact], or for nobody by name. Marked as sent when the phone says an
  /// app took it: the app never learns which, or who it went to. [origin] is
  /// where the share sheet points from on iPad.
  Future<SendOutcome> sendRecord(Trip trip, List<Luggage> luggages, TrustedContact? contact, Lang lang, {Rect? origin}) async {
    if (currentSeal(store.getGuardRecord(trip.id)) == null) throw const GuardRecordError('Seal the record before sending it.');
    return _send(trip.id, luggages, (name: trip.name, flight: trip.flightNumber), contact, lang, origin);
  }

  /// [sendRecord] for a record whose trip is gone ([sealedTrip]), at its
  /// latest seal, also one opened to make changes that never came. Only a
  /// current seal can be marked as sent.
  Future<SendOutcome> sendKeptRecord(String tripId, TrustedContact? contact, Lang lang, {Rect? origin}) =>
      _send(tripId, const [], sealedTrip(store.getGuardRecord(tripId)), contact, lang, origin);

  Future<SendOutcome> _send(
    String tripId,
    List<Luggage> luggages,
    ({String name, String? flight}) trip,
    TrustedContact? contact,
    Lang lang,
    Rect? origin,
  ) async {
    final record = await signer.signRest(tripId);
    final seal = currentSeal(record) ?? record.seals.lastOrNull;
    if (seal == null) throw const GuardRecordError('Seal the record before sending it.');
    final signature = seal.signature;
    final arrivals = record.arrivalSeal;
    final result = await shareReport(
      sharer,
      reportFileName(trip.name, now: now()),
      (await buildRecordReport(luggages, record, lang: lang))!,
      ShareCopy(
        title: 'My checked baggage record',
        text: contactMessage(
          contactName: contact?.name,
          tripName: trip.name,
          flight: trip.flight,
          fingerprint: seal.sha256,
          sealedAt: seal.sealedAt,
          key: signature == null ? null : shortKey(signature),
          arrivals: arrivals == null ? null : (sealedAt: arrivals.sealedAt, fingerprint: arrivals.sha256),
        ),
      ),
      tripId: tripId,
      origin: origin,
    );
    final sent = result == ShareResult.shared && currentSeal(store.getGuardRecord(tripId)) != null;
    return SendOutcome(sent ? store.markShared(tripId, 'share-sheet') : store.getGuardRecord(tripId), result);
  }
}

final guardSenderProvider = Provider<GuardSender>(
  (ref) => GuardSender(
    store: ref.watch(guardStoreProvider),
    claims: ref.watch(claimPackStoreProvider),
    photos: ref.watch(guardPhotoStoreProvider),
    videos: ref.watch(guardVideoStoreProvider),
    signer: ref.watch(guardSignerProvider),
    sharer: ref.watch(fileSharerProvider),
    now: ref.watch(clockProvider),
  ),
);
