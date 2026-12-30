import 'package:signals/signals.dart';

import 'orders.dart';

class OrderSignals {
  OrderSignals(this.api);

  final Warehouse api;
  final _rows = signal<List<Order>>([]);
  final _cursor = signal<int?>(0);
  final _loading = signal(false);
  final _pageFailed = signal(false);
  final _saving = signal<Set<int>>({});
  final _rejected = signal<Set<int>>({});
  bool _disposed = false;

  late final state = computed(
    () => Orders(
      rows: _rows.value,
      next: _cursor.value,
      loading: _loading.value,
      pageFailed: _pageFailed.value,
      saving: _saving.value,
      rejected: _rejected.value,
    ),
  );

  Future<void> load() async {
    final cursor = _cursor.value;
    if (_loading.value || cursor == null) return;
    batch(() {
      _loading.value = true;
      _pageFailed.value = false;
    });
    try {
      final page = await api.page(cursor);
      if (_disposed) return;
      batch(() {
        _rows.value = [..._rows.value, ...page.orders];
        _cursor.value = page.next;
        _loading.value = false;
      });
    } on RequestFailed {
      if (_disposed) return;
      batch(() {
        _pageFailed.value = true;
        _loading.value = false;
      });
    }
  }

  Future<void> toggle(int id) async {
    if (_saving.value.contains(id)) return;
    final previous = state.value.byId(id);
    final change = previous.toggle();
    void patch(Order order, {bool pending = false, bool failed = false}) {
      if (_disposed) return;
      final next = state.value.replace(order, pending: pending, failed: failed);
      batch(() {
        _rows.value = next.rows;
        _saving.value = next.saving;
        _rejected.value = next.rejected;
      });
    }

    patch(change, pending: true);
    try {
      patch(await api.save(change));
    } on RequestFailed {
      patch(previous, failed: true);
    }
  }

  void dispose() {
    _disposed = true;
    state.dispose();
    _rows.dispose();
    _cursor.dispose();
    _loading.dispose();
    _pageFailed.dispose();
    _saving.dispose();
    _rejected.dispose();
  }
}
