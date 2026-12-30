import 'package:fluquery_comparison/src/sdk_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' as rp;
import 'package:provider/provider.dart' as p;
import 'package:signals/signals_flutter.dart' as sig;

import 'bloc_orders.dart';
import 'comparison.dart';
import 'orders.dart';
import 'provider_orders.dart';
import 'riverpod_orders.dart';

const ink = Color(0xff172c44);
const muted = Color(0xff54677c);
const line = Color(0xffdae2ec);
const blue = Color(0xff1849b0);
const green = Color(0xff007354);
const red = Color(0xffb1322c);
const amber = Color(0xff9e5700);

/// Each panel listens to its own state owner through the library's binding.
class BoundPanel extends StatelessWidget {
  const BoundPanel({
    super.key,
    required this.run,
    required this.stack,
    required this.locked,
    this.retry,
  });
  final VoidCallback? retry;
  final Comparison run;
  final StackType stack;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    Widget render(Orders state) => OrderColumn(
      stack: stack,
      state: state,
      reads: run.server(stack).reads.length,
      writes: run.server(stack).writes.length,
      locked: locked,
      load: run.load,
      toggle: run.toggle,
      retry: retry,
    );

    return switch (stack) {
      StackType.fluquery => HookBuilder(
        builder: (_) {
          useStream(run.fluquery.client.queryCache.events);
          useStream(run.fluquery.client.mutationCache.events);
          return render(run.fluquery.state);
        },
      ),
      StackType.bloc => BlocBuilder<OrderBloc, Orders>(
        bloc: run.bloc,
        builder: (_, state) => render(state),
      ),
      StackType.provider => p.ChangeNotifierProvider.value(
        value: run.provider,
        child: p.Consumer<OrderModel>(
          builder: (_, model, _) => render(model.state),
        ),
      ),
      StackType.riverpod => rp.UncontrolledProviderScope(
        container: run.riverpod,
        child: rp.Consumer(
          builder: (_, ref, _) => render(ref.watch(ordersProvider)),
        ),
      ),
      StackType.signals => sig.SignalBuilder(
        builder: (_) => render(run.signals.state.value),
      ),
    };
  }
}

extension on StackType {
  String get duplicate => switch (this) {
    StackType.fluquery =>
      'InfiniteQuery shares the pending request for this cursor.',
    StackType.bloc =>
      'The LoadPage handler returns early if a read is in progress.',
    StackType.provider =>
      'The model checks its loading flag before notifying listeners.',
    StackType.riverpod =>
      'The notifier checks state.loading before reading the next cursor.',
    StackType.signals =>
      'The action reads the loading signal before starting a request.',
  };

  String get rollback => switch (this) {
    StackType.fluquery =>
      'onError restores one cache key from the snapshot returned by onMutate.',
    StackType.bloc =>
      'The event handler emits a copy of the latest list with one row restored.',
    StackType.provider =>
      'The model patches the current list and calls notifyListeners().',
    StackType.riverpod =>
      'The notifier checks ref.mounted and replaces one row in state.',
    StackType.signals =>
      'A batch updates the row, the pending IDs and the failed IDs together.',
  };
}

Future<void> _source(BuildContext context, StackType stack) async {
  final path = 'lib/src/${stack.name}_orders.dart';
  final source = rootBundle.loadString(path, cache: false);
  await showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800, maxHeight: 820),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(
                '${stack.label} implementation',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(path),
              trailing: IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
              child: Text(
                '${stack.duplicate} ${stack.rollback}',
                style: const TextStyle(color: muted),
              ),
            ),
            Expanded(
              child: ColoredBox(
                color: ink,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: FutureBuilder<String>(
                      future: source,
                      builder: (context, snapshot) => SelectableText(
                        snapshot.data ??
                            (snapshot.hasError
                                ? 'Source unavailable'
                                : 'Reading source…'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: 'monospace',
                          fontFamilyFallback: ['Menlo', 'Courier'],
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class ComparisonNotes extends StatelessWidget {
  const ComparisonNotes({super.key});

  @override
  Widget build(BuildContext context) {
    TableRow explain(String title, String Function(StackType) detail) =>
        TableRow(
          children: [
            for (final stack in StackType.values)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: blue,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      detail(stack),
                      style: const TextStyle(
                        color: ink,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
    const divider = BorderSide(color: line);
    return Table(
      border: const TableBorder(
        top: divider,
        horizontalInside: divider,
        verticalInside: divider,
      ),
      children: [
        explain('Duplicate page', (s) => s.duplicate),
        explain('Rejected save', (s) => s.rollback),
      ],
    );
  }
}

class OrderColumn extends StatelessWidget {
  const OrderColumn({
    super.key,
    required this.stack,
    required this.state,
    required this.reads,
    required this.writes,
    required this.load,
    required this.toggle,
    required this.locked,
    this.retry,
  });

  final StackType stack;
  final Orders state;
  final int reads;
  final int writes;
  final VoidCallback load;
  final ValueChanged<int> toggle;
  final VoidCallback? retry;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final failed = state.pageFailed;
    final more = state.next != null;
    return Column(
      children: [
        InkWell(
          onTap: () => _source(context, stack),
          key: ValueKey('code-${stack.name}'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 17, 12, 16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        stack.label,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        stack.pattern,
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Tooltip(
                  message: 'View ${stack.label} code',
                  child: const Icon(Icons.code, size: 21, color: blue),
                ),
              ],
            ),
          ),
        ),
        for (final order in state.rows)
          _OrderRow(
            key: ValueKey('${stack.name}-${order.id}'),
            order: order,
            pending: state.saving.contains(order.id),
            failed: state.rejected.contains(order.id),
            toggle: locked
                ? (state.rejected.contains(order.id) ? retry : null)
                : () => toggle(order.id),
          ),
        if (state.loading)
          const Padding(
            padding: EdgeInsets.all(20),
            child: LinearProgressIndicator(minHeight: 3, color: blue),
          )
        else if (more)
          ColoredBox(
            color: failed ? const Color(0xfffff0ed) : const Color(0xfff6f9fd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (failed)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'Page 2 failed (503)',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: red,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                TextButton.icon(
                  key: ValueKey('load-${stack.name}'),
                  onPressed: locked ? null : load,
                  style: TextButton.styleFrom(
                    foregroundColor: failed ? red : blue,
                  ),
                  icon: Icon(
                    failed ? Icons.refresh_rounded : Icons.expand_more_rounded,
                    size: 20,
                  ),
                  label: Text(failed ? 'Retry page' : 'Load more'),
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Text(
              'All ${state.rows.length} orders loaded',
              style: const TextStyle(color: muted, fontSize: 13),
            ),
          ),
        const Divider(height: 1, color: line),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(
            '$reads ${reads == 1 ? 'read' : 'reads'}   ·   $writes ${writes == 1 ? 'write' : 'writes'}',
            style: const TextStyle(
              color: muted,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({
    super.key,
    required this.order,
    required this.pending,
    required this.failed,
    required this.toggle,
  });

  final Order order;
  final bool pending;
  final bool failed;
  final VoidCallback? toggle;

  @override
  Widget build(BuildContext context) {
    final color = failed
        ? red
        : pending
        ? amber
        : order.packed
        ? green
        : muted;
    final icon = failed
        ? Icons.replay_rounded
        : order.packed
        ? Icons.check_box_rounded
        : Icons.check_box_outline_blank_rounded;
    final action = failed
        ? 'Retry'
        : pending
        ? 'Saving'
        : order.packed
        ? 'Packed'
        : 'Pack';
    return Semantics(
      label: '$action order ${order.id} for ${order.customer}',
      button: true,
      enabled: !pending && toggle != null,
      child: Ink(
        decoration: BoxDecoration(
          border: const Border(top: BorderSide(color: line)),
          color: failed
              ? const Color(0xffffefec)
              : pending
              ? const Color(0xfffff6df)
              : order.packed
              ? const Color(0xffeef9f5)
              : Colors.white,
        ),
        child: InkWell(
          onTap: pending ? null : toggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '#${order.id}',
                            style: const TextStyle(
                              color: ink,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 5),
                          if (pending || failed)
                            Flexible(
                              child: Text(
                                action,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: color,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        order.customer,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: muted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
