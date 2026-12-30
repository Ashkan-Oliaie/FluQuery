import 'dart:async';
import '../common/common.dart';
import 'query_impl.dart';
import 'query_cache.dart';
import 'query_options.dart';

/// Result returned by a query observer
/// Uses Object? internally to avoid web runtime generic cast issues
class QueryResult<TData, TError> {
  final Object? _data;
  final Object? _error;
  final QueryStatus status;
  final FetchStatus fetchStatus;
  final bool isLoading;
  final bool isFetching;
  final bool isPending;
  final bool isError;
  final bool isSuccess;
  final bool isRefetching;
  final bool isStale;
  final bool isPaused;
  final bool hasData;
  final DateTime? dataUpdatedAt;
  final DateTime? errorUpdatedAt;
  final int failureCount;
  final Object? failureReason;
  final Future<TData> Function() refetch;

  /// Whether the data is placeholder data
  final bool isPlaceholderData;

  /// Whether the data is from a previous query (keepPreviousData)
  final bool isPreviousData;

  /// Whether a refetch failed but we still have cached data
  /// Useful for showing "offline" or "stale data" indicators
  final bool isRefetchError;

  QueryResult({
    required Object? data,
    required Object? error,
    required this.status,
    required this.fetchStatus,
    required this.isLoading,
    required this.isFetching,
    required this.isPending,
    required this.isError,
    required this.isSuccess,
    required this.isRefetching,
    required this.isStale,
    required this.isPaused,
    required this.hasData,
    required this.dataUpdatedAt,
    required this.errorUpdatedAt,
    required this.failureCount,
    required this.failureReason,
    required this.refetch,
    this.isPlaceholderData = false,
    this.isPreviousData = false,
    this.isRefetchError = false,
  })  : _data = data,
        _error = error;

  /// Get data using dynamic to avoid web runtime cast issues
  TData? get data {
    if (_data == null) return null;
    final dynamic d = _data;
    return d;
  }

  /// Get error using dynamic to avoid web runtime cast issues
  TError? get error {
    if (_error == null) return null;
    final dynamic e = _error;
    return e;
  }

  /// Raw error without type casting - for internal use
  Object? get rawError => _error;

  /// Raw data without type casting - for internal use
  Object? get rawData => _data;

  /// Create from query
  static QueryResult<TData, TError> fromQuery<TData, TError>(
    Query<TData, TError> query, {
    PlaceholderData<TData>? placeholder,
    bool? throwOnError,
  }) {
    final state = query.state;

    // Use rawData/rawError to bypass type checking which fails on web with erased generics
    final fallback = state.isPending && !state.hasData
        ? switch (placeholder) {
            PlaceholderValue<TData> value => value.value,
            PlaceholderFromCache<TData> value =>
              value.selector?.call(query.queryKey),
            _ => null,
          }
        : null;
    final Object? rawData = state.rawData ?? fallback;
    final Object? rawError = state.rawError;

    // isRefetchError: we have data AND there was an error (network failed during refetch)
    final isRefetchError = state.hasData && state.hasError;

    return QueryResult<TData, TError>(
      data: rawData,
      error: rawError,
      status: state.status,
      fetchStatus: state.fetchStatus,
      isLoading: state.isLoading && fallback == null,
      isFetching: state.isFetching,
      isPending: state.isPending,
      isError: state.isError,
      isSuccess: state.isSuccess,
      isRefetching: state.isRefetching,
      isStale: query.isStale,
      isPaused: state.isPaused,
      hasData: state.hasData || fallback != null,
      isPlaceholderData: fallback != null,
      dataUpdatedAt: state.dataUpdatedAt,
      errorUpdatedAt: state.errorUpdatedAt,
      failureCount: state.fetchFailureCount,
      failureReason: state.fetchFailureReason,
      isRefetchError: isRefetchError,
      refetch: () async {
        final result = await query.fetch(
            forceRefetch: true,
            throwOnError: !query.state.hasData ? true : throwOnError);
        final dynamic d = result;
        return d;
      },
    );
  }

  /// Create loading state
  factory QueryResult.loading({
    required Future<TData> Function() refetch,
  }) {
    return QueryResult<TData, TError>(
      data: null,
      error: null,
      status: QueryStatus.pending,
      fetchStatus: FetchStatus.fetching,
      isLoading: true,
      isFetching: true,
      isPending: true,
      isError: false,
      isSuccess: false,
      isRefetching: false,
      isStale: true,
      isPaused: false,
      hasData: false,
      dataUpdatedAt: null,
      errorUpdatedAt: null,
      failureCount: 0,
      failureReason: null,
      refetch: refetch,
    );
  }

  @override
  String toString() =>
      'QueryResult(status: $status, data: $_data, error: $_error)';
}

/// Observer for a query that manages subscriptions and state updates
///
/// Each observer maintains its own options for observer-specific behavior
/// (like refetchInterval, refetchOnMount, etc.) while the Query maintains
/// merged options for shared behavior (staleTime, cacheTime, retry).
class QueryObserver<TData, TError> {
  final QueryCache _cache;
  QueryOptions<TData, TError> _options;
  Query<TData, TError>? _currentQuery;
  Timer? _refetchIntervalTimer;

  final StreamController<QueryResult<TData, TError>> _resultController =
      StreamController<QueryResult<TData, TError>>.broadcast();

  QueryResult<TData, TError>? _currentResult;

  QueryObserver({
    required QueryCache cache,
    required QueryOptions<TData, TError> options,
  })  : _cache = cache,
        _options = cache.defaults.apply(options);

  /// Stream of query results
  Stream<QueryResult<TData, TError>> get stream => _resultController.stream;

  /// Current result
  QueryResult<TData, TError>? get currentResult => _currentResult;

  /// Current options (observer-specific)
  QueryOptions<TData, TError> get options => _options;

  /// Update options
  void setOptions(QueryOptions<TData, TError> newOptions) {
    newOptions = _cache.defaults.apply(newOptions);
    final prevOptions = _options;

    // If query key changed, we need to switch queries
    if (_currentQuery != null &&
        _currentQuery!.queryHash !=
            QueryKeyUtils.hashKey(newOptions.queryKey)) {
      _unsubscribe();
      _options = newOptions;
      _subscribe();
    } else if (_currentQuery != null) {
      // Same query, update observer options
      _currentQuery!.removeObserverOptions(prevOptions);
      _options = newOptions;
      _currentQuery!.addObserverOptions(newOptions);
      _currentResult = QueryResult.fromQuery<TData, TError>(_currentQuery!,
          placeholder: _options.placeholderData,
          throwOnError: _options.throwOnError);
    } else {
      _options = newOptions;
    }

    // Update refetch interval if changed (observer-specific)
    if (prevOptions.refetchInterval != newOptions.refetchInterval ||
        prevOptions.enabled != newOptions.enabled) {
      _updateRefetchInterval();
    }
  }

  /// Subscribe to a query
  void _subscribe() {
    _currentQuery = _cache.build<TData, TError>(options: _options);
    _currentQuery!.addObserver(_onQueryUpdate);
    _currentQuery!.addObserverOptions(_options);
    _updateResult();
    _updateRefetchInterval();
  }

  /// Unsubscribe from current query
  void _unsubscribe() {
    if (_currentQuery != null) {
      _currentQuery!.removeObserver(_onQueryUpdate);
      _currentQuery!.removeObserverOptions(_options);
      _currentQuery = null;
    }
    _stopRefetchInterval();
  }

  /// Handle query state update - receives dynamic to avoid web type issues
  void _onQueryUpdate(dynamic state) {
    _updateResult();
  }

  /// Update the current result
  void _updateResult() {
    if (_currentQuery == null) return;

    _currentResult = QueryResult.fromQuery<TData, TError>(_currentQuery!,
        placeholder: _options.placeholderData,
        throwOnError: _options.throwOnError);
    _resultController.add(_currentResult!);
  }

  /// Start the observer
  Future<QueryResult<TData, TError>> start() async {
    if (_currentQuery == null) _subscribe();
    final query = _currentQuery!;
    if (_options.enabled &&
        (!query.state.hasData || (query.isStale && _options.refetchOnMount))) {
      try {
        await query.fetch(
            queryFn: _options.queryFn, throwOnError: _options.throwOnError);
      } on QueryCancelledException {
        // Cancellation leaves the current result available to observers.
      } catch (_) {
        if (_options.throwOnError) rethrow;
      }
    }
    return _currentResult!;
  }

  /// Fetch data - returns Object? to avoid web type issues
  Future<Object?> fetch({bool forceRefetch = false}) async {
    if (_currentQuery == null) {
      _subscribe();
    }
    return await _currentQuery!.fetch(
      queryFn: _options.queryFn,
      forceRefetch: forceRefetch,
      throwOnError: _options.throwOnError,
    );
  }

  /// Refetch data
  Future<Object?> refetch() => fetch(forceRefetch: true);

  /// Update refetch interval
  void _updateRefetchInterval() {
    _stopRefetchInterval();

    if (_options.refetchInterval != null && _options.enabled) {
      FluQueryLogger.debug(
          'QueryObserver: starting refetchInterval=${_options.refetchInterval} for ${_options.queryKey}');
      _refetchIntervalTimer = Timer.periodic(
        _options.refetchInterval!,
        (_) {
          FluQueryLogger.debug(
              'QueryObserver: refetchInterval triggered for ${_options.queryKey}');
          if (_cache.isFocused || _options.refetchIntervalInBackground) {
            if (_currentQuery?.isFetching == false) refetch().ignore();
          }
        },
      );
    }
  }

  /// Stop refetch interval
  void _stopRefetchInterval() {
    _refetchIntervalTimer?.cancel();
    _refetchIntervalTimer = null;
  }

  /// Destroy the observer
  void destroy() {
    _unsubscribe();
    _resultController.close();
  }
}
