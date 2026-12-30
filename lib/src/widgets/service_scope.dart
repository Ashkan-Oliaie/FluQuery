import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/query/query.dart';
import '../core/query_client.dart';
import '../core/service/services.dart';
import 'query_client_provider.dart';

/// Owns a set of services for the lifetime of a widget subtree.
///
/// The nearest parent scope or initialized query client supplies inherited
/// services. Without either, this is a standalone root for local state.
/// Use a new [key] (for example a session ID) to replace the registrations.
/// An ordinary parent rebuild keeps existing services and subscriptions.
class ServiceScope extends StatefulWidget {
  const ServiceScope({
    super.key,
    required this.configure,
    required this.child,
    this.loading = const SizedBox.shrink(),
    this.errorBuilder,
  });

  final void Function(ServiceContainer services) configure;
  final Widget child;
  final Widget loading;
  final Widget Function(BuildContext context, Object error, StackTrace stack)?
      errorBuilder;

  /// Resolve the nearest scope without crossing into another query client.
  static ServiceContainer? maybeOf(BuildContext context) {
    final client = QueryClientProvider.maybeOf(context);
    final parent = context.dependOnInheritedWidgetOfExactType<_Services>();
    if (parent != null && identical(parent.client, client)) {
      return parent.container;
    }
    return client?.services;
  }

  static ServiceContainer of(BuildContext context) {
    final services = maybeOf(context);
    if (services == null) {
      throw StateError('Wrap this widget in ServiceScope or call '
          'QueryClient.initServices before mounting QueryClientProvider.');
    }
    return services;
  }

  @override
  State<ServiceScope> createState() => _ServiceScopeState();
}

class _ServiceScopeState extends State<ServiceScope> {
  QueryClient? _client;
  ServiceContainer? _parent;
  ServiceContainer? _scope;
  QueryCache? _ownedCache;
  late Future<void> _ready;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final client = QueryClientProvider.maybeOf(context);
    final parent = ServiceScope.maybeOf(context);
    if (_scope != null &&
        identical(client, _client) &&
        identical(parent, _parent)) {
      return;
    }
    _close();
    _client = client;
    _parent = parent;
    final scope = _scope = parent?.createScope() ??
        ServiceContainer(
          queryCache: client?.queryCache ?? (_ownedCache = QueryCache()),
          defaultOptions: client?.defaultOptions ?? DefaultQueryOptions(),
        );
    _ready = _open(scope);
  }

  Future<void> _open(ServiceContainer scope) async {
    try {
      widget.configure(scope);
      await scope.initialize();
    } catch (error, stack) {
      await scope.disposeAll();
      if (mounted && identical(scope, _scope) && widget.errorBuilder == null) {
        FlutterError.reportError(FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'fluquery',
          context: ErrorDescription('initializing a ServiceScope'),
        ));
      }
      rethrow;
    }
  }

  void _close() {
    final scope = _scope;
    final cache = _ownedCache;
    _scope = null;
    _ownedCache = null;
    if (scope != null) {
      unawaited(scope.disposeAll().whenComplete(() => cache?.dispose()));
    }
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final container = _scope!;
    return FutureBuilder<void>(
      key: ObjectKey(container),
      future: _ready,
      builder: (context, snapshot) {
        // A graph of lazy services needs no startup frame.
        if (!container.isInitialized &&
            snapshot.connectionState != ConnectionState.done) {
          return widget.loading;
        }
        if (snapshot.hasError) {
          return widget.errorBuilder?.call(
                context,
                snapshot.error!,
                snapshot.stackTrace ?? StackTrace.empty,
              ) ??
              ErrorWidget(snapshot.error!);
        }
        return _Services(
            container: container, client: _client, child: widget.child);
      },
    );
  }
}

class _Services extends InheritedWidget {
  const _Services({
    required this.container,
    required this.client,
    required super.child,
  });

  final ServiceContainer container;
  final QueryClient? client;

  @override
  bool updateShouldNotify(_Services oldWidget) =>
      !identical(container, oldWidget.container);
}

/// Read a command target without rebuilding on its state changes.
extension ServiceContext on BuildContext {
  T readService<T extends Service>({String? name}) =>
      ServiceScope.of(this).getSync<T>(name: name);
}
