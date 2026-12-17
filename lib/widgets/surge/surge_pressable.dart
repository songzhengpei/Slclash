import 'dart:async';

import 'package:flutter/material.dart';

import 'surge_motion.dart';
import 'surge_theme_extension.dart';

class SurgePressable extends StatefulWidget {
  const SurgePressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius = BorderRadius.zero,
    this.overlayInsets = EdgeInsets.zero,
    this.overlayBaseColor,
    this.scaleFeedback = true,
    this.overlayFeedback = true,
    this.overlayOpacity,
    this.compact = false,
    this.enabled = true,
    this.semanticLabel,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadiusGeometry borderRadius;
  final EdgeInsetsGeometry overlayInsets;
  final Color? overlayBaseColor;
  final bool scaleFeedback;
  final bool overlayFeedback;
  final double? overlayOpacity;
  final bool compact;
  final bool enabled;
  final String? semanticLabel;
  final HitTestBehavior behavior;

  @override
  State<SurgePressable> createState() => _SurgePressableState();
}

class _SurgePressableState extends State<SurgePressable> {
  bool _pressed = false;
  bool _down = false;
  bool _reduceMotion = false;
  Timer? _minimumPress;

  bool get _interactive =>
      widget.enabled && (widget.onTap != null || widget.onLongPress != null);

  void _press(TapDownDetails _) {
    _down = true;
    _minimumPress?.cancel();
    // A tap that wins the gesture arena on release can send down and up
    // before the next frame. Hold only the visual feedback, never the tap.
    if (!_reduceMotion) {
      _minimumPress = Timer(const Duration(milliseconds: 56), () {
        _minimumPress = null;
        if (!_down) _cancel();
      });
    }
    if (!_pressed) setState(() => _pressed = true);
  }

  void _release(TapUpDetails _) {
    _down = false;
    if (_minimumPress == null) _cancel();
  }

  void _reset() {
    _minimumPress?.cancel();
    _minimumPress = null;
    _pressed = _down = false;
  }

  void _cancel() {
    if (_pressed) setState(_reset);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _minimumPress?.cancel();
      _minimumPress = null;
      _pressed = _down;
    }
  }

  @override
  void didUpdateWidget(covariant SurgePressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_interactive) _reset();
  }

  @override
  void dispose() {
    _minimumPress?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final duration = _reduceMotion ? Duration.zero : SurgeMotion.press;
    final overlayInsets = widget.overlayInsets.resolve(
      Directionality.of(context),
    );
    final overlayColor = surge.textPrimary.withValues(
      alpha: widget.overlayOpacity ?? SurgeMotion.pressedOverlayOpacity,
    );
    final pressedSurfaceColor = widget.overlayBaseColor == null
        ? null
        : Color.alphaBlend(overlayColor, widget.overlayBaseColor!);
    final scale = !widget.scaleFeedback || !_pressed
        ? 1.0
        : widget.compact
        ? SurgeMotion.compactPressedScale
        : SurgeMotion.pressedScale;
    Widget result = AnimatedScale(
      scale: scale,
      duration: duration,
      curve: SurgeMotion.stateCurve,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          ClipRRect(borderRadius: widget.borderRadius, child: widget.child),
          if (widget.overlayFeedback)
            Positioned(
              left: -overlayInsets.left,
              top: -overlayInsets.top,
              right: -overlayInsets.right,
              bottom: -overlayInsets.bottom,
              child: IgnorePointer(
                child: ClipRRect(
                  borderRadius: widget.borderRadius,
                  child: AnimatedOpacity(
                    opacity: _pressed ? 1 : 0,
                    duration: duration,
                    curve: SurgeMotion.stateCurve,
                    child: ColoredBox(color: overlayColor),
                  ),
                ),
              ),
            ),
          if (pressedSurfaceColor != null && overlayInsets.top > 0)
            Positioned(
              left: -overlayInsets.left,
              top: -overlayInsets.top,
              right: -overlayInsets.right,
              height: overlayInsets.top * 2,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _pressed ? 1 : 0,
                  duration: duration,
                  curve: SurgeMotion.stateCurve,
                  child: ColoredBox(color: pressedSurfaceColor),
                ),
              ),
            ),
          if (pressedSurfaceColor != null && overlayInsets.bottom > 0)
            Positioned(
              left: -overlayInsets.left,
              right: -overlayInsets.right,
              bottom: -overlayInsets.bottom,
              height: overlayInsets.bottom * 2,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _pressed ? 1 : 0,
                  duration: duration,
                  curve: SurgeMotion.stateCurve,
                  child: ColoredBox(color: pressedSurfaceColor),
                ),
              ),
            ),
        ],
      ),
    );
    result = GestureDetector(
      behavior: widget.behavior,
      onTap: _interactive ? widget.onTap : null,
      onLongPress: _interactive ? widget.onLongPress : null,
      onTapDown: _interactive ? _press : null,
      onTapUp: _interactive ? _release : null,
      onTapCancel: _interactive ? _cancel : null,
      child: result,
    );
    return Semantics(
      button: _interactive,
      enabled: widget.enabled,
      label: widget.semanticLabel,
      child: result,
    );
  }
}
