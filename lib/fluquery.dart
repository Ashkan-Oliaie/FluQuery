/// FluQuery shares server data between Flutter widgets and Dart callers.
///
/// A [QueryClient] caches results by key. Read them with [useQuery] or
/// [QueryBuilder], and invalidate matching keys after a successful write.
/// Optional persistence restores cached reads. Applications supply their own
/// optimistic rollback and offline write policies.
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
