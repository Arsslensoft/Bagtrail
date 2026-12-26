/// What tag guard says about photos and filming. It never says that
/// anything is legal or allowed: it says what it doesn't ask for, and that
/// local rules differ.
library;

import 'package:flutter/material.dart';

import '../../ui/ui.dart';

/// The note tag guard shows until the traveller has read it.
const photoNote =
    'Rules on filming and photos at airports differ by country. Tag guard never needs photos of people or of airport areas: record your bag at home and after you leave the airport.';

/// What the terms of use say about tag guard's photos and videos.
const photoTerms =
    "Tag guard doesn't give legal advice. You are responsible for following the local rules on photos and filming wherever you use it, including at airports and border controls.";

/// What tag guard asks the camera for, and where.
const _where = [
  (Icons.home_outlined, 'At home or the hotel, before you leave: your bag open and packed, closed with its seal, and whole.'),
  (Icons.keyboard_outlined, 'At the desk and the carousel: nothing. Type or scan the tag numbers, and note weights and the seal.'),
  (Icons.photo_camera_outlined, 'After you leave the airport: the claim stub, and the bag and its seal as they arrived.'),
  (Icons.person_off_outlined, 'Never people. Keep staff, officials and other travellers out of every photo.'),
];

/// The note, where tag guard takes photos, and the terms, in a sheet.
Future<void> showPhotoRulesSheet(BuildContext context) => showAppSheet<void>(
  context,
  (sheet) => AppSheet(
    title: 'Photos and filming',
    icon: Icons.photo_camera_outlined,
    actions: [AppButton.secondary(label: 'Close', large: true, expand: true, onPressed: () => Navigator.of(sheet).pop())],
    children: [
      Text(photoNote, style: sheet.t.body.copyWith(color: sheet.c.textBody)),
      const SizedBox(height: 16),
      for (final (icon, text) in _where)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: sheet.c.text2),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text, style: sheet.t.small.copyWith(color: sheet.c.textBody)),
              ),
            ],
          ),
        ),
      const SizedBox(height: 4),
      Text(photoTerms, style: sheet.t.small.copyWith(color: sheet.c.text3)),
    ],
  ),
);
