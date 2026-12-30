import 'package:flutter_bloc/flutter_bloc.dart';

import 'orders.dart';

sealed class OrderEvent {}

class LoadPage extends OrderEvent {}

class TogglePacked extends OrderEvent {
  TogglePacked(this.id);
  final int id;
}

class OrderBloc extends Bloc<OrderEvent, Orders> {
  OrderBloc(this.api) : super(const Orders()) {
    on<LoadPage>(_load);
    on<TogglePacked>(_toggle);
  }

  final Warehouse api;

  Future<void> _load(LoadPage event, Emitter<Orders> emit) async {
    final cursor = state.next;
    if (state.loading || cursor == null) return;
    emit(state.reading());
    try {
      final page = await api.page(cursor);
      if (!emit.isDone) emit(state.append(page));
    } on RequestFailed {
      if (!emit.isDone) emit(state.reading(failed: true));
    }
  }

  // Keep different IDs concurrent, even while a page is arriving.
  Future<void> _toggle(TogglePacked event, Emitter<Orders> emit) async {
    if (state.saving.contains(event.id)) return;
    final previous = state.byId(event.id);
    final change = previous.toggle();
    emit(state.replace(change, pending: true));
    try {
      final saved = await api.save(change);
      if (!emit.isDone) emit(state.replace(saved));
    } on RequestFailed {
      if (!emit.isDone) emit(state.replace(previous, failed: true));
    }
  }
}
