import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'sheet_glass_scope.dart';
import 'surge/surge_glass.dart';
import 'surge/surge_sheet_lab.dart';

extension on SheetFinish {
  bool get fullHeight =>
      this == SheetFinish.full || this == SheetFinish.layered;
}

Color? sheetBarrierColor(
  SheetFinish finish,
  Brightness brightness,
  bool nested,
) {
  if (finish != SheetFinish.balanced && !finish.fullHeight) return null;
  final dark = brightness == Brightness.dark;
  return Colors.black.withValues(
    alpha: nested ? (dark ? 0.20 : 0.16) : (dark ? 0.42 : 0.30),
  );
}

class SheetSurface extends StatelessWidget {
  const SheetSurface({
    super.key,
    required this.finish,
    required this.color,
    required this.header,
    required this.body,
    this.glass04 = SurgeGlass.enabled,
  });

  final SheetFinish finish;
  final Color color;
  final Widget header;
  final Widget body;
  final bool glass04;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = color.withValues(alpha: 1);
    final media = MediaQuery.of(context);
    Widget content = Padding(
      padding: EdgeInsets.only(
        // The keyboard already covers the system navigation area.
        bottom: media.viewInsets.bottom + media.padding.bottom,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: body,
      ),
    );
    if (!finish.fullHeight) {
      content = ColoredBox(color: base, child: content);
      if (finish != SheetFinish.matte) {
        // Cover the fractional pixel where the moving header clip meets the body.
        content = DecoratedBox(
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: base,
                offset: Offset(0, -1 / media.devicePixelRatio),
              ),
            ],
          ),
          child: content,
        );
      }
    }
    Widget panel = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        finish.fullHeight ? header : _headerSurface(base, dark),
        Flexible(child: content),
      ],
    );
    if (finish.fullHeight) {
      final lightGlass = glass04 && finish == SheetFinish.layered;
      final tint = base.withValues(
        alpha: lightGlass ? SurgeGlass.sheetTint(dark) : (dark ? 0.69 : 0.76),
      );
      panel = BackdropFilter(
        filter: lightGlass
            ? SurgeGlass.sheetFilter(dark)
            : ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, 0.28, 1],
              colors: [
                Color.alphaBlend(
                  Colors.white.withValues(alpha: dark ? 0.06 : 0.23),
                  tint,
                ),
                tint,
                tint,
              ],
            ),
          ),
          child: panel,
        ),
      );
    }
    panel = ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: panel,
    );
    return finish == SheetFinish.layered
        ? SheetGlassScope(child: panel)
        : panel;
  }

  Widget _headerSurface(Color base, bool dark) {
    final glass = finish == SheetFinish.glass || finish == SheetFinish.balanced;
    final tint = glass ? base.withValues(alpha: dark ? 0.78 : 0.82) : base;
    Widget top = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.025, 0.6, 1],
          colors: [
            Color.alphaBlend(
              Colors.white.withValues(alpha: dark ? 0.19 : 0.75),
              tint,
            ),
            tint,
            tint,
            base,
          ],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: const Alignment(-0.6, 1),
            colors: [
              Colors.white.withValues(alpha: dark ? 0.06 : 0.28),
              Colors.white.withValues(alpha: 0),
            ],
          ),
        ),
        child: header,
      ),
    );
    if (glass) {
      // The outer clip rounds the corners. Bound sampling to the header too.
      top = ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 11, sigmaY: 11),
          child: top,
        ),
      );
    }
    return top;
  }
}
