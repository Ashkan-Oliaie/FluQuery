import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluquery/fluquery.dart';
import 'package:fluquery_example/api/api_client.dart';
import 'package:fluquery_example/main.dart';

class _DelayedPersister extends InMemoryPersister {
  final ready = Completer<void>();
  int closes = 0;

  @override
  Future<void> init() => ready.future;

  @override
  Future<void> close() async {
    closes++;
  }
}

Future<void> openGallery(WidgetTester tester) async {
  await tester.pumpWidget(FluQueryExampleApp(
    persister: InMemoryPersister(),
    manageConnectivity: false,
    useRemoteFonts: false,
    loadConfig: () async => AppConfig.fromJson({'version': 42}),
  ));
  for (var i = 0; i < 10 && find.text('v42').evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('leaving during storage startup closes the opened store once',
      (tester) async {
    final persister = _DelayedPersister();
    await tester.pumpWidget(FluQueryExampleApp(
      persister: persister,
      manageConnectivity: false,
      useRemoteFonts: false,
    ));
    await tester.pumpWidget(const SizedBox());
    expect(persister.closes, 0);
    persister.ready.complete();
    await tester.pump();
    expect(persister.closes, 1);
  });

  testWidgets('initialization reaches the gallery without a device or backend',
      (tester) async {
    await openGallery(tester);
    expect(find.text('Initializing...'), findsNothing);
    expect(find.text('FluQuery'), findsOneWidget);
    expect(find.text('Daybreak Coffee'), findsOneWidget);
    expect(find.text('v42'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Basic Query'), 200);
    expect(find.text('Basic Query'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets(
      'coffee checkout handles back and leaving the demo releases its cart',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await openGallery(tester);

    Future<void> tap(Finder control) async {
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Daybreak Coffee'));
    await tap(find.byTooltip('Add Flat white'));
    await tap(find.textContaining('Review order'));
    expect(find.text('Your order'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('Review order'), findsOneWidget);
    await tap(find.text('All examples'));
    expect(find.text('Daybreak Coffee'), findsOneWidget);
    await tap(find.text('Daybreak Coffee'));
    expect(find.text('Add a drink to start'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Daybreak Coffee'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
