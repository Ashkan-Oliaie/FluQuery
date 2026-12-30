import 'dart:async';

import 'package:fluquery/fluquery.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';

const _profile = ['profile'];
const _policy = PersistOptions<String>(
    serializer: JsonSerializer<String>(), keyPrefix: 'account-a');

class _SlowDisk extends InMemoryPersister {
  final firstWrite = Completer<void>();
  final writing = Completer<void>();
  final reading = Completer<void>();
  final resumeRead = Completer<void>();

  @override
  Future<void> persistQuery(PersistedQuery query) async {
    if (!writing.isCompleted) {
      writing.complete();
      await firstWrite.future;
    }
    await super.persistQuery(query);
  }

  @override
  Future<List<PersistedQuery>> restoreAll() async {
    final records = await super.restoreAll();
    reading.complete();
    await resumeRead.future;
    return records;
  }
}

void main() {
  group('Persistence at a session boundary', () {
    late _SlowDisk disk;
    late QueryClient client;

    setUp(() {
      disk = _SlowDisk();
      client = QueryClient(persister: disk)
        ..registerPersistOptions(_profile, _policy);
    });
    tearDown(() async {
      if (!disk.firstWrite.isCompleted) disk.firstWrite.complete();
      if (!disk.resumeRead.isCompleted) disk.resumeRead.complete();
      await client.dispose();
    });

    Future<void> save(String value) =>
        client.persistQuery(_profile, value, DateTime.now());

    for (final all in [false, true]) {
      test('${all ? "clear" : "unpersist"} cannot be undone by an older write',
          () async {
        final old = save('account-a');
        await disk.writing.future;
        final deletion =
            all ? client.clearPersistence() : client.unpersistQuery(_profile);
        await Future<void>.delayed(Duration.zero);
        disk.firstWrite.complete();
        await Future.wait([old, deletion]);
        expect(
            await disk.restoreQuery(
                _policy.getEffectiveHash(QueryKeyUtils.hashKey(_profile))),
            isNull);
      });
    }

    test('the last snapshot wins even with out-of-order storage latency',
        () async {
      final old = save('old');
      await disk.writing.future;
      final recent = save('new');
      await Future<void>.delayed(Duration.zero);
      disk.firstWrite.complete();
      await Future.wait([old, recent]);
      final record = await disk.restoreQuery(
          _policy.getEffectiveHash(QueryKeyUtils.hashKey(_profile)));
      expect(record?.serializedData, 'new');
    });

    test('a new registration survives a clear waiting on a previous write',
        () async {
      final previous = save('old');
      await disk.writing.future;
      final clearing = client.clearPersistence();
      client.registerPersistOptions(_profile, _policy);
      final current = save('new');
      disk.firstWrite.complete();
      await Future.wait([previous, clearing, current]);
      final saved = await disk.restoreQuery(
          _policy.getEffectiveHash(QueryKeyUtils.hashKey(_profile)));
      expect(saved?.serializedData, 'new');
    });

    test('a slow write does not block an unrelated key', () async {
      final old = save('old');
      await disk.writing.future;
      const other = ['other'];
      client.registerPersistOptions(other, _policy);
      await client
          .persistQuery(other, 'other', null)
          .timeout(const Duration(seconds: 2));
      disk.firstWrite.complete();
      await old;
    });

    test('clearing a client discards a pending restore', () async {
      disk.firstWrite.complete();
      await save('old');
      final restoring = client.hydrate();
      await disk.reading.future;
      client.clear();
      final clearing = client.clearPersistence();
      disk.resumeRead.complete();
      await Future.wait([restoring, clearing]);
      expect(client.getQueryData<String>(_profile), isNull);
      client.registerPersistOptions(_profile, _policy);
      expect(client.getQueryData<String>(_profile), isNull);
    });

    test('closing a client waits for outstanding disk writes', () async {
      final write = save('ready');
      await disk.writing.future;
      var closed = false;
      final closing = client.dispose().then((_) => closed = true);
      await Future<void>.delayed(Duration.zero);
      expect(closed, isFalse);
      disk.firstWrite.complete();
      await write;
      await closing;
      expect(closed, isTrue);
    });
  });

  test('reset forgets a result but tracks the submission until it finishes',
      () async {
    final client = QueryClient();
    addTearDown(client.dispose);
    final result = Completer<int>();
    var calls = 0;
    final save = client.mutationCache.build<int, Object, int, void>(
        options: MutationOptions(
      mutationFn: (_) => result.future,
      onSettled: (_, __, ___, ____) => calls++,
    ));
    final future = save.mutate(1);
    save.reset();
    expect(save.state.isIdle, isTrue);
    expect(client.mutatingCount(), 1);
    result.complete(5);
    expect(await future, 5);
    expect(calls, 1);
    expect(client.mutatingCount(), 0);
    expect(save.state.isIdle, isTrue);
  });

  test('a stale success leaves the newer failure visible', () async {
    final client = QueryClient();
    addTearDown(client.dispose);
    final pending = Completer<int>();
    final save = client.mutationCache.build<int, Object, int, void>(
      options: MutationOptions(
        mutationFn: (value) async {
          if (value == 2) throw StateError('rejected');
          return pending.future;
        },
      ),
    );
    final first = save.mutate(1);
    await expectLater(save.mutate(2), throwsStateError);
    pending.complete(1);
    await first;
    expect(save.state.variables, 2);
    expect(save.state.isError, isTrue);
    expect(save.state.error, isA<StateError>());
    expect(client.mutatingCount(), 0);
  });

  test('a late mutation failure cannot replace the latest success', () async {
    final client = QueryClient();
    addTearDown(client.dispose);
    final first = Completer<int>();
    final second = Completer<int>();
    final settled = <int>[];
    final mutation = client.mutationCache.build<int, Object, int, int>(
        options: MutationOptions(
      mutationKey: const ['save'],
      mutationFn: (value) => value == 1 ? first.future : second.future,
      onMutate: (value) => value * 100,
      onSettled: (_, __, value, context) {
        expect(context, value * 100);
        settled.add(value);
      },
    ));
    final older = mutation.mutate(1);
    final newer = mutation.mutate(2);
    second.complete(22);
    expect(await newer, 22);
    final pending = client.mutatingCount(mutationKey: const ['save']);
    first.completeError(StateError('late failure'));
    await expectLater(older, throwsStateError);
    expect(settled, [2, 1]);
    expect(mutation.state.isSuccess, isTrue);
    expect(mutation.state.data, 22);
    expect(mutation.state.variables, 2);
    expect(pending, 1);
    expect(client.isMutating(), isFalse);
  });

  testWidgets('unmounted overlapping writes stay counted until both finish',
      (tester) async {
    final client = QueryClient();
    addTearDown(client.dispose);
    final pending = [Completer<int>(), Completer<int>()];
    late UseMutationResult<int, Object, int, void> action;
    await tester.pumpWidget(QueryClientProvider(
      client: client,
      showDevtools: false,
      manageConnectivity: false,
      manageFocus: false,
      child: HookBuilder(builder: (_) {
        action = useMutation<int, Object, int, void>(
            mutationKey: const ['save', 1],
            mutationFn: (i) => pending[i].future);
        return const SizedBox();
      }),
    ));
    final a = action.mutate(0);
    final b = action.mutate(1);
    expect(client.mutatingCount(mutationKey: const ['save']), 2);
    await tester.pumpWidget(const SizedBox());
    pending[1].complete(2);
    await b;
    await tester.pump();
    expect(client.mutatingCount(), 1);
    pending[0].complete(1);
    await a;
    await tester.pump();
    expect(client.mutationCache.length, 0);
  });

  test('a throwing success callback cannot roll back a confirmed write',
      () async {
    final client = QueryClient();
    addTearDown(client.dispose);
    var rolledBack = false;
    var settled = 0;
    final save = client.mutationCache.build<int, Object, int, void>(
      options: MutationOptions(
        mutationFn: (value) async => value,
        onSuccess: (_, __, ___) => throw StateError('UI callback'),
        onError: (_, __, ___) => rolledBack = true,
        onSettled: (_, __, ___, ____) => settled++,
      ),
    );
    await expectLater(save.mutate(42), throwsStateError);
    expect(rolledBack, isFalse);
    expect(save.state.isSuccess, isTrue);
    expect(settled, 1);
    expect(client.isMutating(), isFalse);
  });
}
