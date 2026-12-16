/// The instance is published before initialization so sync accessors see it at once; a failed
/// initialization rolls back so the next call retries, and the `identical` guards keep that
/// rollback safe once a later call has replaced the state.
class AsyncSingleton<T extends Object> {
  T? _instance;
  Future<void>? _initialization;

  Future<void>? debugGate;

  T? get instance => _instance;

  Future<T> getInstance(T Function() create, Future<void> Function(T instance) initialize) async {
    final existing = _instance;
    if (existing != null) {
      final inFlight = _initialization;
      if (inFlight != null) await inFlight;
      return existing;
    }

    final instance = create();
    _instance = instance;
    final initialization = _initialize(instance, initialize);
    _initialization = initialization;
    try {
      await initialization;
    } catch (_) {
      if (identical(_instance, instance)) _instance = null;
      rethrow;
    } finally {
      if (identical(_initialization, initialization)) _initialization = null;
    }
    return instance;
  }

  Future<void> _initialize(T instance, Future<void> Function(T instance) initialize) async {
    final gate = debugGate;
    if (gate != null) await gate;
    await initialize(instance);
  }

  void debugReset({T? instance}) {
    _instance = instance;
    _initialization = null;
    debugGate = null;
  }
}
