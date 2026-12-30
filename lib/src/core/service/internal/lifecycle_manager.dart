import 'dart:async';

import '../service.dart';
import '../service_key.dart';
import '../service_ref.dart';

/// Each initializer runs once per instance. Track awaited dependencies across
/// async gaps so concurrent initializers cannot silently wait on one another.
class LifecycleManager {
  final _pending = Map<Service, Future<void>>.identity();
  final _waiting = <ServiceKey, Set<ServiceKey>>{};

  Future<void> initializeWithLock(ServiceKey key, Service service,
      {bool background = false}) async {
    if (service.isInitialized) return;
    final source = background ? null : Zone.current[this] as ServiceKey?;
    final edges = _waiting[source];
    if (source != null && edges != null) {
      final path = _path(key, source, {});
      if (path != null) {
        throw CircularDependencyException(
          [source.type, ...path.map((entry) => entry.type)],
        );
      }
      edges.add(key);
    }
    try {
      var future = _pending[service];
      if (future == null) {
        final completion = Completer<void>();
        future = _pending[service] = completion.future;
        _waiting[key] = {};
        // Publish the future before onInit can request another service.
        completion.complete(runZoned(() async {
          try {
            await service.initialize();
          } finally {
            _waiting.remove(key);
            _pending.remove(service);
          }
        }, zoneValues: {this: key}));
      }
      await future;
    } finally {
      edges?.remove(key);
    }
  }

  List<ServiceKey>? _path(
      ServiceKey from, ServiceKey target, Set<ServiceKey> seen) {
    if (from == target) return [target];
    if (!seen.add(from)) return null;
    for (final next in _waiting[from] ?? const <ServiceKey>{}) {
      final path = _path(next, target, seen);
      if (path != null) return [from, ...path];
    }
    return null;
  }

  Future<void> settle(Service service) async {
    // The original caller receives initialization errors. Cleanup still runs.
    await _pending[service]?.catchError((_) {});
  }

  Future<void> waitForPendingInitializations() async {
    while (_pending.isNotEmpty) {
      await Future.wait(_pending.keys.toList().map(settle));
    }
  }
}
