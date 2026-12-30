# FluQuery examples

Use Flutter 3.32 or later. The commands below assume a fresh terminal in the repository root. To match the checked-in lockfile, run `fvm install` there and prefix the Flutter and Dart commands with `fvm`.

## Try one shared request

```sh
cd example
flutter pub get
flutter run -d chrome -t lib/quick_start.dart
```

[The gate demo](lib/quick_start.dart) uses local data. Tap **Change gate** and watch both readers retain the previous gate until the refresh completes. The debug inspector shows a single cache entry. [The test](test/quick_start_test.dart) checks that each change makes exactly one new request.

## Explore the gallery

The default entry point uses a local [Dart REST server](../backend/README.md) for several demos. Start it in the first terminal.

```sh
cd backend
dart pub get
dart run bin/server.dart
```

In a second terminal, launch the app.

```sh
cd example
flutter pub get
flutter run -d chrome
```

The client defaults to `http://localhost:8080`. Check `/health` if requests fail. To use an Android emulator, set `ApiConfig.setBaseUrl('http://10.0.2.2:8080')` before the app starts. For a physical device, use an address it can reach.

| Scenario | Starting point |
| --- | --- |
| Loading, errors and freshness | [Basic query](lib/examples/basic_query/basic_query_example.dart) |
| Saving data | [Mutation](lib/examples/mutation/mutation_example.dart) |
| Loading another page | [Infinite query](lib/examples/infinite_query/infinite_query_example.dart) |
| Waiting on a prerequisite | [Dependent queries](lib/examples/dependent_queries/dependent_queries_example.dart) |
| Refreshing on a timer | [Polling](lib/examples/polling/polling_example.dart) |
| Keeping a previous value for rollback | [Optimistic update](lib/examples/optimistic_update/optimistic_update_example.dart) |
| Controlling overlapping responses | [Race conditions](lib/examples/race_condition/race_condition_example.dart) |
| Restoring saved reads | [Persistence](lib/examples/persistence/persistence_example.dart) |
| Managing local state | [Task services](lib/examples/task_manager/task_service.dart) |

## Run the checks

```sh
cd example
flutter pub get
flutter test
flutter build web
flutter build web --wasm
```

The gallery smoke test supplies a local configuration, in-memory persistence and system fonts. Neither widget test requires the REST server. For the same shared-read scenario across five libraries, see the [architecture guide](../doc/architecture.md).
