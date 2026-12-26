/// Work for a trip that runs one at a time, such as sealing the carousel
/// checks: checks made in a row then share one new seal.
library;

/// Runs jobs one at a time per key. A job asked for while one runs waits
/// for it, then runs once for every request made meanwhile, so the last
/// request is always covered by a run that started after it.
class OneAtATime<T> {
  final _running = <String, Future<T>>{};
  final _queued = <String, Future<T>>{};

  /// Runs [job] for [key] now, or once the run going for [key] ends. Requests
  /// already waiting share one run, of the first [job] they asked for.
  Future<T> run(String key, Future<T> Function() job) {
    final queued = _queued[key];
    if (queued != null) return queued;
    final running = _running[key];
    if (running == null) return _start(key, job);
    // The run going ends first, however it ends.
    final next = running.then<void>((_) {}, onError: (Object _) {}).then((_) {
      _queued.remove(key);
      return _start(key, job);
    });
    return _queued[key] = next;
  }

  Future<T> _start(String key, Future<T> Function() job) {
    final future = job();
    _running[key] = future;
    void done() {
      if (identical(_running[key], future)) _running.remove(key);
    }

    future.then<void>((_) => done(), onError: (Object _) => done());
    return future;
  }
}
