import 'package:flutter/widgets.dart';

import 'surge_nav_shape.dart';

class NavShapeScope extends InheritedWidget {
  const NavShapeScope({super.key, required this.shape, required super.child});

  final NavShape shape;

  static NavShape of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NavShapeScope>()?.shape ??
      NavShape.original;

  @override
  bool updateShouldNotify(NavShapeScope oldWidget) => shape != oldWidget.shape;
}
