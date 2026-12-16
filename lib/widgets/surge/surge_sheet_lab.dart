import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/foundation.dart';

const bool sheetFinishEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SL_SHEET_LAB');
const bool sheetLabEnabled = kProfileMode && sheetFinishEnabled;

enum SheetFinish { original, matte, glass, balanced, full, layered }

// New routes read the last selection without rebuilding the page underneath.
SheetFinish _finish = SheetFinish.layered;

SheetFinish get currentSheetFinish =>
    sheetFinishEnabled ? _finish : SheetFinish.original;

void selectSheetFinish(SheetFinish finish) {
  if (sheetLabEnabled) _finish = finish;
}
