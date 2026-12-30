import 'package:fluquery/fluquery.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final size in const [
    Size(390, 844),
    Size(1024, 768),
    Size(812, 375),
    Size(640, 300),
  ]) {
    testWidgets('focus and Devtools at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = QueryClient();
      addTearDown(client.dispose);
      client.setQueryData<int>(['items'], 1);
      await tester.pumpWidget(QueryClientProvider(
        client: client,
        manageConnectivity: false,
        showDevtools: true,
        child: const SizedBox.expand(),
      ));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(client.isFocused, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(client.isFocused, isTrue);

      await tester.tap(find.byType(AnimatedRotation));
      await tester.pumpAndSettle();
      expect(find.text('Queries'), findsOneWidget);
      await tester.tap(find.text('Services'));
      await tester.pumpAndSettle();
      expect(find.text('No services registered'), findsOneWidget);
      await tester.tap(find.text('Queries'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      // Keep the panel reachable and update its controls after rotation.
      tester.view.physicalSize = size.flipped;
      await tester.pumpAndSettle();
      final close = find
          .byTooltip(size.flipped.width < 600 ? 'Close' : 'Close (Shift+D)');
      expect(close.hitTestable(), findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.text('Queries'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(client.isMounted, isFalse);
    });
  }
}
