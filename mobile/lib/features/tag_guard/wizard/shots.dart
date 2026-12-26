/// The shots the check-in wizard asks for, and the order a camera session
/// walks through them (`shots.tsx`). The bag is photographed at home; the
/// shots at the desk are only ever offered.
library;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import '../checks.dart';
import '../models.dart';

enum Shot {
  packed,
  closure,
  bag,
  video,
  scale,
  tag;

  /// The photo kind this shot is kept as; null for the video.
  PhotoKind? get photoKind => switch (this) {
    Shot.packed => PhotoKind.packed,
    Shot.closure => PhotoKind.closure,
    Shot.bag => PhotoKind.bag,
    Shot.scale => PhotoKind.scale,
    Shot.tag => PhotoKind.tag,
    Shot.video => null,
  };
}

/// One shot: its name, what to frame, and its icon.
class ShotInfo {
  const ShotInfo(this.shot, this.label, this.hint, this.icon);

  final Shot shot;
  final String label;
  final String hint;
  final IconData icon;
}

/// Said with every shot taken inside the airport.
const airportCaution = 'Only if photos are allowed here, and only of your bag.';

/// The shots at home, in the order the slots show them: the bag open, then
/// closed with its seal, then whole, and a clip of it alone.
const homeShots = [
  ShotInfo(
    Shot.packed,
    'Packed',
    'Your bag open and packed, before you close it. Keep people out of the frame.',
    Icons.inventory_2_outlined,
  ),
  ShotInfo(
    Shot.closure,
    'Seal',
    'Your bag closed with a numbered zip tie, tape or lock, with its number readable. Keep people out of the frame.',
    Icons.lock_outline_rounded,
  ),
  ShotInfo(
    Shot.bag,
    'Bag',
    'The whole bag, closed, plus anything that makes it yours: stickers, a ribbon, scuffs. Keep people out of the frame.',
    Icons.luggage_outlined,
  ),
  ShotInfo(
    Shot.video,
    'Video',
    'Film your bag at home before you leave: up to 20 seconds of your bag alone, turned around and ending on the seal. Keep people out of the frame.',
    Icons.videocam_outlined,
  ),
];

/// The shots at the desk, which the record never needs.
const deskShots = [
  ShotInfo(
    Shot.scale,
    'Scale',
    '$airportCaution Your bag on the scale, with the weight readable. Keep people out of the frame.',
    Icons.scale_outlined,
  ),
  ShotInfo(
    Shot.tag,
    'Tag',
    '$airportCaution The airline tag on your bag, with the barcode and number readable. Keep people out of the frame.',
    Icons.local_offer_outlined,
  ),
];

/// Every shot.
const shots = [...homeShots, ...deskShots];

ShotInfo shotInfo(Shot shot) => shots.firstWhere((info) => info.shot == shot);

/// The photo shots a camera session at home walks through for each bag. Video is offered, never forced.
const homeSession = [Shot.packed, Shot.closure, Shot.bag];

/// The photo shots a camera session at the desk walks through.
const deskSession = [Shot.scale, Shot.tag];

bool hasShot(RecordedBag bag, Shot shot) =>
    shot == Shot.video ? (bag.evidence.videos ?? const []).isNotEmpty : bag.evidence.photos.any((p) => p.kind == shot.photoKind);

/// Where a camera session goes after a shot: the next missing shot in
/// [order] of this bag, then of the next bag.
({String bagId, Shot shot})? nextShot(List<RecordedBag> bags, String bagId, Shot shot, {List<Shot> order = homeSession}) {
  final found = bags.indexWhere((b) => b.luggage.id == bagId);
  final start = found < 0 ? 0 : found;
  final ordered = [...bags.sublist(start), ...bags.sublist(0, start)];
  for (final bag in ordered) {
    final missing = order.firstWhereOrNull((s) => !hasShot(bag, s) && !(bag.luggage.id == bagId && s == shot));
    if (missing != null) return (bagId: bag.luggage.id, shot: missing);
  }
  return null;
}
