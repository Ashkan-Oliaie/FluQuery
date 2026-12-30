import 'package:fluquery_example/sdk_material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:fluquery/fluquery.dart';
import '../../api/api_client.dart';
import '../../constants/query_keys.dart';
import '../shared/shared.dart';
import 'widgets/info_banner.dart';
import 'widgets/optimistic_todos_list.dart';

class OptimisticUpdateExample extends HookWidget {
  const OptimisticUpdateExample({super.key, this.save});

  final Future<Todo> Function(Todo)? save;

  @override
  Widget build(BuildContext context) {
    final saving = useIsMutating(mutationKey: const ['toggle']) > 0;
    final accentColor = Theme.of(context).colorScheme.primary;

    final todosQuery = useQuery<List<Todo>, Object>(
      queryKey: QueryKeys.todos,
      queryFn: (_) => ApiClient.getTodos(),
      refetchOnWindowFocus: !saving,
      refetchOnReconnect: !saving,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Optimistic Updates'),
        actions: [
          IconButton(
            icon: todosQuery.isFetching
                ? SmallSpinner(color: accentColor)
                : const Icon(Icons.refresh),
            onPressed: todosQuery.isFetching || saving
                ? null
                : () => todosQuery.refetch().ignore(),
          ),
        ],
      ),
      body: GradientBackground(
        child: Column(
          children: [
            const InfoBanner(),
            Expanded(
              child: OptimisticTodosList(
                query: todosQuery,
                save: save ??
                    (todo) => ApiClient.updateTodo(todo.id,
                        completed: todo.completed),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
