import 'package:fluquery/fluquery.dart';

import 'orders.dart';

class FluQueryOrders {
  FluQueryOrders(this.api) {
    feed = client.getInfiniteQuery<OrderPage, Object, int>(
      InfiniteQueryOptions(
        queryKey: const ['orders'],
        initialPageParam: 0,
        getNextPageParam: (page, _, _, _) => page.next,
        retry: 0, // Make the first failure visible, as in the other panels.
        queryFn: (request) => api.page(request.pageParam! as int),
      ),
    );
  }

  final Warehouse api;
  final client = QueryClient(
    config: QueryClientConfig(logLevel: LogLevel.none),
  );
  late final InfiniteQuery<OrderPage, Object, int> feed;
  final _saves = <int, Mutation<Order, Object, Order, Order>>{};
  bool _disposed = false;

  Order _read(int id) => feed.state.pages
      .expand((page) => page.orders)
      .firstWhere((order) => order.id == id);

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
    if (_disposed) return;
    feed.updateItems<Order>(
      items: (page) => page.orders,
      replace: (page, rows) => (orders: rows, next: page.next),
      where: (row) => row.id == order.id,
      update: (_) => order,
    );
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
      rows: [for (final p in page.pages) ...p.orders],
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
