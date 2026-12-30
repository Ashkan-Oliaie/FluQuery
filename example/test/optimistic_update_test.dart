import 'dart:async';

import 'package:fluquery_example/sdk_material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluquery/fluquery.dart';
import 'package:fluquery_example/api/api_client.dart';
import 'package:fluquery_example/constants/query_keys.dart';
import 'package:fluquery_example/examples/optimistic_update/optimistic_update_example.dart';

void main() {
  testWidgets('an older failed save rolls back only its row', (tester) async {
    final client = QueryClient(
        config: QueryClientConfig(
      logLevel: LogLevel.none,
      defaultOptions: DefaultQueryOptions(staleTime: StaleTime.infinity),
    ));
    const first = Todo(id: 1, title: 'Book taxi', completed: false);
    const second = Todo(id: 2, title: 'Check in', completed: false);
    client.setQueryData<List<Todo>>(QueryKeys.todos, [first, second]);
    final requests = <int, Completer<Todo>>{};
    await tester.pumpWidget(MaterialApp(
      home: QueryClientProvider(
        client: client,
        manageConnectivity: false,
        showDevtools: false,
        child: OptimisticUpdateExample(
          save: (todo) {
            expect(requests.containsKey(todo.id), isFalse);
            return (requests[todo.id] = Completer<Todo>()).future;
          },
        ),
      ),
    ));
    await tester.tap(find.text('Book taxi'));
    await tester.pump();
    await tester.tap(find.text('Book taxi'));
    await tester.tap(find.text('Check in'));
    await tester.pump();
    expect(client.mutatingCount(mutationKey: ['toggle']), 2);
    expect(find.byIcon(Icons.check), findsNWidgets(2));

    requests[2]!.complete(second.copyWith(completed: true));
    await tester.pump();
    expect(client.mutatingCount(mutationKey: ['toggle']), 1);
    requests[1]!.completeError(StateError('Save failed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final saved = client.getQueryData<List<Todo>>(QueryKeys.todos)!;
    expect(saved.map((todo) => todo.completed), [false, true]);
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.textContaining('Change undone'), findsOneWidget);
    expect(client.isMutating(), isFalse);
    await tester.pumpWidget(const SizedBox());
    await client.dispose();
  });
}
