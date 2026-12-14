import 'package:flutter/foundation.dart';

const bool navShapeEnabled =
    kProfileMode && bool.fromEnvironment('SL_NAV_SHAPE');

enum NavShape { original, floating, dock, integrated, base, beacon }

final navShape = ValueNotifier<NavShape>(
  navShapeEnabled ? NavShape.base : NavShape.original,
);
