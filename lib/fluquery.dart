/// A complete Flutter state management library with built-in server-state
/// management and dependency injection.
///
/// Give each feature a lifetime with [ServiceScope]. Use
/// [ServiceContainer.bind] to supply plain Dart interfaces and
/// [ServiceContainer.register] to create services the scope will dispose.
///
/// Manage shared app state with [StatefulService], derive values with
/// [ComputedState] and rebuild selected parts of a view with [ServiceSelector]
/// or [ServiceHooks.useSelect].
///
/// Share server reads by key with [QueryClient], [useQuery] and [QueryBuilder].
/// Use [useInfiniteQuery] for pagination and [useMutation] for writes.
/// Your app chooses how to roll back optimistic edits and resolve conflicts.
library;

// Core modules (using barrel exports)
export 'src/core/common/common.dart';
export 'src/core/query/query.dart' hide DefaultQueryOptions;
export 'src/core/mutation/mutation.dart';
export 'src/core/persistence/persistence.dart' hide PersistenceManager;
export 'src/core/service/services.dart';
export 'src/core/query_client.dart';

// Widgets
export 'src/widgets/query_client_provider.dart';
export 'src/widgets/service_scope.dart';
export 'src/widgets/query_builder.dart';

// Hooks
export 'src/hooks/use_query_client.dart';
export 'src/hooks/use_query.dart';
export 'src/hooks/use_mutation.dart';
export 'src/hooks/use_infinite_query.dart';
export 'src/hooks/use_is_fetching.dart';
export 'src/hooks/use_queries.dart';
export 'src/hooks/use_service.dart';

// Utilities
export 'src/utils/focus_manager.dart';
export 'src/utils/connectivity_manager.dart';

// Devtools
export 'src/devtools/devtools.dart';
