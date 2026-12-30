import 'dart:async';

import 'stateful_service.dart';

/// An application-owned store for one service in one account. Implementations
/// decide how to encode a value, version it and recover from invalid data.
abstract interface class StateStorage<T extends Object> {
  /// A missing value is represented by null.
  Future<T?> read();

  Future<void> write(T value);
}

/// A service that restores an immutable snapshot and saves changed state.
///
/// Register eagerly to finish restoration before mounting readers. Writes run
/// serially and coalesce changes made while the previous write was pending.
/// Await [flush] at a durability boundary to observe a storage failure.
abstract class PersistedService<T extends Object> extends StatefulService<T> {
  PersistedService(super.initialState, {required StateStorage<T> storage})
      : _storage = storage;

  final StateStorage<T> _storage;
  Future<void>? _restoring;
  bool _dirty = false;
  Future<void>? _pending;
  AsyncError? _error;

  @override
  Future<void> onInit() => _restoring = _restore();

  Future<void> _restore() async {
    stateListenable.addListener(_changed);
    try {
      await super.onInit();
      final saved = await _storage.read();
      if (!_dirty && saved != null) {
        stateListenable.removeListener(_changed);
        try {
          state = saved;
          // Synchronous listeners can normalize the restored snapshot.
          if (state != saved) _dirty = true;
        } finally {
          stateListenable.addListener(_changed);
        }
      }
    } catch (_) {
      stateListenable.removeListener(_changed);
      rethrow;
    } finally {
      _restoring = null;
    }
    if (_dirty) _schedule();
  }

  void _changed() {
    _dirty = true;
    if (_restoring == null) _schedule();
  }

  void _schedule() {
    _pending ??= Future.microtask(_drain);
  }

  Future<void> _drain() async {
    while (_dirty) {
      _dirty = false;
      try {
        await _storage.write(state);
        _error = null;
      } catch (error, stack) {
        _error = AsyncError(error, stack);
      }
    }
    _pending = null;
  }

  /// Wait for the last scheduled write. A newer successful write clears an
  /// earlier failure because it supersedes the entire previous snapshot.
  Future<void> flush() async {
    if (_restoring != null) await _restoring;
    await _pending;
    final failure = _error;
    if (failure != null) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
  }

  @override
  Future<void> onDispose() async {
    stateListenable.removeListener(_changed);
    try {
      await flush();
    } finally {
      await super.onDispose();
    }
  }
}
