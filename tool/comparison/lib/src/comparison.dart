import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bloc_orders.dart';
import 'fluquery_orders.dart';
import 'orders.dart';
import 'provider_orders.dart';
import 'riverpod_orders.dart';
import 'signals_orders.dart';

enum StackType {
  fluquery('FluQuery', 'InfiniteQuery'),
  bloc('BLoC', 'Bloc events'),
  provider('Provider', 'ChangeNotifier'),
  riverpod('Riverpod', 'Notifier'),
  signals('Signals', 'Computed');

  const StackType(this.label, this.pattern);
  final String label;
  final String pattern;
}

/// Broadcast user input only. Each implementation has a separate data source,
/// load guard, optimistic state and retry path.
class Comparison {
  final fluquery = FluQueryOrders(Warehouse());
  final bloc = OrderBloc(Warehouse());
  final provider = OrderModel(Warehouse());
  final riverpod = ProviderContainer();
  final signals = OrderSignals(Warehouse());

  Warehouse server(StackType stack) => switch (stack) {
    StackType.fluquery => fluquery.api,
    StackType.bloc => bloc.api,
    StackType.provider => provider.api,
    StackType.riverpod => riverpod.read(warehouseProvider),
    StackType.signals => signals.api,
  };

  Orders snapshot(StackType stack) => switch (stack) {
    StackType.fluquery => fluquery.state,
    StackType.bloc => bloc.state,
    StackType.provider => provider.state,
    StackType.riverpod => riverpod.read(ordersProvider),
    StackType.signals => signals.state.value,
  };

  void load() {
    fluquery.load();
    bloc.add(LoadPage());
    provider.load();
    riverpod.read(ordersProvider.notifier).load();
    signals.load();
  }

  void toggle(int id) {
    fluquery.toggle(id);
    bloc.add(TogglePacked(id));
    provider.toggle(id);
    riverpod.read(ordersProvider.notifier).toggle(id);
    signals.toggle(id);
  }

  void dispose() {
    fluquery.dispose();
    bloc.close();
    provider.dispose();
    riverpod.dispose();
    signals.dispose();
  }
}
