import 'dart:async';

import '../common/common.dart';
import '../query/query.dart';
import 'internal/internal.dart';
import 'service.dart';
import 'service_key.dart';
import 'service_ref.dart';

/// Owns services registered in one scope. Children share inherited singletons
/// and can shadow individual registrations without modifying their parent.
class ServiceContainer implements ServiceRef {
  ServiceContainer({
    required this.queryCache,
    required this.defaultOptions,
    ServiceContainer? parent,
  }) : _parent = parent;

  final QueryCache queryCache;
  final DefaultQueryOptions defaultOptions;
  final ServiceContainer? _parent;
  final _registry = ServiceRegistry();
  final _lifecycle = LifecycleManager();
  final _resolution = ResolutionContext();
  final _factoryResolution = ResolutionContext();
  final _instances = <ServiceKey, Service>{};
  Future<void>? _initializing;
  Future<void>? _disposing;
  bool _initialized = false;

  bool get isInitialized => _initialized;

  /// Locally owned, unnamed instances for inspection.
  Iterable<Service> get instances => _instances.entries
      .where((entry) => !entry.key.isNamed)
      .map((entry) => entry.value);

  /// Locally owned, named instances grouped by type.
  Map<Type, Map<String, Service>> get namedInstances {
    final result = <Type, Map<String, Service>>{};
    for (final entry in _instances.entries) {
      final key = entry.key;
      if (key.name != null) {
        (result[key.type] ??= {})[key.name!] = entry.value;
      }
    }
    return Map.unmodifiable(result);
  }

  int get registeredCount =>
      _registry.singletons.length + (_parent?.registeredCount ?? 0);
  int get factoryCount =>
      _registry.factories.length + (_parent?.factoryCount ?? 0);

  /// Register a singleton. Eager services finish setup during [initialize].
  void register<T extends Service>(ServiceFactory<T> factory,
      {bool lazy = true}) {
    _registry.register(
        ServiceKey(T), ServiceRegistration<T>(factory: factory, lazy: lazy));
  }

  /// Register an independent singleton under [name].
  void registerNamed<T extends Service>(String name, ServiceFactory<T> factory,
      {bool lazy = true}) {
    _registry.register(ServiceKey(T, name),
        ServiceRegistration<T>(factory: factory, lazy: lazy));
  }

  /// Supply a plain Dart dependency by its contract. The caller retains
  /// ownership. Retrieve it in constructors with `ref.read<MyInterface>()`.
  void bind<T extends Object>(T value, {String? name}) {
    if (name == null) {
      register<_Binding<T>>((_) => _Binding(value));
    } else {
      registerNamed<_Binding<T>>(name, (_) => _Binding(value));
    }
  }

  /// Create a fresh instance per [create] call. The caller initializes and
  /// disposes factory instances.
  void registerFactory<T extends Service>(ServiceFactory<T> factory,
      {String? name}) {
    _registry.register(
        ServiceKey(T, name), ServiceRegistration<T>(factory: factory),
        factory: true);
  }

  /// Remove a local singleton registration and dispose its instance.
  Future<void> unregister<T extends Service>({String? name}) async {
    _registry.singletons.remove(ServiceKey(T, name));
    await dispose<T>(name: name);
  }

  ServiceContainer _owner(ServiceKey key) {
    if (_registry.singletons.containsKey(key)) return this;
    if (_parent != null) return _parent._owner(key);
    throw ServiceNotFoundException(key.type, name: key.name);
  }

  Service _resolve(ServiceKey key) {
    final existing = _instances[key];
    if (existing != null && !existing.isDisposed) return existing;
    final registration = _registry.singletons[key]!;
    return _instances[key] =
        _resolution.create(key, () => registration.factory(this)..setRef(this));
  }

  /// Resolve and wait for async initialization in the registration's scope.
  @override
  Future<T> get<T extends Service>({String? name}) async {
    final key = ServiceKey(T, name);
    final owner = _owner(key);
    final service = owner._resolve(key) as T;
    await owner._lifecycle.initializeWithLock(key, service);
    return service;
  }

  /// Synchronous reads do not wait for async setup. Register services with
  /// asynchronous prerequisites eagerly or await [get] before reading them.
  @override
  T getSync<T extends Service>({String? name}) {
    final key = ServiceKey(T, name);
    final owner = _owner(key);
    final service = owner._resolve(key) as T;
    if ((owner._initialized || owner._initializing != null) &&
        !service.isInitialized) {
      owner._lifecycle
          .initializeWithLock(key, service, background: true)
          .catchError((Object error, StackTrace stack) {
        FluQueryLogger.error(
            'Async initialization failed for $key', error, stack);
      });
    }
    return service;
  }

  ServiceRegistration? _factory(ServiceKey key) =>
      _registry.factories[key] ?? _parent?._factory(key);

  @override
  T create<T extends Service>({String? name}) {
    final key = ServiceKey(T, name);
    final registration = _factory(key);
    if (registration == null) {
      throw ServiceNotFoundException(T,
          name: name, message: 'Factory $key is not registered.');
    }
    return _factoryResolution.create(
        key, () => (registration.factory(this)..setRef(this)) as T);
  }

  @override
  bool has<T extends Service>({String? name}) {
    final key = ServiceKey(T, name);
    return _registry.singletons.containsKey(key) ||
        _registry.factories.containsKey(key) ||
        (_parent?.has<T>(name: name) ?? false);
  }

  bool isInstantiated<T extends Service>({String? name}) {
    final key = ServiceKey(T, name);
    if (_registry.singletons.containsKey(key)) {
      return _instances.containsKey(key);
    }
    return _parent?.isInstantiated<T>(name: name) ?? false;
  }

  /// Wait for eager and already resolved local services. Concurrent callers
  /// share startup, including dependencies requested by onInit.
  Future<void> initialize() {
    if (_initialized) return Future.value();
    if (_initializing != null) return _initializing!;
    if (_instances.isEmpty && _registry.eager.isEmpty) {
      _initialized = true;
      return Future.value();
    }
    final ready = Completer<void>();
    _initializing = ready.future;
    ready.complete(_start().whenComplete(() => _initializing = null));
    return ready.future;
  }

  Future<void> _start() async {
    for (final key in {..._registry.eager, ..._instances.keys}) {
      await _lifecycle.initializeWithLock(key, _resolve(key));
    }
    _initialized = true;
  }

  /// Dispose a local service. Inherited instances belong to their parent.
  Future<void> dispose<T extends Service>({String? name}) async {
    final key = ServiceKey(T, name);
    final instance = _instances[key];
    if (instance == null) return;
    await _lifecycle.settle(instance);
    if (identical(_instances[key], instance)) {
      _instances.remove(key);
      await instance.dispose();
    }
  }

  /// Dispose local services in reverse creation order.
  Future<void> disposeAll() =>
      _disposing ??= _disposeAll().whenComplete(() => _disposing = null);

  Future<void> _disposeAll() async {
    await _initializing?.catchError((_) {});
    await _lifecycle.waitForPendingInitializations();
    for (final service in _instances.values.toList().reversed) {
      try {
        await service.dispose();
      } catch (error, stack) {
        FluQueryLogger.error(
            'Error disposing ${service.runtimeType}', error, stack);
      }
    }
    _instances.clear();
    _initialized = false;
  }

  /// Reset or dispose a local service, leaving its registration in place.
  Future<void> reset<T extends Service>(
      {String? name, bool recreate = false}) async {
    if (recreate) return dispose<T>(name: name);
    final instance = _instances[ServiceKey(T, name)];
    if (instance == null) return;
    await _lifecycle.settle(instance);
    await instance.reset();
  }

  Future<void> resetAll({bool recreate = false}) async {
    if (recreate) {
      await disposeAll();
      await initialize();
      return;
    }
    for (final service in _instances.values.toList()) {
      await _lifecycle.settle(service);
      try {
        await service.reset();
      } catch (error, stack) {
        FluQueryLogger.error(
            'Error resetting ${service.runtimeType}', error, stack);
      }
    }
  }

  /// A child can supply a fake or a feature-local controller. Its inherited
  /// singletons continue resolving their dependencies in the original scope.
  ServiceContainer createScope() => ServiceContainer(
      queryCache: queryCache, defaultOptions: defaultOptions, parent: this);
}

// The wrapper participates in lookup without taking ownership of its value.
class _Binding<T extends Object> extends Service {
  _Binding(this.value);
  final T value;
}

/// Read plain dependencies bound with [ServiceContainer.bind].
extension ServiceBindings on ServiceRef {
  T read<T extends Object>({String? name}) {
    if (!has<_Binding<T>>(name: name)) {
      throw ServiceNotFoundException(T, name: name);
    }
    return getSync<_Binding<T>>(name: name).value;
  }
}
