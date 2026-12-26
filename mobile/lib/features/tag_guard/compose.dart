import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../../core/time.dart';

/// A mail link with no recipient yet, for a letter the traveller addresses themselves.
String mailtoUrl(String subject, String body) => 'mailto:?subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}';

/// Hands links to the phone, which opens mail links in the mail app. Tests
/// replace it to see what was opened.
class ExternalLinks {
  const ExternalLinks();

  /// Opens [url] outside the app. False when no app on the phone takes it.
  Future<bool> openExternal(String url) async {
    try {
      // The text as it is: parsing it into a Uri first would re-encode the message.
      return await launchUrlString(url, mode: LaunchMode.externalApplication);
    } on Object catch (err) {
      // Only the scheme and the kind of failure: the link holds the whole letter, and the phone's log keeps what is
      // printed, also in release builds. The error's own text can repeat the link.
      debugPrint('Could not open a ${Uri.tryParse(url)?.scheme ?? 'malformed'} link: ${err.runtimeType}');
      return false;
    }
  }
}

final externalLinksProvider = Provider<ExternalLinks>((ref) => const ExternalLinks());

/// `2026-10-13 08:12 UTC`: one clock for every reader, whatever their time zone.
String _utc(String iso) {
  final time = parseIso(iso);
  return time == null ? iso : '${isoString(time).substring(0, 16).replaceFirst('T', ' ')} UTC';
}

/// The message that goes with the report file: enough to act on, and to
/// check the file against, even if the file is lost on the way.
///
/// [sealedAt] is when the phone sealed it, by its own clock, and [key] the
/// start of the fingerprint of the key it was signed with. [arrivals] is the
/// seal over the carousel checks.
String contactMessage({
  String? contactName,
  required String tripName,
  String? flight,
  required String fingerprint,
  required String sealedAt,
  String? key,
  ({String sealedAt, String fingerprint})? arrivals,
}) {
  final name = (contactName ?? '').trim().split(RegExp(r'\s+')).first;
  final trip =
      '${tripName.trim().isEmpty ? '' : ' for ${tripName.trim()}'}${flight != null && flight.isNotEmpty ? ' (flight $flight)' : ''}';
  return [
    '${name.isEmpty ? 'This' : 'Hi $name, this'} is the record of my checked bags$trip. '
        'It is the file with this message, and opens in any browser.',
    [
      "Sealed at ${_utc(sealedAt)} by my phone's clock. Fingerprint: $fingerprint",
      if (key != null && key.isNotEmpty) "\nSigned with my phone's key: $key",
    ].join(),
    if (arrivals != null)
      'It includes my checks at the carousel, sealed at ${_utc(arrivals.sealedAt)}. Their fingerprint: ${arrivals.fingerprint}',
    'If anything happens to me or my bags on this trip, this record shows which bags were mine. Please keep this message and the file.',
  ].join('\n\n');
}
