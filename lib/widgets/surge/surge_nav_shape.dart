import 'package:fl_clash/common/ui_renewal.dart';

import 'surge_sheet_finish.dart';

const bool navShapeEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SL_NAV_SHAPE');
const bool navFinishEnabled =
    navShapeEnabled ||
    sheetFinishEnabled ||
    (uiRenewalEnabled && bool.fromEnvironment('SL_NAV_LAB'));

enum NavFinish { original, glass }

enum NavShape { original, base }

const navShape = navShapeEnabled ? NavShape.base : NavShape.original;
