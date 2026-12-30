import 'dart:async';
import 'package:flutter/widgets.dart';
import '../core/common/common.dart';
import '../core/query/query.dart';
import '../core/query_client.dart';
import 'query_client_provider.dart';

/// Builder widget for queries (alternative to hooks)
class QueryBuilder<TData, TError> extends StatefulWidget {
  /// Unique key for the query
  final QueryKey queryKey;

  /// Function to fetch data
  final QueryFn<TData> queryFn;

  /// Builder function
  final Widget Function(BuildContext context, QueryResult<TData, TError> result)
      builder;

  /// Time after which data is considered stale
  final StaleTime? _staleTime;
  StaleTime get staleTime => _staleTime ?? StaleTime.zero;

  /// How long inactive query data remains in cache before removal
  final CacheTime? _cacheTime;
  CacheTime get cacheTime => _cacheTime ?? CacheTime.defaultTime;

  /// Whether the query is enabled
  final bool enabled;

  /// Polling interval
  final Duration? refetchInterval;

  /// Number of retries
  final int? _retry;
  int get retry => _retry ?? 3;

  /// Placeholder data
  final TData? placeholderData;

  const QueryBuilder({
    super.key,
    required this.queryKey,
    required this.queryFn,
    required this.builder,
    StaleTime? staleTime,
    CacheTime? cacheTime,
    this.enabled = true,
    this.refetchInterval,
    int? retry,
    this.placeholderData,
  })  : _staleTime = staleTime,
        _cacheTime = cacheTime,
        _retry = retry;

  @override
  State<QueryBuilder<TData, TError>> createState() =>
      _QueryBuilderState<TData, TError>();
}

class _QueryBuilderState<TData, TError>
    extends State<QueryBuilder<TData, TError>> {
  QueryClient? _client;
  QueryObserver<TData, TError>? _observer;
  StreamSubscription? _subscription;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final client = QueryClientProvider.of(context);
    if (client != _client) {
      _client = client;
      _setupObserver();
    }
  }

  QueryOptions<TData, TError> get _options => QueryOptions<TData, TError>(
        queryKey: widget.queryKey,
        queryFn: widget.queryFn,
        staleTime: widget._staleTime,
        cacheTime: widget._cacheTime,
        enabled: widget.enabled,
        refetchInterval: widget.refetchInterval,
        retry: widget._retry,
        placeholderData: widget.placeholderData != null
            ? PlaceholderValue(widget.placeholderData as TData)
            : null,
      );

  void _setupObserver() {
    _subscription?.cancel();
    _observer?.destroy();
    final observer = _observer = QueryObserver<TData, TError>(
      cache: _client!.queryCache,
      options: _options,
    );
    _subscription = observer.stream.listen((_) {
      if (mounted && identical(observer, _observer)) setState(() {});
    });
    observer.start().ignore();
  }

  @override
  void didUpdateWidget(QueryBuilder<TData, TError> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!QueryKeyUtils.equals(widget.queryKey, oldWidget.queryKey) ||
        widget.enabled != oldWidget.enabled) {
      _setupObserver();
    } else {
      _observer?.setOptions(_options);
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _observer?.destroy();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _observer!.currentResult!);
  }
}

/// Builder widget for mutations (alternative to hooks)
class MutationBuilder<TData, TError, TVariables> extends StatefulWidget {
  /// Function to perform mutation
  final Future<TData> Function(TVariables variables) mutationFn;

  /// Builder function
  final Widget Function(
    BuildContext context,
    Future<TData> Function(TVariables) mutate,
    MutationBuilderState<TData, TError, TVariables> state,
  ) builder;

  /// Called on success
  final void Function(TData data, TVariables variables)? onSuccess;

  /// Called on error
  final void Function(TError error, TVariables variables)? onError;

  /// Called when settled
  final void Function(TData? data, TError? error, TVariables variables)?
      onSettled;

  const MutationBuilder({
    super.key,
    required this.mutationFn,
    required this.builder,
    this.onSuccess,
    this.onError,
    this.onSettled,
  });

  @override
  State<MutationBuilder<TData, TError, TVariables>> createState() =>
      _MutationBuilderState<TData, TError, TVariables>();
}

/// State for MutationBuilder
class MutationBuilderState<TData, TError, TVariables> {
  final TData? data;
  final TError? error;
  final bool isIdle;
  final bool isPending;
  final bool isError;
  final bool isSuccess;
  final TVariables? variables;

  const MutationBuilderState({
    this.data,
    this.error,
    this.isIdle = true,
    this.isPending = false,
    this.isError = false,
    this.isSuccess = false,
    this.variables,
  });

  MutationBuilderState<TData, TError, TVariables> copyWith({
    TData? data,
    TError? error,
    bool? isIdle,
    bool? isPending,
    bool? isError,
    bool? isSuccess,
    TVariables? variables,
    bool clearData = false,
    bool clearError = false,
  }) {
    return MutationBuilderState(
      data: clearData ? null : (data ?? this.data),
      error: clearError ? null : (error ?? this.error),
      isIdle: isIdle ?? this.isIdle,
      isPending: isPending ?? this.isPending,
      isError: isError ?? this.isError,
      isSuccess: isSuccess ?? this.isSuccess,
      variables: variables ?? this.variables,
    );
  }
}

class _MutationBuilderState<TData, TError, TVariables>
    extends State<MutationBuilder<TData, TError, TVariables>> {
  MutationBuilderState<TData, TError, TVariables> _state =
      const MutationBuilderState();

  Future<TData> _mutate(TVariables variables) async {
    setState(() {
      _state = _state.copyWith(
        isIdle: false,
        isPending: true,
        isError: false,
        isSuccess: false,
        variables: variables,
        clearError: true,
      );
    });

    try {
      final data = await widget.mutationFn(variables);

      setState(() {
        _state = _state.copyWith(
          data: data,
          isIdle: false,
          isPending: false,
          isError: false,
          isSuccess: true,
        );
      });

      widget.onSuccess?.call(data, variables);
      widget.onSettled?.call(data, null, variables);

      return data;
    } catch (error) {
      final typedError = error as TError;
      setState(() {
        _state = _state.copyWith(
          error: typedError,
          isIdle: false,
          isPending: false,
          isError: true,
          isSuccess: false,
        );
      });

      widget.onError?.call(typedError, variables);
      widget.onSettled?.call(null, typedError, variables);

      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _mutate, _state);
  }
}
