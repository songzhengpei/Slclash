import 'package:flutter/foundation.dart';

const bool dashboardFinishEnabled =
    kProfileMode && bool.fromEnvironment('SL_HERO_CONTROLS');

enum DashboardControlFinish { original, satin, glass }

final dashboardControlFinish = ValueNotifier<DashboardControlFinish>(
  DashboardControlFinish.glass,
);
