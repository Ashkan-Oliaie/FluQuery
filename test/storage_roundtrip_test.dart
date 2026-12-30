import 'dart:io';

import 'package:fluquery/fluquery.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Preferences implements SharedPrefsAdapter {
  final values = <String, String>{};
  @override
  String? getString(String key) => values[key];

  @override
  Future<bool> remove(String key) async => values.remove(key) != null;

  @override
  Future<bool> setString(String key, String value) async {
    values[key] = value;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final hive in [true, false]) {
    test(
        '${hive ? "Hive CE" : "SharedPrefs"} restores only the matching account after restart',
        () async {
      final prefs = _Preferences();
      final name = 'fluquery_test_${DateTime.now().microsecondsSinceEpoch}';
      Directory? dir;
      if (hive && !kIsWeb) {
        final folder = dir = await Directory.systemTemp.createTemp('fluquery');
        const channel = MethodChannel('plugins.flutter.io/path_provider');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (_) async => folder.path);
        addTearDown(() async {
          messenger.setMockMethodCallHandler(channel, null);
          await folder.delete(recursive: true);
        });
      }
      const key = [
        'cart',
        {'currency': 'GBP'}
      ];
      Future<void> session(
          String account, Future<void> Function(QueryClient) run) async {
        final Persister storage = hive
            ? HiveCePersister(boxName: name, path: dir?.path)
            : SharedPrefsPersister(getPrefs: () async => prefs);
        await storage.init();
        final client = QueryClient(persister: storage);
        try {
          await client.hydrate();
          client.registerPersistOptions<String>(
              key,
              PersistOptions(
                keyPrefix: account,
                serializer: const JsonSerializer<String>(),
              ));
          await run(client);
        } finally {
          await client.dispose();
          await storage.close();
        }
      }

      await session(
          'a', (client) => client.persistQuery(key, 'first', DateTime.now()));
      await session('b', (client) async {
        expect(client.getQueryData<String>(key), isNull);
        await client.persistQuery(key, 'second', DateTime.now());
      });
      await session('a', (client) async {
        expect(client.getQueryData<String>(key), 'first');
        await client.unpersistQuery(key);
      });
      await session('a', (client) async {
        expect(client.getQueryData<String>(key), isNull);
      });
      await session('b', (client) async {
        expect(client.getQueryData<String>(key), 'second');
        await client.clearPersistence();
      });
      await session('b', (client) async {
        expect(client.getQueryData<String>(key), isNull);
      });
    });
  }
}
