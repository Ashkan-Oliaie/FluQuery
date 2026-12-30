import '../service_key.dart';
import '../service_ref.dart';

/// Constructor recursion is tracked by type and name, scoped to one owner.
class ResolutionContext {
  final _constructing = <ServiceKey>{};

  T create<T>(ServiceKey key, T Function() build) {
    if (!_constructing.add(key)) {
      throw CircularDependencyException(
        [..._constructing.map((k) => k.type), key.type],
      );
    }
    try {
      return build();
    } finally {
      _constructing.remove(key);
    }
  }
}
