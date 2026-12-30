import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'orders.dart';

final warehouseProvider = Provider<Warehouse>((ref) => Warehouse());
final ordersProvider = NotifierProvider<OrderNotifier, Orders>(
  OrderNotifier.new,
);

class OrderNotifier extends Notifier<Orders> {
  @override
  Orders build() => const Orders();

  Future<void> load() async {
    final cursor = state.next;
    if (state.loading || cursor == null) return;
    state = state.reading();
    try {
      final page = await ref.read(warehouseProvider).page(cursor);
      if (ref.mounted) state = state.append(page);
    } on RequestFailed {
      if (ref.mounted) state = state.reading(failed: true);
    }
  }

  Future<void> toggle(int id) async {
    if (state.saving.contains(id)) return;
    final previous = state.byId(id);
    final change = previous.toggle();
    state = state.replace(change, pending: true);
    try {
      final saved = await ref.read(warehouseProvider).save(change);
      if (ref.mounted) state = state.replace(saved);
    } on RequestFailed {
      if (ref.mounted) state = state.replace(previous, failed: true);
    }
  }
}
