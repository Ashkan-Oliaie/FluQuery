# FluQuery

[![pub package](https://img.shields.io/pub/v/fluquery.svg)](https://pub.dev/packages/fluquery)
[![CI](https://github.com/Ashkan-Oliaie/FluQuery/actions/workflows/ci.yml/badge.svg)](https://github.com/Ashkan-Oliaie/FluQuery/actions/workflows/ci.yml)

A boarding pass and a departure alert both need the gate for flight FQ217. How many requests should that take?

**One to load the gate. One more when it changes.** FluQuery lets Flutter widgets and Dart callers share server data by key. It handles freshness, in-flight requests, retries and invalidation. Your app chooses what to fetch and when to invalidate it.

[Quick start](#quick-start) · [Cache behavior and upgrades](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/doc/cache-behavior.md) · [BLoC, Provider, Riverpod and Signals comparison](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/doc/architecture.md) · [Examples](https://github.com/Ashkan-Oliaie/FluQuery/tree/main/example)

![The boarding pass and departure alert show B12. FluQuery Devtools shows one gate query with two observers.](https://raw.githubusercontent.com/Ashkan-Oliaie/FluQuery/main/doc/shared-gate.png)

## Quick start

Use Flutter 3.32 or later. Add the package to your app's `pubspec.yaml` and run `flutter pub get`.

```yaml
dependencies:
  fluquery: ^1.3.4
```

To try the [complete example](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/example/lib/quick_start.dart) from this repository, run these commands. The example simulates a 400 ms response locally.

```sh
cd example
flutter pub get
flutter run -d chrome -t lib/quick_start.dart
```

Create one `QueryClient` outside `build` and wrap the readers in `QueryClientProvider(client: client, child: ...)`. Import `package:fluquery/fluquery.dart`. Each reader below subscribes independently.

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
| Read a detail screen or prefetch before navigation | `QueryBuilder`, `useQuery`, `fetchQuery`, `prefetchQuery` | The key, loader and freshness window |
| Show related data | `useQueries`, `enabled`, `useQuerySelect` | Which requests depend on earlier results |
| Load a feed | `useInfiniteQuery` | How to extract cursors and how many pages to keep |
| Save a change | `useMutation`, `useIsMutating` | Rollback, write ordering and keys to invalidate |
| Restore a cached read after restart | `PersistOptions`, `HiveCePersister`, `hydrate` | Storage scope, serialization and maximum age |
| Track work across screens | `useIsFetching`, `useIsMutating`, Devtools | Which key prefixes matter to this view |

Hooks require a `HookWidget` or `HookBuilder` from `flutter_hooks`. Add it as a direct dependency if you import it. Widgets using `QueryBuilder` need no hook setup.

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

Use FluQuery when several screens repeat the same cache, refresh and invalidation rules. Keep drafts, focus and navigation with the UI. A Cubit, notifier or signal can own a workflow while FluQuery owns its server reads. If an existing Riverpod provider or repository already handles those reads well, keep that owner.

For a concrete decision, see [the same two-reader test in five libraries](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/tool/comparison/test/shared_gate_test.dart) and the [architecture guide](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/doc/architecture.md). FluQuery 1.3.4 restores saved reads. Durable offline writes and conflict resolution remain application responsibilities.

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
