import 'package:intl/intl.dart';

import '../core/time.dart';

/// `just now`, `5m ago`, `3h ago`, `12d ago`, then the calendar date in the
/// phone's locale, like `Oct 12, 2026`. A time in the future reads as just
/// now; text that is not a date reads as nothing.
String formatDistanceToNow(String isoString, {DateTime? now}) {
  final then = parseIso(isoString);
  if (then == null) return '';
  final diff = (now ?? DateTime.now()).difference(then).inMilliseconds ~/ 1000;

  if (diff < 60) return 'just now';
  if (diff < 3600) return '${diff ~/ 60}m ago';
  if (diff < 86400) return '${diff ~/ 3600}h ago';
  if (diff < 86400 * 30) return '${diff ~/ 86400}d ago';
  return DateFormat.yMMMd().format(then.toLocal());
}
