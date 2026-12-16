import 'package:flutter/material.dart';

import 'dashboard_control_finish.dart';

Widget buildDashboardFinish(
  DashboardControlFinish? override,
  Widget Function(DashboardControlFinish) builder,
) {
  if (override != null) return builder(override);
  if (!dashboardFinishEnabled) return builder(DashboardControlFinish.original);
  return ValueListenableBuilder(
    valueListenable: dashboardControlFinish,
    builder: (_, finish, _) => builder(finish),
  );
}

/// Paint the entire field pair or the moving thumb in one piece. The border
/// belongs to DecoratedBox, so it never consumes space inside a hit target.
class DashboardControlSurface extends StatelessWidget {
  const DashboardControlSurface({
    super.key,
    required this.base,
    required this.radius,
    this.thumb = false,
    this.lightModeThumb = false,
    this.child,
  });

  final Color base;
  final BorderRadius radius;
  final bool thumb;
  final bool lightModeThumb;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final lightEdge = thumb && lightModeThumb;
    final opacity = thumb ? .89 : .82;
    Color tone(double amount) => Color.lerp(
      base,
      amount > 0 ? Colors.white : Colors.black,
      amount.abs(),
    )!.withValues(alpha: opacity);

    final shadowAlpha = thumb ? (dark ? .14 : .075) : (dark ? .19 : .085);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: thumb ? const [0, .10, 1] : null,
          colors: thumb
              ? [
                  tone(dark ? .045 : 1),
                  tone(dark ? .026 : .62),
                  tone(dark ? -.012 : -.002),
                ]
              : [tone(dark ? .045 : .55), tone(dark ? -.025 : -.012)],
        ),
        border: Border.all(
          color: lightEdge
              ? Colors.white.withValues(alpha: dark ? .12 : .55)
              : (dark ? Colors.white : Colors.black).withValues(
                  alpha: thumb ? (dark ? .105 : .07) : .085,
                ),
          width: .5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: lightEdge ? shadowAlpha * .5 : shadowAlpha,
            ),
            offset: Offset(0, thumb ? .8 : .9),
            blurRadius: 1.7,
            spreadRadius: thumb ? -.5 : -.35,
          ),
        ],
      ),
      child: child,
    );
  }
}
