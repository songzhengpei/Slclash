import 'dart:async';
import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:flutter/material.dart';

/// Drives the star trails and action dots only while visible.
class HeroSignalMotion extends StatefulWidget {
  const HeroSignalMotion({
    super.key,
    required this.state,
    required this.builder,
    this.enabled = true,
  });
  final HeroLinkState state;
  final bool enabled;
  final CustomPainter Function(Animation<double>) builder;
  @override
  State<HeroSignalMotion> createState() => _HeroSignalMotionState();
}

class _HeroSignalMotionState extends State<HeroSignalMotion>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(vsync: this);
  Timer? _sweep;
  HeroLinkState? _running;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant HeroSignalMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state ||
        oldWidget.enabled != widget.enabled) {
      _syncMotion();
    }
  }

  void _syncMotion() {
    final enabled =
        widget.enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    final next = enabled ? widget.state : null;
    if (_running == next) return;
    _running = next;
    _sweep?.cancel();
    _phase.reset();
    switch (next) {
      case HeroLinkState.active:
        // Let the raster thread rest for 1.6 seconds between light passes.
        _phase.duration = heroSweepDuration;
        _phase.forward();
        _sweep = Timer.periodic(
          heroSignalCycle,
          (_) => _phase.forward(from: 0),
        );
      case HeroLinkState.paused:
        _phase.repeat(period: const Duration(milliseconds: 5200));
      case HeroLinkState.changing:
        _phase.repeat(period: const Duration(milliseconds: 1600));
      case HeroLinkState.idle || HeroLinkState.failed || null:
        break;
    }
  }

  @override
  void dispose() {
    _sweep?.cancel();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: widget.builder(_phase),
        child: const SizedBox.expand(),
      ),
    );
  }
}
