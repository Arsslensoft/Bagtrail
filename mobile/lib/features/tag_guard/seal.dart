/// Sealing: the manifest a seal fingerprints, and the arrival seal over the
/// carousel checks. A manifest is hashed as [canonicalJson] and kept as
/// that exact text, so a seal can be checked again later without
/// rebuilding it.
library;

import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../../core/json.dart';
import '../../core/time.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import 'checks.dart';
import 'events.dart';
import 'hash.dart';
import 'models.dart';
import 'store.dart';

export 'events.dart' show canonicalJson;
export 'hash.dart' show sha256Hex;

/// A photo as a manifest lists it: everything but its id on the phone.
class ManifestPhoto {
  const ManifestPhoto({
    required this.kind,
    required this.takenAt,
    required this.sha256,
    this.source,
    this.originalSha256,
    this.exifTakenAt,
    this.location,
  });

  factory ManifestPhoto.of(GuardPhoto photo) => ManifestPhoto(
    kind: photo.kind,
    takenAt: photo.takenAt,
    sha256: photo.sha256,
    source: photo.source,
    originalSha256: photo.originalSha256,
    exifTakenAt: photo.exifTakenAt,
    location: photo.location,
  );

  static ManifestPhoto? fromJson(Object? json) {
    final map = asMap(json);
    final kind = PhotoKind.fromJson(map?['kind']);
    if (map == null || kind == null) return null;
    return ManifestPhoto(
      kind: kind,
      takenAt: asString(map['takenAt']) ?? '',
      sha256: asString(map['sha256']) ?? '',
      source: MediaSource.fromJson(map['source']),
      originalSha256: asString(map['originalSha256']),
      exifTakenAt: asString(map['exifTakenAt']),
      location: GeoFix.fromJson(map['location']),
    );
  }

  final PhotoKind kind;
  final String takenAt;
  final String sha256;
  final MediaSource? source;
  final String? originalSha256;
  final String? exifTakenAt;
  final GeoFix? location;

  JsonMap toJson() => compactJson({
    'kind': kind.name,
    'takenAt': takenAt,
    'sha256': sha256,
    'source': source?.name,
    'originalSha256': originalSha256,
    'exifTakenAt': exifTakenAt,
    'location': location?.toJson(),
  });
}

/// A video as a manifest lists it.
class ManifestVideo {
  const ManifestVideo({
    required this.takenAt,
    required this.sha256,
    required this.mimeType,
    required this.bytes,
    required this.source,
    this.durationS,
  });

  factory ManifestVideo.of(GuardVideo video) => ManifestVideo(
    takenAt: video.takenAt,
    sha256: video.sha256,
    mimeType: video.mimeType,
    durationS: video.durationS,
    bytes: video.bytes,
    source: video.source,
  );

  static ManifestVideo? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return ManifestVideo(
      takenAt: asString(map['takenAt']) ?? '',
      sha256: asString(map['sha256']) ?? '',
      mimeType: asString(map['mimeType']) ?? 'video/mp4',
      durationS: asDouble(map['durationS']),
      bytes: asInt(map['bytes']) ?? 0,
      source: MediaSource.fromJson(map['source']) ?? MediaSource.camera,
    );
  }

  final String takenAt;
  final String sha256;
  final String mimeType;
  final double? durationS;
  final int bytes;
  final MediaSource source;

  JsonMap toJson() => compactJson({
    'takenAt': takenAt,
    'sha256': sha256,
    'mimeType': mimeType,
    'durationS': jsNumber(durationS),
    'bytes': bytes,
    'source': source.name,
  });
}

/// An item packed in a sealed bag.
class ManifestItem {
  const ManifestItem({required this.name, required this.barcode, required this.quantity, this.brand});

  static ManifestItem? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return ManifestItem(
      name: asString(map['name']) ?? '',
      brand: asString(map['brand']),
      barcode: asString(map['barcode']) ?? '',
      quantity: asInt(map['quantity']) ?? 1,
    );
  }

  final String name;
  final String? brand;
  final String barcode;
  final int quantity;

  JsonMap toJson() => compactJson({'name': name, 'brand': brand, 'barcode': barcode, 'quantity': quantity});
}

/// One checked bag as a seal froze it.
class ManifestBag {
  const ManifestBag({
    required this.id,
    required this.name,
    required this.tagNumber,
    required this.photos,
    required this.contents,
    this.tagFrom,
    this.weightKg,
    this.weightFrom,
    this.homeWeightKg,
    this.marks,
    this.closure,
    this.videos,
    this.packedPhotos,
  });

  static ManifestBag? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return ManifestBag(
      id: asString(map['id']) ?? '',
      name: asString(map['name']) ?? '',
      tagNumber: asString(map['tagNumber']) ?? '',
      tagFrom: ValueFrom.fromJson(map['tagFrom']),
      weightKg: asDouble(map['weightKg']),
      weightFrom: ValueFrom.fromJson(map['weightFrom']),
      homeWeightKg: asDouble(map['homeWeightKg']),
      marks: asString(map['marks']),
      closure: Closure.fromJson(map['closure']),
      photos: [for (final photo in asList(map['photos'])) ?ManifestPhoto.fromJson(photo)],
      videos: map['videos'] is List ? [for (final video in asList(map['videos'])) ?ManifestVideo.fromJson(video)] : null,
      packedPhotos: map['packedPhotos'] is List
          ? [for (final photo in asList(map['packedPhotos'])) ?asString(asMap(photo)?['sha256'])]
          : null,
      contents: [for (final item in asList(map['contents'])) ?ManifestItem.fromJson(item)],
    );
  }

  final String id;
  final String name;

  /// Empty when the claim stub had not been given yet.
  final String tagNumber;
  final ValueFrom? tagFrom;
  final double? weightKg;
  final ValueFrom? weightFrom;

  /// Weight on a scale at home.
  final double? homeWeightKg;
  final String? marks;
  final Closure? closure;
  final List<ManifestPhoto> photos;
  final List<ManifestVideo>? videos;

  /// SHA-256 of each photo of the packed bag from its claim pack, written
  /// as `[{"sha256": …}]`.
  final List<String>? packedPhotos;
  final List<ManifestItem> contents;

  JsonMap toJson() => compactJson({
    'id': id,
    'name': name,
    'tagNumber': tagNumber,
    'tagFrom': tagFrom?.name,
    'weightKg': jsNumber(weightKg),
    'weightFrom': weightFrom?.name,
    'homeWeightKg': jsNumber(homeWeightKg),
    'marks': marks,
    'closure': closure?.toJson(),
    'photos': [for (final photo in photos) photo.toJson()],
    'videos': videos == null ? null : [for (final video in videos!) video.toJson()],
    'packedPhotos': packedPhotos == null
        ? null
        : [
            for (final sha256 in packedPhotos!) {'sha256': sha256},
          ],
    'contents': [for (final item in contents) item.toJson()],
  });
}

class ManifestTrip {
  const ManifestTrip({required this.name, this.flightNumber, this.from, this.to, this.departureAt});

  static ManifestTrip fromJson(Object? json) {
    final map = asMap(json) ?? const {};
    return ManifestTrip(
      name: asString(map['name']) ?? '',
      flightNumber: asString(map['flightNumber']),
      from: asString(map['from']),
      to: asString(map['to']),
      departureAt: asString(map['departureAt']),
    );
  }

  final String name;
  final String? flightNumber;
  final String? from;
  final String? to;
  final String? departureAt;

  JsonMap toJson() => compactJson({'name': name, 'flightNumber': flightNumber, 'from': from, 'to': to, 'departureAt': departureAt});
}

/// The passenger, from the trip's boarding pass. The booking reference isn't
/// here: with the surname, it is enough to change or cancel the booking, and
/// the manifest goes to whoever the record is sent to.
class ManifestPassenger {
  const ManifestPassenger({required this.name, required this.flight, required this.from, required this.to, required this.date});

  static ManifestPassenger? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return ManifestPassenger(
      name: asString(map['name']) ?? '',
      flight: asString(map['flight']) ?? '',
      from: asString(map['from']) ?? '',
      to: asString(map['to']) ?? '',
      date: asString(map['date']) ?? '',
    );
  }

  final String name;
  final String flight;
  final String from;
  final String to;
  final String date;

  JsonMap toJson() => {'name': name, 'flight': flight, 'from': from, 'to': to, 'date': date};
}

/// A seal version and its fingerprint: the seal a new one replaces, or the
/// check-in seal an arrival seal is tied to.
class SealRef {
  const SealRef({required this.version, required this.sha256});

  static SealRef? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return SealRef(version: asInt(map['version']) ?? 1, sha256: asString(map['sha256']) ?? '');
  }

  final int version;
  final String sha256;

  JsonMap toJson() => {'version': version, 'sha256': sha256};
}

/// The event chain up to sealing: its length and the hash of its last event.
class ChainRef {
  const ChainRef({required this.count, required this.head});

  static ChainRef? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return ChainRef(count: asInt(map['count']) ?? 0, head: asString(map['head']) ?? '');
  }

  final int count;
  final String head;

  JsonMap toJson() => {'count': count, 'head': head};
}

/// What a seal fingerprints: the trip, the passenger, where the bags were
/// checked in, and for each checked bag its tag, weight, seal, photo and
/// video hashes and packed contents, as they were at sealing. A seal made at
/// home, before the airport, says so in [stage].
class SealManifest {
  const SealManifest({
    required this.version,
    required this.sealedAt,
    required this.trip,
    required this.log,
    required this.bags,
    this.app = 'lo-tag-guard',
    this.stage,
    this.previous,
    this.passenger,
    this.desk,
    this.devicePlatform,
  });

  static SealManifest fromJson(Object? json) {
    final map = asMap(json) ?? const {};
    return SealManifest(
      app: asString(map['app']) ?? '',
      version: asInt(map['version']) ?? 1,
      stage: asString(map['stage']),
      previous: SealRef.fromJson(map['previous']),
      sealedAt: asString(map['sealedAt']) ?? '',
      trip: ManifestTrip.fromJson(map['trip']),
      passenger: ManifestPassenger.fromJson(map['passenger']),
      desk: DeskInfo.fromJson(map['desk']),
      devicePlatform: asString(asMap(map['device'])?['platform']),
      log: ChainRef.fromJson(map['log']) ?? const ChainRef(count: 0, head: genesis),
      bags: [for (final bag in asList(map['bags'])) ?ManifestBag.fromJson(bag)],
    );
  }

  /// The manifest format, `v`.
  static const format = 2;

  /// Always `lo-tag-guard`.
  final String app;

  /// Which seal of this record it is.
  final int version;

  /// [homeStage] for a seal made at home; absent for one made at the desk.
  final String? stage;

  /// The seal this one replaces, after the traveller made changes.
  final SealRef? previous;
  final String sealedAt;
  final ManifestTrip trip;
  final ManifestPassenger? passenger;
  final DeskInfo? desk;

  /// `device.platform`: `ios`, `android` or `web`.
  final String? devicePlatform;
  final ChainRef log;
  final List<ManifestBag> bags;

  JsonMap toJson() => compactJson({
    'app': app,
    'v': format,
    'version': version,
    'stage': stage,
    'previous': previous?.toJson(),
    'sealedAt': sealedAt,
    'trip': trip.toJson(),
    'passenger': passenger?.toJson(),
    'desk': desk?.toJson(),
    'device': devicePlatform == null ? null : {'platform': devicePlatform},
    'log': log.toJson(),
    'bags': [for (final bag in bags) bag.toJson()],
  });
}

/// The [SealManifest.stage] of a seal made at home, before the airport.
const homeStage = 'home';

/// Whether [seal] was made at home: its manifest says so.
bool isHomeSeal(Seal seal) {
  try {
    return parseManifest(seal).stage == homeStage;
  } on FormatException {
    return false;
  }
}

/// The latest seal made at home, current or not.
Seal? homeSeal(GuardRecord record) => record.seals.lastWhereOrNull(isHomeSeal);

/// The seal made at home that still stands for the bags: the current one,
/// or one the traveller left for the desk rather than unsealed to change.
Seal? standingHomeSeal(GuardRecord record) {
  final seal = homeSeal(record);
  if (seal == null || seal.supersededAt == null) return seal;
  final leftForDesk = record.events.any(
    (e) => e.knownType == GuardEventType.unsealed && e.data['version'] == seal.version && e.data['for'] == 'desk',
  );
  return leftForDesk ? seal : null;
}

/// Hashes of the claim pack's packed-bag photos, by bag id.
typedef PackedPhotoHashes = Map<String, List<String>>;

/// The platform as manifests name it: `ios`, `android`, or `web` for
/// anything else.
String devicePlatform() {
  if (kIsWeb) return 'web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.iOS => 'ios',
    TargetPlatform.android => 'android',
    _ => 'web',
  };
}

/// What sealing [record] now would fingerprint. [platform] defaults to
/// this phone's. A seal made at home ([stage] [homeStage]) leaves out the
/// desk, which comes later.
SealManifest buildManifest(
  Trip trip,
  List<Luggage> luggages,
  GuardRecord record,
  String sealedAt, {
  PackedPhotoHashes packed = const {},
  String? platform,
  String? stage,
}) {
  final pass = tripBoardingPass(luggages);
  final previous = record.seals.lastOrNull;
  final desk = record.desk;
  final deskNumber = desk?.desk?.trim() ?? '';
  return SealManifest(
    version: record.seals.length + 1,
    stage: stage,
    previous: previous == null ? null : SealRef(version: previous.version, sha256: previous.sha256),
    sealedAt: sealedAt,
    trip: ManifestTrip(
      name: trip.name,
      flightNumber: trip.flightNumber,
      from: trip.fromAirportCode?.toUpperCase(),
      to: trip.toAirportCode?.toUpperCase(),
      departureAt: trip.departureAt,
    ),
    // Without the booking reference: it isn't needed to show which bags were the passenger's.
    passenger: pass == null
        ? null
        : ManifestPassenger(name: pass.passengerName, flight: pass.flight, from: pass.fromAirport, to: pass.toAirport, date: pass.date),
    desk: stage != homeStage && desk != null && ((desk.desk ?? '').isNotEmpty || desk.location != null)
        ? DeskInfo(desk: deskNumber.isEmpty ? null : deskNumber, location: desk.location)
        : null,
    devicePlatform: platform ?? devicePlatform(),
    log: ChainRef(count: record.events.length, head: chainHead(record.events)),
    bags: [
      for (final RecordedBag(:luggage, :evidence) in checkedBags(luggages, record))
        ManifestBag(
          id: luggage.id,
          name: luggage.name,
          tagNumber: evidence.tagNumber ?? '',
          tagFrom: evidence.tagFrom,
          weightKg: evidence.weightKg,
          weightFrom: evidence.weightFrom,
          homeWeightKg: evidence.homeWeightKg,
          marks: switch (evidence.marks?.trim()) {
            final marks? when marks.isNotEmpty => marks,
            _ => null,
          },
          closure: evidence.closure,
          photos: [for (final photo in evidence.photos) ManifestPhoto.of(photo)],
          videos: evidence.videos?.isNotEmpty ?? false ? [for (final video in evidence.videos!) ManifestVideo.of(video)] : null,
          packedPhotos: packed[luggage.id]?.isNotEmpty ?? false ? [...packed[luggage.id]!] : null,
          contents: [
            for (final product in luggage.products)
              ManifestItem(name: product.name, brand: product.brand, barcode: product.barcode, quantity: product.quantity),
          ],
        ),
    ],
  );
}

/// Freezes the record: fingerprints the manifest as it stands [now]. The
/// caller stores it as the next version with `GuardStore.addSeal`.
Future<SealDraft> sealRecord(
  Trip trip,
  List<Luggage> luggages,
  GuardRecord record, {
  DateTime? now,
  PackedPhotoHashes packed = const {},
  String? platform,
  String? stage,
}) async {
  final sealedAt = isoString(now ?? DateTime.now());
  final manifest = canonicalJson(
    buildManifest(trip, luggages, record, sealedAt, packed: packed, platform: platform, stage: stage).toJson(),
  );
  return SealDraft(sealedAt: sealedAt, manifest: manifest, sha256: await sha256Hex(manifest));
}

/// The manifest a seal holds. Throws a [FormatException] when it is not JSON.
SealManifest parseManifest(Seal seal) => SealManifest.fromJson(jsonDecode(seal.manifest));

/// The carousel checks as an arrival seal lists them. Photos are listed by
/// kind, time and hash only.
List<JsonMap> _arrivalChecks(GuardRecord record) => [
  for (final check in record.arrivals)
    compactJson({
      ...check.toJson(),
      'photos': check.photos?.map((p) => {'kind': p.kind.name, 'takenAt': p.takenAt, 'sha256': p.sha256}).toList(),
      'laterPhotos': check.laterPhotos?.map((p) => {'kind': p.kind.name, 'takenAt': p.takenAt, 'sha256': p.sha256}).toList(),
    }),
];

/// What the arrival seal fingerprints: the carousel checks, tied to the
/// check-in seal and the event chain.
JsonMap buildArrivalManifest(GuardRecord record, String sealedAt) {
  final seal = currentSeal(record) ?? record.seals.lastOrNull;
  return compactJson({
    'app': 'lo-tag-guard',
    'type': 'arrival',
    'v': 2,
    'sealedAt': sealedAt,
    'seal': seal == null ? null : SealRef(version: seal.version, sha256: seal.sha256).toJson(),
    'log': ChainRef(count: record.events.length, head: chainHead(record.events)).toJson(),
    'arrivals': _arrivalChecks(record),
  });
}

/// Whether [record]'s arrival seal covers its carousel checks as they stand:
/// one made before a check was added, or a photo added to one, leaves them
/// out.
bool sealsEveryCheck(GuardRecord record) {
  final seal = record.arrivalSeal;
  if (seal == null) return record.arrivals.isEmpty;
  try {
    return canonicalJson(asMap(jsonDecode(seal.manifest))?['arrivals']) == canonicalJson(_arrivalChecks(record));
  } on FormatException {
    return false;
  }
}

/// Seals the carousel checks as they stand [now]. The caller stores it with `GuardStore.setArrivalSeal`.
Future<ArrivalSeal> sealArrivals(GuardRecord record, {DateTime? now}) async {
  final sealedAt = isoString(now ?? DateTime.now());
  final manifest = canonicalJson(buildArrivalManifest(record, sealedAt));
  return ArrivalSeal(sealedAt: sealedAt, manifest: manifest, sha256: await sha256Hex(manifest));
}

/// `3f2a 9c1d 77e0 12ab`: the start of the hash, short enough to read out over the phone.
String shortFingerprint(String sha256) {
  final start = sha256.length > 16 ? sha256.substring(0, 16) : sha256;
  return [for (var i = 0; i < start.length; i += 4) start.substring(i, i + 4 > start.length ? start.length : i + 4)].join(' ');
}
