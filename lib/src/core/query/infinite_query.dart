import 'query_impl.dart';
import 'query_cache.dart';
import 'query_options.dart';
import 'query_state.dart';
import '../common/common.dart';

/// State for infinite query pages
class InfiniteQueryState<TData, TError, TPageParam> {
  final List<TData> pages;
  final List<TPageParam?> pageParams;
  final TError? error;
  final QueryStatus status;
  final FetchStatus fetchStatus;
  final bool isInvalidated;
  final DateTime? dataUpdatedAt;
  final bool hasNextPage;
  final bool hasPreviousPage;
  final bool isFetchingNextPage;
  final bool isFetchingPreviousPage;

  const InfiniteQueryState({
    this.pages = const [],
    this.pageParams = const [],
    this.error,
    this.status = QueryStatus.pending,
    this.fetchStatus = FetchStatus.idle,
    this.isInvalidated = false,
    this.dataUpdatedAt,
    this.hasNextPage = false,
    this.hasPreviousPage = false,
    this.isFetchingNextPage = false,
    this.isFetchingPreviousPage = false,
  });

  bool get isFetching => fetchStatus == FetchStatus.fetching;
  bool get isPending => status == QueryStatus.pending;
  bool get isError => status == QueryStatus.error;
  bool get isSuccess => status == QueryStatus.success;
  bool get isLoading => isPending && isFetching;
  bool get hasData => pages.isNotEmpty;

  InfiniteQueryState<TData, TError, TPageParam> copyWith({
    List<TData>? pages,
    List<TPageParam?>? pageParams,
    TError? error,
    QueryStatus? status,
    FetchStatus? fetchStatus,
    bool? isInvalidated,
    DateTime? dataUpdatedAt,
    bool? hasNextPage,
    bool? hasPreviousPage,
    bool? isFetchingNextPage,
    bool? isFetchingPreviousPage,
    bool clearError = false,
  }) {
    return InfiniteQueryState(
      pages: pages ?? this.pages,
      pageParams: pageParams ?? this.pageParams,
      error: clearError ? null : (error ?? this.error),
      status: status ?? this.status,
      fetchStatus: fetchStatus ?? this.fetchStatus,
      isInvalidated: isInvalidated ?? this.isInvalidated,
      dataUpdatedAt: dataUpdatedAt ?? this.dataUpdatedAt,
      hasNextPage: hasNextPage ?? this.hasNextPage,
      hasPreviousPage: hasPreviousPage ?? this.hasPreviousPage,
      isFetchingNextPage: isFetchingNextPage ?? this.isFetchingNextPage,
      isFetchingPreviousPage:
          isFetchingPreviousPage ?? this.isFetchingPreviousPage,
    );
  }
}

/// Options for infinite queries
class InfiniteQueryOptions<TData, TError, TPageParam> {
  final QueryKey queryKey;
  final Future<TData> Function(QueryFnContext context) queryFn;
  final TPageParam? initialPageParam;
  final GetNextPageParamFn<TData, TPageParam>? getNextPageParam;
  final GetPreviousPageParamFn<TData, TPageParam>? getPreviousPageParam;
  final StaleTime? _staleTime;
  StaleTime get staleTime => _staleTime ?? StaleTime.zero;
  final CacheTime? _cacheTime;
  CacheTime get cacheTime => _cacheTime ?? CacheTime.defaultTime;
  final bool? _refetchOnWindowFocus;
  bool get refetchOnWindowFocus => _refetchOnWindowFocus ?? true;
  final bool? _refetchOnReconnect;
  bool get refetchOnReconnect => _refetchOnReconnect ?? true;
  final int? _retry;
  int get retry => _retry ?? 3;
  final RetryDelayFn? _retryDelay;
  RetryDelayFn get retryDelay => _retryDelay ?? defaultRetryDelay;
  final bool enabled;
  final int? maxPages;

  const InfiniteQueryOptions({
    required this.queryKey,
    required this.queryFn,
    required this.initialPageParam,
    this.getNextPageParam,
    this.getPreviousPageParam,
    StaleTime? staleTime,
    CacheTime? cacheTime,
    bool? refetchOnWindowFocus,
    bool? refetchOnReconnect,
    int? retry,
    RetryDelayFn? retryDelay,
    this.enabled = true,
    this.maxPages,
  })  : assert(maxPages == null || maxPages > 0),
        _staleTime = staleTime,
        _cacheTime = cacheTime,
        _refetchOnWindowFocus = refetchOnWindowFocus,
        _refetchOnReconnect = refetchOnReconnect,
        _retry = retry,
        _retryDelay = retryDelay;
}

/// One cache entry owns the pages, so ordinary and infinite queries use
/// the same retry, invalidation, observer lifetime and cancellation rules.
class InfiniteQuery<TData, TError, TPageParam> {
  final QueryKey queryKey;
  final String queryHash;
  final QueryCache? _cache;
  InfiniteQueryOptions<TData, TError, TPageParam> _options;
  late final Query<InfiniteQueryState<TData, TError, TPageParam>, TError>
      _entry;
  final _observers = <void Function(
          InfiniteQueryState<TData, TError, TPageParam>),
      void Function(dynamic)>{};
  final _subscriptions =
      <void Function(InfiniteQueryState<TData, TError, TPageParam>),
          ({
    InfiniteQueryOptions<TData, TError, TPageParam> pages,
    QueryOptions<InfiniteQueryState<TData, TError, TPageParam>, TError> query
  })>{};
  int _direction = 0;

  InfiniteQuery({
    required this.queryKey,
    required InfiniteQueryOptions<TData, TError, TPageParam> options,
    InfiniteQueryState<TData, TError, TPageParam>? initialState,
    QueryCache? cache,
  })  : queryHash = QueryKeyUtils.hashKey(queryKey),
        _options = options,
        _cache = cache {
    _entry = Query(
      queryKey: queryKey,
      queryHash: 'infinite:$queryHash',
      options: _queryOptions(_options),
      prepareResult: _commitPage,
      onUpdate: cache?.notifyUpdate,
      isOnline: () => cache?.isOnline ?? true,
      initialState: initialState == null
          ? null
          : QueryState(
              data: initialState.hasData ? initialState : null,
              error: initialState.error,
              status: initialState.status,
              fetchStatus: initialState.fetchStatus,
              isInvalidated: initialState.isInvalidated,
              dataUpdatedAt: initialState.dataUpdatedAt,
            ),
    );
    cache?.registerInfinite(this, _entry);
  }

  QueryOptions<InfiniteQueryState<TData, TError, TPageParam>, TError>
      _queryOptions(InfiniteQueryOptions<TData, TError, TPageParam> pages) {
    final options =
        QueryOptions<InfiniteQueryState<TData, TError, TPageParam>, TError>(
      queryKey: queryKey,
      queryFn: (ctx) => _load(ctx, 0),
      enabled: pages.enabled,
      staleTime: pages._staleTime,
      cacheTime: pages._cacheTime,
      retry: pages._retry,
      retryDelay: pages._retryDelay,
      refetchOnWindowFocus: pages._refetchOnWindowFocus,
      refetchOnReconnect: pages._refetchOnReconnect,
    );
    return _cache?.defaults.apply(options) ?? options;
  }

  InfiniteQueryState<TData, TError, TPageParam> get state {
    final value = _entry.state;
    final data = value.data ?? InfiniteQueryState<TData, TError, TPageParam>();
    return data.copyWith(
      status: value.status,
      fetchStatus: value.fetchStatus,
      isInvalidated: value.isInvalidated,
      error: value.error,
      clearError: !value.hasError,
      dataUpdatedAt: value.dataUpdatedAt,
      isFetchingNextPage: value.isFetching && _direction == 1,
      isFetchingPreviousPage: value.isFetching && _direction == -1,
    );
  }

  InfiniteQueryOptions<TData, TError, TPageParam> get options => _options;
  int get observerCount => _entry.observerCount;
  bool get hasObservers => _entry.hasObservers;
  bool get isStale => _entry.isStale;

  void setOptions(InfiniteQueryOptions<TData, TError, TPageParam> options) {
    _options = options;
    // The page controller owns the entry's options.
    // ignore: deprecated_member_use_from_same_package
    _entry.setOptions(_queryOptions(options));
  }

  /// Keep disabled listeners from overriding an enabled listener's refresh policy.
  void setObserverOptions(
      void Function(InfiniteQueryState<TData, TError, TPageParam>) observer,
      InfiniteQueryOptions<TData, TError, TPageParam> options) {
    final previous = _subscriptions[observer];
    if (previous != null) _entry.removeObserverOptions(previous.query);
    final resolved = _queryOptions(options);
    _subscriptions[observer] = (pages: options, query: resolved);
    _entry.addObserverOptions(resolved);
    _selectPageOptions();
  }

  void _selectPageOptions() {
    if (_subscriptions.isEmpty) return;
    final pages = _subscriptions.values.map((s) => s.pages);
    _options = pages.firstWhere((o) => o.enabled, orElse: () => pages.first);
  }

  void addObserver(
      void Function(InfiniteQueryState<TData, TError, TPageParam>) observer) {
    if (_observers.containsKey(observer)) return;
    void listener(dynamic _) => observer(state);
    _observers[observer] = listener;
    _entry.addObserver(listener);
  }

  void removeObserver(
      void Function(InfiniteQueryState<TData, TError, TPageParam>) observer) {
    final listener = _observers.remove(observer);
    if (listener != null) _entry.removeObserver(listener);
    final previous = _subscriptions.remove(observer);
    if (previous != null) {
      _entry.removeObserverOptions(previous.query);
      _selectPageOptions();
    }
  }

  Future<InfiniteQueryState<TData, TError, TPageParam>> _load(
      QueryFnContext context, int direction) async {
    _direction = direction;
    final options = _options;
    final current = state;
    final pages = current.pages;
    final params = current.pageParams;
    final previous = direction < 0;
    final cursor = direction == 0
        ? options.initialPageParam
        : previous
            ? options.getPreviousPageParam
                ?.call(pages.first, pages, params.first, params)
            : options.getNextPageParam
                ?.call(pages.last, pages, params.last, params);
    if (direction != 0 && cursor == null) return _entry.state.data ?? current;

    final data = await options.queryFn(QueryFnContext(
      queryKey: queryKey,
      pageParam: cursor,
      signal: context.signal,
    ));
    if (context.signal?.isCancelled == true) {
      throw const QueryCancelledException();
    }
    return InfiniteQueryState(pages: [data], pageParams: [cursor]);
  }

  InfiniteQueryState<TData, TError, TPageParam> _commitPage(
      InfiniteQueryState<TData, TError, TPageParam> incoming) {
    final current = _entry.state.data;
    if (identical(current, incoming) || incoming.pages.isEmpty) return incoming;
    final options = _options;
    final previous = _direction < 0;
    final pages = <TData>[if (_direction != 0) ...?current?.pages];
    final params = <TPageParam?>[if (_direction != 0) ...?current?.pageParams];
    pages.insert(previous ? 0 : pages.length, incoming.pages.single);
    params.insert(previous ? 0 : params.length, incoming.pageParams.single);
    final limit = options.maxPages;
    if (limit != null && pages.length > limit) {
      final start = previous ? limit : 0;
      final end = previous ? pages.length : pages.length - limit;
      pages.removeRange(start, end);
      params.removeRange(start, end);
    }
    return InfiniteQueryState<TData, TError, TPageParam>(
      pages: pages,
      pageParams: params,
      hasNextPage: options.getNextPageParam
              ?.call(pages.last, pages, params.last, params) !=
          null,
      hasPreviousPage: options.getPreviousPageParam
              ?.call(pages.first, pages, params.first, params) !=
          null,
      status: QueryStatus.success,
    );
  }

  /// Replace matching rows in the latest loaded pages, notifying readers
  /// once. Return the number of replacements. Pages without changes retain
  /// their identity. The callbacks must be pure and preserve cursor metadata.
  ///
  /// An append or prepend merges with these edits. A full refetch replaces
  /// pages, so cancel a conflicting refresh before an optimistic update.
  int updateItems<TItem>({
    required List<TItem> Function(TData page) items,
    required TData Function(TData page, List<TItem> rows) replace,
    required bool Function(TItem item) where,
    required TItem Function(TItem item) update,
  }) {
    final current = _entry.state.data;
    if (current == null) return 0;
    List<TData>? pages;
    var changes = 0;
    for (var i = 0; i < current.pages.length; i++) {
      final page = current.pages[i];
      final rows = items(page);
      List<TItem>? edited;
      for (var j = 0; j < rows.length; j++) {
        final row = rows[j];
        if (!where(row)) continue;
        final next = update(row);
        if (identical(row, next)) continue;
        (edited ??= List<TItem>.of(rows))[j] = next;
        changes++;
      }
      if (edited != null) {
        (pages ??= List<TData>.of(current.pages))[i] = replace(page, edited);
      }
    }
    if (pages != null) _entry.patchData(current.copyWith(pages: pages));
    return changes;
  }

  Future<List<TData>> _fetch(int direction, {bool force = false}) async {
    final current = state;
    if (direction == 1 && !current.hasNextPage ||
        direction == -1 && !current.hasPreviousPage) {
      return current.pages;
    }
    final join = _entry.isFetching && !force;
    if (!join) _direction = direction;
    await _entry.fetch(
      queryFn: (ctx) => _load(ctx, direction),
      forceRefetch: force || (!join && direction != 0),
      throwOnError: true,
    );
    return state.pages;
  }

  Future<List<TData>> fetch() => _fetch(0);
  Future<List<TData>> refetch() => _fetch(0, force: true);
  Future<List<TData>> fetchNextPage() => _fetch(1);
  Future<List<TData>> fetchPreviousPage() => _fetch(-1);
  void cancel() => _entry.cancel();
  void invalidate() => _entry.invalidate();
  void reset() => _entry.reset();
}
