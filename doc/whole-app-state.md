# Manage an app with FluQuery

[Daybreak Coffee](../example/lib/coffee.dart) uses FluQuery for server reads, shared state, dependency injection and checkout. Run it from the repository root.

```sh
cd example
fvm flutter pub get
fvm flutter run -d chrome -t lib/coffee.dart
```

Add a flat white. Delivery adds $3 to the $4.50 drink. Going back keeps the drink and discards the delivery choice. The mock rejects the first order. Retry to get a receipt and clear the cart. The [tests](../example/test/coffee_test.dart) exercise both layouts and prove that a second tap during submission sends only one request.

## Choose a lifetime for each value

| Data | Owner | When it changes or goes away |
| --- | --- | --- |
| Menu | Query keyed by `['menu']` | Reads share the same five-minute freshness window. |
| Selected drinks | `Cart` in the app scope | Cart commands change quantities. Acceptance clears the cart. |
| Delivery choice and submission status | `Checkout` in a route scope | Every new checkout starts with pickup. The route disposes the draft. |
| Total | `ComputedState<int>` | Changes when quantities or the delivery fee change. |
| Receipt confirmation | Menu widget | The result comes back through the navigator. |
| Focus, scroll and animation | Flutter widgets | Flutter manages these with the widget tree. |

A standalone `ServiceScope` works without a query client. Add a `QueryClientProvider` above it for queries, mutations or a shared cache. Keep the client outside `build` and dispose it when its owner closes. For a service graph used outside Flutter widgets, configure the root with `await client.initServices(...)` and read it with `client.getService<T>()`. Descendant widget scopes can inherit those services.

## Wire dependencies at the boundary

The [menu and order contracts](../example/lib/examples/coffee/menu.dart) are plain Dart. An existing dependency container can supply the two objects. Only the [app entry point](../example/lib/coffee.dart) chooses which implementations to use.

```dart
ServiceScope(
  configure: (services) => services
    ..bind<Menu>(menu)
    ..bind<Orders>(orders)
    ..register<Cart>((_) => Cart()),
  child: const MaterialApp(home: MenuScreen()),
)
```

Place that scope **above the navigator** so its routes can all see the same cart. Inside the checkout route, use `ServiceScope(configure: registerCheckout, child: ...)`. The [checkout configuration](../example/lib/examples/coffee/services.dart) connects two dependencies to a constructor.

```dart
void registerCheckout(ServiceContainer services) {
  services.register<Checkout>((ref) => Checkout(
        ref.getSync<Cart>().stateListenable,
        ref.read<Orders>(),
      ));
}
```

`Checkout` can read quantities and send orders. Its constructor has no access to the cart's commands, the menu loader or the navigator. You can instantiate it with `Checkout(cart.stateListenable, fakeOrders)` in a unit test. A test can also bind a fake `Orders` in the route configuration before registering checkout.

- `bind<T>(value)` borrows an object. The caller keeps responsibility for closing a database or HTTP client.
- `register<T>(factory)` creates one managed instance per registration. An inherited singleton resolves its own dependencies in the parent. For a child-specific version, register the dependent service in the child too.
- `registerFactory<T>` creates a fresh instance on each `create<T>()`. Its caller handles initialization and disposal.
- A normal rebuild preserves the scope. Change its key to replace registrations, for example `ValueKey(accountId)` when switching accounts. A new scope alone leaves a shared query cache intact. Scope the client and storage by account too.
- Use `lazy: false` for setup the UI needs before it can render. `ServiceScope` displays `loading` during startup and accepts `errorBuilder` on failure. To retry, create a fresh scope with a new key. A synchronous lookup can return before lazy initialization finishes. Use `await ref.get<T>()` inside `onInit` when a dependency must be ready.

## Subscribe only to what the widget displays

In a `HookWidget`, `useService` finds the instance. A selector subscribes to one result. With immutable state, changing the quantity of another drink leaves this row alone.

```dart
final cart = useService<Cart>();
final quantity = cart.useSelect((items) => items[drink] ?? 0);
```

Use `cart.useWatch()` to render the entire cart. For a command in an ordinary widget, use `context.readService<Cart>().add(drink)`. For a selective reader without hooks, use the widget API.

```dart
ServiceSelector<Cart, int>(
  select: (cart) => subtotal(cart.state),
  builder: (context, cents, child) => Text(price(cents)),
)
```

Selections use `==` and shallow list, set or map equality by default. Supply `equals` to change the comparison. Replace collections instead of mutating them in place. Selectors still run on notifications, so keep them cheap. Put an expensive shared calculation in one computed value with explicit dependencies.

```dart
late final total = ComputedState<int>(
  [items, stateListenable],
  () => subtotal(items.value) + (state.delivery ? 300 : 0),
);
```

A `ComputedState` implements `ValueListenable`. Use `useValueListenable(checkout.total)` or `ValueListenableBuilder`. Readers share one subscription per source while observed. The final listener detaches from the inputs. Unobserved reads compute on demand. Dispose owned computed values in `onDispose` and call `super.onDispose()`.

## Run a side effect once

A retry button belongs in the UI. A decision about whether another submission is allowed belongs in the service. The [checkout screen](../example/lib/examples/coffee/screens.dart) reacts when a submission becomes accepted.

```dart
checkout.useListener((_, next) {
  cart.clear();
  Navigator.of(context).pop(next.receipt);
}, when: (previous, current) =>
    previous.status != current.status &&
    current.status == Submission.accepted);
```

Listeners run synchronously on state changes. They skip the initial state and do not request a rebuild. Keep commands outside `build`. If an effect must run after layout, schedule a post-frame callback and check `context.mounted`. When doing asynchronous work, guard late completions after disposal. Closing a scope cannot cancel an arbitrary network call.

## Restore local preferences

`PersistedService` accepts a typed store. Here the app supplies a `StateStorage<bool>` with `Future<bool?> read()` and `Future<void> write(bool value)`.

```dart
class CompactMode extends PersistedService<bool> {
  CompactMode(StateStorage<bool> store) : super(false, storage: store);
  void toggle() => state = !state;
}

void registerPreferences(ServiceContainer services, StateStorage<bool> store) {
  services.register<CompactMode>((_) => CompactMode(store), lazy: false);
}
```

A null read keeps the initial value. An edit made during a delayed read wins. Writes run one at a time and coalesce pending snapshots. Call `await preferences.flush()` before a durability boundary such as account switch to observe a write error while the UI can still react. A newer successful snapshot clears the error. Widget teardown starts asynchronous cleanup and cannot guarantee completion before the process exits.

The app chooses serialization, migrations, account keys and storage. Keep offline order delivery and conflict resolution in the data layer. [Query persistence](cache-behavior.md#restore-a-saved-read) independently saves server reads.

## Upgrading from 1.3.4

1. Existing query APIs, `client.initServices` and the top-level selection hooks remain available. Move a feature to a widget scope when its lifetime follows a route. Remove its matching manual register and unregister calls.
2. Child scopes now share the original named and unnamed singleton instances. Explicitly register a child override anywhere you used to rely on a second copy. A new successful `initServices` call disposes the previous container.
3. Selectors see updated widget inputs immediately. `useSelectItem` returns null for missing IDs and propagates errors thrown by application selectors.
4. For paginated optimistic updates, see [the row-level rollback](../tool/comparison/README.md#the-line-that-prevents-data-loss). Appends and prepends merge with edits. A full refresh replaces the pages.
