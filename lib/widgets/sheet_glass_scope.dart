import 'package:flutter/widgets.dart';

class SheetGlassScope extends InheritedWidget {
  const SheetGlassScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SheetGlassScope>() != null;

  @override
  bool updateShouldNotify(SheetGlassScope oldWidget) => false;
}
