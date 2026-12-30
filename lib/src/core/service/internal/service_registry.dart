import '../../common/common.dart';
import '../service.dart';
import '../service_key.dart';

/// Registrations belong to one scope. The owner resolves its own singletons.
class ServiceRegistry {
  final singletons = <ServiceKey, ServiceRegistration>{};
  final factories = <ServiceKey, ServiceRegistration>{};

  void register(ServiceKey key, ServiceRegistration registration,
      {bool factory = false}) {
    final entries = factory ? factories : singletons;
    if (entries.containsKey(key)) {
      FluQueryLogger.warn('Already registered $key. Overwriting.');
    }
    entries[key] = registration;
  }

  Iterable<ServiceKey> get eager => singletons.keys.where(
        (key) => !singletons[key]!.lazy,
      );
}
