import 'dart:async';

import 'package:fl_clash/views/dashboard/hero_identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Editing locks the hero without muting its controls or session transitions.
class HeroSignalPause extends InheritedWidget {
  const HeroSignalPause({
    super.key,
    required this.paused,
    required super.child,
  });

  final bool paused;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HeroSignalPause>()?.paused ??
      false;

  @override
  bool updateShouldNotify(HeroSignalPause oldWidget) =>
      oldWidget.paused != paused;
}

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
  Duration _epoch = Duration.zero;
  Duration _elapsed = Duration.zero;
  bool _paused = false;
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
    final enabled = widget.enabled && !MediaQuery.disableAnimationsOf(context);
    final next = enabled ? widget.state : null;
    final paused =
        !TickerMode.valuesOf(context).enabled ||
        (next != HeroLinkState.changing &&
            (ModalRoute.isCurrentOf(context) == false ||
                HeroSignalPause.of(context)));
    if (_running == next && _paused == paused) return;
    _sweep?.cancel();
    final binding = SchedulerBinding.instance;
    final now = binding.schedulerPhase == SchedulerPhase.idle
        ? Duration.zero
        : binding.currentFrameTimeStamp;
    if (_running != next) {
      _phase.reset();
      _elapsed = Duration.zero;
    } else if (paused) {
      _phase.stop();
      _elapsed = now - _epoch;
    }
    _running = next;
    _paused = paused;
    if (paused) return;
    switch (next) {
      case HeroLinkState.active:
        _epoch = now - _elapsed;
        _phase.duration = heroSweepDuration;
        if (!_phase.isCompleted) _phase.forward();
        final offset = Duration(
          microseconds:
              _elapsed.inMicroseconds % heroSignalCycle.inMicroseconds,
        );
        if (offset == Duration.zero) {
          _repeatSweep();
        } else {
          // Resume the interrupted pass or its quiet interval, without
          // replaying cycles that elapsed behind the sheet.
          _sweep = Timer(heroSignalCycle - offset, () {
            _phase.forward(from: 0);
            _repeatSweep();
          });
        }
      case HeroLinkState.paused:
        _phase.repeat(period: const Duration(milliseconds: 5200));
      case HeroLinkState.changing:
        _phase.repeat(period: const Duration(milliseconds: 1600));
      case HeroLinkState.idle || HeroLinkState.failed || null:
        break;
    }
  }

  void _repeatSweep() {
    _sweep = Timer.periodic(heroSignalCycle, (_) => _phase.forward(from: 0));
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
