import 'package:flutter_test/flutter_test.dart';
import 'package:fluquery_comparison/src/comparison.dart';
import 'package:fluquery_comparison/src/orders.dart';

void main() {
  testWidgets(
    'five isolated queues retain pages and roll back the older write only',
    (tester) async {
      final run = Comparison();
      addTearDown(run.dispose);
      const stacks = StackType.values;

      Future<void> elapse(int milliseconds) async {
        // Flush the BLoC event queue before advancing fake network time.
        await tester.pump();
        await tester.pump(Duration(milliseconds: milliseconds));
      }

      void check(void Function(Orders, Warehouse, String) verify) {
        for (final stack in stacks) {
          verify(run.snapshot(stack), run.server(stack), stack.label);
        }
      }

      expect(stacks.map(run.server).toSet(), hasLength(5));
      run
        ..load()
        ..load();
      await elapse(510);
      check((state, server, name) {
        expect(state.rows, hasLength(3), reason: name);
        expect(server.reads, [0], reason: name);
      });

      run
        ..load()
        ..load();
      await elapse(510);
      check((state, server, name) {
        expect(state.pageFailed, isTrue, reason: name);
        expect(state.rows.map((o) => o.id), [1048, 1047, 1046], reason: name);
        expect(state.next, 3, reason: name);
        expect(server.reads, [0, 3], reason: name);
      });

      run.load();
      await elapse(510);
      check((state, server, name) {
        expect(state.pageFailed, isFalse, reason: name);
        expect(state.rows, hasLength(6), reason: name);
        expect(server.reads, [0, 3, 3], reason: name);
      });

      run
        ..toggle(1048)
        ..toggle(1048)
        ..toggle(1045)
        ..load()
        ..load();
      await elapse(1);
      check((state, server, name) {
        expect(state.saving, {1048, 1045}, reason: name);
        expect(state.byId(1048).packed, isTrue, reason: name);
        expect(state.byId(1045).packed, isTrue, reason: name);
        expect(server.stored(1048).packed, isFalse, reason: name);
        expect(server.writes, [1048, 1045], reason: name);
        expect(state.loading, isTrue, reason: name);
      });

      await elapse(800);
      check((state, server, name) {
        expect(state.rows, hasLength(8), reason: name);
        expect(state.saving, {1048}, reason: name);
        expect(state.byId(1045).packed, isTrue, reason: name);
        expect(server.settled, [1045], reason: name);
      });

      await elapse(1010);
      check((state, server, name) {
        expect(state.byId(1048).packed, isFalse, reason: name);
        expect(state.byId(1045).packed, isTrue, reason: name);
        expect(state.saving, isEmpty, reason: name);
        expect(state.rejected, {1048}, reason: name);
        expect(server.settled, [1045, 1048], reason: name);
        expect(state.next, isNull, reason: name);
      });

      run
        ..toggle(1048)
        ..load();
      await elapse(800);
      check((state, server, name) {
        expect(
          state.rows.map((o) => o.id),
          Warehouse.seed.map((o) => o.id),
          reason: name,
        );
        expect(state.rejected, isEmpty, reason: name);
        expect(state.byId(1048).packed, isTrue, reason: name);
        expect(server.reads, [0, 3, 3, 6], reason: name);
        expect(server.writes, [1048, 1045, 1048], reason: name);
        for (final row in state.rows) {
          expect(row.packed, server.stored(row.id).packed, reason: name);
        }
      });
    },
  );

  testWidgets('disposal during a read or write cannot affect the next run', (
    tester,
  ) async {
    final reading = Comparison()..load();
    await tester.pump();
    reading.dispose();
    final writing = Comparison()..load();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    writing.toggle(1048);
    await tester.pump();
    writing.dispose();
    final fresh = Comparison()..load();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    for (final stack in StackType.values) {
      expect(fresh.snapshot(stack).rejected, isEmpty, reason: stack.label);
      expect(
        fresh.snapshot(stack).byId(1048).packed,
        isFalse,
        reason: stack.label,
      );
    }
    fresh.dispose();
  });
}
