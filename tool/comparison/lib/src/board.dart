import 'dart:math' as math;

import 'package:fluquery_comparison/src/sdk_material.dart';

import 'comparison.dart';
import 'orders.dart';
import 'panel.dart';

class OrderBoard extends StatefulWidget {
  const OrderBoard({super.key});
  @override
  State<OrderBoard> createState() => _OrderBoardState();
}

class _OrderBoardState extends State<OrderBoard> {
  int _generation = 0;
  bool _play = false;

  @override
  Widget build(BuildContext context) => _Run(
    key: ValueKey(_generation),
    play: _play,
    restart: (play) => setState(() {
      _generation++;
      _play = play;
    }),
  );
}

enum _Stage {
  manual(
    'Try the order queue',
    'Tap an order to pack it across all five lists, or run the failure scenario.',
  ),
  page(
    'Loading page 2 twice',
    'Each implementation should request the same cursor only once.',
  ),
  rejected(
    'Page 2 unavailable',
    'Three orders are still visible. Retrying the same cursor next.',
  ),
  retry(
    'Retrying page 2',
    'The retry should append three orders without repeating page 1.',
  ),
  saving(
    'Packing #1048 and #1045',
    'The checkmarks appear immediately. Page 3 is loading at the same time.',
  ),
  partial(
    '#1045 saved first',
    'All eight orders are here. The older save for #1048 is still pending.',
  ),
  rollback(
    '#1048 failed (409)',
    'Only Ava’s order rolled back. Leo’s order stayed packed and page 3 is still here.',
  ),
  recovering(
    'Retrying #1048',
    'This retry writes one order and leaves the pages alone.',
  ),
  done(
    'All five queues recovered',
    'Each server received four reads and three writes. Both orders are packed.',
  ),
  stopped(
    'The queues diverged',
    'One implementation did not reach the expected state. Inspect the columns and reset.',
  );

  const _Stage(this.title, this.hint);
  final String title;
  final String hint;
}

class _Run extends StatefulWidget {
  const _Run({super.key, required this.play, required this.restart});
  final bool play;
  final ValueChanged<bool> restart;
  @override
  State<_Run> createState() => _RunState();
}

class _RunState extends State<_Run> {
  final run = Comparison();
  final scroll = ScrollController();
  _Stage stage = _Stage.manual;

  @override
  void initState() {
    super.initState();
    run.load();
    if (widget.play) _play();
  }

  @override
  void dispose() {
    run.dispose();
    scroll.dispose();
    super.dispose();
  }

  // Only presentation pacing uses the clock. Advance on real controller state
  // and stop if a panel misses the checkpoint instead of simulating success.
  Future<bool> _until(bool Function(Orders) ready, {int hold = 0}) async {
    for (var attempt = 0; attempt < 150; attempt++) {
      if (!mounted) return false;
      if (StackType.values.every((s) => ready(run.snapshot(s)))) {
        await Future<void>.delayed(Duration(milliseconds: hold));
        return mounted;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (mounted) setState(() => stage = _Stage.stopped);
    return false;
  }

  Future<void> _play() async {
    stage = _Stage.page;
    if (!await _until((s) => s.rows.length == 3, hold: 350)) return;
    run
      ..load()
      ..load();
    if (!await _until((s) => s.pageFailed && s.rows.length == 3)) return;
    setState(() => stage = _Stage.rejected);
    if (!await _until((s) => s.next == 3, hold: 1600)) return;
    setState(() => stage = _Stage.retry);
    run.load();
    if (!await _until((s) => s.rows.length == 6 && !s.pageFailed, hold: 650)) {
      return;
    }

    setState(() => stage = _Stage.saving);
    run
      ..toggle(1048)
      ..toggle(1045)
      ..load();
    if (!await _until(
      (s) =>
          s.rows.length == 8 &&
          s.saving.contains(1048) &&
          !s.saving.contains(1045) &&
          s.byId(1045).packed,
    )) {
      return;
    }
    setState(() => stage = _Stage.partial);
    if (!await _until(
      (s) =>
          s.rejected.contains(1048) &&
          !s.byId(1048).packed &&
          s.byId(1045).packed &&
          s.rows.length == 8,
    )) {
      return;
    }
    setState(() => stage = _Stage.rollback);
  }

  Future<void> _recover() async {
    setState(() => stage = _Stage.recovering);
    run.toggle(1048);
    if (!await _until(
      (s) =>
          s.rejected.isEmpty &&
          s.saving.isEmpty &&
          s.byId(1048).packed &&
          s.byId(1045).packed,
    )) {
      return;
    }
    final matched = StackType.values.every((stack) {
      final api = run.server(stack);
      return api.reads.length == 4 &&
          api.writes.length == 3 &&
          run
              .snapshot(stack)
              .rows
              .every((row) => api.stored(row.id).packed == row.packed);
    });
    setState(() => stage = matched ? _Stage.done : _Stage.stopped);
  }

  Widget _toolbar() {
    final retry = stage == _Stage.rollback;
    final running =
        widget.play &&
        !retry &&
        stage != _Stage.done &&
        stage != _Stage.stopped;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 14,
      children: [
        const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inventory_2_outlined, color: blue, size: 33),
            SizedBox(width: 12),
            Flexible(
              child: Text(
                'Order queue',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.7,
                  color: ink,
                ),
              ),
            ),
          ],
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: () => widget.restart(false),
              icon: const Icon(Icons.restart_alt_rounded),
              label: const Text('Reset'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              key: const ValueKey('run'),
              onPressed: running
                  ? null
                  : retry
                  ? _recover
                  : () => widget.restart(true),
              icon: Icon(
                retry ? Icons.replay_rounded : Icons.play_arrow_rounded,
              ),
              label: Text(
                running
                    ? 'Running…'
                    : retry
                    ? 'Retry #1048'
                    : stage == _Stage.done
                    ? 'Run again'
                    : 'Run scenario',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _status() {
    final retry = stage == _Stage.rollback;
    final failed = retry || stage == _Stage.rejected || stage == _Stage.stopped;
    final color = failed
        ? red
        : stage == _Stage.done
        ? green
        : blue;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(
            failed
                ? Icons.error_outline_rounded
                : stage == _Stage.done
                ? Icons.check_circle_outline_rounded
                : Icons.info_outline,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stage.title,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  stage.hint,
                  style: const TextStyle(
                    color: ink,
                    fontSize: 14,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _panels() => LayoutBuilder(
    builder: (context, constraints) {
      final width = math.max(constraints.maxWidth, 5 * 188.0 + 4);
      final overflow = width > constraints.maxWidth;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (overflow)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                'Swipe across to compare all five lists.',
                style: TextStyle(color: muted),
              ),
            ),
          Scrollbar(
            controller: scroll,
            thumbVisibility: overflow,
            child: SingleChildScrollView(
              controller: scroll,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.only(bottom: overflow ? 12 : 0),
              child: SizedBox(
                width: width,
                child: Material(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: line),
                  ),
                  clipBehavior: Clip.antiAlias,
                  color: Colors.white,
                  child: Column(
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final stack in StackType.values) ...[
                              if (stack.index != 0)
                                const VerticalDivider(color: line, width: 1),
                              Expanded(
                                child: BoundPanel(
                                  run: run,
                                  stack: stack,
                                  locked: widget.play,
                                  retry: stage == _Stage.rollback
                                      ? _recover
                                      : null,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const ComparisonNotes(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1440),
              child: Padding(
                padding: EdgeInsets.all(
                  MediaQuery.sizeOf(context).width > 800 ? 24 : 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _toolbar(),
                    const SizedBox(height: 18),
                    _status(),
                    const SizedBox(height: 18),
                    _panels(),
                    const SizedBox(height: 16),
                    const Wrap(
                      spacing: 20,
                      runSpacing: 10,
                      children: [
                        _Legend(Icons.check_box_rounded, green, 'Packed'),
                        _Legend(Icons.schedule, amber, 'Saving'),
                        _Legend(Icons.replay_rounded, red, 'Save failed'),
                        _Legend(
                          Icons.code,
                          blue,
                          'Tap a column title for source code',
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      widget.play
                          ? 'Reset to try manual edits. Each column uses its own mock server.'
                          : 'The first read of page 2 and the first save of #1048 fail once on each mock server.',
                      style: const TextStyle(
                        color: muted,
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.icon, this.color, this.label);
  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 19, color: color),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          label,
          style: const TextStyle(
            color: muted,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    ],
  );
}
