# FluQuery

[![pub package](https://img.shields.io/pub/v/fluquery.svg)](https://pub.dev/packages/fluquery)
[![CI](https://github.com/Ashkan-Oliaie/FluQuery/actions/workflows/ci.yml/badge.svg)](https://github.com/Ashkan-Oliaie/FluQuery/actions/workflows/ci.yml)

**FluQuery is a complete Flutter state management library with built-in server-state management and dependency injection (DI).**

[Quick start](#quick-start) · [Whole-app state](#whole-app-state) · [Shared queries](#shared-queries) · [Cache behavior and upgrades](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/doc/cache-behavior.md) · [BLoC, Provider, Riverpod and Signals comparison](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/doc/architecture.md) · [Examples](https://github.com/Ashkan-Oliaie/FluQuery/tree/main/example)

Try [Daybreak Coffee](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/example/lib/coffee.dart). Add two drinks, choose delivery and send the order. The mock café goes offline on the first attempt. Your cart, delivery choice and total stay in place so you can retry.

![A flat white and a cold brew total $8.50 in the cart. The failed order keeps both drinks and includes $3 delivery in the $11.50 retry total.](https://raw.githubusercontent.com/Ashkan-Oliaie/FluQuery/main/doc/daybreak.png)

| Concern | What FluQuery handles | What you supply |
| --- | --- | --- |
| App state | `StatefulService` shares the cart. `ComputedState` derives the total. | Cart commands and delivery rules |
| Server state | `QueryClient` caches the menu and shares in-flight requests. | A query key, loader and freshness policy |
| Dependency injection | `ServiceScope` creates and disposes services for the app or a route. | Dart interfaces and their implementations |

## Quick start

Use Flutter 3.32 or later. Add FluQuery to your app's `pubspec.yaml` and run `flutter pub get`.

```yaml
dependencies:
  fluquery: ^1.4.0
```

Import `package:fluquery/fluquery.dart`. For hooks, also add `flutter_hooks` and use a `HookWidget` or `HookBuilder`. The `ServiceSelector` and `QueryBuilder` widgets work without hooks.

To try the coffee shop, run these commands from a repository checkout. The app uses mock data and takes no payments.

```sh
cd example
flutter pub get
flutter run -d chrome -t lib/coffee.dart
```

## Whole-app state

### Share one cart across screens

Create a `QueryClient` once in the root widget's state and dispose it with that widget. Wrap the `MaterialApp` in a `ServiceScope` so every route inherits the same cart. If your app already has DI, pass its repositories into the [root widget](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/example/lib/coffee.dart). The scope borrows the repositories and owns the cart. The mock app turns off connectivity tracking and the debug overlay.

```dart
return QueryClientProvider(
  client: client,
  manageConnectivity: false,
  showDevtools: false,
  child: ServiceScope(
    configure: (services) => services
      ..bind<Menu>(widget.menu)
      ..bind<Orders>(widget.orders)
      ..register<Cart>((_) => Cart()),
    child: app,
  ),
);
```

### Load the menu and watch one quantity

The [menu screen](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/example/lib/examples/coffee/screens.dart) reads the `Menu` interface and treats the cached result as fresh for five minutes.

```dart
final menu = ServiceScope.of(context).read<Menu>();
final drinks = useQuery<List<Drink>, Object>(
  queryKey: const ['menu'],
  queryFn: (_) => menu.load(),
  staleTime: const StaleTime(Duration(minutes: 5)),
  retry: 0,
);
```

Each drink row watches its own quantity. Adding a flat white leaves the cold brew row alone.

```dart
final cart = useService<Cart>();
final quantity = cart.useSelect((items) => items[drink] ?? 0);
```

### Keep checkout independent

Give the checkout route its own `ServiceScope` with `configure: registerCheckout`. The [checkout service](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/example/lib/examples/coffee/services.dart) receives a read-only cart and an order interface. You can [test it with a fake](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/example/test/coffee_test.dart) without a widget tree or a backend.

```dart
void registerCheckout(ServiceContainer services) {
  services.register<Checkout>((ref) => Checkout(
        ref.getSync<Cart>().stateListenable,
        ref.read<Orders>(),
      ));
}
```

Go back before submitting and the next checkout starts with pickup. The cart survives. After an order succeeds, a listener clears the cart and returns to the menu.

The [whole-app guide](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/doc/whole-app-state.md) covers computed totals, one-time effects, storage, test overrides and upgrading from 1.3.4.

## Shared queries

A boarding pass and a departure alert both need the gate for flight FQ217. With the same query key they share one request. When the gate changes, one refresh updates both widgets.

![The boarding pass and departure alert show B12. FluQuery Devtools shows one gate query with two observers.](https://raw.githubusercontent.com/Ashkan-Oliaie/FluQuery/main/doc/shared-gate.png)

To try the [flight example](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/example/lib/quick_start.dart) from this repository, run these commands. The example simulates a 400 ms response locally.

```sh
cd example
flutter pub get
flutter run -d chrome -t lib/quick_start.dart
```

Create one `QueryClient` outside `build` and wrap the readers in `QueryClientProvider(client: client, child: ...)`. Each reader below subscribes independently.

```dart
final client = QueryClientProvider.of(context);
const key = ['gate', 'FQ217'];

Widget reader(String label) => QueryBuilder<String, Object>(
      queryKey: key,
      staleTime: const StaleTime(Duration(minutes: 5)),
      queryFn: (_) => desk.read(),
      builder: (_, result) => ListTile(
        title: Text(label),
        subtitle: Text(result.isRefetchError
            ? 'Refresh failed. Showing the last known gate.'
            : result.isFetching
                ? 'Checking the gate…'
                : 'Flight FQ217'),
        trailing: Text(result.data ?? (result.isError ? 'Error' : '…'),
            style: Theme.of(context).textTheme.headlineSmall),
      ),
    );
```

Place both readers in a column. Tap **Change gate** to switch the simulated response and invalidate the shared key.

```dart
reader('Boarding pass'),
reader('Departure alert'),
```

```dart
desk.gate = desk.gate == 'B12' ? 'C04' : 'B12';
client.invalidateQueries(queryKey: key);
```

Both readers keep B12 visible until C04 arrives. The debug inspector opens from the bug button. Look for one entry named `gate / FQ217` and an observer count of two. The [widget test](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/example/test/quick_start_test.dart) checks the request count and the intermediate frame.

## Which API fits?

| When you need to… | Use | Your app decides |
| --- | --- | --- |
| Give a feature a lifetime | `ServiceScope`, `StatefulService`, `bind` | Which services a route owns and which it inherits |
| Rebuild part of the UI | `ServiceSelector`, `service.useSelect`, `service.useWatch` | Which changes affect this widget |
| Derive a total or react to success | `ComputedState`, `service.useListener` | The inputs, equality and transition |
| Save a local preference | `PersistedService`, `StateStorage` | Where and how to store each account's data |
| Read a detail screen or prefetch before navigation | `QueryBuilder`, `useQuery`, `fetchQuery`, `prefetchQuery` | The key, loader and freshness window |
| Show related data | `useQueries`, `enabled`, `useQuerySelect` | Which requests depend on earlier results |
| Load a feed and edit individual rows | `useInfiniteQuery`, `InfiniteQuery.updateItems` | How to extract cursors and how many pages to keep |
| Save a change | `useMutation`, `useIsMutating` | Rollback, write ordering and keys to invalidate |
| Restore a cached read after restart | `PersistOptions`, `HiveCePersister`, `hydrate` | Storage scope, serialization and maximum age |
| Track work across screens | `useIsFetching`, `useIsMutating`, Devtools | Which key prefixes matter to this view |

## What happens when two orders save out of order?

Pack orders on two different pages while a third page loads. The second save succeeds. The first fails. Restoring the whole list would lose both the successful edit and the newly loaded page.

The [interactive order queue](https://github.com/Ashkan-Oliaie/FluQuery/tree/main/tool/comparison) runs the same actions in FluQuery, BLoC, Provider, Riverpod and Signals. Each column talks to a separate mock server. Choose **Run scenario**, then **Retry #1048**. Tap a column title to inspect its actual Dart implementation.

Run the demo from a repository checkout. [FVM](https://fvm.app/) reads the project's Flutter version from [`.fvmrc`](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/.fvmrc). If your Flutter installation already matches, skip the install step and omit the `fvm` prefix.

```sh
fvm install
cd tool/comparison
fvm flutter pub get
fvm flutter run -d chrome
```

See the [side-by-side comparison](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/tool/comparison/README.md#how-the-five-implementations-differ) for which steps each library handles and what remains in application code. The comparison dependencies are isolated from the FluQuery package.

## Where it fits

FluQuery can be the only state management package in your app. Use queries for server data, services for shared decisions and drafts, and Flutter for focus, navigation and animations. You can also adopt the cache on its own in an app that already has controllers and dependency injection. Give each resource a single owner.

For a concrete decision, see [the same two-reader test in five libraries](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/tool/comparison/test/shared_gate_test.dart) and the [architecture guide](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/doc/architecture.md). Durable offline writes and conflict resolution remain application responsibilities.

## Contributing

From the repository root, run the checks with the pinned SDK.

```sh
fvm install
fvm flutter pub get
fvm dart analyze --fatal-infos lib test example/lib example/test
fvm flutter test
fvm dart tool/check_release.dart
cd example
fvm flutter test
```

[CI](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/.github/workflows/ci.yml) tests the package on Flutter 3.32 and the latest stable release. The comparison and publication checks use the FVM pin. CI also covers Chrome, JavaScript and WebAssembly.

[Changelog](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/CHANGELOG.md) · [License](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/LICENSE)
