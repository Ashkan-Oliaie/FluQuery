import 'package:flutter/foundation.dart';

import 'orders.dart';

class OrderModel extends ChangeNotifier {
  OrderModel(this.api);

  final Warehouse api;
  Orders _state = const Orders();
  Orders get state => _state;
  bool _disposed = false;

  void _publish(Orders next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  Future<void> load() async {
    final cursor = state.next;
    if (state.loading || cursor == null) return;
    _publish(state.reading());
    try {
      final page = await api.page(cursor);
      _publish(state.append(page));
    } on RequestFailed {
      _publish(state.reading(failed: true));
    }
  }

  Future<void> toggle(int id) async {
    if (state.saving.contains(id)) return;
    final previous = state.byId(id);
    final change = previous.toggle();
    _publish(state.replace(change, pending: true));
    try {
      final saved = await api.save(change);
      _publish(state.replace(saved));
    } on RequestFailed {
      _publish(state.replace(previous, failed: true));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
