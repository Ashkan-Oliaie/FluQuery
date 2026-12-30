import 'dart:async';

import 'package:fluquery/fluquery.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';

class _Cart extends StatefulService<List<int>> {
  _Cart([super.initialState = const [10, 20]]);
}

Widget _host(QueryClient client, Widget child) => QueryClientProvider(
      client: client,
      manageFocus: false,
      manageConnectivity: false,
      showDevtools: false,
      child: Directionality(textDirection: TextDirection.ltr, child: child),
    );

class _Boot extends Service {
  _Boot(this.ready);
  final Future<void> ready;

  @override
  Future<void> onInit() => ready;
}

class _Source extends ValueNotifier<int> {
  _Source(super.value);
  bool get observed => hasListeners;
}

void main() {
  late QueryClient client;
  setUp(() async {
    client = QueryClient();
    await client.initServices((s) {
      s.register<_Cart>((_) => _Cart());
      s.registerNamed<_Cart>('second', (_) => _Cart([11, 12]));
    });
  });
  tearDown(() => client.dispose());

  testWidgets(
      'selectors follow new closures even if service and ID stay the same',
      (tester) async {
    Widget build(int index) => _host(client, HookBuilder(builder: (_) {
          final value = useSelect<_Cart, List<int>, int>((s) => s[index]);
          final item = useSelectItem<_Cart, List<int>, int, int>(
              (s) => s, 0, (v) => v - (index + 1) * 10);
          final ids = useSelectIds<_Cart, List<int>, int, int>(
              (s) => s, (v) => v + index);
          return Text('$value / $item / $ids');
        }));
    await tester.pumpWidget(build(0));
    expect(find.text('10 / 10 / [10, 20]'), findsOneWidget);
    await tester.pumpWidget(build(1));
    expect(find.text('20 / 20 / [11, 21]'), findsOneWidget);
    client.getService<_Cart>().state = const [10, 30];
    await tester.pump();
    expect(find.text('30 / null / [11, 31]'), findsOneWidget);
  });

  test('a child shares inherited named and unnamed instances with their owner',
      () async {
    final root = client.services!;
    final scope = root.createScope();
    await scope.initialize();
    final inherited = await scope.get<_Cart>();
    final named = scope.getSync<_Cart>(name: 'second');
    expect(root.getSync<_Cart>(), same(inherited));
    expect(root.getSync<_Cart>(name: 'second'), same(named));
    await scope.disposeAll();
    expect(inherited.isDisposed, isFalse);
    expect(named.isDisposed, isFalse);
  });

  testWidgets('typed selection skips unrelated updates, including equal lists',
      (tester) async {
    var countBuilds = 0;
    var idsBuilds = 0;
    var widgetBuilds = 0;
    await tester.pumpWidget(_host(
        client,
        Column(children: [
          HookBuilder(builder: (_) {
            countBuilds++;
            final length =
                useService<_Cart>().useSelect((items) => items.length);
            return Text('count=$length');
          }),
          HookBuilder(builder: (_) {
            idsBuilds++;
            final ids = useSelectIds<_Cart, List<int>, int, int>(
                (items) => items, (i) => i ~/ 10);
            return Text('ids=$ids');
          }),
          ServiceSelector<_Cart, int>(
            select: (cart) => cart.state.first,
            builder: (_, value, child) {
              widgetBuilds++;
              return Text('first=$value');
            },
          ),
        ])));
    final cart = client.getService<_Cart>();
    cart.state = const [11, 21];
    await tester.pump();
    expect([countBuilds, idsBuilds, widgetBuilds], [1, 1, 2]);
    expect(find.text('first=11'), findsOneWidget);
    cart.state = const [11, 20, 30];
    await tester.pump();
    expect([countBuilds, idsBuilds, widgetBuilds], [2, 2, 2]);
    expect(find.text('count=3'), findsOneWidget);
  });

  testWidgets(
      'listener uses the latest callback, filters transitions and detaches',
      (tester) async {
    final events = <String>[];
    var builds = 0;
    Widget build(String label, {String? key}) =>
        _host(client, HookBuilder(builder: (_) {
          builds++;
          useService<_Cart>(key: key).useListener((previous, current) {
            events.add('$label ${previous.length}->${current.length}');
          }, when: (a, b) => a.isNotEmpty && b.isEmpty);
          return const SizedBox();
        }));
    await tester.pumpWidget(build('a'));
    await tester.pumpWidget(build('b'));
    final cart = client.getService<_Cart>();
    cart.state = const [1];
    cart.state = const [];
    await tester.pump();
    expect(events, ['b 1->0']);
    expect(builds, 2);
    await tester.pumpWidget(build('c', key: 'second'));
    cart.state = const [1];
    cart.state = const [];
    final second = client.getService<_Cart>(name: 'second');
    second.state = const [];
    await tester.pumpWidget(const SizedBox());
    second.state = const [3];
    second.state = const [];
    expect(events, ['b 1->0', 'c 2->0']);
  });

  testWidgets(
      'a scope keeps state across parent updates and releases it on replacement',
      (tester) async {
    final instances = <_Cart>[];
    Widget feature(int id) => _host(
        client,
        ServiceScope(
          key: ValueKey(id),
          configure: (services) => services.register<_Cart>((_) {
            final cart = _Cart([id]);
            instances.add(cart);
            return cart;
          }),
          child: HookBuilder(builder: (context) {
            final cart = context.readService<_Cart>();
            expect(cart, same(useService<_Cart>()));
            return Text('cart=${cart.useWatch().first}');
          }),
        ));
    await tester.pumpWidget(feature(1));
    await tester.pumpAndSettle();
    instances.single.state = const [99];
    await tester.pumpWidget(feature(1));
    expect(find.text('cart=99'), findsOneWidget);
    expect(instances.length, 1);
    await tester.pumpWidget(feature(2));
    await tester.pumpAndSettle();
    expect(find.text('cart=2'), findsOneWidget);
    expect(instances.first.isDisposed, isTrue);
    expect(client.getService<_Cart>().state, [10, 20]);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(instances.last.isDisposed, isTrue);
  });

  testWidgets('a lazy scope can render a selection on the first frame',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: ServiceScope(
        configure: (s) => s.register<_Cart>((_) => _Cart()),
        loading: const Text('Loading'),
        child: ServiceSelector<_Cart, int>(
          select: (cart) => cart.state.first,
          equals: (a, b) => a ~/ 10 == b ~/ 10,
          builder: (_, number, child) {
            calls++;
            return Text('first=$number');
          },
        ),
      ),
    ));
    expect(find.text('Loading'), findsNothing);
    expect(find.text('first=10'), findsOneWidget);
    final context = tester.element(find.text('first=10'));
    final cart = context.readService<_Cart>();
    cart.state = const [11];
    await tester.pump();
    expect(calls, 1);
    cart.state = const [22];
    await tester.pump();
    expect(calls, 2);
    expect(find.text('first=22'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(cart.isDisposed, isTrue);
  });

  testWidgets(
      'a standalone scope waits for initialization and shows startup errors',
      (tester) async {
    final ready = Completer<void>();
    late _Boot boot;
    await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: ServiceScope(
          configure: (s) =>
              s.register<_Boot>((_) => boot = _Boot(ready.future), lazy: false),
          loading: const Text('Starting'),
          errorBuilder: (_, error, stack) => Text(error.toString()),
          child: const Text('Ready'),
        )));
    expect(find.text('Starting'), findsOneWidget);
    ready.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.textContaining('offline'), findsOneWidget);
    expect(boot.isDisposed, isTrue);
    expect(find.text('Ready'), findsNothing);
  });

  testWidgets(
      'closing during startup disposes the old service after init finishes',
      (tester) async {
    final ready = Completer<void>();
    final boot = _Boot(ready.future);
    await tester.pumpWidget(ServiceScope(
      configure: (s) => s.register<_Boot>((_) => boot, lazy: false),
      child: const SizedBox(),
    ));
    await tester.pumpWidget(const SizedBox());
    expect(boot.isDisposed, isFalse);
    ready.complete();
    await tester.pump();
    expect(boot.isDisposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new query client takes precedence over the outer scope',
      (tester) async {
    final other = QueryClient();
    addTearDown(other.dispose);
    await other.initServices((s) => s.register<_Cart>((_) => _Cart([999])));
    await tester.pumpWidget(_host(
        client,
        ServiceScope(
          configure: (s) => s.register<_Cart>((_) => _Cart([123])),
          child: _host(
              other,
              HookBuilder(
                  builder: (_) =>
                      Text('value=${useService<_Cart>().useWatch().single}'))),
        )));
    await tester.pumpAndSettle();
    expect(find.text('value=999'), findsOneWidget);
  });

  test(
      'computed state shares work, compares collections and detaches when idle',
      () {
    final cart = _Source(20);
    final shipping = _Source(1);
    var runs = 0;
    final total = ComputedState([cart, shipping, cart], () {
      runs++;
      return [(cart.value ~/ 10) + shipping.value];
    });
    expect(total.value, [3]);
    expect(cart.observed, isFalse);
    var notifications = 0;
    void listener() {
      notifications++;
    }

    void second() {
      notifications++;
    }

    total.addListener(listener);
    total.addListener(second);
    expect(shipping.observed, isTrue);
    cart.value = 21;
    expect(notifications, 0);
    shipping.value = 2;
    expect(total.value, [4]);
    expect(runs, 4);
    expect(notifications, 2);
    total.removeListener(listener);
    total.removeListener(second);
    expect(cart.observed, isFalse);
    shipping.value = 5;
    expect(total.value, [7]);
    total.addListener(listener);
    total.dispose();
    expect(shipping.observed, isFalse);
    shipping.dispose();
    cart.dispose();
  });
}
