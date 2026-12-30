import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../core/service/computed_state.dart';
import '../core/service/services.dart';
import '../widgets/service_scope.dart';

/// Read a service from the nearest [ServiceScope] or query client.
/// Use a selection to subscribe to state changes.
T useService<T extends Service>({String? key}) =>
    ServiceScope.of(useContext()).getSync<T>(name: key);

/// Hooks with the state type inferred from the service instance.
extension ServiceHooks<S> on StatefulService<S> {
  /// Rebuild on any state change.
  S useWatch() => useValueListenable(stateListenable);

  /// Rebuild only when the selected value changes. For example,
  /// `final count = useService<Cart>().useSelect((s) => s.items.length);`
  R useSelect<R>(R Function(S state) selector, {bool Function(R, R)? equals}) =>
      use(_Selection<R>(stateListenable, () => selector(state), equals));

  /// Observe transitions without rebuilding or replaying the initial value.
  /// The callback is synchronous. For navigation during a build, schedule a
  /// post-frame callback and check that the context is still mounted.
  void useListener(void Function(S previous, S current) listener,
      {bool Function(S previous, S current)? when}) {
    final callback = useRef(listener)..value = listener;
    final predicate = useRef(when)..value = when;
    final source = stateListenable;
    useEffect(() {
      var previous = source.value;
      void changed() {
        final before = previous;
        final current = source.value;
        previous = current;
        if (predicate.value?.call(before, current) ?? true) {
          callback.value(before, current);
        }
      }

      source.addListener(changed);
      return () => source.removeListener(changed);
    }, [source]);
  }
}

/// Select state from a service. The instance method on [ServiceHooks] also
/// supports type inference when the caller already has the service.
R useSelect<TService extends StatefulService<TState>, TState, R>(
  R Function(TState state) selector, {
  String? key,
}) =>
    useService<TService>(key: key).useSelect(selector);

/// Select a single item by ID. A missing ID yields null.
T? useSelectItem<TService extends StatefulService<TState>, TState, T, TId>(
  List<T> Function(TState state) listSelector,
  TId id,
  TId Function(T item) getId, {
  String? key,
}) =>
    useSelect<TService, TState, T?>((state) {
      for (final item in listSelector(state)) {
        if (getId(item) == id) return item;
      }
      return null;
    }, key: key);

/// Select the ordered IDs and skip rebuilds when only row content changes.
List<TId>
    useSelectIds<TService extends StatefulService<TState>, TState, T, TId>(
  List<T> Function(TState state) listSelector,
  TId Function(T item) getId, {
  String? key,
}) =>
        useSelect<TService, TState, List<TId>>(
          (state) => listSelector(state).map(getId).toList(),
          key: key,
        );

/// A selective reader for ordinary widgets. The selector must read from the
/// supplied service. For multiple sources use a [ComputedState] instead.
class ServiceSelector<T extends StatefulService<Object?>, R>
    extends HookWidget {
  const ServiceSelector({
    super.key,
    required this.select,
    required this.builder,
    this.name,
    this.equals,
    this.child,
  });

  final String? name;
  final R Function(T service) select;
  final bool Function(R, R)? equals;
  final Widget Function(BuildContext context, R value, Widget? child) builder;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final service = useService<T>(key: name);
    final selected = use(
        _Selection<R>(service.stateListenable, () => select(service), equals));
    return builder(context, selected, child);
  }
}

// Keep one subscription across builds, even for inline selectors. A rebuild
// replaces the closure and immediately re-evaluates captured inputs.
class _Selection<R> extends Hook<R> {
  const _Selection(this.source, this.read, this.equals);

  final Listenable source;
  final R Function() read;
  final bool Function(R, R)? equals;

  @override
  HookState<R, _Selection<R>> createState() => _SelectionState<R>();
}

class _SelectionState<R> extends HookState<R, _Selection<R>> {
  late R _value;

  @override
  void initHook() {
    super.initHook();
    _value = hook.read();
    hook.source.addListener(_changed);
  }

  @override
  void didUpdateHook(_Selection<R> oldHook) {
    super.didUpdateHook(oldHook);
    if (!identical(oldHook.source, hook.source)) {
      oldHook.source.removeListener(_changed);
      hook.source.addListener(_changed);
    }
    _value = hook.read();
  }

  void _changed() {
    final next = hook.read();
    if (!(hook.equals ?? sameSelection<R>)(_value, next)) {
      setState(() => _value = next);
    }
  }

  @override
  R build(BuildContext context) => _value;

  @override
  void dispose() {
    hook.source.removeListener(_changed);
    super.dispose();
  }
}
