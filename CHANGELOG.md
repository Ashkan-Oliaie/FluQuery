# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.4.0] - 2026-12-30

FluQuery now covers app state, server-state management and dependency injection in one Flutter library. Start with **Daybreak Coffee** in the example gallery to see the three work together.

### Added

- Own app, session or route services with `ServiceScope`. Inject plain Dart contracts through `bind` and `ref.read`, and override dependencies in a child scope.
- Subscribe with `service.useWatch()`, `service.useSelect()` or the `ServiceSelector` widget. Observe transitions with `service.useListener()` and derive values across services with `ComputedState`.
- Restore local state and serialize writes with `PersistedService` and an application-provided `StateStorage`.
- Edit matching rows in loaded pages with `InfiniteQuery.updateItems`. In-flight page appends and prepends preserve those edits.
- Try a standalone coffee shop, a scoped task manager and an updated five-library order queue. See the [whole-app guide](https://github.com/Ashkan-Oliaie/FluQuery/blob/main/doc/whole-app-state.md).

### Fixed

- Re-evaluate selectors when captured inputs change. Detach listeners when readers change services or leave the tree. Missing items return null while selector errors now surface.
- Share parent singletons and pending initialization across child scopes. Detect circular dependencies across asynchronous startup, clean up failed setup and dispose replaced service containers.
- Keep the last working services when overlapping replacements fail. Wait for startup and pending storage writes on disposal. Save changes made by listeners during state restoration.
- Order cache writes and deletions per storage key. Discard stale hydration results on clear so a delayed read cannot restore an earlier session.
- Keep the latest mutation result visible while tracking every pending submission. Run callbacks with their own results and avoid rolling back a confirmed save when a success callback throws.
- Require `platform` 3.1.0 or newer within the 3.x series so minimum dependency resolution works on Dart 3.
- Align the example's Android build with the pinned Flutter SDK and check a debug APK in CI.
- Keep Devtools usable on short screens and after rotation. Fit the debug actions within the panel width.

## [1.3.4] - 2026-12-30

### Fixed

- Share concurrent reads and discard late results after cancellation or a forced refresh. Preserve original errors for imperative callers and expose refresh failures with cached data.
- Escape query key segments, migrate older stored hashes and restore the matching storage prefix. Successful refreshes after hydration update storage.
- Apply client defaults and respect disabled observers, focus, reconnect, polling, network policy, structural sharing and error settings.
- Include infinite queries in invalidation, cancellation, loading counts, garbage collection and Devtools. Concurrent page requests share work.
- Release subscriptions when widgets change keys or clients. Update query and mutation counters as work starts and finishes. Filter mutations by key prefix.
- Use `package:web` for browser focus and visibility events. Update example dependencies and make initialization testable without a network.

### Added

- A runnable two-reader example, a guide to cache behavior and an architecture comparison with BLoC, Provider, Riverpod and Signals.
- A [five-library order queue](https://github.com/Ashkan-Oliaie/FluQuery/tree/main/tool/comparison) with a failed page, overlapping saves, row-level rollback, retry and an iOS simulator test.
- Regression tests, browser checks, JavaScript and WebAssembly example builds, and release checks in CI.
- An FVM pin for Flutter 3.50.4 and Dart 3.14.4 for contributors. The package still supports Flutter 3.32.

### Upgrading

Review non-default `networkMode` and `throwOnError` settings, which now take effect. A superseded fetch can complete with `QueryCancelledException`. See the [upgrade notes](doc/cache-behavior.md#upgrading-from-133).

## [1.3.3] - 2025-12-29

### Fixed
- Fix some service-related issues

### Added
- **Services**: Service layer for managing application state

## [1.3.2] - 2025-12-27

### Fixed
- Fix some service-related issues
- Remove store-related hooks

### Added
- **ViewModel**: Experimental ViewModel approach for managing application state
  - `ViewModelProvider` for managing ViewModel instances
  - `useViewModel` hook for getting a ViewModel
  - `useViewModelSelect` hook for selecting state from a ViewModel




## [1.3.1] - 2025-12-27

### Fixed
- Fix devtools issue in release builds


## [1.3.0] - 2025-12-27

### Fixed
- Add devtools to the project
- Fix issue with store ownership



## [1.2.0] - 2025-12-26

### Added(Experimental)
- **Services**: Service layer for managing application state
  - `Service` base class for creating services
  - `ServiceContainer` for managing service registration, resolution, and lifecycle
  - `ServiceRef` for dependency injection
  - `ServiceDisposedException` for handling service disposal
  - `ServiceStatus` for managing service status


## [1.1.1] - 2025-12-26

### Fixed
- Refine query client

## [1.1.0] - 2025-12-26

### Added
- **Persistence**: Persist query data to storage and restore on app restart
  - `useQuery` hook now supports `persist` option
  - `QueryClient` now supports `persister` option
  - `HiveCePersister` implementation for production use
  - `InMemoryPersister` implementation for testing
  - `PersistOptions` for configuring persistence


## [1.0.6] - 2024-12-26

### Fixed
- Fix issue with multiple query keys for the same query function


## [1.0.5] - 2024-12-25

### Added
- **QueryStore**: Persistent query stores that exist independently of widget lifecycle
  - Background polling without widgets
  - Never garbage collected (until disposed)
  - Stream-based subscriptions
  - Direct data manipulation (`setData`, `updateData`)
  - `client.createStore()` factory method
  - `client.getStore()`, `client.removeStore()` management
- **Query.subscribe()**: Subscribe to query state changes without widget lifecycle
- **client.subscribeToQuery()**: Lightweight subscription to any query

### Example
```dart
// Create a persistent store
final userStore = client.createStore<User, Object>(
  queryKey: ['user'],
  queryFn: fetchUser,
  refetchInterval: Duration(minutes: 5),
);

// Access anywhere
userStore.data;
userStore.subscribe((state) => print(state));
userStore.refetch();
userStore.dispose();
```

## [1.0.4] - 2024-12-25

### Fixed
- Fix `use_infinite_query.dart` issue

## [1.0.3] - 2024-12-25

### Fixed
- Bug fixes

## [1.0.2] - 2024-12-25

### Fixed
- Reduced `use_todo_mutations.dart` from 320 lines to 175 lines by removing unnecessary optimistic update complexity

## [1.0.1] - 2024-12-25

### Fixed
- **Polling**: Fixed interval changes not taking effect - `refetchInterval` now properly updates the polling timer when changed
- Lowered `flutter_lints` version to `^5.0.0` for broader SDK compatibility

### Added
- **Nested Queries Example**: Complex master-detail pattern demonstrating:
  - Per-item queries (each list item fetches its own data)
  - Modal with multiple dependent queries
  - Optimistic updates on subtasks
  - Cache invalidation cascading
  - Real-time activity tracking with auto-polling
- New backend endpoints for todo details, subtasks, and activities

### Changed
- Removed Docker files from repository (simplified to Dart-only backend)
- Updated documentation with expanded API endpoints

## [1.0.0] - 2024-12-25

### Added
- Initial release of FluQuery
- **Core Features:**
  - `useQuery` hook for data fetching with automatic caching
  - `useQuerySelect` hook for data fetching with transformation
  - `useMutation` hook for create/update/delete operations
  - `useInfiniteQuery` hook for paginated/infinite scroll queries
  - `useQueries` hook for parallel queries
  - `useQueryClient` hook to access the QueryClient
  - `useIsFetching` hook to check fetching state
  - `useIsMutating` hook to check mutation state
  - `useSimpleQuery` hook for simplified queries

- **Caching & Synchronization:**
  - Automatic query caching with configurable stale times
  - Garbage collection for unused cache entries
  - Cache invalidation and refetching
  - Manual cache manipulation via `setQueryData` and `getQueryData`

- **Background Refetching:**
  - Refetch on window/tab focus (web and mobile)
  - Refetch on network reconnection
  - Refetch on widget mount
  - Configurable polling intervals

- **Race Condition Handling:**
  - Automatic cancellation of stale requests
  - Query cancellation via `CancellationToken`
  - `cancelQueries` method for manual cancellation

- **Data Transformation:**
  - `select` function for transforming query data
  - `useQuerySelect` hook for select + query in one

- **Smooth Transitions:**
  - `keepPreviousData` option for smooth UI transitions
  - `isPreviousData` property to detect stale data display

- **Error Handling:**
  - Automatic retry with exponential backoff
  - Configurable retry count and delay
  - Error state management

- **Optimistic Updates:**
  - `onMutate` callback for optimistic updates
  - `onError` callback for rollback
  - `onSettled` callback for cleanup
  - `onSuccess` callback for cache updates

- **Widgets:**
  - `QueryClientProvider` for dependency injection
  - `QueryBuilder` widget as an alternative to hooks

- **Utilities:**
  - `QueryFocusManager` for app lifecycle management
  - `ConnectivityManager` for network state
  - `FluQueryLogger` for debug logging

### Example App
- Basic query example with loading/error states
- Mutation example with CRUD operations
- Infinite query example with pagination
- Dependent queries example
- Polling example with server time
- Optimistic updates example
- Race condition handling example (with 3 demos: Search, Filters, Cancellation)
- Advanced features example (with 3 demos: Select, Keep Previous Data, Comparison)

### Backend
- Simple Dart backend for testing (run with `dart run bin/server.dart`)
- In-memory database with todos, posts, users, comments
- Configurable artificial delays for race condition demos
