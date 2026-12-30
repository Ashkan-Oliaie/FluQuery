# Cache behavior in FluQuery 1.4.0

## Give a result one identity

Keep a stable `QueryClient` above the routes sharing data. Create it outside `build`, unmount its provider when leaving that scope and call `await client.dispose()` when its owner is done. The provider mounts the client and manages focus and connectivity. The caller owns disposal.

Use immutable JSON-compatible key segments. Include every input that changes the response, including the account, filters, sort order and locale when relevant. Keep the same result type, error type and loader semantics for a given key.

```dart
final key = ['tasks', accountId, {'project': projectId, 'done': false}];
final tasks = useQuery<List<Task>, Object>(
  queryKey: key,
  queryFn: (request) => api.tasks(accountId, projectId, done: false),
  staleTime: const StaleTime(Duration(minutes: 5)),
  cacheTime: const CacheTime(Duration(minutes: 15)),
);
```

Map order does not affect identity. List order does. A string containing punctuation remains a single segment. Avoid mutable model instances as keys. For a paginated feed include the filters in the key and pass the cursor through `context.pageParam`.

## Choose when to read

| Option | Default | Behavior |
| --- | --- | --- |
| `staleTime` | Zero | A successful result is immediately eligible for a later refresh. A longer duration lets subsequent readers reuse it. Expiry alone starts no request. |
| `cacheTime` | Five minutes | Once the last observer leaves, start a removal timer. A new observer cancels it. |
| `enabled` | True | Disabled observers can see cached updates. They do not request automatic reads. |
| `refetchOnMount`, `refetchOnWindowFocus`, `refetchOnReconnect` | True | Permit stale reads on those events. An enabled observer with no data still makes its initial request. |
| `refetchInterval` | Off | Poll while observed. Polling skips an in-flight request and pauses in the background unless `refetchIntervalInBackground` is true. |
| `retry` | Three retries for queries, zero for mutations | Set zero to fail on the first attempt. Use `retryDelay` for a custom schedule. |
| `structuralSharing` | True | Reuse the previous top-level value when the runtime types match and the complete results are deeply equal. Partial tree merging is outside this behavior. |
| `throwOnError` | False | A low-level read can return the previous value after a failure. Set true to rethrow. Automatic widget reads expose failures through the result. |

Set defaults with `QueryClientConfig(defaultOptions: DefaultQueryOptions(...))`. Explicit per-query options take precedence. When observers share a key, enabled observers contribute the shortest freshness window and highest retry count. Any enabled observer can request a focus or reconnect refresh. The longest retention window includes disabled observers. Use consistent network and serialization policies for the same key.

### Network modes

These names have specific meanings in FluQuery. Check them when porting code from another query library.

| Mode | Reads | Mutations |
| --- | --- | --- |
| `NetworkMode.online` | Attempt the loader even if connectivity reports offline. This is the default. | Attempt the write. |
| `NetworkMode.offlineFirst` | While offline, return cached data and pause a needed refresh. On reconnect, active eligible observers can resume. | Fail with `StateError` if already offline. |
| `NetworkMode.always` | Always use the cache. Skip the loader even while online. | Reject the write with `StateError`. |

With `manageConnectivity: false`, update the client yourself with `setOnline`. A network interface becoming available does not guarantee that the API can be reached. A paused read is different from an HTTP error. Write attempts blocked by policy never enter a durable queue.

## Distinguish an initial error from a failed refresh

Read `result.hasData` before replacing content with an error screen. With cached data, a failed refresh keeps the value and sets `isRefetchError`. Offer a retry and show `dataUpdatedAt` if age matters. With no data, handle `isPaused`, `isError` and the first loading state separately.

- `fetchQuery<T, Object>` throws the original loader error after retries. A cache-only miss throws `StateError`.
- `prefetchQuery` is best effort and absorbs failures.
- `result.refetch()` forces a read. It throws when no value is available. With cached data it returns that value on failure unless `throwOnError` is enabled.
- `useQuerySelect` transforms a reader's result. The cache keeps the original data. `placeholderData` supplies a temporary display value. `keepPreviousData` can retain a previous key's result during a transition within one client. Avoid it across identity boundaries.

## Invalidate or cancel

```dart
// Refresh active task lists for this account.
await client.invalidateQueries(queryKey: ['tasks', accountId]);

// Mark matching data stale without starting a read.
await client.invalidateQueries(
  queryKey: ['tasks', accountId],
  refetch: RefetchType.none,
);
```

Filters match whole key segments by prefix. The default `RefetchType.active` refreshes observed, enabled queries with a loader. `RefetchType.all` includes eligible inactive queries. An ordinary concurrent fetch shares the current request. A forced refresh supersedes it. Catch `QueryCancelledException` if a direct request can be cancelled by other work.

Before a local edit, call `client.cancelQueries(queryKey: key)` and then `client.setQueryData(key, updated)`. The cache ignores a cancelled response even if the loader finishes later. To abort actual I/O, connect `context.signal?.addListener` to the transport's cancellation method and remove that listener in a `finally` block.

### Pagination

`useInfiniteQuery` and `getInfiniteQuery` use the same client lifecycle as ordinary queries. Use `getNextPageParam` and optionally `getPreviousPageParam` to return a cursor or null at the boundary. Repeated calls during a page request share the pending work. Wait for it to finish before requesting the opposite direction. `maxPages` trims pages and cursor history together. A full refetch rebuilds from the initial page. Check `pages` and `error` together when a later page fails. Prefix filters also match feeds. Disk hydration in this release covers ordinary queries.

For an edit inside loaded pages, call `feed.updateItems<T>(items: ..., replace: ..., where: ..., update: ...)` on the result of `client.getInfiniteQuery`. Use pure callbacks that return new rows and preserve page metadata. The method returns the number of replacements and sends one notification if anything changed. Unchanged pages keep their identity. The operation preserves freshness, pending requests and existing page errors. Appends and prepends merge into the current pages. A full refetch replaces them. See the [order rollback](../tool/comparison/README.md#where-fluquery-helps-and-what-it-costs).

## Save changes safely

The [optimistic task example](../example/lib/examples/optimistic_update/widgets/optimistic_todos_list.dart) and [its regression test](../example/test/optimistic_update_test.dart) show how to avoid losing a second edit.

1. Use `mutationKey: ['toggle', todo.id]` to show pending state per row. Keys filter work. They do not serialize writes.
2. In `onMutate`, cancel older reads, patch the cached list and return the previous row as context.
3. In `onSuccess`, replace the row with the server response. In `onError`, restore only that row in the latest list.
4. Decide when to invalidate related lists or summaries. Prevent a full refresh from replacing edits that are still pending.

Both `mutate` and `mutateAsync` return futures that can fail. Handle errors at the call site or use `.ignore()` when callbacks already handle them. Automatic retries of writes require an API that tolerates repeated requests.

When calls overlap, the mutation state reflects the latest submission. Each call still resolves its own future and runs its own callbacks. Use `pendingCount` on a mutation or `useIsMutating` across keys to count all pending work. Calling `reset()` clears the displayed result without cancelling the requests. If `onSuccess` throws, the caller receives the exception and `onSettled` still runs. FluQuery keeps the successful result and skips `onError` to avoid rolling back a confirmed save.

## Restore a saved read

```dart
final storage = HiveCePersister();
await storage.init();
final client = QueryClient(persister: storage);
await client.hydrate();
```

Initialize Flutter bindings before starting plugin-backed storage. Register the same policy each time you use a key. In a hook, pass `persist` to `useQuery`. For imperative calls use `client.registerPersistOptions(key, policy)` before reading the restored value.

```dart
final policy = PersistOptions<String>(
  keyPrefix: accountId,
  serializer: const JsonSerializer<String>(),
  maxAge: const Duration(days: 1),
);
```

The first registration determines the serializer and storage prefix for that key in a client. A prefix scopes disk storage only. Put the account ID in memory keys too, or give each session its own client. Scoped records wait for a matching registration. Use a custom `QueryDataSerializer` for domain objects. A schema mismatch discards incompatible data and an enabled reader can fetch again.

A successful fetch saves its data in the background. Direct `setQueryData` edits stay in memory unless you explicitly call `persistQuery`. With `persistErrors: true`, a refresh failure can store the existing data with an error status. Exceptions are never serialized. On restart the saved value is available without reviving the failure.

`client.clear()` removes in-memory entries and discards staged or pending restoration. It leaves saved data on disk. `await client.unpersistQuery(key)` removes a saved entry using the registered prefix. `await client.clearPersistence()` clears the entire configured store, including other prefixes and registrations.

One client orders saves and deletions for each storage key. Clearing the store waits for earlier saves. On sign-out, stop readers and writes for that session and await deletion if required. Call `await client.dispose()` before `await storage.close()` so pending writes can finish. Use a separate client per session. Cache storage is best effort, so keep critical writes in an application-owned durable store.

## Optional services

You can manage local state with a [widget scope](whole-app-state.md) or configure services on a client before starting the app.

```dart
class Filters extends StatefulService<bool> {
  Filters() : super(false);
  void toggle() => state = !state;
}
```

Register the service once and await initialization before a synchronous reader needs it.

```dart
await client.initServices((services) {
  services.register<Filters>((ref) => Filters());
});
final filters = await client.getServiceAsync<Filters>();
```

In a hook widget use `useService<Filters>().useWatch()` to watch the flag and `useService<Filters>().toggle()` to change it. A factory produces a fresh instance per call. Inject its dependencies during construction or initialize it explicitly. See [the task manager](../example/lib/examples/task_manager/task_service.dart).

## Upgrading from 1.3.4

Existing query calls still work. The [service migration notes](whole-app-state.md#upgrading-from-134) cover selector behavior, scoped instances and storage.

## Upgrading from 1.3.3

- FluQuery 1.x keeps Devtools on the SDK Material widgets to support Flutter 3.32. The cache and query APIs work without Material. For apps using the standalone `material_ui` package, check [Flutter's migration guidance](https://docs.flutter.dev/release/breaking-changes/material-ui-and-cupertino-ui#compatibility-bridge) before enabling the Devtools overlay.
- Keep your existing public imports and query calls. Review any explicit `networkMode`, `throwOnError` or `structuralSharing` values and any custom client defaults. These settings now affect execution.
- Handle cancellation on direct requests that can be superseded. Re-check code that previously relied on an older response winning a race.
- Hydration recalculates escaped hashes from saved key segments and migrates recognized legacy records. An entry already overwritten by a collision cannot be recovered. Let a fresh read repopulate missing data.
- If an app previously relied on a disk prefix for in-memory account isolation, include identity in the query key and retire the old client on sign-out.

The [review regressions](../test/fluquery_review_test.dart) and [lifecycle tests](../test/query_lifecycle_test.dart) exercise these guarantees with controlled responses and in-memory storage.
