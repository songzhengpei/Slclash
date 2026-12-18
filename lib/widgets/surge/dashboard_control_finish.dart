import 'package:fl_clash/common/ui_renewal.dart';

const bool dashboardFinishEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SL_HERO_CONTROLS');

enum DashboardControlFinish { original, glass }

const dashboardControlFinish = dashboardFinishEnabled
    ? DashboardControlFinish.glass
    : DashboardControlFinish.original;
