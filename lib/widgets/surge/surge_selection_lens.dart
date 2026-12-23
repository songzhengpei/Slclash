import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kProfileMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Replaces only a moving selection's material. Labels and hit targets are
/// painted by the parent afterwards. The child is the non-shader fallback.
class SurgeSelectionLens extends SingleChildRenderObjectWidget {
  const SurgeSelectionLens({
    super.key,
    required this.radius,
    required this.film,
    required this.dark,
    this.lightModeThumb = false,
    this.navigationLimit = 0,
    required super.child,
  });

  final double radius;
  final Color film;
  final bool dark;
  final bool lightModeThumb;

  /// Dark maximum / light minimum sRGB channel on the navigation reading
  /// plane. Zero keeps the original segmented-control optics.
  final int navigationLimit;

  _LensStyle _style(BuildContext context) => (
    radius: radius,
    film: film,
    dark: dark,
    lightModeThumb: lightModeThumb,
    navigationLimit: navigationLimit,
    dpr: MediaQuery.devicePixelRatioOf(context),
    screen: MediaQuery.sizeOf(context),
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
  bool lightModeThumb,
  int navigationLimit,
  double dpr,
  Size screen,
});

class _SelectionLens extends RenderProxyBox {
  _SelectionLens(this._style) {
    _prepare();
  }

  static final _program = _load();
  static Future<ui.FragmentProgram?> _load() async {
    if (!ui.ImageFilter.isShaderFilterSupported) {
      if (kProfileMode) {
        debugPrint('M05_LENS unsupported fallback=M04');
      }
      return null;
    }
    try {
      return await ui.FragmentProgram.fromAsset(
        'shaders/surge_selection_lens.frag',
      );
    } catch (e) {
      if (kProfileMode) {
        debugPrint('M05_LENS load failed fallback=M04 $e');
      }
      return null;
    }
  }

  _LensStyle _style;
  set style(_LensStyle value) {
    if (_style == value) return;
    _style = value;
    markNeedsPaint();
  }

  final _backdrop = LayerHandle<SelectionLensLayer>();
  ({Rect bounds, Offset passOrigin, _LensStyle style})? _lastInputs;
  ui.ImageFilter? _lastFilter;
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
      if (kProfileMode) {
        debugPrint('M05_LENS init failed fallback=M04 $e');
      }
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

    final radius = _style.radius;
    final dark = _style.dark;
    final dpr = _style.dpr;
    final rect = offset & size;
    if (_backdrop.layer == null) {
      try {
        // Validate the uniform layout and backend before replacing M04.
        _filterFor(
          Rect.fromLTWH(0, 0, size.width * dpr, size.height * dpr),
          Offset.zero,
        );
      } catch (e) {
        if (kProfileMode) {
          debugPrint('M05_LENS filter failed fallback=M04 $e');
        }
        _shader = null;
        shader.dispose();
        super.paint(context, offset);
        return;
      }
      if (kProfileMode) {
        debugPrint('M05_LENS ready size=$size radius=$radius dpr=$dpr');
      }
      _backdrop.layer = SelectionLensLayer(_filterFor);
    }
    _backdrop.layer!.bounds = rect;
    final shape = RRect.fromRectAndRadius(
      rect,
      Radius.circular(radius),
    ).scaleRadii();
    // Blur only the exterior contact edge, never the sampled image.
    context.canvas.drawRRect(
      shape.shift(const Offset(0, .65)),
      Paint()
        ..color = _style.lightModeThumb
            ? Color(dark ? 0x15000000 : 0x0d000000)
            : Color(dark ? 0x29000000 : 0x19000000)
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

  ui.ImageFilter _filterFor(Rect bounds, Offset passOrigin) {
    final inputs = (bounds: bounds, passOrigin: passOrigin, style: _style);
    if (inputs == _lastInputs) return _lastFilter!;
    final (
      :radius,
      :film,
      :dark,
      :dpr,
      :screen,
      :lightModeThumb,
      :navigationLimit,
    ) = _style;
    final width = screen.width;
    final position = width > 0 ? 2 * bounds.center.dx / (width * dpr) - 1 : 0.0;
    final shader = _shader!;
    shader
      ..setFloat(2, bounds.left)
      ..setFloat(3, bounds.top)
      ..setFloat(4, bounds.width)
      ..setFloat(5, bounds.height)
      ..setFloat(6, dpr)
      ..setFloat(7, radius)
      ..setFloat(8, film.r)
      ..setFloat(9, film.g)
      ..setFloat(10, film.b)
      ..setFloat(11, film.a)
      ..setFloat(12, dark ? 1 : 0)
      ..setFloat(13, position.clamp(-1.0, 1.0))
      ..setFloat(14, passOrigin.dx)
      ..setFloat(15, passOrigin.dy)
      ..setFloat(16, screen.width * dpr)
      ..setFloat(17, screen.height * dpr)
      ..setFloat(18, lightModeThumb ? 1 : 0)
      ..setFloat(19, navigationLimit / 255);
    _lastFilter = ui.ImageFilter.shader(shader);
    _lastInputs = inputs;
    return _lastFilter!;
  }
}

/// A retained repaint boundary can move without repainting the lens. Resolve
/// the clip in backdrop pixels when its ancestors push their scene transforms.
/// The root TransformLayer already includes the device pixel ratio.
@visibleForTesting
class SelectionLensLayer extends ContainerLayer {
  SelectionLensLayer(this._filterFor);

  final ui.ImageFilter Function(Rect, Offset) _filterFor;
  late Rect bounds;

  @override
  bool get alwaysNeedsAddToScene => true;

  Offset _applyAncestors(Layer child, Matrix4 transform) {
    final ancestor = child.parent;
    if (ancestor == null) return Offset.zero;
    final origin = _applyAncestors(ancestor, transform);
    ancestor.applyTransform(child, transform);
    // StretchEffect inserts an ImageFiltered pass during overscroll. Its
    // corner markers anchor the pass to the viewport, before the stretch.
    if (ancestor is ImageFilterLayer) {
      return MatrixUtils.transformPoint(transform, Offset.zero);
    }
    return origin;
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    final transform = Matrix4.identity();
    final passOrigin = _applyAncestors(this, transform);
    final pixels = MatrixUtils.transformRect(transform, bounds);
    engineLayer = builder.pushBackdropFilter(
      _filterFor(pixels, passOrigin),
      oldLayer: engineLayer as ui.BackdropFilterEngineLayer?,
    );
    builder.pop();
  }
}
