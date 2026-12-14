import 'package:flutter/widgets.dart';

import 'surge_nav_shape.dart';

class NavShapeScope extends InheritedNotifier<ValueNotifier<NavShape>> {
  const NavShapeScope({
    super.key,
    required super.notifier,
    required super.child,
  });

  static NavShape of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<NavShapeScope>()
          ?.notifier
          ?.value ??
      NavShape.original;
}
