import 'package:bagtrail/features/backup/clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime.utc(2026, 10, 15, 8);

  group('Hlc', () {
    test('orders by time, then counter, then node', () {
      const a = Hlc(1000, 0, 'b');
      expect(const Hlc(1001, 0, 'a') > a, isTrue);
      expect(const Hlc(1000, 1, 'a') > a, isTrue);
      expect(const Hlc(1000, 0, 'c') > a, isTrue);
      expect(const Hlc(1000, 0, 'a') < a, isTrue);
      expect(const Hlc(1000, 0, 'b'), a);
    });

    test('reads back what it writes, and sorts as text as it does as timestamps', () {
      final stamps = [const Hlc(5, 40, 'aa'), const Hlc(1792051200000, 0, 'ff'), const Hlc(5, 3, 'zz'), Hlc.zero];
      for (final stamp in stamps) {
        expect(Hlc.tryParse(stamp.toString()), stamp);
      }
      final sorted = [...stamps]..sort();
      expect([...stamps.map((s) => '$s')]..sort(), [for (final s in sorted) '$s']);
      expect(Hlc.tryParse('nope'), isNull);
      expect(Hlc.tryParse(12), isNull);
    });
  });

  group('HybridClock', () {
    test('counts writes in the same millisecond, and starts again when time moves on', () {
      var now = t0;
      final clock = HybridClock(node: 'a', wall: () => now);

      final first = clock.tick();
      final second = clock.tick();
      now = now.add(const Duration(milliseconds: 1));
      final third = clock.tick();

      expect(
        [first, second, third],
        [Hlc(t0.millisecondsSinceEpoch, 0, 'a'), Hlc(t0.millisecondsSinceEpoch, 1, 'a'), Hlc(t0.millisecondsSinceEpoch + 1, 0, 'a')],
      );
    });

    test('never goes back when the wall clock does', () {
      var now = t0;
      final clock = HybridClock(node: 'a', wall: () => now);
      final before = clock.tick();

      now = t0.subtract(const Duration(hours: 1));

      expect(clock.tick() > before, isTrue);
    });

    test('a phone whose clock is behind still writes after what it received', () {
      final behind = HybridClock(node: 'a', wall: () => t0.subtract(const Duration(minutes: 9)));
      final received = Hlc(t0.millisecondsSinceEpoch, 4, 'z');

      behind.receive(received);
      final next = behind.tick();

      expect(next > received, isTrue);
      expect(next.node, 'a');
    });

    test('refuses a timestamp more than ten minutes ahead, and keeps its time', () {
      expect(maxClockAhead, const Duration(minutes: 10));
      final clock = HybridClock(node: 'a', wall: () => t0);
      final before = clock.tick();
      final ahead = Hlc(t0.add(maxClockAhead).millisecondsSinceEpoch + 1, 0, 'z');

      expect(() => clock.receive(ahead), throwsA(isA<ClockAheadError>()));
      expect(() => clock.receive(Hlc(t0.add(const Duration(hours: 23)).millisecondsSinceEpoch, 0, 'z')), throwsA(isA<ClockAheadError>()));
      expect(clock.last, before);
      // Up to ten minutes ahead is taken.
      clock.receive(Hlc(t0.add(maxClockAhead).millisecondsSinceEpoch, 0, 'z'));
      expect(clock.last.millis, t0.add(maxClockAhead).millisecondsSinceEpoch);
    });

    test('with its counter at the most it makes, moves on to the next millisecond, and every timestamp still reads back', () {
      final ms = t0.millisecondsSinceEpoch;
      for (final counter in [maxReceivedCounter, Hlc.maxCounter]) {
        // The highest one it takes, and the highest the text holds.
        final clock = HybridClock(node: 'a', last: Hlc(ms, counter, 'z'), wall: () => t0);

        final next = clock.tick();
        final after = clock.tick();

        expect(next, Hlc(ms + 1, 0, 'a'));
        expect(after, Hlc(ms + 1, 1, 'a'));
        expect(next > Hlc(ms, counter, 'z'), isTrue);
        for (final stamp in [next, after]) {
          expect(Hlc.tryParse('$stamp'), stamp);
          expect(HybridClock.leavesRoom(stamp), isTrue);
        }
      }
      expect('${Hlc(ms, Hlc.maxCounter, 'z')}', contains('-zzzz-'));
    });

    test('leaves out a timestamp whose counter leaves no room to count on', () {
      final ms = t0.millisecondsSinceEpoch;
      expect(HybridClock.leavesRoom(Hlc(ms, Hlc.maxCounter, 'z')), isFalse);
      expect(HybridClock.leavesRoom(Hlc(ms, maxReceivedCounter + 1, 'z')), isFalse);
      expect(HybridClock.leavesRoom(Hlc(ms, maxReceivedCounter, 'z')), isTrue);
      expect(HybridClock.leavesRoom(Hlc(ms, 5000, 'z')), isTrue);
    });

    test('picks up from the last timestamp it was given', () {
      final clock = HybridClock(node: 'a', last: Hlc(t0.millisecondsSinceEpoch, 7, 'a'), wall: () => t0);

      expect(clock.tick(), Hlc(t0.millisecondsSinceEpoch, 8, 'a'));
    });
  });
}
