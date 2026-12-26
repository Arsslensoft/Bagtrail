import 'dart:async';

import 'package:bagtrail/features/tag_guard/one_at_a_time.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OneAtATime', () {
    late OneAtATime<int> jobs;
    late List<Completer<int>> runs;

    setUp(() {
      jobs = OneAtATime();
      runs = [];
    });

    /// A job that runs until the test ends it.
    Future<int> job() {
      final run = Completer<int>();
      runs.add(run);
      return run.future;
    }

    test('runs one job at a time, and one more for every request made meanwhile', () async {
      final first = jobs.run('trip-1', job);
      final second = jobs.run('trip-1', job);
      final third = jobs.run('trip-1', job);
      expect(runs, hasLength(1));
      expect(identical(second, third), isTrue);

      runs.single.complete(1);
      expect(await first, 1);
      await pumpEventQueue();
      expect(runs, hasLength(2));

      runs.last.complete(2);
      expect(await second, 2);
      expect(await third, 2);

      // Nothing runs now, so the next starts at once.
      unawaited(jobs.run('trip-1', job));
      expect(runs, hasLength(3));
    });

    test('keeps trips apart', () {
      unawaited(jobs.run('trip-1', job));
      unawaited(jobs.run('trip-2', job));
      expect(runs, hasLength(2));
    });

    test('goes on after a job fails, and hands the failure only to its own requests', () async {
      final first = jobs.run('trip-1', job);
      final second = jobs.run('trip-1', job);

      runs.single.completeError(StateError('offline'));
      await expectLater(first, throwsStateError);
      await pumpEventQueue();
      runs.last.complete(2);
      expect(await second, 2);
    });
  });
}
