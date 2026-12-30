import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart' as bloc;
import 'package:flutter_riverpod/flutter_riverpod.dart' as riverpod;
import 'package:flutter_test/flutter_test.dart';
import 'package:fluquery/fluquery.dart';
import 'package:provider/provider.dart' as provider;
import 'package:signals/signals_flutter.dart' as signals;

class Desk {
  final requests = <Completer<String>>[];

  Future<String> read() {
    final request = Completer<String>();
    requests.add(request);
    return request.future;
  }
}

Widget label(String? gate) => Text(gate ?? 'Waiting');

Widget board(Widget Function() reader, VoidCallback refresh) => Column(
  children: [
    reader(),
    reader(),
    GestureDetector(onTap: refresh, child: const Text('Refresh')),
  ],
);

Widget fluQuery(Desk desk) {
  const key = ['gate', 'FQ217'];
  final client = QueryClient();
  addTearDown(client.dispose);
  return QueryClientProvider(
    client: client,
    manageFocus: false,
    manageConnectivity: false,
    showDevtools: false,
    child: board(
      () => QueryBuilder<String, Object>(
        queryKey: key,
        cacheTime: CacheTime.infinity, // The test owns the client's lifetime.
        queryFn: (_) => desk.read(),
        builder: (_, result) => label(result.data),
      ),
      () => client.invalidateQueries(queryKey: key),
    ),
  );
}

class GateCubit extends bloc.Cubit<String?> {
  GateCubit(this.desk) : super(null);
  final Desk desk;

  Future<void> refresh() async {
    final gate = await desk.read();
    if (!isClosed) emit(gate);
  }
}

Widget cubit(Desk desk) {
  final gate = GateCubit(desk)..refresh();
  addTearDown(gate.close);
  return board(
    () => bloc.BlocBuilder<GateCubit, String?>(
      bloc: gate,
      builder: (_, value) => label(value),
    ),
    gate.refresh,
  );
}

class GateNotifier extends ChangeNotifier {
  GateNotifier(this.desk);
  final Desk desk;
  String? gate;

  Future<void> refresh() async {
    gate = await desk.read();
    notifyListeners();
  }
}

Widget changeNotifier(Desk desk) {
  final model = GateNotifier(desk)..refresh();
  addTearDown(model.dispose);
  return provider.ChangeNotifierProvider.value(
    value: model,
    child: board(
      () => provider.Consumer<GateNotifier>(
        builder: (_, model, _) => label(model.gate),
      ),
      model.refresh,
    ),
  );
}

Widget futureProvider(Desk desk) {
  final gate = riverpod.FutureProvider<String>((ref) => desk.read());
  return riverpod.ProviderScope(
    child: riverpod.Consumer(
      builder: (_, ref, _) => board(
        () => riverpod.Consumer(
          builder: (_, ref, _) => label(ref.watch(gate).value),
        ),
        () => ref.invalidate(gate),
      ),
    ),
  );
}

Widget futureSignal(Desk desk) {
  final gate = signals.futureSignal(desk.read);
  addTearDown(gate.dispose);
  return board(
    () => signals.SignalBuilder(builder: (_) => label(gate.value.value)),
    gate.refresh,
  );
}

void main() {
  for (final example in {
    'FluQuery': fluQuery,
    'BLoC (Cubit)': cubit,
    'Provider (ChangeNotifier)': changeNotifier,
    'Riverpod (FutureProvider)': futureProvider,
    'Signals (FutureSignal)': futureSignal,
  }.entries) {
    testWidgets(
      '${example.key} shares a read and keeps the gate during refresh',
      (tester) async {
        final desk = Desk();
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: example.value(desk),
          ),
        );
        await tester.pump();
        expect(find.text('Waiting'), findsNWidgets(2));
        expect(desk.requests, hasLength(1));

        desk.requests.single.complete('B12');
        await tester.pumpAndSettle();
        expect(find.text('B12'), findsNWidgets(2));

        await tester.tap(find.text('Refresh'));
        await tester.pumpAndSettle();
        expect(find.text('B12'), findsNWidgets(2));
        expect(desk.requests, hasLength(2));

        desk.requests.last.complete('C04');
        await tester.pumpAndSettle();
        expect(find.text('C04'), findsNWidgets(2));
        expect(desk.requests, hasLength(2));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
