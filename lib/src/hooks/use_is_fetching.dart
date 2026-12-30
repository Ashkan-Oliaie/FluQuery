import 'package:flutter_hooks/flutter_hooks.dart';
import '../core/common/common.dart';
import 'use_query_client.dart';

/// Number of in-flight requests, optionally restricted by query key prefix.
int useIsFetching({QueryKey? queryKey}) {
  final client = useQueryClient();
  useStream(client.queryCache.events);
  return client.fetchingCount(queryKey: queryKey);
}

/// Number of pending mutations, optionally restricted by mutation key prefix.
int useIsMutating({QueryKey? mutationKey}) {
  final client = useQueryClient();
  useStream(client.mutationCache.events);
  return client.mutatingCount(mutationKey: mutationKey);
}
