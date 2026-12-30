import 'package:fluquery_example/sdk_material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:fluquery/fluquery.dart';
import '../../../constants/query_keys.dart';
import '../../../api/api_client.dart';
import '../../shared/shared.dart';
import 'optimistic_todo_tile.dart';

class OptimisticTodosList extends StatelessWidget {
  final QueryResult<List<Todo>, Object> query;
  final Future<Todo> Function(Todo) save;

  const OptimisticTodosList({
    super.key,
    required this.query,
    required this.save,
  });

  @override
  Widget build(BuildContext context) {
    if (query.isLoading) {
      return const LoadingIndicator();
    }

    if (query.isError) {
      return Center(
        child: Text(
          'Error: ${query.error}',
          style: const TextStyle(color: Colors.red),
        ),
      );
    }

    final todos = query.data ?? [];
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: todos.length,
      itemBuilder: (context, index) {
        final todo = todos[index];
        return _OptimisticRow(key: ValueKey(todo.id), todo: todo, save: save);
      },
    );
  }
}

class _OptimisticRow extends HookWidget {
  const _OptimisticRow({super.key, required this.todo, required this.save});

  final Todo todo;
  final Future<Todo> Function(Todo) save;

  @override
  Widget build(BuildContext context) {
    final client = useQueryClient();
    final mutationKey = ['toggle', todo.id];
    final pending = useIsMutating(mutationKey: mutationKey) > 0;

    // Always patch the latest list so another row's save survives a rollback.
    void replace(Todo value) {
      final current = client.getQueryData<List<Todo>>(QueryKeys.todos);
      if (current == null) return;
      client.setQueryData<List<Todo>>(QueryKeys.todos, [
        for (final item in current) item.id == value.id ? value : item,
      ]);
    }

    final toggle = useMutation<Todo, Object, Todo, Todo>(
      mutationKey: mutationKey,
      mutationFn: save,
      onMutate: (updated) {
        client.cancelQueries(queryKey: QueryKeys.todos);
        replace(updated);
        return todo;
      },
      onSuccess: (confirmed, _, __) => replace(confirmed),
      onError: (error, _, previous) {
        if (previous != null) replace(previous);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content:
                    Text('Could not save "${todo.title}". Change undone.')),
          );
        }
      },
    );
    return OptimisticTodoTile(
      todo: todo,
      isUpdating: pending,
      onToggle: () {
        if (client.isMutating(mutationKey: mutationKey)) return;
        // onError above handles a failed save.
        toggle.mutate(todo.copyWith(completed: !todo.completed)).ignore();
      },
    );
  }
}
