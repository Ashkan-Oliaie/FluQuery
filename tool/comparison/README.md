# Five ways to pack an order

A warehouse worker checks off two orders on different pages while the app loads more rows. One save succeeds, then the older save fails. What should the worker see?

**Only the rejected order should become unpacked again.** The later save and every newly loaded order must survive. The five columns run the same actions against independent mock servers. Tap any column title to open the exact Dart file running that implementation.

![iPad simulator showing five queues after #1048 failed. All eight orders remain and #1045 stays packed.](screenshots/ipad-rollback.png)

The iPad capture shows the 1.3.4 implementation. The 1.4.0 demo uses `updateItems` for the same rollback.

## Run the comparison

Use the Flutter version in [`.fvmrc`](../../.fvmrc) to match the lockfile. This demo is separate from the published library. Start from the repository root. If you already have the matching Flutter SDK, skip the install step and omit the `fvm` prefix.

```sh
fvm install
cd tool/comparison
fvm flutter pub get
fvm flutter run -d chrome
```

For an iOS simulator, boot a device running iOS 15 or later in Xcode, run `fvm flutter devices` and replace `<device-id>` in `fvm flutter run -d <device-id>`. A tablet shows all five columns. Swipe horizontally on a phone.

- **Run scenario** starts with fresh data, drives all five columns through a failed page and two overlapping writes, then pauses after the rollback.
- **Retry #1048** submits just the failed edit. The banner checks the request counts and compares the displayed orders with each server.
- **Reset** returns to manual mode. Tap **Load more** or any row to send the action to all five. You can retry failed reads and saves separately.

The [mock warehouse](lib/src/orders.dart) runs in memory. No network, credentials or Docker setup are required. The status codes simulate responses. The data resets when you restart the scenario.

## Follow the requests

| Action | What to watch for | Reads / writes per server |
| --- | --- | --- |
| Open page 1 | Three orders appear. The next cursor is 3. | 1 / 0 |
| Request page 2 twice while it is pending | One read of cursor 3 fails with 503. The previous rows and cursor remain available. | 2 / 0 |
| Retry the page | Cursor 3 succeeds. Six distinct rows are visible. | 3 / 0 |
| Pack #1048 and #1045, then load page 3 | Both checkmarks appear before the server replies. Cursor 6 brings in two more rows. | 4 / 2 |
| #1045 succeeds at 750 ms | Leo stays packed. Ava's save is still pending. | 4 / 2 |
| #1048 fails at 1,800 ms | Ava's row offers a retry. Leo stays packed and all eight rows remain. | 4 / 2 |
| Retry #1048 | Both orders are packed. No pages reload. | 4 / 3 |

The timings are inputs to the mock. They are not performance measurements. The first failure for #1048 uses a simulated 409 with an unchanged server row. In production a conflict can mean another person edited the record. Fetch the current version and reconcile it before retrying.

## How the five implementations differ

The same [immutable view data](lib/src/orders.dart), [widgets](lib/src/panel.dart) and [action dispatcher](lib/src/comparison.dart) keep the comparison consistent. Each library owns its own asynchronous work. Only the input is broadcast. No column receives another column's results.

| Responsibility | [FluQuery](lib/src/fluquery_orders.dart) | [BLoC](lib/src/bloc_orders.dart) | [Provider](lib/src/provider_orders.dart) | [Riverpod](lib/src/riverpod_orders.dart) | [Signals](lib/src/signals_orders.dart) |
| --- | --- | --- | --- | --- | --- |
| Own the feed | One infinite query of order pages | Bloc state and two event handlers | ChangeNotifier model | Notifier in a provider container | Signals projected into a computed view |
| Handle duplicate page requests | `fetchNextPage()` joins the in-flight call | Guard in `LoadPage` | Guard before notifying | Guard before assigning state | Check the loading signal |
| Retry a failed page | The query retains pages and exposes the error | Keep the cursor in error state | Publish the error with the previous list | Assign an error flag while retaining rows | Set the failure signal and leave the cursor alone |
| Prevent duplicate writes | Check `isMutating` for the order key | Check pending IDs in the event handler | Check pending IDs on the model | Check pending IDs in the notifier | Check the saving set |
| Undo one failed edit | Return the prior row from `onMutate`, restore it in `onError` | Emit a patch of the current state | Publish a patch of the latest list | Replace one row in the current state | Batch the row change and both flags |
| Stop updating after disposal | Dispose the client and guard late mutation callbacks | Check `emit.isDone` | Guard `notifyListeners` | Check `ref.mounted` | Dispose the signals and guard completions |

### The line that prevents data loss

Saving a snapshot of the entire list when #1048 starts is tempting. That snapshot contains six rows, with #1045 unpacked. Restoring it after the failure would erase two rows and undo a successful write. Capture one row instead. Apply it to the **current** collection when the response arrives.

The BLoC, Provider, Riverpod and Signals examples share an application helper, [`Orders.replace`](lib/src/orders.dart). It copies the latest rows and changes only the matching ID and its pending and failure flags. FluQuery uses `feed.updateItems<Order>` to restore the previous order by ID in the current pages. All five implementations decide which row to capture and when to restore it.

| Implementation | Where the previous row lives | Code used after failure |
| --- | --- | --- |
| FluQuery | Mutation context | `if (previous != null) _put(previous);` |
| BLoC | Local variable in the event handler | `if (!emit.isDone) emit(state.replace(previous, failed: true));` |
| Provider | Local variable in the model method | `_publish(state.replace(previous, failed: true));` |
| Riverpod | Local variable in the notifier method | `if (ref.mounted) state = state.replace(previous, failed: true);` |
| Signals | Local variable in the async action | `patch(previous, failed: true);` |

### Where FluQuery helps, and what it costs

FluQuery takes care of joining reads, retaining earlier pages after a failure and tracking mutation status by key. This implementation explicitly sets `retry: 0` so that users can see the same failure in all five columns. The application supplies the rollback policy.

In 1.4.0 the FluQuery panel stores each order directly in its page. The app defines how to extract rows, preserve the cursor and match an ID. The library scans the loaded rows and copies only the changed pages and their row lists. A concurrently loaded page merges with those edits.

```dart
feed.updateItems<Order>(
  items: (page) => page.orders,
  replace: (page, rows) => (orders: rows, next: page.next),
  where: (row) => row.id == order.id,
  update: (_) => order,
);
```

A full refresh replaces the feed. Cancel a conflicting refresh before an optimistic update. A separate detail query has its own cache entry, so update or invalidate that key too.

This exercise assumes a stable sort order, disjoint pages and one active save per order. A refresh returning overlapping rows would also need to reconcile pending edits. Durable offline delivery, server versioning, database conflicts and real transport cancellation are outside this mock.

## Reproduce the tests

Run these commands from `tool/comparison`.

```sh
fvm flutter test
fvm flutter test --platform chrome
fvm flutter test -d <device-id> integration_test/orders_test.dart
```

[The request tests](test/pagination_test.dart) verify exact cursor and write sequences, duplicate suppression, out-of-order completion, retry and disposal. [The layout tests](test/board_test.dart) and [the simulator test](integration_test/orders_test.dart) drive the same [UI scenario](test/scenario.dart). The [original gate comparison](test/shared_gate_test.dart) covers a simpler shared read.
