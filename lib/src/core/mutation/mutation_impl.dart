import 'dart:async';
import '../common/common.dart';
import 'mutation_state.dart';

/// Options for configuring a mutation
class MutationOptions<TData, TError, TVariables, TContext> {
  /// Function to perform the mutation
  final MutationFn<TData, TVariables> mutationFn;

  /// Called when mutation starts
  final TContext Function(TVariables variables)? onMutate;

  /// Called on mutation success
  final void Function(TData data, TVariables variables, TContext? context)?
      onSuccess;

  /// Called on mutation error
  final void Function(TError error, TVariables variables, TContext? context)?
      onError;

  /// Called when mutation settles (success or error)
  final void Function(
          TData? data, TError? error, TVariables variables, TContext? context)?
      onSettled;

  /// Number of retries on failure
  final int retry;

  /// Delay between retries
  final RetryDelayFn retryDelay;

  /// Network mode
  final NetworkMode networkMode;

  /// Mutation key for filtering and tracking pending operations
  final List<dynamic>? mutationKey;

  /// Metadata
  final Map<String, dynamic> meta;

  const MutationOptions({
    required this.mutationFn,
    this.onMutate,
    this.onSuccess,
    this.onError,
    this.onSettled,
    this.retry = 0,
    this.retryDelay = defaultRetryDelay,
    this.networkMode = NetworkMode.online,
    this.mutationKey,
    this.meta = const {},
  });
}

/// A Mutation manages the state and lifecycle of a mutation operation
class Mutation<TData, TError, TVariables, TContext> {
  final String mutationId;
  final void Function(Mutation)? _onUpdate;
  final bool Function()? _isOnline;
  MutationOptions<TData, TError, TVariables, TContext> _options;
  MutationState<TData, TError, TVariables, TContext> _state;

  int _latestSubmission = 0;
  int _inFlight = 0;

  /// Includes older submissions even after the newest submission settles.
  int get pendingCount => _inFlight == 0 && _state.isPending ? 1 : _inFlight;

  // Use dynamic observer type to avoid web cast issues
  final List<void Function(dynamic)> _observers = [];

  Mutation({
    required this.mutationId,
    required MutationOptions<TData, TError, TVariables, TContext> options,
    MutationState<TData, TError, TVariables, TContext>? initialState,
    void Function(Mutation)? onUpdate,
    bool Function()? isOnline,
  })  : _onUpdate = onUpdate,
        _isOnline = isOnline,
        _options = options,
        _state = initialState ??
            MutationState<TData, TError, TVariables, TContext>();

  /// Current state
  MutationState<TData, TError, TVariables, TContext> get state => _state;

  /// Current options
  MutationOptions<TData, TError, TVariables, TContext> get options => _options;

  /// Update options
  void setOptions(
      MutationOptions<TData, TError, TVariables, TContext> options) {
    _options = options;
  }

  /// Add an observer
  void addObserver(void Function(dynamic) observer) {
    _observers.add(observer);
  }

  /// Remove an observer
  void removeObserver(void Function(dynamic) observer) {
    _observers.remove(observer);
  }

  /// Notify all observers
  void _notifyObservers() {
    _onUpdate?.call(this);
    for (final observer in _observers.toList()) {
      observer(_state);
    }
  }

  /// Update state
  void _setState(MutationState<TData, TError, TVariables, TContext> newState) {
    _state = newState;
    _notifyObservers();
  }

  // The view follows the newest submission. Each call still resolves its
  // own future and runs its callbacks, including an older row's rollback.
  void _finish(
      int id, MutationState<TData, TError, TVariables, TContext> next) {
    _inFlight--;
    if (id == _latestSubmission) _state = next;
    _notifyObservers();
  }

  /// Execute a mutation. Overlapping calls share a view of the most recent
  /// submission. Use [pendingCount] to track all operations still in progress.
  Future<Object?> mutate(TVariables variables) async {
    final options = _options;
    final id = ++_latestSubmission;
    _inFlight++;
    TContext? context;
    Object? data;
    final previousData = _state.rawData;
    final submittedAt = DateTime.now();
    MutationState<TData, TError, TVariables, TContext> snapshot() =>
        MutationState<TData, TError, TVariables, TContext>(
          data: previousData,
          status: MutationStatus.pending,
          variables: variables,
          context: context,
          submittedAt: submittedAt,
        );

    try {
      if (options.networkMode == NetworkMode.always ||
          (options.networkMode == NetworkMode.offlineFirst &&
              _isOnline?.call() == false)) {
        throw StateError('Mutation blocked by network policy');
      }
      context = options.onMutate?.call(variables);
      if (id == _latestSubmission) _setState(snapshot());

      FluQueryLogger.debug('Mutation started: $mutationId');

      int failureCount = 0;

      while (true) {
        try {
          final dynamic result = await options.mutationFn(variables);
          data = result as Object?;
          break;
        } catch (error) {
          failureCount++;
          if (failureCount > options.retry) {
            rethrow;
          }
          await Future.delayed(options.retryDelay(failureCount - 1, error));
        }
      }
    } catch (error, stackTrace) {
      FluQueryLogger.error('Mutation error: $mutationId', error, stackTrace);
      _finish(id, snapshot().withError(error));
      final dynamic typedError = error;
      try {
        options.onError?.call(typedError, variables, context);
      } finally {
        options.onSettled?.call(null, typedError, variables, context);
      }
      rethrow;
    }

    // A failed UI callback must never turn a confirmed write into a rollback.
    _finish(id, snapshot().withSuccess(data));
    FluQueryLogger.debug('Mutation success: $mutationId');
    final dynamic typedData = data;
    try {
      options.onSuccess?.call(typedData, variables, context);
    } finally {
      options.onSettled?.call(typedData, null, variables, context);
    }
    return data;
  }

  /// Clear the displayed result. Older requests can still settle and run
  /// their callbacks, but cannot repopulate this view.
  void reset() {
    _latestSubmission++;
    _setState(MutationState<TData, TError, TVariables, TContext>());
  }
}
