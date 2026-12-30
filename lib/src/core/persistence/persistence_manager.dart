import 'dart:async';

import '../common/common.dart';
import '../query/query.dart';
import 'persisted_query.dart';
import 'persister.dart';
import 'persist_options.dart';
import 'serializers.dart';

/// Manages query persistence - hydration, serialization, and storage.
///
/// This class is responsible for:
/// - Hydrating cache from persistent storage on app startup
/// - Persisting query data when queries succeed
/// - Deserializing hydrated data when queries are accessed
/// - Managing persistence options registration (first-wins strategy)
class PersistenceManager {
  final Persister _persister;
  final QueryCache _queryCache;

  /// Track which queries have persistence enabled and their serializers.
  /// Uses first-wins strategy: first observer to register persistence options
  /// determines the serializer used for that query key.
  final Map<String, PersistOptions> _persistOptions = {};

  /// Track how many observers are using persistence for each query.
  /// When count drops to 0, we keep options but remove from counts.
  final Map<String, int> _persistObserverCounts = {};

  final _storage = _StorageQueue();
  int _restoreGeneration = 0;
  bool _closed = false;
  bool _isHydrated = false;
  Future<void>? _hydrating;
  final Map<String, PersistedQuery> _pending = {};
  final Map<String, QueryState> _unclaimed = {};
  final Map<String, void Function()> _restoreRegistered = {};

  PersistenceManager({
    required Persister persister,
    required QueryCache queryCache,
  })  : _persister = persister,
        _queryCache = queryCache;

  /// Whether the cache has been hydrated from persistence
  bool get isHydrated => _isHydrated;

  /// The underlying persister
  Persister get persister => _persister;

  /// Get registered persist options for a query hash
  PersistOptions? getOptions(String hash) => _persistOptions[hash];

  /// Check if a query has persistence options registered
  bool hasOptions(String hash) => _persistOptions.containsKey(hash);

  // ============================================================
  // HYDRATION
  // ============================================================

  /// Hydrate the cache from persisted storage.
  ///
  /// Call this during app initialization before rendering any queries.
  /// This restores previously cached query data from disk.
  Future<void> hydrate() {
    if (_closed || _isHydrated) return Future.value();
    final generation = _restoreGeneration;
    return _hydrating ??= _storage.run(null, () => _hydrate(generation));
  }

  Future<void> _hydrate(int generation) async {
    bool superseded() => generation != _restoreGeneration;
    try {
      if (superseded()) return;
      final persistedQueries = await _persister.restoreAll();
      if (superseded()) return;
      FluQueryLogger.info(
          'Hydrating ${persistedQueries.length} queries from persistence');

      final legacyTargets = <String, String>{};
      for (final persisted in persistedQueries) {
        final key = persisted.queryKey;
        final hash = QueryKeyUtils.hashKey(key);
        final stored = persisted.queryHash;
        var effective = stored;
        if (stored != hash && !stored.endsWith(':$hash')) {
          // Recompute from the stored key, never from the ambiguous old text.
          final legacy = QueryKeyUtils.legacyHashKey(key);
          if (stored != legacy && !stored.endsWith(':$legacy')) continue;
          effective = stored.substring(0, stored.length - legacy.length) + hash;
          legacyTargets[stored] = effective;
        }
        final prior = _pending[effective];
        if (prior == null ||
            prior.persistedAt.isBefore(persisted.persistedAt)) {
          _pending[effective] = persisted;
        }
      }

      // A legacy hash can also be the canonical hash of another key.
      // Write the newest record first and never delete a migration target.
      for (final entry in _pending.entries.toList()) {
        final record = entry.value;
        if (record.queryHash == entry.key) continue;
        final canonical = PersistedQuery(
          queryKey: record.queryKey,
          queryHash: entry.key,
          serializedData: record.serializedData,
          dataUpdatedAt: record.dataUpdatedAt,
          persistedAt: record.persistedAt,
          status: record.status,
        );
        try {
          await _persister.persistQuery(canonical);
          if (superseded()) return;
          // Some storage adapters report a failed write only on readback.
          final saved = await _persister.restoreQuery(entry.key);
          if (superseded()) return;
          if (saved != null &&
              saved.persistedAt.isAtSameMomentAs(canonical.persistedAt)) {
            _pending[entry.key] = canonical;
          }
        } catch (error) {
          FluQueryLogger.warn('Could not migrate saved query: $error');
        }
      }
      for (final old in legacyTargets.entries) {
        if (superseded()) return;
        if (!_pending.containsKey(old.key) &&
            _pending[old.value]?.queryHash == old.value) {
          await _persister.removeQuery(old.key).catchError((Object error) {
            FluQueryLogger.warn('Could not remove legacy query: $error');
          });
        }
      }

      if (superseded()) return;
      for (final persisted in _pending.values.toList()) {
        final hash = QueryKeyUtils.hashKey(persisted.queryKey);
        final restore = _restoreRegistered[hash];
        if (restore != null) {
          restore();
        } else if (identical(_pending[hash], persisted)) {
          // Prefixed records wait for the matching registration. Only
          // unscoped records are visible before a serializer is registered.
          _restore(persisted.queryKey, hash, hash);
        }
      }
      FluQueryLogger.info('Cache hydration complete');
    } catch (e) {
      FluQueryLogger.error('Failed to hydrate cache: $e');
    } finally {
      _restoreRegistered.clear();
      _isHydrated = true;
    }
  }

  // ============================================================
  // REGISTRATION
  // ============================================================

  void _restore(QueryKey key, String hash, String effective) {
    final existing = _queryCache.getUntyped(key);
    if (existing != null) {
      if (!identical(_unclaimed[hash], existing.state) ||
          existing.hasObservers) {
        return;
      }
      if (hash == effective) return;
      _queryCache.remove(existing);
      _unclaimed.remove(hash);
    }
    final record = _pending.remove(effective);
    if (record == null) return;
    _queryCache.hydrateQuery(
      queryKey: key,
      queryHash: hash,
      serializedData: record.serializedData,
      dataUpdatedAt: record.dataUpdatedAt,
    );
    _unclaimed[hash] = _queryCache.getUntyped(key)!.state;
  }

  /// Register persistence options for a query.
  /// Called internally by useQuery when persist option is set.
  ///
  /// Uses first-wins strategy: the first observer to register persistence
  /// options determines the serializer and maxAge for that query key.
  void registerOptions<TData>(
    QueryKey queryKey,
    PersistOptions<TData> options,
  ) {
    if (_closed) return;
    final hash = QueryKeyUtils.hashKey(queryKey);

    // Increment observer count
    _persistObserverCounts[hash] = (_persistObserverCounts[hash] ?? 0) + 1;

    if (_persistOptions.containsKey(hash)) return;
    // A client uses one serializer per in-memory key.

    _persistOptions[hash] = options;
    void restore() {
      _restore(queryKey, hash, options.getEffectiveHash(hash));
      if (_unclaimed.remove(hash) != null) {
        _tryDeserializeHydratedData<TData>(queryKey, options);
      }
    }

    if (!_isHydrated) _restoreRegistered[hash] = restore;
    restore();
  }

  /// Unregister persistence options when an observer unmounts.
  void unregisterOptions(QueryKey queryKey) {
    final hash = QueryKeyUtils.hashKey(queryKey);
    final count = _persistObserverCounts[hash] ?? 0;

    if (count <= 1) {
      _persistObserverCounts.remove(hash);
      FluQueryLogger.debug(
          'Last persistence observer unregistered for $queryKey (keeping options)');
    } else {
      _persistObserverCounts[hash] = count - 1;
      FluQueryLogger.debug(
          'Persistence observer unregistered for $queryKey (remaining: ${count - 1})');
    }
  }

  // ============================================================
  // DESERIALIZATION
  // ============================================================

  /// Try to deserialize hydrated data for a query.
  ///
  /// This method:
  /// 1. Validates maxAge - discards data older than maxAge
  /// 2. Attempts deserialization using the provided serializer
  /// 3. Handles schema changes gracefully
  void _tryDeserializeHydratedData<TData>(
    QueryKey queryKey,
    PersistOptions options,
  ) {
    final existingQuery = _queryCache.getUntyped(queryKey);
    if (existingQuery == null || existingQuery.state.rawData == null) {
      return;
    }

    final rawData = existingQuery.state.rawData;
    final dataUpdatedAt = existingQuery.state.dataUpdatedAt;

    // Validate maxAge
    if (options.maxAge != null && dataUpdatedAt != null) {
      final age = DateTime.now().difference(dataUpdatedAt);
      if (age > options.maxAge!) {
        FluQueryLogger.debug(
            'Hydrated data for $queryKey exceeded maxAge (${age.inMinutes}m > ${options.maxAge!.inMinutes}m), discarding');
        _queryCache.remove(existingQuery);
        _removeStored(options.getEffectiveHash(QueryKeyUtils.hashKey(queryKey)))
            .ignore();
        return;
      }
    }

    // This is an unclaimed disk record. A custom serializer may also
    // transform values with the same Dart type (for example, a String).
    try {
      final deserialized = options.serializer.deserialize(rawData);
      _queryCache.setQueryData<TData>(
        queryKey,
        deserialized,
        updatedAt: dataUpdatedAt,
      );
      FluQueryLogger.debug('Deserialized hydrated data for: $queryKey');
    } catch (e, stackTrace) {
      FluQueryLogger.warn(
          'Schema mismatch for $queryKey - persisted data incompatible with current model. '
          'Discarding stale data and fetching fresh.');
      FluQueryLogger.debug('Deserialization error: $e', e, stackTrace);

      _queryCache.remove(existingQuery);

      if (options.removeOnDeserializationError) {
        _removeStored(options.getEffectiveHash(QueryKeyUtils.hashKey(queryKey)))
            .ignore();
      }
    }
  }

  // ============================================================
  // PERSISTENCE OPERATIONS
  // ============================================================

  /// Persist a query to storage.
  Future<void> persist<TData>(
    QueryKey queryKey,
    TData data,
    DateTime? dataUpdatedAt, {
    bool failed = false,
  }) async {
    if (_closed || data == null) return;

    final hash = QueryKeyUtils.hashKey(queryKey);
    final options = _persistOptions[hash];
    if (options == null) return;

    try {
      final serializer = options.serializer as QueryDataSerializer<TData>;
      final serialized = serializer.serialize(data);
      final effectiveHash = options.getEffectiveHash(hash);

      final persisted = PersistedQuery(
        queryKey: queryKey,
        queryHash: effectiveHash,
        serializedData: serialized,
        dataUpdatedAt: dataUpdatedAt,
        persistedAt: DateTime.now(),
        status: failed ? 'error' : 'success',
      );

      await _storage.run(
          effectiveHash, () => _persister.persistQuery(persisted));
      FluQueryLogger.debug('Persisted query: $queryKey (hash: $effectiveHash)');
    } catch (e) {
      FluQueryLogger.error('Failed to persist query $queryKey: $e');
    }
  }

  Future<void> _removeStored(String key) =>
      _storage.run(key, () => _persister.removeQuery(key));

  /// Remove a query from persistence.
  Future<void> unpersist(QueryKey queryKey) async {
    final hash = QueryKeyUtils.hashKey(queryKey);
    final options = _persistOptions[hash];
    final effectiveHash = options?.getEffectiveHash(hash) ?? hash;

    _restoreRegistered.remove(hash);
    _persistOptions.remove(hash);
    _persistObserverCounts.remove(hash);
    await _removeStored(effectiveHash);
    _pending.remove(effectiveHash);
    _unclaimed.remove(hash);
    FluQueryLogger.debug('Unpersisted query: $queryKey');
  }

  /// Invalidate staged records as well as the disk read currently in flight.
  void discardHydration() {
    _restoreGeneration++;
    _pending.clear();
    _unclaimed.clear();
    _restoreRegistered.clear();
  }

  void _forgetRegistrations() {
    discardHydration();
    _persistOptions.clear();
    _persistObserverCounts.clear();
  }

  /// Drain accepted writes before the caller closes its storage adapter.
  Future<void> dispose() {
    _closed = true;
    _forgetRegistrations();
    return _storage.drain();
  }

  /// Clear after earlier writes, before writes for any new registrations.
  Future<void> clear() async {
    _forgetRegistrations();
    await _storage.run(null, _persister.clear);
    FluQueryLogger.info('Cleared all persisted queries');
  }

  /// Dehydrate - get all persistable queries for manual handling.
  Future<List<PersistedQuery>> dehydrate() async {
    final results = <PersistedQuery>[];

    for (final query in _queryCache.getAll()) {
      final hash = query.queryHash;
      final options = _persistOptions[hash];
      if (options == null) continue;

      final data = query.state.rawData;
      if (data == null) continue;

      try {
        final serialized = options.serializer.serialize(data);
        results.add(PersistedQuery(
          queryKey: query.queryKey,
          queryHash: options.getEffectiveHash(hash),
          serializedData: serialized,
          dataUpdatedAt: query.state.dataUpdatedAt,
          persistedAt: DateTime.now(),
          status: options.persistErrors && query.state.hasError
              ? 'error'
              : 'success',
        ));
      } catch (e) {
        FluQueryLogger.error('Failed to dehydrate query ${query.queryKey}: $e');
      }
    }

    return results;
  }

  /// Persist only the failure status alongside existing data. Exceptions
  /// can contain sensitive response details and are never serialized.
  void onFetchError(Query query) {
    if (_persistOptions[query.queryHash]?.persistErrors != true) return;
    persist(query.queryKey, query.state.rawData, query.state.dataUpdatedAt,
        failed: true);
  }

  /// Called when a query successfully fetches data.
  /// This is wired up as a callback from QueryCache.
  void onQueryDataSuccess(
    QueryKey queryKey,
    Object? data,
    DateTime? dataUpdatedAt,
  ) {
    if (data == null) return;

    final hash = QueryKeyUtils.hashKey(queryKey);
    if (!_persistOptions.containsKey(hash)) return;

    // Fire and forget
    persist(queryKey, data, dataUpdatedAt);
  }
}

/// Order writes and removals per effective storage key. A null key denotes
/// a store-wide operation (restore or clear) which must run exclusively.
class _StorageQueue {
  final _pending = <String?, Future<void>>{};

  Future<void> run(String? key, Future<void> Function() operation) async {
    final previous = key == null
        ? _pending.values.toList()
        : <Future<void>>[
            if ((_pending[key] ?? _pending[null]) case final prior?) prior,
          ];
    if (key == null) _pending.clear();

    // Publish the wait handle before invoking the adapter. Each caller sees
    // its own result, but a failed operation must not block subsequent work.
    final done = Completer<void>();
    _pending[key] = done.future;
    try {
      if (previous.isNotEmpty) await Future.wait(previous);
      await operation();
    } finally {
      if (identical(_pending[key], done.future)) _pending.remove(key);
      done.complete();
    }
  }

  Future<void> drain() async {
    while (_pending.isNotEmpty) {
      await Future.wait(_pending.values.toList());
    }
  }
}
