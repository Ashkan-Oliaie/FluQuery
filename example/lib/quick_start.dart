// Keep this standalone example usable on Flutter 3.32.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:fluquery/fluquery.dart';

void main() {
  final client = QueryClient();
  final desk = FlightDesk();
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xff00695c)),
    home: QueryClientProvider(
      client: client,
      manageConnectivity: false,
      child: GateBoard(desk: desk),
    ),
  ));
}

class FlightDesk {
  String gate = 'B12';
  int reads = 0;

  Future<String> read() async {
    reads++;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return gate;
  }
}

class GateBoard extends StatelessWidget {
  const GateBoard({super.key, required this.desk});
  final FlightDesk desk;

  @override
  Widget build(BuildContext context) {
    final client = QueryClientProvider.of(context);
    const key = ['gate', 'FQ217'];

    Widget reader(String label) => QueryBuilder<String, Object>(
          queryKey: key,
          staleTime: const StaleTime(Duration(minutes: 5)),
          queryFn: (_) => desk.read(),
          builder: (_, result) => ListTile(
            title: Text(label),
            subtitle: Text(result.isRefetchError
                ? 'Refresh failed. Showing the last known gate.'
                : result.isFetching
                    ? 'Checking the gate…'
                    : 'Flight FQ217'),
            trailing: Text(result.data ?? (result.isError ? 'Error' : '…'),
                style: Theme.of(context).textTheme.headlineSmall),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Flight FQ217')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            reader('Boarding pass'),
            reader('Departure alert'),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () {
                desk.gate = desk.gate == 'B12' ? 'C04' : 'B12';
                client.invalidateQueries(queryKey: key);
              },
              child: const Text('Change gate'),
            ),
          ]),
        ),
      ),
    );
  }
}
