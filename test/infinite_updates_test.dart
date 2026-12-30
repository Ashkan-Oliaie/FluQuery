import 'dart:async';

import 'package:fluquery/fluquery.dart';
import 'package:flutter_test/flutter_test.dart';

class _Page {
  _Page(this.rows);
  final List<int> rows;
}

typedef _Feed = InfiniteQuery<_Page, Object, int>;

int _edit(_Feed feed, int from, int to) => feed.updateItems<int>(
      items: (page) => page.rows,
      replace: (_, rows) => _Page(rows),
      where: (item) => item == from,
      update: (_) => to,
    );

void main() {
  late QueryClient client;
  late _Feed feed;
  late Completer<_Page> response;
  late Completer<void> started;

  setUp(() {
    client = QueryClient(config: QueryClientConfig(logLevel: LogLevel.none));
    response = Completer<_Page>();
    started = Completer<void>();
    feed = client.getInfiniteQuery<_Page, Object, int>(
      InfiniteQueryOptions(
        queryKey: const ['feed'],
        initialPageParam: 1,
        retry: 0,
        maxPages: 2,
        queryFn: (ctx) async {
          if (ctx.pageParam == 1) return _Page([11, 12]);
          started.complete();
          return response.future;
        },
        getNextPageParam: (_, __, cursor, ___) =>
            cursor == 2 ? null : cursor! + 1,
        getPreviousPageParam: (_, __, cursor, ___) =>
            cursor == 0 ? null : cursor! - 1,
      ),
    );
  });
  tearDown(() => client.dispose());

  for (final forward in [true, false]) {
    test(
        'edits survive an in-flight ${forward ? 'append' : 'prepend'} and rollback',
        () async {
      expect(_edit(feed, 11, 13), 0);
      await feed.fetch();
      final initial = feed.state;
      final pending = forward ? feed.fetchNextPage() : feed.fetchPreviousPage();
      await started.future;
      var calls = 0;
      void observe(InfiniteQueryState<_Page, Object, int> state) => calls++;
      feed.addObserver(observe);
      expect(_edit(feed, 99, 13), 0);
      expect(_edit(feed, 11, 11), 0);
      expect(calls, 0);
      expect(_edit(feed, 11, 13), 1);
      expect(calls, 1);
      expect(feed.state.dataUpdatedAt, initial.dataUpdatedAt);
      expect(feed.state.isFetchingNextPage, forward);
      expect(feed.state.isFetchingPreviousPage, !forward);
      expect(initial.pages.first.rows, [11, 12]);
      final other = _Page([forward ? 21 : 1]);
      response.complete(other);
      await pending;
      expect(feed.state.pageParams, forward ? [1, 2] : [0, 1]);
      expect(feed.state.hasNextPage, !forward);
      expect(feed.state.hasPreviousPage, forward);
      expect(feed.state.pages[forward ? 0 : 1].rows, [13, 12]);
      expect(_edit(feed, 13, 11), 1);
      expect(feed.state.pages[forward ? 0 : 1].rows, [11, 12]);
      expect(feed.state.pages[forward ? 1 : 0], same(other));
      feed.removeObserver(observe);
    });
  }

  test('a failed page and a stale flag survive a local edit', () async {
    await feed.fetch();
    final pending = feed.fetchNextPage();
    await started.future;
    final error = StateError('offline');
    response.completeError(error);
    await expectLater(pending, throwsA(same(error)));
    feed.invalidate();
    expect(_edit(feed, 12, 14), 1);
    expect(feed.state.error, same(error));
    expect(feed.state.isInvalidated, isTrue);
    expect(feed.state.hasNextPage, isTrue);
    expect(feed.state.isFetching, isFalse);
  });

  test('a throwing updater never publishes a partially changed feed', () async {
    await feed.fetch();
    final pending = feed.fetchNextPage();
    await started.future;
    response.complete(_Page([21, 22]));
    await pending;
    final before = feed.state.pages;
    expect(
        () => feed.updateItems<int>(
              items: (page) => page.rows,
              replace: (_, rows) => _Page(rows),
              where: (_) => true,
              update: (row) => row == 21 ? throw StateError('bad') : row + 1,
            ),
        throwsStateError);
    expect(feed.state.pages, same(before));
    expect(feed.state.pages.first.rows, [11, 12]);
  });

  test('a cancelled append cannot undo a later edit', () async {
    await feed.fetch();
    final pending = feed.fetchNextPage();
    await started.future;
    feed.cancel();
    await expectLater(pending, throwsA(isA<QueryCancelledException>()));
    expect(_edit(feed, 12, 13), 1);
    response.complete(_Page([21, 22]));
    await Future<void>.delayed(Duration.zero);
    expect(feed.state.pages.single.rows, [11, 13]);
    expect(feed.state.pageParams, [1]);
  });
}
