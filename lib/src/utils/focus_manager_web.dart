import 'dart:async';

import 'package:web/web.dart' as web;

/// Initialize web focus listener
/// Returns an object that can be used to dispose the listener
Object initWebFocusListener({
  required void Function() onFocus,
  required void Function() onBlur,
}) {
  final subscriptions = <StreamSubscription>[];

  // Listen to visibility changes
  subscriptions.add(
    web.document.onVisibilityChange.listen((_) {
      if (web.document.visibilityState == 'visible') {
        onFocus();
      } else {
        onBlur();
      }
    }),
  );

  // Listen to window focus/blur
  subscriptions.add(web.EventStreamProviders.focusEvent
      .forTarget(web.window)
      .listen((_) => onFocus()));
  subscriptions.add(web.EventStreamProviders.blurEvent
      .forTarget(web.window)
      .listen((_) => onBlur()));

  return subscriptions;
}

/// Dispose web focus listener
void disposeWebFocusListener(Object listener) {
  if (listener is List<StreamSubscription>) {
    for (final sub in listener) {
      sub.cancel();
    }
  }
}
