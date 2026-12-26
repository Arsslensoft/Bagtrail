import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/json.dart';
import '../../core/providers.dart';
import '../../data/trips_repository.dart';
import '../../models/luggage.dart';
import '../../models/trip.dart';
import '../../ui/ui.dart';
import '../../utils/pick_media.dart';
import '../../utils/share_file.dart';

/// What went wrong, in words for a snackbar: the error's own message when it
/// has one, else [fallback].
String errorMessage(Object error, String fallback) {
  final message = switch (error) {
    FormatException(:final message) => message,
    StateError(:final message) => message,
    _ => '',
  };
  return message.trim().isEmpty ? fallback : message;
}

/// Shares the trip and its bags as a `lo-trip` file, from [context]'s
/// widget on iPad. A failure is told in a snackbar.
Future<void> exportTripFile(BuildContext context, WidgetRef ref, Trip trip) =>
    _exportJson(context, ref, name: trip.name, kind: 'trip', payload: () => ref.read(tripsRepositoryProvider).exportTrip(trip.id));

/// Shares the bag as a `lo-bag` file. A failure is told in a snackbar.
Future<void> exportLuggageFile(BuildContext context, WidgetRef ref, Luggage luggage) =>
    _exportJson(context, ref, name: luggage.name, kind: 'bag', payload: () => ref.read(tripsRepositoryProvider).exportLuggage(luggage.id));

Future<void> _exportJson(
  BuildContext context,
  WidgetRef ref, {
  required String name,
  required String kind,
  required JsonMap Function() payload,
}) async {
  final origin = shareOrigin(context);
  try {
    final json = const JsonEncoder.withIndent('  ').convert(payload());
    final fileName = exportFileName(name, kind, now: ref.read(clockProvider)());
    await ref
        .read(fileSharerProvider)
        .saveJsonFile(
          fileName,
          json,
          ShareCopy(title: '${kind == 'trip' ? 'Trip' : 'Bag'} export: $name', text: 'Exported $kind data ($fileName)'),
          origin: origin,
        );
  } catch (err) {
    if (context.mounted) showAppSnack(context, errorMessage(err, 'Export failed'));
  }
}

/// Lets the traveller pick a `lo-trip` file, adds its trip and bags, and
/// says so in a snackbar, or what was wrong with the file. Resolves to the
/// new trip, or null when nothing was imported.
Future<Trip?> importTripFile(BuildContext context, WidgetRef ref) async {
  try {
    final picked = await ref.read(mediaPickerProvider).pickFile(extensions: const ['json']);
    if (picked == null) return null;

    final Object? payload;
    try {
      payload = jsonDecode(utf8.decode(picked.bytes));
    } on FormatException {
      if (context.mounted) showAppSnack(context, 'This file is not valid JSON.');
      return null;
    }

    final trip = ref.read(tripsRepositoryProvider).importTrip(payload);
    unawaited(HapticFeedback.mediumImpact());
    if (context.mounted) {
      final source = picked.name.isEmpty ? 'selected file' : picked.name;
      showAppSnack(context, 'Imported trip "${trip.name}" from $source');
    }
    return trip;
  } catch (err) {
    if (context.mounted) showAppSnack(context, errorMessage(err, 'Failed to import trip file'));
    return null;
  }
}
