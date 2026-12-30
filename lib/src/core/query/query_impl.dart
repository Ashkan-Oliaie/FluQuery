import 'dart:async';
import 'package:collection/collection.dart';
import '../common/common.dart';
import 'query_state.dart';
import 'query_options.dart';

/// Retryer for handling query retries - uses Object? to avoid web type issues
class Retryer {
  final Future<Object?> Function() fn;
  final int retryCount;
  final RetryDelayFn retryDelay;
  final CancellationToken? signal;
  final bool Function(int failureCount, Object error)? shouldRetry;

  Retryer({
    required this.fn,
    this.retryCount = 3,
    this.retryDelay = defaultRetryDelay,
    this.signal,
    this.shouldRetry,
  });

  Future<Object?> run() async {
    int failureCount = 0;

    while (true) {
      if (signal?.isCancelled == true) {
        throw QueryCancelledException();
      }

      try {
        return await fn();
      } catch (error) {
        if (error is QueryCancelledException || signal?.isCancelled == true) {
          throw const QueryCancelledException();
        }
        failureCount++;

        final canRetry = shouldRetry?.call(failureCount, error) ??
            (failureCount <= retryCount);

        if (!canRetry) {
          rethrow;
        }

        final delay = retryDelay(failureCount - 1, error);
        FluQueryLogger.debug(
            'Query retry $failureCount after ${delay.inMilliseconds}ms');

        final ready = Completer<void>();
        final timer = Timer(delay, ready.complete);
        void stopWaiting() {
          timer.cancel();
          if (!ready.isCompleted) ready.complete();
        }

        signal?.addListener(stopWaiting);
        try {
          await ready.future;
        } finally {
          signal?.removeListener(stopWaiting);
        }
      }
    }
  }
}

/// A Query manages the state and lifecycle of a single piece of server data
class Query<TData, TError> {
  final QueryKey queryKey;
  final String queryHash;

  QueryState<TData, TError> _state;
  CancellationToken? _currentCancellationToken;
  Timer? _cacheTimer;
  final bool Function()? _isOnline;
  final void Function(Query)? _onUpdate;
  final void Function(Query)? _onFetchError;
  final TData Function(TData)? _prepareResult;

  // Use dynamic to avoid web type issues with callbacks
  final List<void Function(dynamic)> _observers = [];
  Future<Object?>? _currentFetch;

  /// Track all observer options to compute merged options
  final List<QueryOptions<TData, TError>> _observerOptions = [];

  /// Merged options computed from all observers (uses most conservative values)
  QueryOptions<TData, TError>? _mergedOptions;

  /// Callback for when data is successfully fetched (used for persistence)
  void Function(QueryKey key, Object? data, DateTime? dataUpdatedAt)?
      onDataSuccess;

  Query({
    required this.queryKey,
    String? queryHash,
    QueryState<TData, TError>? initialState,
    QueryOptions<TData, TError>? options,
    bool Function()? isOnline,
    void Function(Query)? onUpdate,
    void Function(Query)? onFetchError,
    TData Function(TData)? prepareResult,
  })  : _prepareResult = prepareResult,
        _isOnline = isOnline,
        _onUpdate = onUpdate,
        _onFetchError = onFetchError,
        queryHash = queryHash ?? QueryKeyUtils.hashKey(queryKey),
        _state = initialState ?? QueryState<TData, TError>(),
        _mergedOptions = options {
    // Apply initial data if provided
    if (options?.initialData != null) {
      _state = _state.withSuccess(options!.initialData,
          updatedAt: options.initialDataUpdatedAt);
    }
  }

  /// Current state of the query
  QueryState<TData, TError> get state => _state;

  /// Current merged options (computed from all observers)
  QueryOptions<TData, TError>? get options => _mergedOptions;

  /// Number of observers
  int get observerCount => _observers.length;

  /// Whether there are any observers
  bool get hasObservers => _observers.isNotEmpty;

  /// Whether any observer has persistence configured
  bool get hasPersistence => _observerOptions.any((opt) => opt.persist != null);

  /// Whether the data is stale
  bool get isStale {
    if (_state.isInvalidated) {
      FluQueryLogger.debug('Query.isStale: $queryKey - invalidated=true');
      return true;
    }
    if (_state.dataUpdatedAt == null) {
      FluQueryLogger.debug('Query.isStale: $queryKey - no dataUpdatedAt');
      return true;
    }
    final staleTime = _mergedOptions?.staleTime;
    if (staleTime == null) {
      FluQueryLogger.debug('Query.isStale: $queryKey - no staleTime option');
      return true;
    }
    final result = staleTime.isStale(_state.dataUpdatedAt!);
    final age = DateTime.now().difference(_state.dataUpdatedAt!);
    FluQueryLogger.debug(
        'Query.isStale: $queryKey - staleTime=${staleTime.duration}, age=$age, isStale=$result');
    return result;
  }

  /// Whether the query is currently being fetched
  bool get isFetching => _state.isFetching;

  /// Whether the query is active (has observers)
  bool get isActive => hasObservers;

  /// Whether the query is inactive
  bool get isInactive => !hasObservers;

  /// Whether the query is disabled
  bool get isDisabled => _mergedOptions?.enabled == false;

  /// Update options - deprecated, use addObserverOptions instead
  @Deprecated('Use addObserverOptions/removeObserverOptions instead')
  void setOptions(QueryOptions<TData, TError> options) {
    _mergedOptions = options;
  }

  /// Add observer options and recalculate merged options
  void addObserverOptions(QueryOptions<TData, TError> options) {
    _observerOptions.add(options);
    _recalculateMergedOptions();
    FluQueryLogger.debug(
        'Query.addObserverOptions: $queryKey - observers=${_observerOptions.length}, '
        'staleTime=${_mergedOptions?.staleTime.duration}, cacheTime=${_mergedOptions?.cacheTime.duration}');
  }

  /// Remove observer options and recalculate merged options
  void removeObserverOptions(QueryOptions<TData, TError> options) {
    _observerOptions.remove(options);
    _recalculateMergedOptions();
    FluQueryLogger.debug(
        'Query.removeObserverOptions: $queryKey - observers=${_observerOptions.length}, '
        'staleTime=${_mergedOptions?.staleTime.duration}, cacheTime=${_mergedOptions?.cacheTime.duration}');
  }

  /// Recalculate merged options from all observer options
  /// Uses the most conservative values:
  /// - staleTime: shortest (data becomes stale sooner)
  /// - cacheTime: longest (keep data in cache longer)
  /// - retry: highest (more retries)
  void _recalculateMergedOptions() {
    if (_observerOptions.isEmpty) {
      // Keep last merged options for GC timing
      // This is important: when all observers leave, we still need
      // valid options for GC scheduling
      return;
    }

    final enabled = _observerOptions.where((o) => o.enabled).toList();
    final active = enabled.isEmpty ? _observerOptions : enabled;
    final first = active.first;
    final stale = active.map((o) => o.staleTime.duration).min;
    final keep = _observerOptions.map((o) => o.cacheTime.duration).max;
    _mergedOptions = first.copyWith(
      queryFn: active.map((o) => o.queryFn).nonNulls.firstOrNull ??
          _mergedOptions?.queryFn,
      staleTime: StaleTime(stale),
      cacheTime: CacheTime(keep),
      retry: active.map((o) => o.retry).max,
      enabled: enabled.isNotEmpty,
      refetchOnWindowFocus: enabled.any((o) => o.refetchOnWindowFocus),
      refetchOnReconnect: enabled.any((o) => o.refetchOnReconnect),
    );
  }

  /// Add an observer - uses dynamic to avoid web type issues
  void addObserver(void Function(dynamic) observer) {
    _observers.add(observer);
    _stopGc();
    FluQueryLogger.debug(
        'Query.addObserver: $queryKey - observers=${_observers.length}');
  }

  /// Remove an observer
  void removeObserver(void Function(dynamic) observer) {
    _observers.remove(observer);
    FluQueryLogger.debug(
        'Query.removeObserver: $queryKey - observers=${_observers.length}');
    if (!hasObservers) {
      FluQueryLogger.debug('Query.removeObserver: scheduling GC for $queryKey');
      _scheduleGc();
    }
  }

  /// Subscribe to state changes without widget lifecycle
  /// Returns an unsubscribe function
  VoidCallback subscribe(
      void Function(QueryState<TData, TError> state) listener) {
    void wrappedListener(dynamic state) {
      listener(state as QueryState<TData, TError>);
    }

    addObserver(wrappedListener);
    return () => removeObserver(wrappedListener);
  }

  /// Notify all observers of state change
  void _notifyObservers() {
    _onUpdate?.call(this);
    for (final observer in _observers.toList()) {
      observer(_state);
    }
  }

  /// Update state and notify observers
  void _setState(QueryState<TData, TError> newState) {
    _state = newState;
    _notifyObservers();
  }

  /// Concurrent callers share work but can choose how to receive failures.
  /// Background refreshes keep their last successful value on error.
  Future<Object?> fetch({
    QueryFn<TData>? queryFn,
    bool forceRefetch = false,
    bool? throwOnError,
  }) async {
    final options = _mergedOptions;
    final mode = options?.networkMode ?? NetworkMode.online;
    if (mode == NetworkMode.always ||
        (mode == NetworkMode.offlineFirst && _isOnline?.call() == false)) {
      if (forceRefetch && _state.isFetching) cancel();
      if (mode == NetworkMode.offlineFirst &&
          !_state.isPaused &&
          (forceRefetch || isStale)) {
        _setState(_state.copyWith(fetchStatus: FetchStatus.paused));
      }
      if (!_state.hasData && (throwOnError ?? options?.throwOnError ?? false)) {
        throw StateError('No cached value for $queryKey');
      }
      return _state.rawData;
    }

    var request = _currentFetch;
    if (request == null || forceRefetch) {
      if (!forceRefetch && !isStale && _state.hasData) return _state.rawData;
      final fn = queryFn ?? options?.queryFn;
      if (fn == null) {
        throw StateError('No queryFn provided for query: $queryKey');
      }

      // Install ownership before notifying listeners. A listener can request
      // another fetch synchronously, even when the transport ignores cancel().
      final previous = _currentCancellationToken;
      final token = CancellationToken();
      final pending = Completer<Object?>();
      _currentCancellationToken = token;
      request = _currentFetch = pending.future;
      previous?.cancel();
      // A transport may ignore the signal and never settle. Release callers
      // immediately while _execute guards any late cache writes.
      final cancelled = Completer<Never>();
      void stop() => cancelled.completeError(const QueryCancelledException());
      token.addListener(stop);
      pending.complete(Future.any<Object?>([
        _execute(fn, token, options),
        cancelled.future,
      ]).whenComplete(() => token.removeListener(stop)));
    }

    try {
      return await request;
    } catch (error) {
      if (error is QueryCancelledException ||
          (throwOnError ?? options?.throwOnError ?? false)) {
        rethrow;
      }
      return _state.rawData;
    }
  }

  Future<Object?> _execute(QueryFn<TData> fn, CancellationToken token,
      QueryOptions<TData, TError>? options) async {
    bool ownsRequest() =>
        identical(_currentCancellationToken, token) && !token.isCancelled;
    try {
      if (!ownsRequest()) throw const QueryCancelledException();
      _setState(
          _state.copyWith(fetchStatus: FetchStatus.fetching, clearError: true));
      final context = QueryFnContext(
        queryKey: queryKey,
        signal: token,
        meta: options?.meta ?? {},
      );
      final response = await Retryer(
        fn: () async => await fn(context),
        retryCount: options?.retry ?? 3,
        retryDelay: options?.retryDelay ?? defaultRetryDelay,
        signal: token,
      ).run();

      if (!ownsRequest()) throw const QueryCancelledException();
      // Merge paginated reads at commit time so edits made during any async
      // gap survive. Only the request that still owns this entry can commit.
      final result =
          _prepareResult == null ? response : _prepareResult(response as TData);
      final reuse = (options?.structuralSharing ?? true) &&
          _state.rawData.runtimeType == result.runtimeType &&
          const DeepCollectionEquality().equals(_state.rawData, result);
      final data = reuse ? _state.rawData : result;
      if (!ownsRequest()) throw const QueryCancelledException();
      _state = _state.withSuccess(data);
      onDataSuccess?.call(queryKey, data, _state.dataUpdatedAt);
      _notifyObservers();
      return data;
    } catch (error, stackTrace) {
      if (!ownsRequest()) throw const QueryCancelledException();
      if (error is QueryCancelledException) {
        _setState(_state.copyWith(fetchStatus: FetchStatus.idle));
        rethrow;
      }
      FluQueryLogger.error('Query error: $queryKey', error, stackTrace);
      final failed = _state.withError(error);
      _state = _state.hasData
          ? failed.copyWith(status: QueryStatus.success)
          : failed;
      _onFetchError?.call(this);
      _notifyObservers();
      rethrow;
    } finally {
      if (identical(_currentCancellationToken, token)) {
        _currentCancellationToken = null;
        _currentFetch = null;
      }
    }
  }

  /// Detach first so a late completion cannot affect a replacement request.
  void cancel() {
    final token = _currentCancellationToken;
    _currentCancellationToken = null;
    _currentFetch = null;
    if (_state.isFetching || _state.isPaused) {
      _setState(_state.copyWith(fetchStatus: FetchStatus.idle));
    }
    token?.cancel();
  }

  /// Invalidate the query (mark as stale)
  void invalidate() {
    _setState(_state.copyWith(isInvalidated: true));
  }

  /// Reset the query to initial state
  void reset() {
    cancel();
    _setState(QueryState<TData, TError>.initial());
  }

  /// Set data directly - takes Object? to avoid web type issues
  void setData(Object? data, {DateTime? updatedAt}) {
    _state = _state.withSuccess(data, updatedAt: updatedAt);
    _notifyObservers();
  }

  /// Apply an optimistic edit without marking a request successful, clearing
  /// its error or advancing the freshness clock.
  void patchData(TData data) {
    _setState(_state
        .withData(data)
        .copyWith(dataUpdateCount: _state.dataUpdateCount + 1));
  }

  /// Set error directly - takes Object? to avoid web type issues
  void setError(Object? error) {
    _state = _state.withError(error);
    _notifyObservers();
  }

  /// Set loading state
  void setLoading() {
    _state = QueryState<TData, TError>(
      data: _state.rawData,
      dataUpdateCount: _state.dataUpdateCount,
      dataUpdatedAt: _state.dataUpdatedAt,
      error: null,
      errorUpdateCount: _state.errorUpdateCount,
      errorUpdatedAt: _state.errorUpdatedAt,
      fetchFailureCount: _state.fetchFailureCount,
      fetchFailureReason: _state.fetchFailureReason,
      status: _state.hasData ? _state.status : QueryStatus.pending,
      fetchStatus: FetchStatus.fetching,
      isInvalidated: _state.isInvalidated,
    );
    _notifyObservers();
  }

  /// Schedule garbage collection
  void _scheduleGc() {
    if (_onGc == null) return;
    _cacheTimer?.cancel();
    final cacheTime = _mergedOptions?.cacheTime ?? CacheTime.defaultTime;
    FluQueryLogger.debug(
        'Query._scheduleGc: $queryKey - cacheTime=${cacheTime.duration}');
    if (cacheTime == CacheTime.infinity) {
      FluQueryLogger.debug('Query._scheduleGc: $queryKey - infinity, skipping');
      return;
    }

    _cacheTimer = Timer(cacheTime.duration, () {
      FluQueryLogger.debug(
          'Query cache expired: $queryKey - hasObservers=$hasObservers');
      _onGc?.call(this);
    });
  }

  /// Stop cache expiration timer
  void _stopGc() {
    _cacheTimer?.cancel();
    _cacheTimer = null;
  }

  /// Callback for garbage collection
  void Function(Query<TData, TError>)? _onGc;

  /// Set the GC callback
  set onGc(void Function(Query<TData, TError>) callback) {
    _onGc = callback;
  }

  /// Destroy the query
  void destroy() {
    _observers.clear();
    _observerOptions.clear();
    cancel();
    _cacheTimer?.cancel();
    _onGc = null;
  }

  @override
  String toString() => 'Query($queryKey, state: $_state)';
}
