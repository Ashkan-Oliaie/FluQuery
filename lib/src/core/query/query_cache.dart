import 'dart:async';
import '../common/common.dart';
import 'infinite_query.dart';
import 'query_impl.dart';
import 'query_options.dart';
import 'query_state.dart';

/// Event types for query cache
enum QueryCacheEventType {
  added,
  removed,
  updated,
}

/// Event emitted by the query cache
class QueryCacheEvent {
  final QueryCacheEventType type;
  final Query query;

  QueryCacheEvent({required this.type, required this.query});
}

/// Cache for storing and managing queries
class QueryCache {
  final Map<String, Query> _queries = {};
  final Map<String, InfiniteQuery> _infinite = {};

  InfiniteQuery<T, E, P>? infinite<T, E, P>(QueryKey key) =>
      _infinite['infinite:${QueryKeyUtils.hashKey(key)}']
          as InfiniteQuery<T, E, P>?;

  /// Paginated and ordinary queries have separate identities but share all
  /// lifecycle operations, filters, cache events and Devtools.
  void registerInfinite(InfiniteQuery feed, Query entry) {
    _infinite[entry.queryHash] = feed;
    entry.onGc = _onQueryGc;
    _add(entry);
  }

  final StreamController<QueryCacheEvent> _eventController =
      StreamController<QueryCacheEvent>.broadcast();

  DefaultQueryOptions defaults = DefaultQueryOptions();
  bool isOnline = true;
  bool isFocused = true;

  /// Callback for persisting query data on success
  void Function(QueryKey key, Object? data, DateTime? dataUpdatedAt)?
      onDataSuccess;

  void Function(Query)? onFetchError;

  /// Stream of cache events
  Stream<QueryCacheEvent> get events => _eventController.stream;

  /// Get all queries
  Iterable<Query> get queries => _queries.values;

  /// Number of queries in the cache
  int get length => _queries.length;

  /// Build a query from options
  ///
  /// Reuse existing data and refresh inactive options. Active observers
  /// contribute their own options through addObserverOptions.
  Query<TData, TError> build<TData, TError>({
    required QueryOptions<TData, TError> options,
    QueryState<TData, TError>? state,
  }) {
    options = defaults.apply(options);
    final queryHash = QueryKeyUtils.hashKey(options.queryKey);

    // Check if query exists with same hash
    final existing = _queries[queryHash];
    if (existing != null) {
      // Refresh inactive metadata, including functions on hydrated entries.
      if (!existing.hasObservers && options.queryFn != null) {
        // ignore: deprecated_member_use_from_same_package
        existing.setOptions(options);
      }
      return _TypedQueryWrapper<TData, TError>(existing);
    }

    // Create new query with initial options
    final query = Query<TData, TError>(
      queryKey: options.queryKey,
      queryHash: queryHash,
      options: options,
      initialState: state,
      isOnline: () => isOnline,
      onUpdate: notifyUpdate,
      onFetchError: onFetchError,
    );

    query.onGc = _onQueryGc;
    query.onDataSuccess = onDataSuccess;
    _add(query);
    return query;
  }

  /// Add a query to the cache
  void _add(Query query) {
    if (_queries.containsKey(query.queryHash)) return;

    _queries[query.queryHash] = query;
    FluQueryLogger.debug('Query added to cache: ${query.queryKey}');

    _eventController.add(QueryCacheEvent(
      type: QueryCacheEventType.added,
      query: query,
    ));
  }

  /// Remove a query from the cache
  void remove(Query query) {
    final removed = _queries.remove(query.queryHash);
    if (removed == null) return;
    _infinite.remove(query.queryHash);
    removed.destroy();
    FluQueryLogger.debug('Query removed from cache: ${query.queryKey}');

    _eventController.add(QueryCacheEvent(
      type: QueryCacheEventType.removed,
      query: query,
    ));
  }

  /// Get a query by key (untyped)
  Query? getUntyped(QueryKey queryKey) {
    final queryHash = QueryKeyUtils.hashKey(queryKey);
    return _queries[queryHash];
  }

  /// Get a typed query by key
  Query<TData, TError>? get<TData, TError>(QueryKey queryKey) {
    final query = getUntyped(queryKey);
    if (query == null) return null;
    return _TypedQueryWrapper<TData, TError>(query);
  }

  /// Get a query by hash
  Query? getByHash(String queryHash) {
    return _queries[queryHash];
  }

  /// Get all queries in the cache
  List<Query> getAll() {
    return _queries.values.toList();
  }

  /// Hydrate a query from persisted storage.
  /// Creates a query with the serialized data, which will be deserialized
  /// when a component subscribes with the appropriate serializer.
  void hydrateQuery({
    required QueryKey queryKey,
    required String queryHash,
    required dynamic serializedData,
    DateTime? dataUpdatedAt,
  }) {
    // Don't overwrite existing queries
    if (_queries.containsKey(queryHash)) {
      FluQueryLogger.debug(
          'Skipping hydration for $queryKey - query already exists');
      return;
    }

    // Create a hydrated query entry
    // Store the serialized data - it will be deserialized when accessed
    final query = Query<dynamic, dynamic>(
      queryKey: queryKey,
      queryHash: queryHash,
      isOnline: () => isOnline,
      onUpdate: notifyUpdate,
      onFetchError: onFetchError,
      initialState: QueryState<dynamic, dynamic>(
        data: serializedData,
        status: QueryStatus.success,
        fetchStatus: FetchStatus.idle,
        dataUpdatedAt: dataUpdatedAt,
        dataUpdateCount: 1,
      ),
    );

    query.onGc = _onQueryGc;
    query.onDataSuccess = onDataSuccess;
    _add(query);

    FluQueryLogger.debug('Hydrated query from persistence: $queryKey');
  }

  /// Find queries matching a filter
  List<Query> findAll({
    QueryKey? queryKey,
    bool? stale,
    bool? fetching,
    bool Function(Query query)? predicate,
  }) {
    return _queries.values.where((query) {
      if (queryKey != null &&
          !QueryKeyUtils.matchesFilter(query.queryKey, queryKey)) {
        return false;
      }
      if (stale != null && query.isStale != stale) {
        return false;
      }
      if (fetching != null && query.isFetching != fetching) {
        return false;
      }
      if (predicate != null && !predicate(query)) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Get query data by key
  TData? getQueryData<TData>(QueryKey queryKey) {
    final query = getUntyped(queryKey);
    if (query == null) return null;
    final data = query.state.data;
    if (data == null) return null;
    final dynamic d = data;
    return d;
  }

  /// Set query data by key
  TData? setQueryData<TData>(
    QueryKey queryKey,
    TData data, {
    DateTime? updatedAt,
  }) {
    final query = getUntyped(queryKey);
    if (query != null) {
      query.setData(data, updatedAt: updatedAt);
      return data;
    }
    return null;
  }

  /// Clear the cache
  void clear() {
    for (final query in _queries.values.toList()) {
      remove(query);
    }
  }

  /// Callback when a query is garbage collected
  void _onQueryGc(Query query) {
    if (query.isInactive) {
      remove(query);
    }
  }

  /// Notify observers of a query update
  void notifyUpdate(Query query) {
    if (_eventController.isClosed ||
        !identical(_queries[query.queryHash], query)) {
      return;
    }
    _eventController.add(QueryCacheEvent(
      type: QueryCacheEventType.updated,
      query: query,
    ));
  }

  /// Dispose the cache
  void dispose() {
    clear();
    _eventController.close();
  }
}

/// Typed wrapper around an untyped query to avoid web runtime cast issues
class _TypedQueryWrapper<TData, TError> implements Query<TData, TError> {
  final Query _inner;

  _TypedQueryWrapper(this._inner);

  @override
  QueryKey get queryKey => _inner.queryKey;

  @override
  String get queryHash => _inner.queryHash;

  @override
  QueryState<TData, TError> get state {
    final innerState = _inner.state;

    // Use rawData/rawError to bypass type checking
    return QueryState<TData, TError>(
      data: innerState.rawData,
      dataUpdateCount: innerState.dataUpdateCount,
      dataUpdatedAt: innerState.dataUpdatedAt,
      error: innerState.rawError,
      errorUpdateCount: innerState.errorUpdateCount,
      errorUpdatedAt: innerState.errorUpdatedAt,
      fetchFailureCount: innerState.fetchFailureCount,
      fetchFailureReason: innerState.fetchFailureReason,
      status: innerState.status,
      fetchStatus: innerState.fetchStatus,
      isInvalidated: innerState.isInvalidated,
    );
  }

  @override
  QueryOptions<TData, TError>? get options {
    final dynamic o = _inner.options;
    return o;
  }

  @override
  int get observerCount => _inner.observerCount;

  @override
  bool get hasObservers => _inner.hasObservers;

  @override
  bool get isStale => _inner.isStale;

  @override
  bool get isFetching => _inner.isFetching;

  @override
  bool get isActive => _inner.isActive;

  @override
  bool get isInactive => _inner.isInactive;

  @override
  bool get isDisabled => _inner.isDisabled;

  @override
  bool get hasPersistence => _inner.hasPersistence;

  @override
  void setOptions(QueryOptions<TData, TError> options) {
    // ignore: deprecated_member_use_from_same_package
    _inner.setOptions(options as dynamic);
  }

  @override
  void addObserverOptions(QueryOptions<TData, TError> options) {
    _inner.addObserverOptions(options as dynamic);
  }

  @override
  void removeObserverOptions(QueryOptions<TData, TError> options) {
    _inner.removeObserverOptions(options as dynamic);
  }

  @override
  void addObserver(void Function(dynamic) observer) {
    _inner.addObserver(observer);
  }

  @override
  void removeObserver(void Function(dynamic) observer) {
    _inner.removeObserver(observer);
  }

  @override
  VoidCallback subscribe(
      void Function(QueryState<TData, TError> state) listener) {
    return _inner.subscribe((state) {
      // Convert inner state to typed state
      listener(QueryState<TData, TError>(
        data: state.rawData,
        dataUpdateCount: state.dataUpdateCount,
        dataUpdatedAt: state.dataUpdatedAt,
        error: state.rawError,
        errorUpdateCount: state.errorUpdateCount,
        errorUpdatedAt: state.errorUpdatedAt,
        fetchFailureCount: state.fetchFailureCount,
        fetchFailureReason: state.fetchFailureReason,
        status: state.status,
        fetchStatus: state.fetchStatus,
        isInvalidated: state.isInvalidated,
      ));
    });
  }

  @override
  Future<Object?> fetch(
      {QueryFn<TData>? queryFn,
      bool forceRefetch = false,
      bool? throwOnError}) async {
    return await _inner.fetch(
      queryFn: queryFn != null ? (ctx) => queryFn(ctx) : null,
      forceRefetch: forceRefetch,
      throwOnError: throwOnError,
    );
  }

  @override
  void cancel() => _inner.cancel();

  @override
  void invalidate() => _inner.invalidate();

  @override
  void reset() => _inner.reset();

  @override
  void setData(Object? data, {DateTime? updatedAt}) {
    _inner.setData(data, updatedAt: updatedAt);
  }

  @override
  void patchData(TData data) => _inner.patchData(data);

  @override
  void setError(Object? error) {
    _inner.setError(error);
  }

  @override
  void setLoading() {
    _inner.setLoading();
  }

  @override
  void destroy() => _inner.destroy();

  @override
  set onGc(void Function(Query<TData, TError>) callback) {
    _inner.onGc = (q) => callback(this);
  }

  @override
  void Function(QueryKey key, Object? data, DateTime? dataUpdatedAt)?
      get onDataSuccess => _inner.onDataSuccess;

  @override
  set onDataSuccess(
      void Function(QueryKey key, Object? data, DateTime? dataUpdatedAt)?
          callback) {
    _inner.onDataSuccess = callback;
  }

  @override
  String toString() => _inner.toString();
}
