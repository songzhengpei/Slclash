import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

class SurgeNavLens extends StatefulWidget {
  const SurgeNavLens({super.key, required this.sigma, required this.child});

  final double sigma;
  final Widget child;

  @override
  State<SurgeNavLens> createState() => _SurgeNavLensState();
}

class _SurgeNavLensState extends State<SurgeNavLens> {
  ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;
  ui.ImageFilter? _lens;
  (Rect, double)? _geometry;

  @override
  void initState() {
    super.initState();
    if (ui.ImageFilter.isShaderFilterSupported) {
      _load();
    } else {
      debugPrint('R03_LENS unsupported');
    }
  }

  Future<void> _load() async {
    try {
      // Flutter caches the program by asset key. Uniforms belong to this bar.
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/surge_nav_lens.frag',
      );
      if (mounted) setState(() => _program = program);
    } catch (_) {
      debugPrint('R03_LENS load failed');
    }
  }

  void _syncBounds(double dpr) {
    if (!mounted || _program == null) return;
    final box = context.findRenderObject() as RenderBox;
    if (!box.hasSize || box.size.isEmpty) return;
    final bounds = box.localToGlobal(Offset.zero) & box.size;
    if (!bounds.isFinite || _geometry == (bounds, dpr)) return;
    ui.FragmentShader? shader;
    try {
      shader = _program!.fragmentShader();
      shader
        ..setFloat(2, bounds.left * dpr)
        ..setFloat(3, bounds.top * dpr)
        ..setFloat(4, bounds.width * dpr)
        ..setFloat(5, bounds.height * dpr)
        ..setFloat(6, dpr);
      _lens = ui.ImageFilter.shader(shader);
      if (_shader == null) debugPrint('R03_LENS ready');
      _geometry = (bounds, dpr);
    } catch (_) {
      shader?.dispose();
      shader = null;
      _program = null;
      _lens = null;
      debugPrint('R03_LENS filter failed');
    }
    _shader?.dispose();
    setState(() => _shader = shader);
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_program != null) {
      final dpr = MediaQuery.of(context).devicePixelRatio;
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncBounds(dpr));
    }
    final blur = ui.ImageFilter.blur(
      sigmaX: widget.sigma,
      sigmaY: widget.sigma,
    );
    final lens = _lens;
    return BackdropFilter(
      filter: lens == null
          ? blur
          : ui.ImageFilter.compose(inner: blur, outer: lens),
      child: widget.child,
    );
  }
}
