import 'package:flutter/material.dart';

import 'surge_motion.dart';

class SurgeAnimatedReveal extends StatefulWidget {
  const SurgeAnimatedReveal({
    super.key,
    required this.visible,
    required this.child,
    this.alignment = Alignment.topCenter,
  });

  final bool visible;
  final Widget child;
  final AlignmentGeometry alignment;

  @override
  State<SurgeAnimatedReveal> createState() => _SurgeAnimatedRevealState();
}

class _SurgeAnimatedRevealState extends State<SurgeAnimatedReveal> {
  // Retain the visible field when switching motion settings. An outgoing
  // child can still be fading out when the next reveal starts.
  var _visibleKey = GlobalKey();

  @override
  void didUpdateWidget(SurgeAnimatedReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible && !oldWidget.visible) _visibleKey = GlobalKey();
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.visible
        ? KeyedSubtree(key: _visibleKey, child: widget.child)
        : const SizedBox(key: ValueKey(false), width: double.infinity);
    if (MediaQuery.disableAnimationsOf(context)) return target;
    return AnimatedSize(
      duration: SurgeMotion.container,
      reverseDuration: SurgeMotion.reveal,
      curve: SurgeMotion.stateCurve,
      alignment: widget.alignment,
      child: AnimatedSwitcher(
        duration: SurgeMotion.reveal,
        reverseDuration: SurgeMotion.state,
        switchInCurve: SurgeMotion.enterCurve,
        switchOutCurve: SurgeMotion.exitCurve,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: widget.alignment,
          children: [...previousChildren, ?currentChild],
        ),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (context, child) => Transform.translate(
              offset: Offset(
                0,
                -SurgeMotion.revealOffset * (1 - animation.value),
              ),
              child: child,
            ),
          ),
        ),
        child: target,
      ),
    );
  }
}
