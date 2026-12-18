import 'package:fl_clash/common/ui_renewal.dart';

const bool sheetFinishEnabled =
    uiRenewalEnabled && bool.fromEnvironment('SL_SHEET_LAB');

enum SheetFinish { original, layered }

const currentSheetFinish = sheetFinishEnabled
    ? SheetFinish.layered
    : SheetFinish.original;
