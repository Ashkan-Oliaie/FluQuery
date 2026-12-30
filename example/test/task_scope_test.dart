import 'package:flutter_test/flutter_test.dart';
import 'package:fluquery/fluquery.dart';
import 'package:fluquery_example/examples/task_manager/task_manager_example.dart';
import 'package:fluquery_example/examples/task_manager/task_service.dart';
import 'package:fluquery_example/sdk_material.dart';

void main() {
  for (final width in [390.0, 1440.0]) {
    testWidgets(
        'task manager owns its named services without a client at $width',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, width < 900 ? 844 : 1100);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MaterialApp(home: TaskManagerExample()));
      await tester.pumpAndSettle();
      final title = find.text('Task Manager');
      expect(title, findsOneWidget);
      final tasks =
          tester.element(title).readService<TaskService>(name: kTaskService);
      expect(tasks.state.tasks, hasLength(5));
      final input = find.byType(TextField);
      await tester.enterText(input, 'authentication');
      await tester.pumpAndSettle();
      expect(find.text('Implement authentication'), findsOneWidget);
      expect(find.text('Create dashboard'), findsNothing);
      await tester.tap(find.byIcon(Icons.clear));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(tasks.state.filteredTasks, hasLength(5));
      if (width < 900) {
        await tester.tap(find.byTooltip('Services & State'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Services & State'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tasks.isDisposed, isTrue);
    });
  }
}
