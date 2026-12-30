import 'package:fluquery_comparison/main.dart';
import 'package:fluquery_comparison/src/panel.dart';
import 'package:fluquery_comparison/src/sdk_material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> exerciseQueue(WidgetTester tester) async {
  await tester.pumpWidget(const ComparisonApp());
  final button = find.byKey(const ValueKey('run'));
  final columns = find.byType(OrderColumn, skipOffstage: false);

  Future<void> waitFor(
    String message,
    bool Function(OrderColumn) matches,
  ) async {
    for (var i = 0; i < 110; i++) {
      await tester.pump(const Duration(milliseconds: 80));
      final views = tester.widgetList<OrderColumn>(columns).toList();
      if (views.length == 5 && views.every(matches)) return;
    }
    fail('Timed out waiting for $message in all five panels');
  }

  await waitFor('initial data', (p) => p.state.rows.length == 3);
  expect(find.text('Duplicate page', skipOffstage: false), findsNWidgets(5));
  expect(find.text('Rejected save', skipOffstage: false), findsNWidgets(5));
  await tester.tap(button);
  await waitFor(
    'page failure',
    (p) => p.state.pageFailed && p.state.rows.length == 3 && p.reads == 2,
  );
  expect(
    find.text('Page 2 failed (503)', skipOffstage: false),
    findsNWidgets(5),
  );
  await waitFor(
    'optimistic checkmarks',
    (p) =>
        p.state.saving.length == 2 &&
        p.state.byId(1048).packed &&
        p.state.byId(1045).packed,
  );
  await waitFor(
    'one confirmed save',
    (p) =>
        p.state.rows.length == 8 &&
        p.state.saving.length == 1 &&
        p.state.saving.contains(1048) &&
        p.state.byId(1045).packed,
  );
  await waitFor(
    'row rollback',
    (p) =>
        p.state.rejected.contains(1048) &&
        !p.state.byId(1048).packed &&
        p.state.byId(1045).packed &&
        p.state.rows.length == 8,
  );
  await tester.pump(const Duration(milliseconds: 200));
  expect(find.text('Retry #1048'), findsOneWidget);
  expect(find.text('Retry', skipOffstage: false), findsNWidgets(5));
  if (const bool.fromEnvironment('CAPTURE_QUEUE')) {
    debugPrint('Ready to capture rollback');
    await tester.pump(const Duration(seconds: 12));
  }
  await tester.tap(button);
  await waitFor(
    'recovery',
    (p) =>
        p.state.saving.isEmpty &&
        p.state.rejected.isEmpty &&
        p.state.byId(1048).packed &&
        p.state.byId(1045).packed &&
        p.reads == 4 &&
        p.writes == 3,
  );
  await tester.pump(const Duration(milliseconds: 200));
  expect(find.text('All five queues recovered'), findsOneWidget);

  await tester.tap(find.text('Reset'));
  await waitFor('reset', (p) => p.state.rows.length == 3 && p.writes == 0);
  await tester.tap(find.byKey(const ValueKey('load-fluquery')));
  await waitFor('manual page failure', (p) => p.state.pageFailed);
  await tester.tap(find.byKey(const ValueKey('load-fluquery')));
  await waitFor('manual retry', (p) => p.state.rows.length == 6);
  await tester.tap(find.byKey(const ValueKey('fluquery-1045')));
  await waitFor(
    'manual packing',
    (p) => p.state.saving.isEmpty && p.state.byId(1045).packed,
  );
  await tester.tap(find.byKey(const ValueKey('code-fluquery')));
  await tester.pumpAndSettle();
  expect(find.text('FluQuery implementation'), findsOneWidget);
  await tester.tap(find.byTooltip('Close'));
  await tester.pumpAndSettle();
  await tester.pumpWidget(const SizedBox());
}
