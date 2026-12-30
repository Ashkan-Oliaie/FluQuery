import 'dart:async';

import 'package:fluquery/fluquery.dart';
import 'package:flutter_test/flutter_test.dart';

abstract interface class _Catalog {
  String get label;
}

class _LocalCatalog implements _Catalog {
  _LocalCatalog(this.label);
  @override
  final String label;
}

class _Feature extends Service {
  _Feature(this.catalog);
  final _Catalog catalog;
}

class _Loader extends Service {
  _Loader(this.setup);
  final Future<void> Function(ServiceRef ref) setup;
  int calls = 0;
  int disposals = 0;

  @override
  Future<void> onInit() async {
    calls++;
    await setup(ref);
  }

  @override
  Future<void> onDispose() async {
    disposals++;
  }
}

class _Store implements StateStorage<int> {
  final restore = Completer<int?>();
  final saves = <int>[];
  final first = Completer<void>();
  bool fail = false;
  @override
  Future<int?> read() => restore.future;
  @override
  Future<void> write(int value) async {
    saves.add(value);
    if (saves.length == 1) await first.future;
    if (fail) throw StateError('disk full');
  }
}

class _Preferences extends PersistedService<int> {
  _Preferences(StateStorage<int> store) : super(0, storage: store);
}

void main() {
  late QueryClient client;
  setUp(() => client = QueryClient());
  tearDown(() => client.dispose());

  test(
      'bind an interface and override it for a subtree without altering the root',
      () async {
    final remote = _LocalCatalog('remote');
    final fake = _LocalCatalog('fake');
    await client.initServices((s) => s
      ..bind<_Catalog>(remote)
      ..bind<_Catalog>(fake, name: 'preview')
      ..register<_Feature>((ref) => _Feature(ref.read<_Catalog>()))
      ..registerFactory<_Feature>((ref) => _Feature(ref.read<_Catalog>())));
    final root = client.services!;
    final child = root.createScope()..bind<_Catalog>(fake);
    await child.initialize();
    // A parent's singleton must not capture the first child's fake.
    expect(child.getSync<_Feature>().catalog, same(remote));
    expect(child.create<_Feature>().catalog, same(fake));
    expect(child.read<_Catalog>(name: 'preview'), same(fake));
    child.register<_Feature>((ref) => _Feature(ref.read<_Catalog>()));
    final override = child.getSync<_Feature>();
    expect(override.catalog, same(fake));
    await child.disposeAll();
    expect(override.isDisposed, isTrue);
    expect(root.getSync<_Feature>().isDisposed, isFalse);
    expect(root.read<_Catalog>(), same(remote));
    expect(() => root.read<_Catalog>(name: 'unknown'),
        throwsA(isA<ServiceNotFoundException>()));
  });

  test('eager named services await lazy prerequisites inside onInit', () async {
    final gate = Completer<void>();
    final dependency = _Loader((_) => gate.future);
    var ready = false;
    final startup = client.initServices((s) => s
      ..registerNamed<_Loader>(
          'screen',
          (_) => _Loader((ref) async {
                final service = await ref.get<_Loader>();
                ready = service.isInitialized;
              }),
          lazy: false)
      ..register<_Loader>((_) => dependency));
    await Future<void>.delayed(Duration.zero);
    expect(dependency.calls, 1);
    expect(ready, isFalse);
    gate.complete();
    await startup;
    expect(ready, isTrue);
    expect(client.getService<_Loader>(name: 'screen').isInitialized, isTrue);
  });

  test('a child and parent share a single in-flight initializer', () async {
    final gate = Completer<void>();
    final loader = _Loader((_) => gate.future);
    await client.initServices((s) => s.register<_Loader>((_) => loader));
    final child = client.services!.createScope();
    final a = child.get<_Loader>();
    final b = client.getServiceAsync<_Loader>();
    expect(loader.calls, 1);
    gate.complete();
    expect(await a, same(await b));
    await child.disposeAll();
    expect(loader.disposals, 0);
  });

  test('a factory can depend on a singleton but cannot construct itself',
      () async {
    await client.initServices((s) => s
      ..register<_Feature>((_) => _Feature(_LocalCatalog('live')))
      ..registerFactory<_Feature>(
          (ref) => _Feature(ref.getSync<_Feature>().catalog))
      ..registerFactory<_Feature>((ref) => ref.create<_Feature>(name: 'loop'),
          name: 'loop'));
    final services = client.services!;
    final feature = services.create<_Feature>();
    expect(feature.catalog.label, 'live');
    await feature.dispose();
    expect(() => services.create<_Feature>(name: 'loop'),
        throwsA(isA<CircularDependencyException>()));
  });

  test('parallel async cycles fail predictably without blocking disposal',
      () async {
    final start = Completer<void>();
    await client.initServices((s) {
      for (final id in ['first', 'second']) {
        s.registerNamed<_Loader>(
            id,
            (_) => _Loader((ref) async {
                  await start.future;
                  await ref.get<_Loader>(
                      name: id == 'first' ? 'second' : 'first');
                }));
      }
    });
    final results = Future.wait([
      for (final id in ['first', 'second'])
        expectLater(client.getServiceAsync<_Loader>(name: id),
            throwsA(isA<CircularDependencyException>())),
    ]);
    start.complete();
    await results.timeout(const Duration(seconds: 2));
  });

  test('one failing initializer has one error path and can be retried',
      () async {
    var calls = 0;
    await client
        .initServices((s) => s.register<_Loader>((_) => _Loader((_) async {
              if (calls++ == 0) throw StateError('retry');
            })));
    await expectLater(client.getServiceAsync<_Loader>(), throwsStateError);
    expect((await client.getServiceAsync<_Loader>()).calls, 2);
  });

  test('scope failure disposes partial setup and keeps an existing container',
      () async {
    final previous = _Loader((_) async {});
    await client
        .initServices((s) => s.register<_Loader>((_) => previous, lazy: false));
    final failed = _Loader((_) async => throw StateError('boot'));
    await expectLater(
        client.initServices(
            (s) => s.register<_Loader>((_) => failed, lazy: false)),
        throwsStateError);
    expect(failed.disposals, 1);
    expect(client.getService<_Loader>(), same(previous));
    expect(previous.isDisposed, isFalse);
  });

  test('overlapping failed replacements leave the last working scope intact',
      () async {
    final root = _Loader((_) async {});
    await client
        .initServices((s) => s.register<_Loader>((_) => root, lazy: false));
    final first = Completer<void>();
    final second = Completer<void>();
    Future<void> replace(Completer<void> gate) => client.initServices((s) {
          s.register<_Loader>(
              (_) => _Loader((_) async {
                    await gate.future;
                    throw StateError('failed startup');
                  }),
              lazy: false);
        });
    final a = expectLater(replace(first), throwsStateError);
    final b = expectLater(replace(second), throwsStateError);
    first.complete();
    await a;
    second.complete();
    await b;
    expect(client.getService<_Loader>(), same(root));
    expect(root.isDisposed, isFalse);
  });

  test('client disposal retires a restored scope when its replacement fails',
      () async {
    final root = _Loader((_) async {});
    await client
        .initServices((s) => s.register<_Loader>((_) => root, lazy: false));
    final gate = Completer<void>();
    final replacement = _Loader((_) => gate.future);
    final startup = expectLater(
        client.initServices(
            (s) => s.register<_Loader>((_) => replacement, lazy: false)),
        throwsStateError);
    final closed = client.dispose();
    gate.completeError(StateError('offline'));
    await Future.wait([startup, closed]);
    expect(root.disposals, 1);
    expect(replacement.disposals, 1);
    expect(client.services, isNull);
    await expectLater(client.initServices((_) {}), throwsStateError);
    await client.dispose();
    expect(root.disposals, 1);
  });

  test(
      'a listener can normalize the restored preference without losing the edit',
      () async {
    final store = _Store()
      ..restore.complete(15)
      ..first.complete();
    final prefs = _Preferences(store);
    prefs.stateListenable.addListener(() {
      if (prefs.state > 10) prefs.state = 10;
    });
    await prefs.initialize();
    await prefs.flush();
    expect(prefs.state, 10);
    expect(store.saves, [10]);
    await prefs.dispose();
  });

  test(
      'restore skips echo writes, serializes snapshots and coalesces pending edits',
      () async {
    final store = _Store()..restore.complete(3);
    await client.initServices((s) =>
        s.register<_Preferences>((_) => _Preferences(store), lazy: false));
    final prefs = client.getService<_Preferences>();
    expect(prefs.state, 3);
    expect(store.saves, isEmpty);
    prefs.state = 5;
    await Future<void>.delayed(Duration.zero);
    prefs.state = 6;
    prefs.state = 7;
    expect(store.saves, [5]);
    store.first.complete();
    await prefs.flush();
    expect(store.saves, [5, 7]);
  });

  test('a user edit during restoration wins and disposal waits for writes',
      () async {
    final store = _Store();
    await client.initServices(
        (s) => s.register<_Preferences>((_) => _Preferences(store)));
    final prefs = client.getService<_Preferences>();
    prefs.state = 9;
    store.restore.complete(2);
    await client.getServiceAsync<_Preferences>();
    expect(prefs.state, 9);
    final done = client.services!.dispose<_Preferences>();
    await Future<void>.delayed(Duration.zero);
    expect(prefs.isDisposed, isFalse);
    store.first.complete();
    await done;
    expect(prefs.isDisposed, isTrue);
    expect(store.saves, [9]);
  });

  test('flush during startup waits for edits made before restore completes',
      () async {
    final store = _Store();
    final prefs = _Preferences(store);
    final ready = prefs.initialize();
    prefs.state = 8;
    var flushed = false;
    final saved = prefs.flush().then((_) => flushed = true);
    await Future<void>.delayed(Duration.zero);
    expect(flushed, isFalse);
    store.restore.complete(3);
    await ready;
    expect(flushed, isFalse);
    store.first.complete();
    await saved;
    expect(store.saves, [8]);
    await prefs.dispose();
  });

  test('failed writes surface through flush and a newer success recovers',
      () async {
    final store = _Store()
      ..restore.complete(null)
      ..first.complete()
      ..fail = true;
    final prefs = _Preferences(store);
    await prefs.initialize();
    prefs.state = 4;
    await expectLater(prefs.flush(), throwsStateError);
    store.fail = false;
    prefs.state = 5;
    await prefs.flush();
    await prefs.dispose();
    expect(store.saves, [4, 5]);
  });
}
