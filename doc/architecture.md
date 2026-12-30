# Should FluQuery be part of the app architecture?

**FluQuery can handle an app's shared state, dependencies and server cache on its own.** Use a `ServiceScope` above the navigator for app-wide services, another inside a route for a short-lived draft, and a `QueryClient` for shared reads. Flutter widgets can keep owning focus, scrolling and animation. An app with existing controllers can adopt just the query layer.

In [Daybreak Coffee](whole-app-state.md), the menu comes from a query, a cart belongs to the app, and a checkout belongs to one route. A checkout can read the cart and submit an order. Only the UI coordinates clearing the cart and leaving the route after success. The [checkout test](../example/test/coffee_test.dart) uses a plain fake order service and a read-only cart without starting a widget tree.

If the app already has a DI container, keep it in charge of constructing repositories. Bind those instances by interface at the app boundary and let each route own its controllers. The caller closes borrowed objects, while FluQuery disposes the services the route creates.

The first design question is who owns the last confirmed server value. Pick one owner per resource. A second cache means a second place to invalidate, retry and clear on sign-out. This fits the separation of views, data access and repositories in [Flutter's architecture guide](https://docs.flutter.dev/app-architecture/guide).

## A paginated order queue with two conflicting outcomes

[Run the five-column comparison](https://github.com/Ashkan-Oliaie/FluQuery/tree/main/tool/comparison). Each implementation receives the same user actions and has its own deterministic mock server. Duplicate page requests, a failed page, two pending edits, a new page arriving during the writes and a late rejection all occur in one run. The UI lets you retry just the failed order and inspect the Dart source behind each column.

The small, single-screen queue makes the trade-off clear. BLoC, Provider, Riverpod and Signals can each keep the list, cursor and per-row state together. In FluQuery 1.4.0 the infinite query stores complete pages. `updateItems` replaces one matching row in the latest pages. A notifier can still be simpler for a short list with no shared reads. If many unrelated lists show the same order, consider a common entity store to avoid updating each list separately.

## A shared gate read with two listeners

A boarding pass and a departure alert mount together. A user changes the gate. Keep B12 visible while the request is pending, then show C04 in both places.

[Run the same widget test five ways](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/tool/comparison/test/shared_gate_test.dart). The test uses controlled responses, two independent listeners and one refresh action. All five implementations make one initial request and one more on refresh.

| Implementation | What the two widgets share | What triggers refresh |
| --- | --- | --- |
| FluQuery | A client and the key `['gate', 'FQ217']` | Invalidate the key. An active query performs the read. |
| [BLoC with Cubit](https://pub.dev/packages/flutter_bloc) | A `GateCubit` emitting the latest value | Call `refresh()` and emit the new gate when it arrives. |
| [Provider with ChangeNotifier](https://docs.flutter.dev/data-and-backend/state-mgmt/simple) | One notifier above both consumers | Update the field and notify listeners after the read. |
| [Riverpod](https://riverpod.dev/docs/concepts2/family) | One `FutureProvider` in a scope | Invalidate the provider and read the previous value while it reloads. |
| [Signals](https://dartsignals.dev/async/future/) | One `FutureSignal` observed by two `SignalBuilder` widgets | Call `refresh()` on that signal. |

```sh
cd tool/comparison
flutter pub get
flutter test
```

The comparison dependencies live in a separate, unpublished package. The gate tests cover a successful refresh of one resource. The order queue exercises recovery from failure. Neither measures execution speed or rebuild performance. The Cubit and notifier keep a nullable gate and would need additional state to distinguish loading from failure. The other three expose async state that the gate tests only partly use.

## Where the work starts to differ

### A flight is opened, closed and reopened four minutes later

The product wants five minutes of freshness, fifteen minutes of retention after the last reader leaves, and an immediate update after a gate change. Freshness, retention and explicit invalidation are three different decisions.

- **FluQuery** sets `staleTime` to five minutes and `cacheTime` to fifteen. Use `invalidateQueries(queryKey: ['gate', flightId])` after the change. Later navigation can reuse a fresh value. A stale value can stay visible while a reader refreshes it.
- **BLoC or Provider** can keep a Cubit or notifier above both routes. For many flights, a repository typically stores per-flight data, completion times and pending requests. It needs a policy for pruning old entries and deciding when to refresh. This work has little benefit if only one screen ever displays one flight. See [BLoC architecture](https://bloclibrary.dev/architecture/) and [Provider lifetimes](https://pub.dev/packages/provider).
- **Riverpod** can use a [family](https://riverpod.dev/docs/concepts2/family) for individual flights and [automatic disposal or keep-alive](https://riverpod.dev/docs/concepts2/auto_dispose) for lifetime. Retaining an instance and checking the age of its last successful value solve different problems. Add a timestamp or timed invalidation if the product needs that distinction. An existing family that already implements it is a strong reason to keep Riverpod alone.
- **Signals** can share a [future signal](https://dartsignals.dev/async/future/) and derive display values from it. For many flights, decide where to look up a signal by ID, when it expires and who calls refresh. A repository can own that policy.

### A slow response arrives after a newer edit

A user edits a task while an old list request is running. The server accepts the edit before the list response arrives. A screen can appear to undo the edit.

- **FluQuery** cancels matching reads with `cancelQueries` before the optimistic patch. A cancelled or superseded read loses permission to write the cache, even if the HTTP operation keeps running. A forced refresh supersedes the previous request. The application must wire the cancellation signal to the transport to stop the I/O itself.
- **BLoC** can use [restartable events](https://pub.dev/packages/bloc_concurrency) for a changing search and droppable events for repeated scroll triggers. Those policies apply to the selected event handler. A repository shared by several handlers still needs a rule for committing responses. A Cubit can use a request generation counter.
- **Provider** can keep a generation counter or cancellation handle in the notifier or repository. Check it before assigning data and avoid notifying after disposal.
- **Riverpod** can give each input its own provider and [cancel on disposal](https://riverpod.dev/docs/how_to/cancel). Invalidate the relevant provider after an edit. Any writes to an external repository cache still need coordination.
- **Signals** can derive a read from the current input. If separate async callbacks assign into the same writable signal, guard the assignment or cancel the superseded work. Keep the derived UI independent of that rule.

### A feed refresh fails, then two scroll events arrive together

In FluQuery, a regular query with cached data exposes `isRefetchError`. A paginated result exposes its existing `pages` and `error`. Check for data before showing a full-screen error. Use `hasNextPage` and `isFetchingNextPage` in the scroll listener. Duplicate calls for a pending next page share work. A full refresh starts again at the initial cursor.

With a Cubit or ChangeNotifier, model pages, cursor, pending direction and the last error in a state object. With Riverpod, a notifier can own those fields and a family can isolate filters. With Signals, a list signal and computed flags work well. In all three designs, decide how to handle duplicate cursors and what happens when a refresh overtakes an append. If the app already needs a custom merge algorithm for a chat timeline, writing that policy in a dedicated controller can be simpler.

### Two users' actions overlap on the same screen

Mark task A complete, mark B complete, let B save, then fail A. Restoring the original list would undo B. [The gallery example](../example/lib/examples/optimistic_update/widgets/optimistic_todos_list.dart) gives each row a mutation key, captures the previous row and replaces only that row in the latest list. [The test](../example/test/optimistic_update_test.dart) exercises that exact order.

FluQuery provides callbacks, scoped pending counts and cache updates. **The rollback algorithm belongs to the app.** The example blocks a second write to the same row. BLoC, a notifier or signals can implement the same rule. For ordered multi-step commands, retries that must survive a restart or conflicts between devices, design a workflow with durable storage and server reconciliation. A cached read cannot guarantee delivery of a write.

## Decision by project

| Project | Recommendation | Reason to reconsider |
| --- | --- | --- |
| New catalog, dashboard or API-heavy app | Start with queries for server data and scoped services for shared state. | A single screen with one request can use a simpler local solution. |
| New checkout, multi-step form or onboarding flow | Put a service above the steps, inject a narrow repository and derive values with `ComputedState`. | If transitions require an auditable event stream, explicitly model events or use an event-based controller. |
| Existing BLoC app | Keep BLoC for transitions and commands. Add FluQuery where several features repeat cache policy. | If the repository already handles freshness and sharing, keep it. |
| Existing Provider app | Provide repositories as usual. Put a client above the routes that share reads. | A small notifier may already cover the entire use case. |
| Existing Riverpod app | Start with Riverpod alone. Reassess after identifying a repeated gap such as cursor management and cache inspection. | [Riverpod already provides retries and experimental persistence](https://riverpod.dev/docs/whats_new). Duplicating a family in a query cache adds two lifecycles. |
| Existing Signals app | Keep [signals and computed values](https://pub.dev/packages/signals) for drafts, filters and totals. Add FluQuery if remote data needs a shared keyed cache. | A single shared future signal may be enough. |
| Offline editor with guaranteed delivery | Give a local database and synchronization layer ownership of records and pending edits. | FluQuery can still cache independent read-only endpoints. |

## A safe first integration

1. Choose one resource used across routes. Keep the HTTP client, authentication and decoding in the repository.
2. Give each session a client. Include the account ID and server-side filters in the key. Keep local sort order or draft text outside the key unless they change the server response.
3. Read the result directly in the UI or subscribe from the existing controller with `subscribeToQuery`. Release the subscription when that controller closes. Keep one authoritative cached copy.
4. After a successful command, update the known item or invalidate the affected keys. Test a late response, a failed refresh and sign-out.
5. Compare the amount of cache coordination left in the feature. Expand only if the new owner removes repeated work.

For the exact defaults, storage rules and migration behavior, see [Cache behavior](cache-behavior.md).
