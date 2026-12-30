import 'dart:async';

import 'package:fluquery/fluquery.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';

const tasks = ['tasks'];

QueryClient clientForTest({Persister? storage, DefaultQueryOptions? options}) {
  final client = QueryClient(
    persister: storage,
    config: QueryClientConfig(
      logLevel: LogLevel.none,
      defaultOptions: options ??
          DefaultQueryOptions(retry: 0, cacheTime: CacheTime.infinity),
    ),
  );
  addTearDown(client.dispose);
  return client;
}

Widget scope(QueryClient client, Widget child) => QueryClientProvider(
      client: client,
      manageFocus: false,
      manageConnectivity: false,
      showDevtools: false,
      child: child,
    );

class _TaggedString implements QueryDataSerializer<String> {
  const _TaggedString();

  @override
  String serialize(String data) => 'tag:$data';

  @override
  String deserialize(dynamic json) => (json as String).substring(4);
}

void main() {
  test('cancellation releases callers even if the transport is still waiting',
      () async {
    final client = clientForTest();
    final response = Completer<int>();
    final read = client.fetchQuery<int, Object>(
        queryKey: tasks, queryFn: (_) => response.future);
    final cancelled =
        expectLater(read, throwsA(isA<QueryCancelledException>()));
    client.cancelQueries();
    await cancelled.timeout(const Duration(seconds: 2));
    expect(response.isCompleted, isFalse);
    response.complete(2);
    await Future<void>.delayed(Duration.zero);
    expect(client.getQueryData<int>(tasks), isNull);
  });

  test(
      'persistErrors saves only the status and restores through a same-type serializer',
      () async {
    final storage = InMemoryPersister();
    const policy = PersistOptions<String>(
        serializer: _TaggedString(), persistErrors: true);
    final client = clientForTest(storage: storage);
    client.registerPersistOptions(tasks, policy);
    final query = client.queryCache.build<String, Object>(
      options: QueryOptions(queryKey: tasks, queryFn: (_) => 'saved'),
    );
    await query.fetch();
    expect((await storage.restoreAll()).single.status, 'success');
    await query.fetch(
        forceRefetch: true, queryFn: (_) => throw StateError('private'));
    final record = (await storage.restoreAll()).single;
    expect(record.status, 'error');
    expect(record.serializedData, 'tag:saved');
    final restored = clientForTest(storage: storage);
    await restored.hydrate();
    restored.registerPersistOptions(tasks, policy);
    expect(restored.getQueryData<String>(tasks), 'saved');
    expect(restored.getQuery<String, Object>(tasks)!.state.hasError, isFalse);
  });

  testWidgets('a passive feed reader does not override an active reader',
      (tester) async {
    final client = clientForTest();
    var reads = 0;
    Widget reader(bool enabled) => HookBuilder(builder: (_) {
          useInfiniteQuery<int, Object, int>(
            queryKey: tasks,
            initialPageParam: 0,
            enabled: enabled,
            queryFn: (_) async =>
                enabled ? ++reads : fail('disabled reader fetched'),
            getNextPageParam: null,
          );
          return const SizedBox();
        });
    await tester.pumpWidget(
        scope(client, Column(children: [reader(true), reader(false)])));
    await tester.pumpAndSettle();
    expect(reads, 1);
    await client.invalidateQueries(queryKey: tasks);
    await tester.pumpAndSettle();
    expect(reads, 2);
    await tester.pumpWidget(scope(client, Column(children: [reader(false)])));
    await client.invalidateQueries(queryKey: tasks);
    await tester.pumpAndSettle();
    expect(reads, 2);
  });

  test(
      'overlapping invalidations leave the latest result in memory and storage',
      () async {
    final storage = InMemoryPersister();
    final client = clientForTest(storage: storage);
    client.registerPersistOptions(
        tasks, const PersistOptions<int>(serializer: JsonSerializer<int>()));
    final slow = Completer<int>();
    var calls = 0;
    final unsubscribe = client.subscribeToQuery<int, Object>(
      queryKey: tasks,
      fetchOnSubscribe: false,
      listener: (_) {},
      queryFn: (_) => ++calls == 1 ? slow.future : 2,
    );
    await Future.wait([client.invalidateQueries(), client.invalidateQueries()]);
    slow.complete(1);
    await Future<void>.delayed(Duration.zero);
    expect(client.getQueryData<int>(tasks), 2);
    expect((await storage.restoreAll()).single.serializedData, 2);
    unsubscribe();
  });

  test('a late failure cannot clear the replacement or its joiners', () async {
    final client = clientForTest();
    final slow = Completer<String>();
    final latest = Completer<String>();
    final query = client.queryCache.build<String, Object>(
      options: QueryOptions(queryKey: tasks, queryFn: (_) => slow.future),
    );
    final cancelled =
        expectLater(query.fetch(), throwsA(isA<QueryCancelledException>()));
    final refresh =
        query.fetch(forceRefetch: true, queryFn: (_) => latest.future);
    slow.completeError(StateError('superseded'));
    await cancelled;
    expect(query.state.hasError, isFalse);
    expect(client.fetchingCount(), 1);
    final joined = query.fetch(queryFn: (_) => fail('duplicate request'));
    latest.complete('new');
    expect(await Future.wait([refresh, joined]), ['new', 'new']);
    expect(client.fetchingCount(), 0);
  });

  test('callers sharing a failed read can choose different error policies',
      () async {
    final client = clientForTest();
    final failure = ArgumentError('bad response');
    final response = Completer<String>();
    final query = client.queryCache.build<String, Object>(
      options: QueryOptions(
          queryKey: tasks,
          initialData: 'saved',
          queryFn: (_) => response.future,
          throwOnError: true),
    );
    final strict =
        expectLater(query.fetch(forceRefetch: true), throwsA(same(failure)));
    final background = query.fetch(throwOnError: false);
    response.completeError(failure);
    await strict;
    expect(await background, 'saved');
    expect(query.state.error, same(failure));
  });

  testWidgets('cancelling interrupts retry backoff without another request',
      (tester) async {
    var attempts = 0;
    final client = clientForTest();
    final query = client.queryCache.build<int, Object>(
      options: QueryOptions(
          queryKey: tasks,
          retry: 3,
          retryDelay: (_, __) => const Duration(hours: 1),
          queryFn: (_) {
            attempts++;
            throw StateError('offline');
          }),
    );
    final cancelled =
        expectLater(query.fetch(), throwsA(isA<QueryCancelledException>()));
    await tester.pump();
    client.cancelQueries(queryKey: tasks);
    await tester.pump();
    await cancelled;
    expect(attempts, 1);
    expect(query.isFetching, isFalse);
  });

  test('structural sharing reuses an equal result unless explicitly disabled',
      () async {
    for (final share in [true, false]) {
      final client = clientForTest();
      final original = <int>[1, 2];
      final query = client.queryCache.build<List<int>, Object>(
        options: QueryOptions(
            queryKey: tasks,
            queryFn: (_) => [1, 2],
            initialData: original,
            structuralSharing: share),
      );
      final result = await query.fetch(forceRefetch: true);
      expect(identical(result, original), share);
      expect(identical(query.state.data, original), share);
    }
  });

  test('cache-only reads and offline mutations respect network policy',
      () async {
    final client = clientForTest(
        options: DefaultQueryOptions(networkMode: NetworkMode.always));
    Future<String> read() => client.fetchQuery<String, Object>(
        queryKey: tasks, queryFn: (_) => fail('unexpected network read'));
    await expectLater(read(), throwsStateError);
    client.setQueryData(tasks, 'saved');
    expect(await read(), 'saved');
    client.setOnline(false);
    final save = client.mutationCache.build<int, Object, int, void>(
      options: MutationOptions(
          networkMode: NetworkMode.offlineFirst,
          mutationFn: (_) => fail('unexpected network write')),
    );
    await expectLater(save.mutate(1), throwsStateError);
    expect(save.state.isError, isTrue);
    expect(client.isMutating(), isFalse);
  });

  testWidgets('offline reads resume only for interested active observers',
      (tester) async {
    final client = clientForTest()
      ..mount()
      ..setOnline(false);
    var calls = 0;
    QueryObserver<int, Object> observer(bool enabled) => QueryObserver(
          cache: client.queryCache,
          options: QueryOptions(
              queryKey: tasks,
              enabled: enabled,
              networkMode: NetworkMode.offlineFirst,
              queryFn: (_) => ++calls),
        );
    final active = observer(true);
    final passive = observer(false);
    await active.start();
    await passive.start();
    expect(active.currentResult!.isPaused, isTrue);
    expect(calls, 0);
    client.setOnline(true);
    await tester.pump();
    expect(passive.currentResult!.data, 1);
    expect(active.currentResult!.isPaused, isFalse);
    active.destroy();
    await client.invalidateQueries(queryKey: tasks);
    client.setOnline(false);
    client.setOnline(true);
    await tester.pump();
    expect(calls, 1);
    passive.destroy();
  });

  testWidgets('polling waits for focus and stops on disposal', (tester) async {
    final client = clientForTest()..setFocused(false);
    var calls = 0;
    final observer = QueryObserver<int, Object>(
      cache: client.queryCache,
      options: QueryOptions(
          queryKey: tasks,
          queryFn: (_) => ++calls,
          refetchInterval: const Duration(seconds: 2)),
    );
    await observer.start();
    await tester.pump(const Duration(seconds: 4));
    expect(calls, 1);
    client.setFocused(true);
    await tester.pump(const Duration(seconds: 2));
    expect(calls, 2);
    observer.destroy();
    await tester.pump(const Duration(seconds: 2));
    expect(calls, 2);
  });

  testWidgets(
      'feed participates in loading, cancellation, reconnect, inspector and eviction',
      (tester) async {
    final client = clientForTest()..mount();
    final page = Completer<int>();
    var reads = 0;
    final options = InfiniteQueryOptions<int, Object, int>(
      queryKey: ['tasks', 'feed'],
      initialPageParam: 1,
      staleTime: StaleTime.infinity,
      cacheTime: CacheTime.zero,
      queryFn: (ctx) async => ctx.pageParam == 1 ? ++reads : page.future,
      getNextPageParam: (_, __, ___, ____) => 2,
    );
    final feed = client.getInfiniteQuery(options);
    void watch(InfiniteQueryState<int, Object, int> _) {}
    feed.addObserver(watch);
    await feed.fetch();
    final pending = expectLater(
        feed.fetchNextPage(), throwsA(isA<QueryCancelledException>()));
    expect(client.fetchingCount(queryKey: tasks), 1);
    expect(feed.state.isFetchingNextPage, isTrue);
    client.cancelQueries(queryKey: tasks);
    page.complete(42);
    await pending;
    expect(feed.state.pages, [1]);
    expect(client.fetchingCount(), 0);
    await client.invalidateQueries(queryKey: tasks);
    expect(feed.state.pages, [2]);
    await client.invalidateQueries(queryKey: tasks, refetch: RefetchType.none);
    client.setOnline(false);
    client.setOnline(true);
    await tester.pump();
    expect(feed.state.pages, [3]);
    expect(QuerySnapshot.fromQuery(client.queryCache.queries.single).data, [3]);
    feed.removeObserver(watch);
    await tester.pump(Duration.zero);
    expect(client.queryCache.length, 0);
    expect(client.getInfiniteQuery(options), isNot(same(feed)));
  });

  test('bidirectional pagination keeps cursors aligned when trimming pages',
      () async {
    final feed = clientForTest().getInfiniteQuery<int, Object, int>(
      InfiniteQueryOptions(
        queryKey: tasks,
        initialPageParam: 1,
        maxPages: 2,
        queryFn: (ctx) async => ctx.pageParam as int,
        getNextPageParam: (last, _, __, ___) => last == 3 ? null : last + 1,
        getPreviousPageParam: (first, _, __, ___) =>
            first == 1 ? null : first - 1,
      ),
    );
    await feed.fetch();
    await feed.fetchNextPage();
    expect(await feed.fetchNextPage(), [2, 3]);
    expect(feed.state.pageParams, [2, 3]);
    expect(feed.state.hasNextPage, isFalse);
    expect(feed.state.hasPreviousPage, isTrue);
    expect(await feed.fetchPreviousPage(), [1, 2]);
    expect(feed.state.pageParams, [1, 2]);
    expect(feed.state.hasPreviousPage, isFalse);
    expect(feed.state.hasNextPage, isTrue);
  });

  test(
      'restoring multiple storage prefixes never falls back to a different account',
      () async {
    final storage = InMemoryPersister();
    PersistOptions<String> policy(String? prefix) => PersistOptions<String>(
        keyPrefix: prefix, serializer: const JsonSerializer<String>());
    for (final account in [null, 'a', 'b']) {
      final client = clientForTest(storage: storage);
      client.registerPersistOptions(tasks, policy(account));
      await client.persistQuery(tasks, account ?? 'public', DateTime.now());
    }
    for (final before in [true, false]) {
      for (final account in ['a', 'b', 'missing']) {
        final client = clientForTest(storage: storage);
        if (before) client.registerPersistOptions(tasks, policy(account));
        await client.hydrate();
        if (!before) client.registerPersistOptions(tasks, policy(account));
        expect(client.getQueryData<String>(tasks),
            account == 'missing' ? null : account);
      }
    }
  });

  test('legacy quoted keys migrate once and cannot return after unpersist',
      () async {
    const key = ['tasks', 'a","b'];
    const separate = ['tasks', 'a', 'b'];
    final storage = InMemoryPersister();
    final oldHash = 'account:${QueryKeyUtils.hashKey(separate)}';
    await storage.persistQuery(PersistedQuery(
      queryKey: key,
      queryHash: oldHash,
      serializedData: 'quoted',
      persistedAt: DateTime.now(),
      status: 'success',
    ));
    const policy = PersistOptions<String>(
        keyPrefix: 'account', serializer: JsonSerializer<String>());
    final client = clientForTest(storage: storage);
    await client.hydrate();
    client.registerPersistOptions(separate, policy);
    client.registerPersistOptions(key, policy);
    expect(client.getQueryData<String>(key), 'quoted');
    expect(client.getQueryData<String>(separate), isNull);
    expect(await storage.restoreQuery(oldHash), isNull);
    expect((await storage.restoreAll()).single.queryHash,
        policy.getEffectiveHash(QueryKeyUtils.hashKey(key)));
    await client.unpersistQuery(key);
    expect(await storage.restoreAll(), isEmpty);
  });

  testWidgets('switching clients releases the previous observer and its data',
      (tester) async {
    final a = clientForTest();
    final b = clientForTest();
    final slow = Completer<String>();
    late QueryResult<String, Object> result;
    Widget screen(QueryClient client) =>
        scope(client, HookBuilder(builder: (_) {
          result = useQuery<String, Object>(
              queryKey: tasks,
              keepPreviousData: true,
              queryFn: (_) => client == a ? 'A' : slow.future);
          return const SizedBox();
        }));
    await tester.pumpWidget(screen(a));
    await tester.pumpAndSettle();
    expect(result.data, 'A');
    await tester.pumpWidget(screen(b));
    expect(a.isMounted, isFalse);
    expect(b.isMounted, isTrue);
    expect(a.getQuery<String, Object>(tasks)!.observerCount, 0);
    expect(result.data, isNull);
    slow.complete('B');
    await tester.pumpAndSettle();
    expect(result.data, 'B');
  });

  testWidgets('parallel hooks resize and distinguish similar-looking keys',
      (tester) async {
    final client = clientForTest();
    late List<QueryResult> results;
    Widget screen(List<QueryKey> keys) =>
        scope(client, HookBuilder(builder: (_) {
          results = useQueries(queries: [
            for (final key in keys)
              QueryConfig<int, Object>(
                queryKey: key,
                queryFn: (_) => key.length,
              ),
          ]);
          return const SizedBox();
        }));
    await tester.pumpWidget(screen([
      ['a, b']
    ]));
    await tester.pumpAndSettle();
    expect(results.single.data, 1);
    await tester.pumpWidget(screen([
      ['a', 'b'],
      ['c']
    ]));
    await tester.pumpAndSettle();
    expect(results.map((r) => r.data), [2, 1]);
    await tester.pumpWidget(screen([]));
    expect(results, isEmpty);
    expect(client.queryCache.queries.every((q) => q.isInactive), isTrue);
  });

  testWidgets(
      'pending mutations remain counted by prefix until completion after unmount',
      (tester) async {
    final client = clientForTest();
    final pending = Completer<int>();
    late UseMutationResult<int, Object, int, void> save;
    late int count;
    Widget screen(bool editing) => scope(
        client,
        Column(children: [
          HookBuilder(builder: (_) {
            count = useIsMutating(mutationKey: ['save']);
            return const SizedBox();
          }),
          if (editing)
            HookBuilder(builder: (_) {
              save = useMutation<int, Object, int, void>(
                mutationKey: ['save', 1],
                mutationFn: (_) => pending.future,
              );
              return const SizedBox();
            }),
        ]));
    await tester.pumpWidget(screen(true));
    final result = save.mutate(1);
    await tester.pumpAndSettle();
    expect(count, 1);
    expect(client.isMutating(mutationKey: ['save', 2]), isFalse);
    await tester.pumpWidget(screen(false));
    expect(count, 1);
    pending.complete(1);
    await result;
    await tester.pumpAndSettle();
    expect(count, 0);
    expect(client.mutationCache.length, 0);
  });
}
