/// Tag guard: evidence a traveller records at the check-in desk, so that
/// if their airline tag is moved onto someone else's bag they can show which
/// bag was really theirs. The `tag_guard` record holds one for each trip.
///
/// Every class writes the keys it reads, leaving unset fields out. Numbers
/// go through [jsNumber], so a whole number is written as `20`, never
/// `20.0`.
library;

import '../../core/json.dart';

const _unset = Object();

T? _pick<T>(Object? value, T? current) => identical(value, _unset) ? current : value as T?;

/// How a photo or clip was taken: with the app's own camera, or picked from the phone.
enum MediaSource {
  camera,
  file;

  static MediaSource? fromJson(Object? value) => switch (value) {
    'camera' => camera,
    'file' => file,
    _ => null,
  };
}

/// What a photo shows. `packed` is the open bag before it was closed,
/// `closure` the numbered zip tie, tape or lock on the zips, and `bag` the
/// whole bag: taken at home. `tag` and `scale` are taken at the desk, only
/// when the traveller chooses to. `stub` is the claim stub, photographed
/// after the airport.
enum PhotoKind {
  bag,
  tag,
  scale,
  packed,
  closure,
  stub;

  static PhotoKind? fromJson(Object? value) => switch (value) {
    'bag' => bag,
    'tag' => tag,
    'scale' => scale,
    'packed' => packed,
    'closure' => closure,
    'stub' => stub,
    _ => null,
  };
}

/// Where the phone was, from its location service.
class GeoFix {
  const GeoFix({required this.lat, required this.lon, required this.accuracyM, required this.at});

  static GeoFix? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    final lat = asDouble(map['lat']);
    final lon = asDouble(map['lon']);
    if (lat == null || lon == null) return null;
    return GeoFix(lat: lat, lon: lon, accuracyM: asDouble(map['accuracyM']) ?? 0, at: asString(map['at']) ?? '');
  }

  final double lat;
  final double lon;

  /// Radius of uncertainty in metres.
  final double accuracyM;

  /// ISO datetime.
  final String at;

  JsonMap toJson() => {'lat': jsNumber(lat), 'lon': jsNumber(lon), 'accuracyM': jsNumber(accuracyM), 'at': at};
}

class GuardPhoto {
  const GuardPhoto({
    required this.id,
    required this.kind,
    required this.takenAt,
    required this.sha256,
    this.source,
    this.originalSha256,
    this.exifTakenAt,
    this.location,
  });

  static GuardPhoto? fromJson(Object? json) {
    final map = asMap(json);
    final kind = PhotoKind.fromJson(map?['kind']);
    if (map == null || kind == null) return null;
    return GuardPhoto(
      id: asString(map['id']) ?? '',
      kind: kind,
      takenAt: asString(map['takenAt']) ?? '',
      sha256: asString(map['sha256']) ?? '',
      source: MediaSource.fromJson(map['source']),
      originalSha256: asString(map['originalSha256']),
      exifTakenAt: asString(map['exifTakenAt']),
      location: GeoFix.fromJson(map['location']),
    );
  }

  final String id;
  final PhotoKind kind;

  /// ISO datetime.
  final String takenAt;

  /// SHA-256 of the stored JPEG bytes, lower-case hex.
  final String sha256;

  /// Unset on photos from before the in-app camera, which came through a file picker.
  final MediaSource? source;

  /// Picked files only: SHA-256 of the file exactly as picked, before it was resized.
  final String? originalSha256;

  /// Picked files only: when the camera says it took the photo (EXIF).
  final String? exifTakenAt;
  final GeoFix? location;

  JsonMap toJson() => compactJson({
    'id': id,
    'kind': kind.name,
    'takenAt': takenAt,
    'sha256': sha256,
    'source': source?.name,
    'originalSha256': originalSha256,
    'exifTakenAt': exifTakenAt,
    'location': location?.toJson(),
  });
}

class GuardVideo {
  const GuardVideo({
    required this.id,
    required this.takenAt,
    required this.sha256,
    required this.mimeType,
    required this.bytes,
    required this.source,
    this.durationS,
    this.location,
  });

  static GuardVideo? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return GuardVideo(
      id: asString(map['id']) ?? '',
      takenAt: asString(map['takenAt']) ?? '',
      sha256: asString(map['sha256']) ?? '',
      mimeType: asString(map['mimeType']) ?? 'video/mp4',
      durationS: asDouble(map['durationS']),
      bytes: asInt(map['bytes']) ?? 0,
      source: MediaSource.fromJson(map['source']) ?? MediaSource.camera,
      location: GeoFix.fromJson(map['location']),
    );
  }

  final String id;
  final String takenAt;

  /// SHA-256 of the stored video bytes, lower-case hex.
  final String sha256;
  final String mimeType;
  final double? durationS;
  final int bytes;
  final MediaSource source;
  final GeoFix? location;

  JsonMap toJson() => compactJson({
    'id': id,
    'takenAt': takenAt,
    'sha256': sha256,
    'mimeType': mimeType,
    'durationS': jsNumber(durationS),
    'bytes': bytes,
    'source': source.name,
    'location': location?.toJson(),
  });
}

/// A numbered seal on the bag's zips: anyone opening the bag has to break it.
enum ClosureKind {
  zipTie('zip-tie'),
  tape('tape'),
  lock('lock');

  const ClosureKind(this.json);

  /// The name the record stores.
  final String json;

  static ClosureKind? fromJson(Object? value) {
    for (final kind in values) {
      if (kind.json == value) return kind;
    }
    return null;
  }
}

class Closure {
  const Closure({required this.kind, this.number});

  static Closure? fromJson(Object? json) {
    final map = asMap(json);
    final kind = ClosureKind.fromJson(map?['kind']);
    if (map == null || kind == null) return null;
    return Closure(kind: kind, number: asString(map['number']));
  }

  final ClosureKind kind;

  /// The number printed on the tie or tape.
  final String? number;

  JsonMap toJson() => compactJson({'kind': kind.json, 'number': number});
}

/// How a value got into the record: typed, scanned with the camera, or read from a photo.
enum ValueFrom {
  typed,
  scan,
  photo;

  static ValueFrom? fromJson(Object? value) => switch (value) {
    'typed' => typed,
    'scan' => scan,
    'photo' => photo,
    _ => null,
  };
}

/// What the traveller recorded for one bag.
class BagEvidence {
  const BagEvidence({
    required this.luggageId,
    this.checked,
    this.tagNumber,
    this.tagFrom,
    this.weightKg,
    this.weightFrom,
    this.homeWeightKg,
    this.marks,
    this.closure,
    this.photos = const [],
    this.videos,
  });

  static BagEvidence? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return BagEvidence(
      luggageId: asString(map['luggageId']) ?? '',
      checked: asBool(map['checked']),
      tagNumber: asString(map['tagNumber']),
      tagFrom: ValueFrom.fromJson(map['tagFrom']),
      weightKg: asDouble(map['weightKg']),
      weightFrom: ValueFrom.fromJson(map['weightFrom']),
      homeWeightKg: asDouble(map['homeWeightKg']),
      marks: asString(map['marks']),
      closure: Closure.fromJson(map['closure']),
      photos: [for (final photo in asList(map['photos'])) ?GuardPhoto.fromJson(photo)],
      videos: map['videos'] is List ? [for (final video in asList(map['videos'])) ?GuardVideo.fromJson(video)] : null,
    );
  }

  final String luggageId;

  /// Goes in the hold. Records from before this flag count bags with a tag number.
  final bool? checked;

  /// IATA 10-digit tag number from the claim stub (digits only). May come only at the end of check-in.
  final String? tagNumber;
  final ValueFrom? tagFrom;

  /// Weight shown on the check-in scale.
  final double? weightKg;
  final ValueFrom? weightFrom;

  /// Weight on a scale at home, before the trip, when the traveller has one.
  final double? homeWeightKg;

  /// Stickers, ribbons, scuffs: anything that tells this bag apart.
  final String? marks;
  final Closure? closure;
  final List<GuardPhoto> photos;
  final List<GuardVideo>? videos;

  JsonMap toJson() => compactJson({
    'luggageId': luggageId,
    'checked': checked,
    'tagNumber': tagNumber,
    'tagFrom': tagFrom?.name,
    'weightKg': jsNumber(weightKg),
    'weightFrom': weightFrom?.name,
    'homeWeightKg': jsNumber(homeWeightKg),
    'marks': marks,
    'closure': closure?.toJson(),
    'photos': [for (final photo in photos) photo.toJson()],
    'videos': videos == null ? null : [for (final video in videos!) video.toJson()],
  });

  BagEvidence copyWith({
    Object? checked = _unset,
    Object? tagNumber = _unset,
    Object? tagFrom = _unset,
    Object? weightKg = _unset,
    Object? weightFrom = _unset,
    Object? homeWeightKg = _unset,
    Object? marks = _unset,
    Object? closure = _unset,
    List<GuardPhoto>? photos,
    Object? videos = _unset,
  }) => BagEvidence(
    luggageId: luggageId,
    checked: _pick(checked, this.checked),
    tagNumber: _pick(tagNumber, this.tagNumber),
    tagFrom: _pick(tagFrom, this.tagFrom),
    weightKg: _pick(weightKg, this.weightKg),
    weightFrom: _pick(weightFrom, this.weightFrom),
    homeWeightKg: _pick(homeWeightKg, this.homeWeightKg),
    marks: _pick(marks, this.marks),
    closure: _pick(closure, this.closure),
    photos: photos ?? this.photos,
    videos: _pick(videos, this.videos),
  );
}

/// Where the bags were checked in.
class DeskInfo {
  const DeskInfo({this.desk, this.location});

  static DeskInfo? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return DeskInfo(desk: asString(map['desk']), location: GeoFix.fromJson(map['location']));
  }

  /// Desk or counter number, which tells investigators which camera to look at.
  final String? desk;
  final GeoFix? location;

  JsonMap toJson() => compactJson({'desk': desk, 'location': location?.toJson()});
}

/// This phone's signature over a sealed text: Ed25519, over the 32 bytes of
/// the text's SHA-256 (`sign.dart`).
class SealSignature {
  const SealSignature({required this.signature, required this.publicKey});

  static SealSignature? fromJson(Object? json) {
    final map = asMap(json);
    final signature = asString(map?['signature']) ?? '';
    final publicKey = asString(map?['publicKey']) ?? '';
    return signature.isEmpty || publicKey.isEmpty ? null : SealSignature(signature: signature, publicKey: publicKey);
  }

  /// The 64 bytes of the signature, Base64.
  final String signature;

  /// The public key that checks it, PEM. Each seal carries its own, so it
  /// still checks once the phone has another key, or is gone.
  final String publicKey;

  JsonMap toJson() => {'algorithm': 'Ed25519', 'signature': signature, 'publicKey': publicKey};
}

/// A seal or the arrival seal: something signed.
abstract interface class Signable {
  /// This phone's signature. Unset until it has signed.
  SealSignature? get signature;
}

/// A sealed text and its fingerprint, before the store numbers it as the
/// next [Seal]: what `sealRecord` returns and `GuardStore.addSeal` takes.
class SealDraft {
  const SealDraft({required this.sealedAt, required this.manifest, required this.sha256});

  final String sealedAt;

  /// The exact text that was hashed.
  final String manifest;

  /// SHA-256 of [manifest], lower-case hex.
  final String sha256;
}

class Seal implements Signable {
  const Seal({
    required this.version,
    required this.sealedAt,
    required this.manifest,
    required this.sha256,
    this.signature,
    this.sharedAt,
    this.sentTo,
    this.supersededAt,
  });

  static Seal? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return Seal(
      version: asInt(map['version']) ?? 1,
      sealedAt: asString(map['sealedAt']) ?? '',
      manifest: asString(map['manifest']) ?? '',
      sha256: asString(map['sha256']) ?? '',
      signature: SealSignature.fromJson(map['phoneSignature']),
      sharedAt: asString(map['sharedAt']),
      sentTo: asString(map['sentTo']),
      supersededAt: asString(map['supersededAt']),
    );
  }

  /// 1 for the first seal, then 2, 3… each time the record is sealed again after changes.
  final int version;
  final String sealedAt;

  /// The exact text that was hashed, so the seal can be checked again later.
  final String manifest;

  /// SHA-256 of [manifest], lower-case hex.
  final String sha256;
  @override
  final SealSignature? signature;

  /// When the record last went out to someone else: the share sheet handed
  /// it to an app, or the traveller said it went.
  final String? sharedAt;

  /// The trusted contact's name, once the traveller said a copy went to
  /// them: the app never learns who the share sheet sent it to.
  final String? sentTo;

  /// When the traveller unsealed it to make changes. The old version stays, so the record's history shows.
  final String? supersededAt;

  JsonMap toJson() => compactJson({
    'version': version,
    'sealedAt': sealedAt,
    'manifest': manifest,
    'sha256': sha256,
    'phoneSignature': signature?.toJson(),
    'sharedAt': sharedAt,
    'sentTo': sentTo,
    'supersededAt': supersededAt,
  });

  Seal copyWith({Object? signature = _unset, Object? sharedAt = _unset, Object? sentTo = _unset, Object? supersededAt = _unset}) => Seal(
    version: version,
    sealedAt: sealedAt,
    manifest: manifest,
    sha256: sha256,
    signature: _pick(signature, this.signature),
    sharedAt: _pick(sharedAt, this.sharedAt),
    sentTo: _pick(sentTo, this.sentTo),
    supersededAt: _pick(supersededAt, this.supersededAt),
  );
}

/// What happened when the traveller checked a bag at the carousel.
enum ArrivalOutcome {
  /// The tag is theirs and so is the bag.
  match('match'),

  /// Their tag is on a bag that is not theirs.
  notMyBag('not-my-bag'),

  /// The scanned tag is not one of theirs.
  notYours('not-yours'),

  /// Their bag came off the belt without its tag.
  noTag('no-tag'),

  /// Their bag never arrived.
  missing('missing'),

  /// Their bag, but with its seal broken or a different weight.
  tampered('tampered');

  const ArrivalOutcome(this.json);

  /// The name the record stores.
  final String json;

  static ArrivalOutcome? fromJson(Object? value) {
    for (final outcome in values) {
      if (outcome.json == value) return outcome;
    }
    return null;
  }
}

/// How the seal on the zips looked at the carousel.
enum ClosureState {
  intact,
  broken,
  missing;

  static ClosureState? fromJson(Object? value) => switch (value) {
    'intact' => intact,
    'broken' => broken,
    'missing' => missing,
    _ => null,
  };
}

class ArrivalCheck {
  const ArrivalCheck({
    required this.at,
    required this.outcome,
    this.luggageId,
    this.scannedTag,
    this.tagFrom,
    this.weightKg,
    this.weightFrom,
    this.closureIntact,
    this.closureState,
    this.closureNumberMatches,
    this.photos,
    this.laterPhotos,
  });

  static ArrivalCheck? fromJson(Object? json) {
    final map = asMap(json);
    final outcome = ArrivalOutcome.fromJson(map?['outcome']);
    if (map == null || outcome == null) return null;
    return ArrivalCheck(
      at: asString(map['at']) ?? '',
      outcome: outcome,
      luggageId: asString(map['luggageId']),
      scannedTag: asString(map['scannedTag']),
      tagFrom: ValueFrom.fromJson(map['tagFrom']),
      weightKg: asDouble(map['weightKg']),
      weightFrom: ValueFrom.fromJson(map['weightFrom']),
      closureIntact: asBool(map['closureIntact']),
      closureState: ClosureState.fromJson(map['closureState']),
      closureNumberMatches: asBool(map['closureNumberMatches']),
      photos: map['photos'] is List ? [for (final photo in asList(map['photos'])) ?GuardPhoto.fromJson(photo)] : null,
      laterPhotos: map['laterPhotos'] is List ? [for (final photo in asList(map['laterPhotos'])) ?GuardPhoto.fromJson(photo)] : null,
    );
  }

  final String at;
  final ArrivalOutcome outcome;

  /// The bag the check was about, when known.
  final String? luggageId;

  /// Digits read from the tag at the carousel, when one was scanned or typed.
  final String? scannedTag;

  /// How [scannedTag] was read: scanned, or typed off the tag. Unset on checks from before typing.
  final ValueFrom? tagFrom;

  /// What the bag weighed on arrival, when the traveller could weigh it.
  final double? weightKg;
  final ValueFrom? weightFrom;

  /// Whether the seal on the zips was unbroken: the yes or no of
  /// [closureState], part of the text the arrival seal fingerprints.
  final bool? closureIntact;

  /// Whether the seal was there and unbroken, broken, or gone. Unset when nobody looked at it.
  final ClosureState? closureState;

  /// Whether the number on the seal is still the one recorded at home.
  final bool? closureNumberMatches;

  /// Photos taken at the carousel, by checks from before photos moved to after the airport.
  final List<GuardPhoto>? photos;

  /// Photos of the bag and its seal, added to this check once the traveller had left the airport.
  final List<GuardPhoto>? laterPhotos;

  JsonMap toJson() => compactJson({
    'at': at,
    'outcome': outcome.json,
    'luggageId': luggageId,
    'scannedTag': scannedTag,
    'tagFrom': tagFrom?.name,
    'weightKg': jsNumber(weightKg),
    'weightFrom': weightFrom?.name,
    'closureIntact': closureIntact,
    'closureState': closureState?.name,
    'closureNumberMatches': closureNumberMatches,
    'photos': photos == null ? null : [for (final photo in photos!) photo.toJson()],
    'laterPhotos': laterPhotos == null ? null : [for (final photo in laterPhotos!) photo.toJson()],
  });

  ArrivalCheck withLaterPhoto(GuardPhoto photo) => ArrivalCheck(
    at: at,
    outcome: outcome,
    luggageId: luggageId,
    scannedTag: scannedTag,
    tagFrom: tagFrom,
    weightKg: weightKg,
    weightFrom: weightFrom,
    closureIntact: closureIntact,
    closureState: closureState,
    closureNumberMatches: closureNumberMatches,
    photos: photos,
    laterPhotos: [...?laterPhotos, photo],
  );
}

/// The kinds of change the event chain records, as the record names them.
enum GuardEventType {
  bags('bags'),
  desk('desk'),
  details('details'),
  photoAdded('photo-added'),
  photoRemoved('photo-removed'),
  videoAdded('video-added'),
  videoRemoved('video-removed'),
  sealed('sealed'),
  unsealed('unsealed'),
  signed('signed'),
  shared('shared'),
  arrival('arrival'),
  arrivalPhotoAdded('arrival-photo-added'),
  arrivalSealed('arrival-sealed'),
  cctvRequested('cctv-requested');

  const GuardEventType(this.json);

  /// The name the record stores.
  final String json;

  static GuardEventType? fromJson(Object? value) {
    for (final type in values) {
      if (type.json == value) return type;
    }
    return null;
  }
}

/// One change to the record. Each event carries the hash of the one before,
/// so removing or editing an event breaks every hash after it.
///
/// [type] and [data] stay exactly as read, never re-typed, because the hash
/// is taken over them: an unknown type or field from a newer version still
/// hashes the same.
class GuardEvent {
  const GuardEvent({required this.seq, required this.at, required this.type, required this.data, required this.prev, required this.hash});

  static GuardEvent? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    final seq = map['seq'];
    return GuardEvent(
      seq: seq is num ? seq : 0,
      at: asString(map['at']) ?? '',
      type: asString(map['type']) ?? '',
      data: asMap(map['data']) ?? const {},
      prev: asString(map['prev']) ?? '',
      hash: asString(map['hash']) ?? '',
    );
  }

  /// 1 for the first event. Kept as read, so a tampered `1.5` still fails the check.
  final num seq;
  final String at;

  /// A [GuardEventType]'s `json` name.
  final String type;

  /// The event's fields, as decoded JSON.
  final JsonMap data;

  /// `hash` of the previous event; 64 zeros for the first.
  final String prev;

  /// SHA-256 of the canonical JSON of `{seq, at, type, data, prev}`.
  final String hash;

  GuardEventType? get knownType => GuardEventType.fromJson(type);

  JsonMap toJson() => {'seq': seq, 'at': at, 'type': type, 'data': data, 'prev': prev, 'hash': hash};
}

/// The carousel checks, sealed and signed on their own after landing.
class ArrivalSeal implements Signable {
  const ArrivalSeal({required this.sealedAt, required this.manifest, required this.sha256, this.signature});

  static ArrivalSeal? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return ArrivalSeal(
      sealedAt: asString(map['sealedAt']) ?? '',
      manifest: asString(map['manifest']) ?? '',
      sha256: asString(map['sha256']) ?? '',
      signature: SealSignature.fromJson(map['phoneSignature']),
    );
  }

  final String sealedAt;
  final String manifest;
  final String sha256;
  @override
  final SealSignature? signature;

  JsonMap toJson() => compactJson({'sealedAt': sealedAt, 'manifest': manifest, 'sha256': sha256, 'phoneSignature': signature?.toJson()});

  ArrivalSeal copyWith({required SealSignature signature}) =>
      ArrivalSeal(sealedAt: sealedAt, manifest: manifest, sha256: sha256, signature: signature);
}

/// Everything tag guard keeps for one trip.
class GuardRecord {
  const GuardRecord({
    required this.tripId,
    required this.updatedAt,
    this.selected,
    this.desk,
    this.bags = const [],
    this.seals = const [],
    this.arrivals = const [],
    this.arrivalSeal,
    this.earlierArrivalSeals,
    this.events = const [],
  });

  static GuardRecord? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null) return null;
    return GuardRecord(
      tripId: asString(map['tripId']) ?? '',
      selected: map['selected'] is List ? [for (final id in asList(map['selected'])) ?asString(id)] : null,
      desk: DeskInfo.fromJson(map['desk']),
      bags: [for (final bag in asList(map['bags'])) ?BagEvidence.fromJson(bag)],
      seals: [for (final seal in asList(map['seals'])) ?Seal.fromJson(seal)],
      arrivals: [for (final check in asList(map['arrivals'])) ?ArrivalCheck.fromJson(check)],
      arrivalSeal: ArrivalSeal.fromJson(map['arrivalSeal']),
      earlierArrivalSeals: map['earlierArrivalSeals'] is List
          ? [for (final seal in asList(map['earlierArrivalSeals'])) ?ArrivalSeal.fromJson(seal)]
          : null,
      events: [for (final event in asList(map['events'])) ?GuardEvent.fromJson(event)],
      updatedAt: asString(map['updatedAt']) ?? '',
    );
  }

  final String tripId;

  /// The bags the traveller is checking in, in the order picked. Unset on records from before the wizard.
  final List<String>? selected;
  final DeskInfo? desk;
  final List<BagEvidence> bags;

  /// Every seal, oldest first. Only the last can be current; earlier ones are superseded.
  final List<Seal> seals;

  /// Carousel checks, newest last. Added after sealing, so covered by the arrival seal rather than the check-in one.
  final List<ArrivalCheck> arrivals;
  final ArrivalSeal? arrivalSeal;

  /// Signed arrival seals that a later one replaced, oldest first: the one
  /// made at the carousel stays when photos are added after the airport.
  final List<ArrivalSeal>? earlierArrivalSeals;
  final List<GuardEvent> events;
  final String updatedAt;

  JsonMap toJson() => compactJson({
    'tripId': tripId,
    'selected': selected,
    'desk': desk?.toJson(),
    'bags': [for (final bag in bags) bag.toJson()],
    'seals': [for (final seal in seals) seal.toJson()],
    'arrivals': [for (final check in arrivals) check.toJson()],
    'arrivalSeal': arrivalSeal?.toJson(),
    'earlierArrivalSeals': earlierArrivalSeals == null ? null : [for (final seal in earlierArrivalSeals!) seal.toJson()],
    'events': [for (final event in events) event.toJson()],
    'updatedAt': updatedAt,
  });

  GuardRecord copyWith({
    Object? selected = _unset,
    Object? desk = _unset,
    List<BagEvidence>? bags,
    List<Seal>? seals,
    List<ArrivalCheck>? arrivals,
    Object? arrivalSeal = _unset,
    List<ArrivalSeal>? earlierArrivalSeals,
    List<GuardEvent>? events,
    String? updatedAt,
  }) => GuardRecord(
    tripId: tripId,
    selected: _pick(selected, this.selected),
    desk: _pick(desk, this.desk),
    bags: bags ?? this.bags,
    seals: seals ?? this.seals,
    arrivals: arrivals ?? this.arrivals,
    arrivalSeal: _pick(arrivalSeal, this.arrivalSeal),
    earlierArrivalSeals: earlierArrivalSeals ?? this.earlierArrivalSeals,
    events: events ?? this.events,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
