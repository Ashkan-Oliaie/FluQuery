import 'package:flutter/foundation.dart';
import 'package:fluquery/fluquery.dart';

import 'menu.dart';

class Cart extends StatefulService<Items> {
  Cart() : super(const {});

  void add(Drink drink) {
    state = Map.unmodifiable({...state, drink: (state[drink] ?? 0) + 1});
  }

  void remove(Drink drink) {
    final next = {...state};
    final count = next[drink] ?? 0;
    if (count <= 1) {
      next.remove(drink);
    } else {
      next[drink] = count - 1;
    }
    state = Map.unmodifiable(next);
  }

  void clear() => state = const {};
}

enum Submission { idle, sending, failed, accepted }

typedef Draft = ({bool delivery, Submission status, String? receipt});

/// A checkout receives read-only cart data and the narrow order contract.
/// It has no access to navigation, the cart's commands or the menu API.
class Checkout extends StatefulService<Draft> {
  Checkout(this.items, this.orders)
      : super((delivery: false, status: Submission.idle, receipt: null));

  final ValueListenable<Items> items;
  final Orders orders;

  late final total = ComputedState<int>(
    [items, stateListenable],
    () => subtotal(items.value) + (state.delivery ? 300 : 0),
  );

  void setDelivery(bool enabled) {
    if (state.status == Submission.sending) return;
    state = (delivery: enabled, status: Submission.idle, receipt: null);
  }

  Future<void> send() async {
    if (items.value.isEmpty ||
        state.status == Submission.sending ||
        state.status == Submission.accepted) {
      return;
    }
    final delivery = state.delivery;
    state = (delivery: delivery, status: Submission.sending, receipt: null);
    try {
      final receipt = await orders.send(items.value, delivery: delivery);
      if (isDisposed) return;
      state =
          (delivery: delivery, status: Submission.accepted, receipt: receipt);
    } on CafeOffline {
      if (isDisposed) return;
      state = (delivery: delivery, status: Submission.failed, receipt: null);
    }
  }

  @override
  Future<void> onDispose() async {
    total.dispose();
    await super.onDispose();
  }
}

void registerCheckout(ServiceContainer services) {
  services.register<Checkout>((ref) => Checkout(
        ref.getSync<Cart>().stateListenable,
        ref.read<Orders>(),
      ));
}
