import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluquery/fluquery.dart';
import 'package:fluquery_example/api/api_client.dart';
import 'package:fluquery_example/main.dart';

void main() {
  testWidgets('initialization reaches the gallery without a device or backend',
      (tester) async {
    await tester.pumpWidget(FluQueryExampleApp(
      persister: InMemoryPersister(),
      manageConnectivity: false,
      useRemoteFonts: false,
      loadConfig: () async => AppConfig.fromJson({'version': 42}),
    ));
    for (var i = 0; i < 10 && find.text('v42').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Initializing...'), findsNothing);
    expect(find.text('FluQuery'), findsOneWidget);
    expect(find.text('Basic Query'), findsOneWidget);
    expect(find.text('v42'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
