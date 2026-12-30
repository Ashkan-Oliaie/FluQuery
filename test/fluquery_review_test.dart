// Regression coverage for 1.3.4. All responses are controlled locally.
import 'dart:async';

import 'package:fluquery/fluquery.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';

const key = ['tasks'];

QueryClient makeClient({Persister? storage, StaleTime? freshness}) {
  final client = QueryClient(
    persister: storage,
    config: QueryClientConfig(
      logLevel: LogLevel.none,
      defaultOptions: DefaultQueryOptions(
        retry: 0,
        staleTime: freshness ?? StaleTime.zero,
      ),
    ),
  );
  addTearDown(client.dispose);
  return client;
}

Future<void> allowCancellation(Future<Object?> operation) async {
  try {
    await operation;
  } on QueryCancelledException {
    // Either cancellation or silent supersession is fine for these tests.
    // What matters is the final cached value.
  }
}

Widget scope(QueryClient client, Widget child) => QueryClientProvider(
      client: client,
      manageFocus: false,
      manageConnectivity: false,
      showDevtools: false,
      child: child,
    );

void main() {
  test('Ordinary concurrent reads share one request', () async {
    final client = makeClient();
    final value = Completer<int>();
    var calls = 0;
    Future<int> read() => client.fetchQuery<int, Object>(
          queryKey: key,
          queryFn: (_) {
            calls++;
            return value.future;
          },
        );
    final requests = [read(), read()];
    value.complete(42);
    expect(await Future.wait(requests), [42, 42]);
    expect(calls, 1);
  });

  test('A slow response cannot overwrite a newer forced refresh', () async {
    final client = makeClient();
    final slow = Completer<String>();
    final query = client.queryCache.build<String, Object>(
      options: QueryOptions(queryKey: key, queryFn: (_) => slow.future),
    );
    final first = allowCancellation(query.fetch());
    await query.fetch(forceRefetch: true, queryFn: (_) => 'new');
    expect(client.getQueryData<String>(key), 'new');
    slow.complete('old');
    await first;
    expect(client.getQueryData<String>(key), 'new');
  });

  test('A cancelled network read cannot undo a local edit', () async {
    final client = makeClient();
    final response = Completer<String>();
    final query = client.queryCache.build<String, Object>(
      options: QueryOptions(queryKey: key, queryFn: (_) => response.future),
    );
    final operation = allowCancellation(query.fetch());
    client.cancelQueries(queryKey: key);
    client.setQueryData(key, 'edited');
    response.complete('before edit');
    await operation;
    expect(client.getQueryData<String>(key), 'edited');
  });

  test('A failed first fetch preserves the original error for the caller',
      () async {
    final client = makeClient();
    final failure = StateError('server unavailable');
    await expectLater(
      client.fetchQuery<String, Object>(
        queryKey: key,
        queryFn: (_) => throw failure,
      ),
      throwsA(same(failure)),
    );
  });

  test('Quoted key segments stay distinct from separate arguments', () {
    final client = makeClient();
    client.setQueryData(['tasks', 'a","b'], 'one filter');
    client.setQueryData(['tasks', 'a', 'b'], 'two filters');
    expect(client.getQueryData<String>(['tasks', 'a","b']), 'one filter');
  });

  test('A disabled observer stays disabled on reconnect', () async {
    final client = makeClient()..mount();
    var calls = 0;
    final observer = QueryObserver<int, Object>(
      cache: client.queryCache,
      options: QueryOptions(
        queryKey: key,
        enabled: false,
        queryFn: (_) => ++calls,
      ),
    );
    addTearDown(observer.destroy);
    await observer.start();
    expect(calls, 0);
    client.setOnline(false);
    client.setOnline(true);
    await Future<void>.delayed(Duration.zero);
    expect(calls, 0);
  });

  test('An opted-out observer skips focus refresh', () async {
    final client = makeClient()..mount();
    var calls = 0;
    final observer = QueryObserver<int, Object>(
      cache: client.queryCache,
      options: QueryOptions(
        queryKey: key,
        refetchOnWindowFocus: false,
        queryFn: (_) => ++calls,
      ),
    );
    addTearDown(observer.destroy);
    await observer.start();
    await client.invalidateQueries(queryKey: key, refetch: RefetchType.none);
    client.setFocused(false);
    client.setFocused(true);
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
  });

  test('Prefix invalidation marks paginated results stale', () async {
    final client = makeClient();
    final feed = client.getInfiniteQuery<int, Object, int>(
      InfiniteQueryOptions(
        queryKey: ['tasks', 'feed'],
        initialPageParam: 1,
        staleTime: StaleTime.infinity,
        queryFn: (_) async => 1,
      ),
    );
    await feed.fetch();
    expect(feed.isStale, false);
    await client.invalidateQueries(queryKey: key, refetch: RefetchType.none);
    expect(feed.isStale, true);
  });

  test('Simultaneous scroll callbacks append the same cursor once', () async {
    final client = makeClient();
    final secondPage = Completer<int>();
    final feed = client.getInfiniteQuery<int, Object, int>(
      InfiniteQueryOptions(
        queryKey: key,
        initialPageParam: 1,
        queryFn: (ctx) async => ctx.pageParam == 1 ? 1 : secondPage.future,
        getNextPageParam: (last, pages, cursor, cursors) =>
            last == 1 ? 2 : null,
      ),
    );
    await feed.fetch();
    final requests = [feed.fetchNextPage(), feed.fetchNextPage()];
    secondPage.complete(2);
    await Future.wait(requests);
    expect(feed.state.pages, [1, 2]);
    expect(feed.state.pageParams, [1, 2]);
  });

  test('Mutation filtering returns only the requested key', () {
    final cache = makeClient().mutationCache;
    for (final name in ['save', 'delete']) {
      cache.build<int, Object, int, void>(
        options: MutationOptions(mutationKey: [name], mutationFn: (v) => v),
      );
    }
    final hits = cache.findAll(mutationKey: ['save']);
    expect(hits.map((m) => m.options.mutationKey).toList(), [
      ['save']
    ]);
  });

  for (final prefix in <String?>[null, 'account-a']) {
    test('A restart restores saved data (prefix = ${prefix ?? "none"})',
        () async {
      final storage = InMemoryPersister();
      await storage.init();
      addTearDown(storage.close);
      final policy = PersistOptions<String>(
        keyPrefix: prefix,
        serializer: const JsonSerializer<String>(),
      );
      final first = makeClient(storage: storage);
      first.registerPersistOptions(key, policy);
      await first.persistQuery(key, 'saved', DateTime.now());
      final next = makeClient(storage: storage);
      await next.hydrate();
      next.registerPersistOptions(key, policy);
      expect(next.getQueryData<String>(key), 'saved');
    });
  }

  test('A fetch after hydration updates the saved value', () async {
    final storage = InMemoryPersister();
    await storage.init();
    addTearDown(storage.close);
    const policy = PersistOptions<String>(serializer: JsonSerializer<String>());
    final first = makeClient(storage: storage);
    first.registerPersistOptions(key, policy);
    await first.persistQuery(key, 'old', DateTime.now());
    final second = makeClient(storage: storage);
    await second.hydrate();
    second.registerPersistOptions(key, policy);
    final observer = QueryObserver<String, Object>(
      cache: second.queryCache,
      options: QueryOptions(
        queryKey: key,
        queryFn: (_) => 'updated',
        persist: policy,
        refetchOnMount: false,
      ),
    );
    addTearDown(observer.destroy);
    await observer.start();
    await observer.refetch();
    await Future<void>.delayed(Duration.zero);
    expect(second.getQueryData<String>(key), 'updated');
    expect((await storage.restoreAll()).single.serializedData, 'updated');
  });

  testWidgets('useQuery respects client freshness when no override is given',
      (tester) async {
    final client = makeClient(freshness: StaleTime.infinity);
    client.setQueryData(key, 'prefetched', updatedAt: DateTime(2022));
    var calls = 0;
    await tester.pumpWidget(scope(client, HookBuilder(builder: (_) {
      useQuery<String, Object>(
        queryKey: key,
        queryFn: (_) {
          calls++;
          return 'fetched again';
        },
        cacheTime: CacheTime.infinity,
      );
      return const SizedBox();
    })));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });

  testWidgets('Changing a QueryBuilder key releases the old observer',
      (tester) async {
    final client = makeClient();
    Widget screen(int id) => scope(
        client,
        QueryBuilder<int, Object>(
          queryKey: ['tasks', id],
          queryFn: (_) => id,
          cacheTime: CacheTime.infinity,
          builder: (_, result) => const SizedBox(),
        ));
    await tester.pumpWidget(screen(1));
    await tester.pumpAndSettle();
    await tester.pumpWidget(screen(2));
    await tester.pumpAndSettle();
    expect(client.getQuery<int, Object>(['tasks', 1])?.observerCount ?? 0, 0);
  });

  testWidgets('The global loading indicator stops when the query finishes',
      (tester) async {
    final client = makeClient();
    var count = -1;
    await tester.pumpWidget(scope(client, HookBuilder(builder: (_) {
      count = useIsFetching();
      return const SizedBox();
    })));
    final response = Completer<int>();
    final request = client.fetchQuery<int, Object>(
      queryKey: key,
      queryFn: (_) => response.future,
    );
    await tester.pump();
    await tester.pump();
    final during = count;
    response.complete(1);
    await tester.pumpAndSettle();
    await request;
    expect([during, count], [1, 0]);
  });

  testWidgets('useQuery exposes a failed refresh alongside the cached value',
      (tester) async {
    final client = makeClient();
    late QueryResult<String, Object> latest;
    await tester.pumpWidget(scope(client, HookBuilder(builder: (_) {
      latest = useQuery<String, Object>(
        queryKey: key,
        initialData: 'cached',
        cacheTime: CacheTime.infinity,
        retry: 0,
        refetchOnMount: false,
        queryFn: (_) => throw StateError('offline'),
      );
      return const SizedBox();
    })));
    await tester.pumpAndSettle();
    await latest.refetch();
    await tester.pumpAndSettle();
    expect(latest.data, 'cached');
    expect(latest.rawError, isA<StateError>());
    expect(latest.isRefetchError, true);
  });
}
