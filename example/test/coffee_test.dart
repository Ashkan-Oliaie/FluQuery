import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluquery_example/coffee.dart';
import 'package:fluquery_example/examples/coffee/menu.dart';
import 'package:fluquery_example/examples/coffee/services.dart';

class _TestOrders implements Orders {
  int submissions = 0;
  final reply = Completer<String>();
  @override
  Future<String> send(Items items, {required bool delivery}) {
    submissions++;
    return reply.future;
  }
}

void main() {
  test('checkout can be tested with a read-only cart and a plain fake',
      () async {
    final orders = _TestOrders();
    final cart = Cart();
    final checkout = Checkout(cart.stateListenable, orders);
    addTearDown(cart.dispose);
    addTearDown(checkout.dispose);
    const tea = (name: 'Tea', note: 'Black', cents: 250);
    cart.add(tea);
    expect(checkout.total.value, 250);
    checkout.setDelivery(true);
    expect(checkout.total.value, 550);
    cart.add(tea);
    expect(checkout.total.value, 800);
    final pending = checkout.send();
    await checkout.send();
    expect(orders.submissions, 1);
    orders.reply.complete('OK');
    await pending;
    expect(checkout.state.receipt, 'OK');
    expect(cart.state[tea], 2);
  });

  for (final width in [375.0, 1024.0]) {
    testWidgets('shared cart, scoped draft, failure and retry at $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 812);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final cafe = DemoCafe();
      await tester.pumpWidget(CoffeeApp(menu: cafe, orders: cafe));
      await tester.pumpAndSettle();
      Future<void> tap(Finder button) async {
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Add Flat white'));
      await tap(find.byTooltip('Add Cold brew'));
      await tap(find.byTooltip('Remove Cold brew'));
      await tap(find.textContaining('Review order'));
      expect(find.text('1 × Flat white'), findsOneWidget);
      await tap(find.text('Delivery'));
      expect(find.textContaining(r'$7.50'), findsOneWidget);
      await tap(find.text('Menu'));
      await tap(find.textContaining('Review order'));
      expect(find.textContaining(r'$4.50'), findsNWidgets(2));
      await tap(find.text('Delivery'));
      await tap(find.textContaining('Send order'));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(find.textContaining('offline'), findsOneWidget);
      expect(find.textContaining(r'$7.50'), findsOneWidget);
      await tap(find.textContaining('Retry'));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(find.text('Order B12 accepted'), findsOneWidget);
      expect(find.text('Add a drink to start'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  }
}
