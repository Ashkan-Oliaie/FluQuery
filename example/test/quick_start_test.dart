import 'package:fluquery_example/sdk_material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluquery/fluquery.dart';
import 'package:fluquery_example/quick_start.dart';

void main() {
  testWidgets('two readers share a request and keep the gate during refresh',
      (tester) async {
    final client = QueryClient();
    final desk = FlightDesk();
    await tester.pumpWidget(MaterialApp(
      home: QueryClientProvider(
        client: client,
        manageConnectivity: false,
        showDevtools: false,
        child: GateBoard(desk: desk),
      ),
    ));
    expect(desk.reads, 1);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('B12'), findsNWidgets(2));
    await tester.tap(find.text('Change gate'));
    await tester.pump();
    expect(desk.reads, 2);
    expect(find.text('B12'), findsNWidgets(2));
    expect(find.text('Checking the gate…'), findsNWidgets(2));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('C04'), findsNWidgets(2));
    expect(desk.reads, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    await client.dispose();
  });
}
