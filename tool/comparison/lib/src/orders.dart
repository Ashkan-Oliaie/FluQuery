class Order {
  const Order(this.id, this.customer, {this.packed = false});

  final int id;
  final String customer;
  final bool packed;

  Order toggle() => Order(id, customer, packed: !packed);
}

typedef OrderPage = ({List<Order> orders, int? next});

class RequestFailed implements Exception {
  const RequestFailed(this.status);
  final int status;
}

/// One server per implementation. Cursors are offsets into a stable sort order.
class Warehouse {
  static const seed = [
    Order(1048, 'Ava Chen'),
    Order(1047, 'Noah Ellis'),
    Order(1046, 'Ida Kim', packed: true),
    Order(1045, 'Leo Ramos'),
    Order(1044, 'Mia Park'),
    Order(1043, 'Zoe Hall', packed: true),
    Order(1042, 'Ari Patel'),
    Order(1041, 'Eli Shaw'),
  ];

  final _orders = [...seed];
  final reads = <int>[];
  final writes = <int>[];
  final settled = <int>[];

  Order stored(int id) => _orders.firstWhere((order) => order.id == id);

  Future<OrderPage> page(int cursor) async {
    final fail = cursor == 3 && !reads.contains(cursor);
    reads.add(cursor);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (fail) throw const RequestFailed(503);
    final rows = _orders.skip(cursor).take(3).toList();
    final offset = cursor + rows.length;
    return (orders: rows, next: offset < _orders.length ? offset : null);
  }

  Future<Order> save(Order change) async {
    final fail = change.id == 1048 && !writes.contains(change.id);
    writes.add(change.id);
    await Future<void>.delayed(Duration(milliseconds: fail ? 1800 : 750));
    settled.add(change.id);
    if (fail) throw const RequestFailed(409);
    final index = _orders.indexWhere((o) => o.id == change.id);
    return _orders[index] = change;
  }
}

/// Immutable view data. The owners decide when requests start and how to
/// reconcile them. A row patch always operates on the current list.
class Orders {
  const Orders({
    this.rows = const [],
    this.next = 0,
    this.loading = false,
    this.pageFailed = false,
    this.saving = const {},
    this.rejected = const {},
  });

  final List<Order> rows;
  final int? next;
  final bool loading;
  final bool pageFailed;
  final Set<int> saving;
  final Set<int> rejected;

  Order byId(int id) => rows.firstWhere((row) => row.id == id);

  Orders reading({bool failed = false}) => Orders(
    rows: rows,
    next: next,
    loading: !failed,
    pageFailed: failed,
    saving: saving,
    rejected: rejected,
  );

  Orders append(OrderPage page) => Orders(
    rows: [...rows, ...page.orders],
    next: page.next,
    saving: saving,
    rejected: rejected,
  );

  Orders replace(
    Order order, {
    bool pending = false,
    bool failed = false,
  }) => Orders(
    rows: [for (final row in rows) row.id == order.id ? order : row],
    next: next,
    loading: loading,
    pageFailed: pageFailed,
    saving: {...saving.where((id) => id != order.id), if (pending) order.id},
    rejected: {...rejected.where((id) => id != order.id), if (failed) order.id},
  );
}
