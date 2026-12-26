/// Photos taken once the traveller has left the airport: the claim stub,
/// added to the check-in record with a new seal, and the bag and its seal,
/// added to the carousel check they belong to. None carries a location.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/luggage.dart';
import '../../models/trip.dart';
import 'camera/types.dart';
import 'models.dart';
import 'seal.dart';
import 'send.dart';
import 'sign.dart';
import 'store.dart';
import 'wizard/media.dart';

/// Whether the record has been sealed at the desk, so a photo of the claim stub can follow it.
bool sealedAtDesk(GuardRecord record) => record.seals.any((seal) => !isHomeSeal(seal));

/// The carousel check a photo of [luggageId] goes with: its latest. -1 when the bag has none.
int laterCheckIndex(GuardRecord record, String luggageId) => record.arrivals.lastIndexWhere((a) => a.luggageId == luggageId);

/// Keeps photos taken after the airport where they belong.
class LaterPhotos {
  const LaterPhotos(this._ref);

  final Ref _ref;

  GuardStore get _store => _ref.read(guardStoreProvider);

  GuardSigner get _signer => _ref.read(guardSignerProvider);

  /// Adds a photo of [luggageId]'s claim stub. Once the record was sealed at
  /// the desk, it is opened, given the photo and sealed again as its next
  /// version, so the seal made at the desk stays as it was, signed.
  ///
  /// What can fail comes first, while the record is as it was: keeping the
  /// photo's bytes and reading the claim pack's photos the seal lists. The
  /// record is sealed again whatever happens after it is opened, and whether
  /// it is goes by the desk's seal rather than by one being current, so a
  /// record an earlier stub left open is sealed with this one.
  Future<GuardRecord> addStubPhoto(Trip trip, List<Luggage> luggages, String luggageId, CapturedMedia media) async {
    final photo = await _ref.read(guardMediaProvider).storePhoto(PhotoKind.stub, media, null);
    final record = _store.getGuardRecord(trip.id);
    if (!sealedAtDesk(record)) return _store.addBagPhoto(trip.id, luggageId, photo);
    final packed = (await _ref.read(guardSenderProvider).packedPhotos(luggages, record)).hashes;
    if (currentSeal(record) != null) _store.unseal(trip.id, reason: 'later');
    try {
      _store.addBagPhoto(trip.id, luggageId, photo);
    } on Object {
      // Sealed again without it, rather than left open.
      await _signer.seal(trip, luggages, packed: packed);
      rethrow;
    }
    return _signer.seal(trip, luggages, packed: packed);
  }

  /// Adds a photo of [kind] to [luggageId]'s latest carousel check. The
  /// checks are sealed and signed again in the background, so the camera
  /// closes as soon as the photo is kept. The seal made at the carousel is
  /// kept with the earlier ones.
  Future<GuardRecord> addArrivalPhoto(String tripId, String luggageId, PhotoKind kind, CapturedMedia media) async {
    final index = laterCheckIndex(_store.getGuardRecord(tripId), luggageId);
    if (index < 0) throw const GuardRecordError('Check the bag at the carousel first.');
    final photo = await _ref.read(guardMediaProvider).storePhoto(kind, media, null);
    final record = _store.addArrivalPhoto(tripId, index, photo);
    unawaited(_signer.signRest(tripId));
    return record;
  }
}

final laterPhotosProvider = Provider<LaterPhotos>(LaterPhotos.new);
