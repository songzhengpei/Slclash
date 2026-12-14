import 'package:flutter/foundation.dart';

const bool sheetLabEnabled =
    kProfileMode && bool.fromEnvironment('SL_SHEET_LAB');

enum SheetFinish { original, matte, glass, balanced, full, layered }

// New routes read the last selection without rebuilding the page underneath.
SheetFinish _finish = SheetFinish.layered;

SheetFinish get currentSheetFinish =>
    sheetLabEnabled ? _finish : SheetFinish.original;

void selectSheetFinish(SheetFinish finish) {
  if (sheetLabEnabled) _finish = finish;
}
