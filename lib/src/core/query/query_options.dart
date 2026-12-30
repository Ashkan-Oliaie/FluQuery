import '../common/common.dart';
import '../persistence/persistence.dart';

/// Options for configuring a query
class QueryOptions<TData, TError> {
  /// Unique key for the query
  final QueryKey queryKey;

  /// Function to fetch the data
  final QueryFn<TData>? queryFn;

  /// Time after which data is considered stale
  StaleTime get staleTime => _staleTime ?? StaleTime.zero;
  final StaleTime? _staleTime;

  /// How long inactive query data remains in cache before being removed.
  /// When no components are observing a query, this determines how long
  /// the cached data is kept before garbage collection.
  CacheTime get cacheTime => _cacheTime ?? CacheTime.defaultTime;
  final CacheTime? _cacheTime;

  /// Whether to refetch on window focus
  bool get refetchOnWindowFocus => _refetchOnWindowFocus ?? true;
  final bool? _refetchOnWindowFocus;

  /// Whether to refetch on reconnect
  bool get refetchOnReconnect => _refetchOnReconnect ?? true;
  final bool? _refetchOnReconnect;

  /// Whether to refetch on mount
  bool get refetchOnMount => _refetchOnMount ?? true;
  final bool? _refetchOnMount;

  /// Polling interval (null = no polling)
  final Duration? refetchInterval;

  /// Whether to poll in background
  final bool refetchIntervalInBackground;

  /// Number of retries on failure
  int get retry => _retry ?? 3;
  final int? _retry;

  /// Delay between retries
  RetryDelayFn get retryDelay => _retryDelay ?? defaultRetryDelay;
  final RetryDelayFn? _retryDelay;

  /// Network mode
  NetworkMode get networkMode => _networkMode ?? NetworkMode.online;
  final NetworkMode? _networkMode;

  /// Whether the query is enabled
  final bool enabled;

  /// Placeholder data while loading
  final PlaceholderData<TData>? placeholderData;

  /// Initial data
  final TData? initialData;

  /// Time when initial data was last updated
  final DateTime? initialDataUpdatedAt;

  /// Metadata attached to the query
  final Map<String, dynamic> meta;

  /// Behavior for structural sharing
  bool get structuralSharing => _structuralSharing ?? true;
  final bool? _structuralSharing;

  /// Throw errors instead of returning them
  bool get throwOnError => _throwOnError ?? false;
  final bool? _throwOnError;

  /// Persistence options for this query.
  /// When set, query data will be persisted to storage and restored on app restart.
  ///
  /// Example:
  /// ```dart
  /// useQuery<List<Todo>, Error>(
  ///   queryKey: ['todos'],
  ///   queryFn: (_) => api.getTodos(),
  ///   persist: PersistOptions(
  ///     serializer: TodoListSerializer(),
  ///     maxAge: Duration(days: 7),
  ///   ),
  /// );
  /// ```
  final PersistOptions<TData>? persist;

  const QueryOptions({
    required this.queryKey,
    this.queryFn,
    StaleTime? staleTime,
    CacheTime? cacheTime,
    bool? refetchOnWindowFocus,
    bool? refetchOnReconnect,
    bool? refetchOnMount,
    this.refetchInterval,
    this.refetchIntervalInBackground = false,
    int? retry,
    RetryDelayFn? retryDelay,
    NetworkMode? networkMode,
    this.enabled = true,
    this.placeholderData,
    this.initialData,
    this.initialDataUpdatedAt,
    this.meta = const {},
    bool? structuralSharing,
    bool? throwOnError,
    this.persist,
  })  : _staleTime = staleTime,
        _cacheTime = cacheTime,
        _refetchOnWindowFocus = refetchOnWindowFocus,
        _refetchOnReconnect = refetchOnReconnect,
        _refetchOnMount = refetchOnMount,
        _retry = retry,
        _retryDelay = retryDelay,
        _networkMode = networkMode,
        _structuralSharing = structuralSharing,
        _throwOnError = throwOnError;

  /// Copy with new values
  QueryOptions<TData, TError> copyWith({
    QueryKey? queryKey,
    QueryFn<TData>? queryFn,
    StaleTime? staleTime,
    CacheTime? cacheTime,
    bool? refetchOnWindowFocus,
    bool? refetchOnReconnect,
    bool? refetchOnMount,
    Duration? refetchInterval,
    bool? refetchIntervalInBackground,
    int? retry,
    RetryDelayFn? retryDelay,
    NetworkMode? networkMode,
    bool? enabled,
    PlaceholderData<TData>? placeholderData,
    TData? initialData,
    DateTime? initialDataUpdatedAt,
    Map<String, dynamic>? meta,
    bool? structuralSharing,
    bool? throwOnError,
    PersistOptions<TData>? persist,
  }) {
    return QueryOptions<TData, TError>(
      queryKey: queryKey ?? this.queryKey,
      queryFn: queryFn ?? this.queryFn,
      staleTime: staleTime ?? _staleTime,
      cacheTime: cacheTime ?? _cacheTime,
      refetchOnWindowFocus: refetchOnWindowFocus ?? _refetchOnWindowFocus,
      refetchOnReconnect: refetchOnReconnect ?? _refetchOnReconnect,
      refetchOnMount: refetchOnMount ?? _refetchOnMount,
      refetchInterval: refetchInterval ?? this.refetchInterval,
      refetchIntervalInBackground:
          refetchIntervalInBackground ?? this.refetchIntervalInBackground,
      retry: retry ?? _retry,
      retryDelay: retryDelay ?? _retryDelay,
      networkMode: networkMode ?? _networkMode,
      enabled: enabled ?? this.enabled,
      placeholderData: placeholderData ?? this.placeholderData,
      initialData: initialData ?? this.initialData,
      initialDataUpdatedAt: initialDataUpdatedAt ?? this.initialDataUpdatedAt,
      meta: meta ?? this.meta,
      structuralSharing: structuralSharing ?? _structuralSharing,
      throwOnError: throwOnError ?? _throwOnError,
      persist: persist ?? this.persist,
    );
  }
}

/// Default query options factory
class DefaultQueryOptions {
  StaleTime staleTime;
  CacheTime cacheTime;
  bool refetchOnWindowFocus;
  bool refetchOnReconnect;
  bool refetchOnMount;
  int retry;
  RetryDelayFn retryDelay;
  NetworkMode networkMode;
  bool structuralSharing;
  bool throwOnError;

  DefaultQueryOptions({
    this.staleTime = StaleTime.zero,
    this.cacheTime = CacheTime.defaultTime,
    this.refetchOnWindowFocus = true,
    this.refetchOnReconnect = true,
    this.refetchOnMount = true,
    this.retry = 3,
    this.retryDelay = defaultRetryDelay,
    this.networkMode = NetworkMode.online,
    this.structuralSharing = true,
    this.throwOnError = false,
  });

  /// Apply defaults to query options
  QueryOptions<TData, TError> apply<TData, TError>(
      QueryOptions<TData, TError> options) {
    return options.copyWith(
      staleTime: options._staleTime ?? staleTime,
      cacheTime: options._cacheTime ?? cacheTime,
      refetchOnWindowFocus:
          options._refetchOnWindowFocus ?? refetchOnWindowFocus,
      refetchOnReconnect: options._refetchOnReconnect ?? refetchOnReconnect,
      refetchOnMount: options._refetchOnMount ?? refetchOnMount,
      retry: options._retry ?? retry,
      retryDelay: options._retryDelay ?? retryDelay,
      networkMode: options._networkMode ?? networkMode,
      structuralSharing: options._structuralSharing ?? structuralSharing,
      throwOnError: options._throwOnError ?? throwOnError,
    );
  }
}
