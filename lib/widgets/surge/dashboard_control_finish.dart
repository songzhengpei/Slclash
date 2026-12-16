import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/foundation.dart';

const bool dashboardFinishEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SL_HERO_CONTROLS');

enum DashboardControlFinish { original, satin, glass }

final dashboardControlFinish = ValueNotifier<DashboardControlFinish>(
  DashboardControlFinish.glass,
);
