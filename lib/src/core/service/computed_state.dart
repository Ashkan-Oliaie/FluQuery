import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Selection semantics shared by computed values and service subscriptions.
/// Collection elements are compared with ==. Replace mutable values on change.
bool sameSelection<T>(T a, T b) {
  if (identical(a, b) || a == b) return true;
  if (a is List && b is List) return listEquals(a, b);
  if (a is Map && b is Map) return mapEquals(a, b);
  if (a is Set && b is Set) return setEquals(a, b);
  return false;
}

/// A read-only projection of one or more explicit dependencies.
///
/// The computation must be synchronous and free of side effects. Multiple
/// readers share one cached result and a single listener per source. Without
/// listeners, [value] computes on demand and retains no subscriptions.
class ComputedState<T> extends ChangeNotifier implements ValueListenable<T> {
  ComputedState(Iterable<Listenable> sources, this._compute,
      {bool Function(T, T)? equals})
      : _sources = LinkedHashSet<Listenable>.identity()..addAll(sources),
        _equals = equals ?? sameSelection;

  final Set<Listenable> _sources;
  final T Function() _compute;
  final bool Function(T, T) _equals;
  late T _cached;

  @override
  T get value => hasListeners ? _cached : _compute();

  void _refresh() {
    if (!hasListeners) return;
    final next = _compute();
    if (_equals(_cached, next)) return;
    _cached = next;
    notifyListeners();
  }

  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) {
      _cached = _compute();
      for (final source in _sources) {
        source.addListener(_refresh);
      }
    }
    super.addListener(listener);
  }

  void _detach() {
    for (final source in _sources) {
      source.removeListener(_refresh);
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    final wasActive = hasListeners;
    super.removeListener(listener);
    if (wasActive && !hasListeners) _detach();
  }

  @override
  void dispose() {
    if (hasListeners) _detach();
    super.dispose();
  }
}
