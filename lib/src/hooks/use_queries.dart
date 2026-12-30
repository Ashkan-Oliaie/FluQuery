import 'package:flutter_hooks/flutter_hooks.dart';
import '../core/common/common.dart';
import '../core/query/query.dart';
import '../widgets/query_client_provider.dart';

/// Configuration for a single query in useQueries
class QueryConfig<TData, TError> {
  final QueryKey queryKey;
  final QueryFn<TData> queryFn;
  final StaleTime? _staleTime;
  StaleTime get staleTime => _staleTime ?? StaleTime.zero;
  final CacheTime? _cacheTime;
  CacheTime get cacheTime => _cacheTime ?? CacheTime.defaultTime;
  final bool enabled;
  final int? _retry;
  int get retry => _retry ?? 3;

  const QueryConfig({
    required this.queryKey,
    required this.queryFn,
    StaleTime? staleTime,
    CacheTime? cacheTime,
    this.enabled = true,
    int? retry,
  })  : _staleTime = staleTime,
        _cacheTime = cacheTime,
        _retry = retry;

  QueryOptions<TData, TError> get _options => QueryOptions<TData, TError>(
        queryKey: queryKey,
        queryFn: queryFn,
        staleTime: _staleTime,
        cacheTime: _cacheTime,
        enabled: enabled,
        retry: _retry,
      );

  QueryObserver<TData, TError> _observer(QueryCache cache) =>
      QueryObserver<TData, TError>(cache: cache, options: _options);
}

/// Hook for running multiple queries in parallel
List<QueryResult<dynamic, dynamic>> useQueries({
  required List<QueryConfig> queries,
}) {
  final context = useContext();
  final client = QueryClientProvider.of(context);

  final observers = useMemoized(
    () => [for (final query in queries) query._observer(client.queryCache)],
    [
      client,
      for (final query in queries) ...[
        QueryKeyUtils.hashKey(query.queryKey),
        query.enabled,
      ],
    ],
  );
  for (var i = 0; i < observers.length; i++) {
    observers[i].setOptions(queries[i]._options);
  }
  final revision = useState(0);
  useEffect(() {
    final subscriptions = [
      for (final observer in observers)
        observer.stream.listen((_) => revision.value++),
    ];
    for (final observer in observers) {
      observer.start().ignore();
    }
    return () {
      for (final subscription in subscriptions) {
        subscription.cancel();
      }
      for (final observer in observers) {
        observer.destroy();
      }
    };
  }, [observers]);

  return [for (final observer in observers) observer.currentResult!];
}
