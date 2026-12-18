import 'package:fl_clash/widgets/sheet_glass_scope.dart';
import 'package:fl_clash/widgets/sheet_surface.dart';
import 'package:fl_clash/widgets/surge/surge_sheet_finish.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';
import 'package:smooth_sheets/smooth_sheets.dart';

const useR51 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R51');

class OverwriteGlass extends InheritedWidget {
  const OverwriteGlass({super.key, required this.close, required super.child});
  final VoidCallback close;
  static OverwriteGlass? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OverwriteGlass>();
  static bool active(BuildContext context) => of(context) != null;
  static double top(BuildContext context, double fallback) =>
      active(context) ? 0 : fallback;
  @override
  bool updateShouldNotify(OverwriteGlass oldWidget) => close != oldWidget.close;
}

// Keep the viewport's content measurement independent of the panel's safe area.
// The decoration tracks the sheet extent, including throughout a route change.
SheetDecoration overwriteDecoration(Color color) => SheetDecorationBuilder(
  size: SheetSize.stretch,
  builder: (context, child) => ClipRRect(
    borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: SheetSurface(
              finish: SheetFinish.layered,
              glass04: true,
              color: color,
              header: const SizedBox.shrink(),
              body: const SizedBox.expand(),
            ),
          ),
        ),
        SheetGlassScope(
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ],
    ),
  ),
);
