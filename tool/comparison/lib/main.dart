import 'package:fluquery_comparison/src/sdk_material.dart';

import 'src/board.dart';

void main() => runApp(const ComparisonApp());

class ComparisonApp extends StatelessWidget {
  const ComparisonApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Order queue',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff1952c4)),
        scaffoldBackgroundColor: const Color(0xfff2f5f9),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xff1849b0),
            foregroundColor: Colors.white,
            minimumSize: const Size(48, 46),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
      home: const OrderBoard(),
    );
  }
}
