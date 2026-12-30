import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';

import 'scenario.dart';

void main() {
  for (final width in [1024.0, 390.0]) {
    testWidgets('interactive comparison at $width logical pixels', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, width == 390 ? 844 : 1366);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await exerciseQueue(tester);
    });
  }
}
