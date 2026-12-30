import 'package:fluquery/fluquery.dart';
import 'package:fluquery_example/sdk_material.dart';

import 'examples/coffee/menu.dart';
import 'examples/coffee/screens.dart';
import 'examples/coffee/services.dart';

void main() {
  final cafe = DemoCafe();
  runApp(CoffeeApp(menu: cafe, orders: cafe));
}

class CoffeeApp extends StatefulWidget {
  const CoffeeApp(
      {super.key, required this.menu, required this.orders, this.onExit});

  final Menu menu;
  final Orders orders;
  final VoidCallback? onExit;

  @override
  State<CoffeeApp> createState() => _CoffeeAppState();
}

class _CoffeeAppState extends State<CoffeeApp> {
  final client = QueryClient();
  final _navigator = GlobalKey<NavigatorState>();

  @override
  void dispose() {
    client.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = MaterialApp(
      title: 'Daybreak Coffee',
      navigatorKey: _navigator,
      // When embedded, handle checkout's back gesture before leaving the demo.
      builder: widget.onExit == null
          ? null
          : (_, child) => NavigatorPopHandler<Object?>(
                onPopWithResult: (_) => _navigator.currentState?.maybePop(),
                child: child!,
              ),
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: ink),
        scaffoldBackgroundColor: paper,
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: ink,
            foregroundColor: paper,
            disabledBackgroundColor: const Color(0xffe6e2d6),
            disabledForegroundColor: const Color(0xff615f56),
            minimumSize: const Size.fromHeight(56),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
      home: MenuScreen(onExit: widget.onExit),
    );

    return QueryClientProvider(
      client: client,
      manageConnectivity: false,
      showDevtools: false,
      child: ServiceScope(
        configure: (services) => services
          ..bind<Menu>(widget.menu)
          ..bind<Orders>(widget.orders)
          ..register<Cart>((_) => Cart()),
        child: app,
      ),
    );
  }
}
