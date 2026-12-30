import 'dart:async';
import 'package:flutter_hooks/flutter_hooks.dart';
import '../core/common/common.dart';
import '../core/query/query.dart';
import '../core/persistence/persistence.dart';
import '../widgets/query_client_provider.dart';

/// Result type for useQuery hook
typedef UseQueryResult<TData, TError> = QueryResult<TData, TError>;

/// Hook for fetching and caching data
///
/// [TData] - The type of data returned by queryFn
/// [TError] - The type of error
///
/// Use [useQuerySelect] if you need to transform data with a select function.
QueryResult<TData, TError> useQuery<TData, TError>({
  required QueryKey queryKey,
  required QueryFn<TData> queryFn,
  StaleTime? staleTime,
  CacheTime? cacheTime,
  bool enabled = true,
  Duration? refetchInterval,
  bool refetchIntervalInBackground = false,
  bool? refetchOnWindowFocus,
  bool? refetchOnReconnect,
  bool? refetchOnMount,
  int? retry,
  RetryDelayFn? retryDelay,
  NetworkMode? networkMode,
  bool? structuralSharing,
  bool? throwOnError,
  TData? placeholderData,
  TData? initialData,
  DateTime? initialDataUpdatedAt,
  bool keepPreviousData = false,
  PersistOptions<TData>? persist,
}) {
  final client = QueryClientProvider.of(useContext());
  final hash = QueryKeyUtils.hashKey(queryKey);
  useEffect(() {
    if (persist == null) return null;
    client.registerPersistOptions(queryKey, persist);
    return () => client.unregisterPersistOptions(queryKey);
  }, [client, hash, persist != null, persist?.keyPrefix]);

  final options = QueryOptions<TData, TError>(
    queryKey: queryKey,
    queryFn: queryFn,
    staleTime: staleTime,
    cacheTime: cacheTime,
    enabled: enabled,
    refetchInterval: refetchInterval,
    refetchIntervalInBackground: refetchIntervalInBackground,
    refetchOnWindowFocus: refetchOnWindowFocus,
    refetchOnReconnect: refetchOnReconnect,
    refetchOnMount: refetchOnMount,
    retry: retry,
    retryDelay: retryDelay,
    networkMode: networkMode,
    structuralSharing: structuralSharing,
    throwOnError: throwOnError,
    initialData: initialData,
    initialDataUpdatedAt: initialDataUpdatedAt,
    persist: persist,
    placeholderData:
        placeholderData == null ? null : PlaceholderValue(placeholderData),
  );
  // Keep one observer per key and read its current snapshot synchronously.
  // A previous observer's start() future must never update the next key.
  final observer = useMemoized(
    () => QueryObserver<TData, TError>(
        cache: client.queryCache, options: options),
    [client, hash, enabled],
  );
  observer.setOptions(options);
  useStream(observer.stream);
  useEffect(() {
    observer.start().ignore();
    return observer.destroy;
  }, [observer]);

  final result = observer.currentResult!;
  final previous = useMemoized(() => _Previous<TData>(), [client]);
  if (result.hasData && !result.isPlaceholderData) {
    previous.data = result.data;
  } else if (!keepPreviousData) {
    previous.data = null;
  }
  if (!result.hasData &&
      result.isFetching &&
      keepPreviousData &&
      previous.data != null) {
    return _mapResult(result, previous.data, result.refetch,
        isPreviousData: true);
  }
  return result;
}

class _Previous<T> {
  T? data;
}

/// Transform a result while keeping the original value in the shared cache.
QueryResult<TSelect, TError> useQuerySelect<TData, TError, TSelect>({
  required TSelect Function(TData data) select,
  required QueryKey queryKey,
  required QueryFn<TData> queryFn,
  StaleTime? staleTime,
  CacheTime? cacheTime,
  bool enabled = true,
  Duration? refetchInterval,
  bool refetchIntervalInBackground = false,
  bool? refetchOnWindowFocus,
  bool? refetchOnReconnect,
  bool? refetchOnMount,
  int? retry,
  RetryDelayFn? retryDelay,
  NetworkMode? networkMode,
  bool? structuralSharing,
  bool? throwOnError,
  TData? placeholderData,
  TData? initialData,
  DateTime? initialDataUpdatedAt,
  bool keepPreviousData = false,
  PersistOptions<TData>? persist,
}) {
  final result = useQuery<TData, TError>(
    queryKey: queryKey,
    queryFn: queryFn,
    staleTime: staleTime,
    cacheTime: cacheTime,
    enabled: enabled,
    refetchInterval: refetchInterval,
    refetchIntervalInBackground: refetchIntervalInBackground,
    refetchOnWindowFocus: refetchOnWindowFocus,
    refetchOnReconnect: refetchOnReconnect,
    refetchOnMount: refetchOnMount,
    retry: retry,
    retryDelay: retryDelay,
    networkMode: networkMode,
    structuralSharing: structuralSharing,
    throwOnError: throwOnError,
    initialData: initialData,
    initialDataUpdatedAt: initialDataUpdatedAt,
    persist: persist,
    placeholderData: placeholderData,
    keepPreviousData: keepPreviousData,
  );
  final data = result.data;
  return _mapResult<TData, TError, TSelect>(
    result,
    data == null ? null : select(data),
    () async => select(await result.refetch()),
    isPreviousData: result.isPreviousData,
  );
}

QueryResult<R, E> _mapResult<T, E, R>(
    QueryResult<T, E> result, R? data, Future<R> Function() refetch,
    {required bool isPreviousData}) {
  return QueryResult<R, E>(
    data: data,
    error: result.rawError,
    status: result.status,
    fetchStatus: result.fetchStatus,
    isLoading: result.isLoading && !isPreviousData,
    isFetching: result.isFetching,
    isPending: result.isPending,
    isError: result.isError,
    isSuccess: result.isSuccess,
    isRefetching: result.isRefetching,
    isStale: result.isStale,
    isPaused: result.isPaused,
    hasData: data != null,
    dataUpdatedAt: result.dataUpdatedAt,
    errorUpdatedAt: result.errorUpdatedAt,
    failureCount: result.failureCount,
    failureReason: result.failureReason,
    refetch: refetch,
    isRefetchError: result.isRefetchError,
    isPlaceholderData: result.isPlaceholderData,
    isPreviousData: isPreviousData,
  );
}

/// Simplified useQuery hook for basic use cases
QueryResult<TData, Object> useSimpleQuery<TData>({
  required QueryKey queryKey,
  required Future<TData> Function() queryFn,
  StaleTime? staleTime,
  bool enabled = true,
  bool keepPreviousData = false,
}) {
  return useQuery<TData, Object>(
    queryKey: queryKey,
    queryFn: (_) => queryFn(),
    staleTime: staleTime,
    enabled: enabled,
    keepPreviousData: keepPreviousData,
  );
}
