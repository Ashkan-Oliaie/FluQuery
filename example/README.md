# FluQuery examples

Start with **Daybreak Coffee** to see how FluQuery manages app state, server data and dependency injection in one Flutter app. The coffee shop and flight examples use local mock data and run without a backend.

The library and widget tests support Flutter 3.32 or later. Use the pinned Flutter SDK for the native example projects. Run `fvm install` in the repository root and prefix the Flutter and Dart commands below with `fvm` to match the SDK and lockfile. The Android build uses Java 17 and Android SDK 36.

## Run an entire app with FluQuery

```sh
cd example
flutter pub get
flutter run -d chrome -t lib/coffee.dart
```

[Daybreak Coffee](lib/coffee.dart) has a mock menu, a shared cart and a checkout with its own lifetime. Add a drink, choose delivery and go back. Reopen the checkout to see the same cart with a fresh pickup choice. Send the order, observe the simulated outage and retry. The cart clears after acceptance.

Start with the [Dart contracts](lib/examples/coffee/menu.dart), [services](lib/examples/coffee/services.dart), [widgets](lib/examples/coffee/screens.dart) and [tests](test/coffee_test.dart). The [whole-app guide](../doc/whole-app-state.md) explains why each piece lives there.

## Try one shared request

```sh
cd example
flutter pub get
flutter run -d chrome -t lib/quick_start.dart
```

[The gate demo](lib/quick_start.dart) uses local data. Tap **Change gate** and watch both readers retain the previous gate until the refresh completes. The debug inspector shows a single cache entry. [The test](test/quick_start_test.dart) checks that each change makes exactly one new request.

## Explore the gallery

The gallery opens with Daybreak Coffee. The task manager demonstrates local state and the services example covers dependency injection. Several server-state examples use a local [Dart REST server](../backend/README.md). Start the server in the first terminal.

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
| Complete app with a shared cart and scoped checkout | [Daybreak Coffee](lib/coffee.dart) |
| Selecting and filtering local state | [Task manager](lib/examples/task_manager/task_manager_example.dart) |
| Injecting and sharing dependencies | [Services](lib/examples/services/services_example.dart) |
| Loading, errors and freshness | [Basic query](lib/examples/basic_query/basic_query_example.dart) |
| Saving data | [Mutation](lib/examples/mutation/mutation_example.dart) |
| Loading another page | [Infinite query](lib/examples/infinite_query/infinite_query_example.dart) |
| Waiting on a prerequisite | [Dependent queries](lib/examples/dependent_queries/dependent_queries_example.dart) |
| Refreshing on a timer | [Polling](lib/examples/polling/polling_example.dart) |
| Keeping a previous value for rollback | [Optimistic update](lib/examples/optimistic_update/optimistic_update_example.dart) |
| Controlling overlapping responses | [Race conditions](lib/examples/race_condition/race_condition_example.dart) |
| Restoring saved reads | [Persistence](lib/examples/persistence/persistence_example.dart) |

## Run the checks

```sh
cd example
flutter pub get
flutter test
flutter build web
flutter build web --wasm
```

The gallery smoke test supplies a local configuration, in-memory persistence and system fonts. The tests run without the REST server. For the same shared-read scenario across five libraries, see the [architecture guide](../doc/architecture.md).
