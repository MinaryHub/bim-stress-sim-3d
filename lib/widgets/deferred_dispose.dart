import 'dart:async';

import 'package:flutter/foundation.dart';

/// Disposes controllers owned by a dialog or bottom sheet only after the route's
/// exit transition has finished.
///
/// `await showDialog(...)` completes as soon as the route is popped, while the
/// dialog (and its `TextField`s) keep rebuilding during the reverse animation.
/// Disposing the controllers right after the `await` therefore triggers
/// "A TextEditingController was used after being disposed" errors.
void disposeAfterRouteExit(
  Iterable<ChangeNotifier> notifiers, {
  Duration delay = const Duration(milliseconds: 450),
}) {
  final list = List<ChangeNotifier>.of(notifiers);
  Timer(delay, () {
    for (final n in list) {
      n.dispose();
    }
  });
}
