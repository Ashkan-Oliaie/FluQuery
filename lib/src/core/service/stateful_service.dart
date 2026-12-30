import 'package:flutter/foundation.dart';
import 'computed_state.dart';
import 'service.dart';

/// A service with reactive state and selector support.
///
/// ```dart
/// class CartService extends StatefulService<CartState> {
///   CartService() : super(const CartState());
///
///   void addItem(CartItem item) {
///     state = state.copyWith(items: [...state.items, item]);
///   }
/// }
///
/// // In widget:
/// final items = useSelect<CartService, CartState, List<CartItem>>(
///   (s) => s.items,
/// );
/// ```
abstract class StatefulService<TState> extends Service {
  final _stateNotifier = _StateNotifier<TState>();

  StatefulService(TState initialState) {
    _stateNotifier._value = initialState;
  }

  TState get state => _stateNotifier.value;

  set state(TState newState) {
    if (_stateNotifier._value != newState) {
      _stateNotifier._value = newState;
      _stateNotifier.notifyListeners();
    }
  }

  void updateState(TState Function(TState current) transformer) {
    state = transformer(state);
  }

  ValueListenable<TState> get stateListenable => _stateNotifier;

  /// Select a part of state. Only notifies when selected value changes.
  ValueListenable<R> select<R>(R Function(TState state) selector) {
    return ComputedState<R>([_stateNotifier], () => selector(state));
  }

  @override
  Future<void> onDispose() async {
    _stateNotifier.dispose();
    await super.onDispose();
  }
}

class _StateNotifier<T> extends ChangeNotifier implements ValueListenable<T> {
  late T _value;

  @override
  T get value => _value;

  @override
  void notifyListeners() => super.notifyListeners();
}
