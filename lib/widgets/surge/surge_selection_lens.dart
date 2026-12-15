import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Replaces only a moving selection's material. Labels and hit targets are
/// painted by the parent afterwards. The child is the unmodified M04 surface.
class SurgeSelectionLens extends SingleChildRenderObjectWidget {
  const SurgeSelectionLens({
    super.key,
    required this.radius,
    required this.film,
    required this.dark,
    required super.child,
  });

  final double radius;
  final Color film;
  final bool dark;

  _LensStyle _style(BuildContext context) => (
    radius: radius,
    film: film,
    dark: dark,
    dpr: MediaQuery.devicePixelRatioOf(context),
    width: MediaQuery.sizeOf(context).width,
  );

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _SelectionLens(_style(context));

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderProxyBox renderObject,
  ) {
    (renderObject as _SelectionLens).style = _style(context);
  }
}

typedef _LensStyle = ({
  double radius,
  Color film,
  bool dark,
  double dpr,
  double width,
});

class _SelectionLens extends RenderProxyBox {
  _SelectionLens(this._style) {
    _prepare();
  }

  static final _program = _load();
  static Future<ui.FragmentProgram?> _load() async {
    if (!ui.ImageFilter.isShaderFilterSupported) {
      debugPrint('M05_LENS unsupported fallback=M04');
      return null;
    }
    try {
      return await ui.FragmentProgram.fromAsset(
        'shaders/surge_selection_lens.frag',
      );
    } catch (e) {
      debugPrint('M05_LENS load failed fallback=M04 $e');
      return null;
    }
  }

  _LensStyle _style;
  set style(_LensStyle value) {
    if (_style == value) return;
    _style = value;
    markNeedsPaint();
  }

  final _backdrop = LayerHandle<BackdropFilterLayer>();
  ui.FragmentShader? _shader;
  bool _disposed = false;

  Future<void> _prepare() async {
    final program = await _program;
    if (program == null || _disposed) return;
    try {
      _shader = program.fragmentShader();
      markNeedsCompositingBitsUpdate();
      markNeedsPaint();
    } catch (e) {
      debugPrint('M05_LENS init failed fallback=M04 $e');
    }
  }

  @override
  bool get alwaysNeedsCompositing => _shader != null;

  @override
  void dispose() {
    _disposed = true;
    _backdrop.layer = null;
    _shader?.dispose();
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final shader = _shader;
    if (shader == null || size.isEmpty) {
      super.paint(context, offset);
      return;
    }
    // Resolve geometry during this paint, never from the previous frame.
    final origin = localToGlobal(Offset.zero);
    final (:radius, :film, :dark, :dpr, :width) = _style;
    final position = width > 0 ? (2 * origin.dx + size.width) / width - 1 : 0.0;
    final ui.ImageFilter filter;
    try {
      shader
        ..setFloat(2, origin.dx * dpr)
        ..setFloat(3, origin.dy * dpr)
        ..setFloat(4, size.width * dpr)
        ..setFloat(5, size.height * dpr)
        ..setFloat(6, dpr)
        ..setFloat(7, radius)
        ..setFloat(8, film.r)
        ..setFloat(9, film.g)
        ..setFloat(10, film.b)
        ..setFloat(11, film.a)
        ..setFloat(12, dark ? 1 : 0)
        ..setFloat(13, position.clamp(-1.0, 1.0));
      filter = ui.ImageFilter.shader(shader);
    } catch (e) {
      debugPrint('M05_LENS filter failed fallback=M04 $e');
      _backdrop.layer = null;
      layer = null;
      _shader = null;
      shader.dispose();
      super.paint(context, offset);
      return;
    }
    if (_backdrop.layer == null) {
      debugPrint('M05_LENS ready size=$size radius=$radius dpr=$dpr');
      _backdrop.layer = BackdropFilterLayer();
    }
    _backdrop.layer!.filter = filter;
    final rect = offset & size;
    final shape = RRect.fromRectAndRadius(
      rect,
      Radius.circular(radius),
    ).scaleRadii();
    // Blur only the exterior contact edge, never the sampled image.
    context.canvas.drawRRect(
      shape.shift(const Offset(0, .65)),
      Paint()
        ..color = Color(dark ? 0x29000000 : 0x19000000)
        ..maskFilter = const ui.MaskFilter.blur(BlurStyle.outer, 1.1),
    );
    layer = context.pushClipRRect(
      needsCompositing,
      Offset.zero,
      rect,
      shape,
      (context, _) =>
          context.pushLayer(_backdrop.layer!, (_, _) {}, Offset.zero),
      oldLayer: layer as ClipRRectLayer?,
    );
  }
}
