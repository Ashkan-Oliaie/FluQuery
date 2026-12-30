import 'package:fluquery/fluquery.dart';

import 'orders.dart';

typedef OrderIndex = ({List<int> ids, int? next});

class FluQueryOrders {
  FluQueryOrders(this.api) {
    feed = client.getInfiniteQuery<OrderIndex, Object, int>(
      InfiniteQueryOptions(
        queryKey: const ['orders', 'index'],
        initialPageParam: 0,
        getNextPageParam: (page, _, _, _) => page.next,
        retry: 0, // Make the first failure visible, as in the other panels.
        queryFn: (request) async {
          final page = await api.page(request.pageParam! as int);
          if (request.signal?.isCancelled == true) {
            throw const QueryCancelledException();
          }
          // The append-only index owns the order of IDs. An entity key owns
          // the value, so a write never needs to rebuild earlier pages.
          for (final order in page.orders) {
            client.setQueryData(rowKey(order.id), order);
          }
          return (ids: page.orders.map((o) => o.id).toList(), next: page.next);
        },
      ),
    );
  }

  final Warehouse api;
  final client = QueryClient(
    config: QueryClientConfig(logLevel: LogLevel.none),
  );
  late final InfiniteQuery<OrderIndex, Object, int> feed;
  final _saves = <int, Mutation<Order, Object, Order, Order>>{};
  bool _disposed = false;

  QueryKey rowKey(int id) => ['orders', 'row', id];
  Order _read(int id) => client.getQueryData<Order>(rowKey(id))!;

  Future<void> load() async {
    try {
      // InfiniteQuery joins repeated requests for the pending page.
      if (feed.state.hasData) {
        await feed.fetchNextPage();
      } else {
        await feed.fetch();
      }
    } on RequestFailed {
      // The error is available alongside the retained pages.
    } on QueryCancelledException {
      // A reset disposed this run.
    }
  }

  void _put(Order order) {
    if (!_disposed) client.setQueryData(rowKey(order.id), order);
  }

  Future<void> toggle(int id) async {
    final key = ['pack', id];
    if (client.isMutating(mutationKey: key)) return;
    final save = _saves.putIfAbsent(
      id,
      () => client.mutationCache.build<Order, Object, Order, Order>(
        options: MutationOptions(
          mutationKey: key,
          mutationFn: api.save,
          onMutate: (updated) {
            final previous = _read(id);
            _put(updated);
            return previous;
          },
          onSuccess: (order, _, _) => _put(order),
          onError: (_, _, previous) {
            if (previous != null) _put(previous);
          },
        ),
      ),
    );
    try {
      await save.mutate(_read(id).toggle());
    } on RequestFailed {
      // onError has restored this row. Keep the mutation error for retry.
    }
  }

  Orders get state {
    final page = feed.state;
    return Orders(
      rows: [
        for (final p in page.pages)
          for (final id in p.ids) _read(id),
      ],
      next: page.pages.isEmpty ? 0 : page.pages.last.next,
      loading: page.isFetching,
      pageFailed: page.error != null,
      saving: {
        for (final m in _saves.entries)
          if (m.value.state.isPending) m.key,
      },
      rejected: {
        for (final m in _saves.entries)
          if (m.value.state.isError) m.key,
      },
    );
  }

  void dispose() {
    _disposed = true;
    client.dispose();
  }
}
