/// The hybrid logical clock that orders the writes a backup merges.
///
/// A timestamp is the wall-clock time in milliseconds, raised past every
/// timestamp this phone has already made or restored, plus a counter for
/// writes in the same millisecond, plus the id of the phone that made it.
/// A phone whose clock is behind still writes after what it has restored,
/// and two writes never compare equal unless they are the same write.
library;

/// How far ahead of this phone's clock a restored timestamp may be. A write
/// stamped further ahead would win every merge until the clocks caught up:
/// one from a phone set a day ahead would for a day. So a backup with one is
/// refused. Phones set their clocks from the network, well within this.
const maxClockAhead = Duration(minutes: 10);

/// The highest counter this phone makes or takes, half of what the text
/// holds. A phone counts up only while its clock is behind the newest
/// timestamp it has seen, once a write, so an honest one stays far below.
/// One restored near [Hlc.maxCounter] would leave no room to count on, and
/// past four places no phone reads the timestamp. So a restored one above
/// this is left out, and this phone never makes one above it either.
const maxReceivedCounter = Hlc.maxCounter ~/ 2;

/// One timestamp. Later [millis] wins, then the higher [counter], then the
/// higher [node], so every phone orders the same two writes the same way.
class Hlc implements Comparable<Hlc> {
  const Hlc(this.millis, this.counter, this.node);

  /// The earliest timestamp, before any write.
  static const zero = Hlc(0, 0, '');

  /// The highest counter the text holds: `zzzz`, four places in base 36.
  static const maxCounter = 36 * 36 * 36 * 36 - 1;

  /// Milliseconds since the epoch, UTC.
  final int millis;

  /// Writes in the same millisecond, counted from 0.
  final int counter;

  /// The phone that made it. Every phone says `local`; tests name theirs.
  final String node;

  /// The timestamp in [text], as [toString] writes it, or null when it isn't one.
  static Hlc? tryParse(Object? text) {
    if (text is! String) return null;
    final match = _pattern.firstMatch(text);
    if (match == null) return null;
    return Hlc(int.parse(match[1]!), int.parse(match[2]!, radix: 36), match[3]!);
  }

  static final _pattern = RegExp(r'^(\d{15})-([0-9a-z]{4})-([0-9a-z]*)$');

  DateTime get time => DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);

  @override
  int compareTo(Hlc other) {
    if (millis != other.millis) return millis.compareTo(other.millis);
    if (counter != other.counter) return counter.compareTo(other.counter);
    return node.compareTo(other.node);
  }

  bool operator >(Hlc other) => compareTo(other) > 0;

  bool operator <(Hlc other) => compareTo(other) < 0;

  @override
  bool operator ==(Object other) => other is Hlc && other.millis == millis && other.counter == counter && other.node == node;

  @override
  int get hashCode => Object.hash(millis, counter, node);

  /// `001792051200000-0000-<node>`: fixed width, so the text sorts as the timestamps do.
  @override
  String toString() => '${millis.toString().padLeft(15, '0')}-${counter.toRadixString(36).padLeft(4, '0')}-$node';
}

/// A restored timestamp is too far ahead of this phone's clock.
class ClockAheadError implements Exception {
  const ClockAheadError(this.received);

  final Hlc received;

  @override
  String toString() => 'ClockAheadError($received)';
}

/// Makes timestamps for one phone.
class HybridClock {
  HybridClock({required this.node, Hlc? last, DateTime Function()? wall}) : _last = last ?? Hlc.zero, _wall = wall ?? DateTime.now;

  /// What this phone's timestamps are signed with.
  final String node;
  final DateTime Function() _wall;
  Hlc _last;

  /// The newest timestamp made or restored so far.
  Hlc get last => _last;

  /// A timestamp for a write now, later than every one before it. With the
  /// counter at [maxReceivedCounter], it moves on to the next millisecond
  /// instead, so other phones take it: a counter past [Hlc.maxCounter]
  /// would take a fifth place, and no phone could read the timestamp.
  Hlc tick() {
    final now = _wall().millisecondsSinceEpoch;
    if (now > _last.millis) {
      _last = Hlc(now, 0, node);
    } else if (_last.counter < maxReceivedCounter) {
      _last = Hlc(_last.millis, _last.counter + 1, node);
    } else {
      _last = Hlc(_last.millis + 1, 0, node);
    }
    return _last;
  }

  /// Raises the clock past [received], so writes made after it come after
  /// it. Throws [ClockAheadError] for a timestamp more than [maxClockAhead]
  /// ahead of this phone's clock, without moving the clock.
  void receive(Hlc received) {
    checkNotAhead(received);
    if (received > _last) _last = Hlc(received.millis, received.counter, node);
  }

  /// Throws [ClockAheadError] when [received] is more than [maxClockAhead] ahead of now.
  void checkNotAhead(Hlc received) {
    if (received.millis > _wall().add(maxClockAhead).millisecondsSinceEpoch) throw ClockAheadError(received);
  }

  /// Whether [received] leaves this phone's clock room to count on from it:
  /// its counter is no higher than [maxReceivedCounter].
  static bool leavesRoom(Hlc received) => received.counter <= maxReceivedCounter;
}
