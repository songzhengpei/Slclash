import 'dart:async';
import 'dart:math';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/color.dart';
import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/common/picker.dart';
import 'package:fl_clash/common/subscription_link.dart';
import 'package:fl_clash/state.dart';

import 'package:fl_clash/theme/typography/typography_context.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> with WidgetsBindingObserver {
  // Android's noDuplicates filter runs before the scan-window check.
  // Retry frames so a code first seen outside the frame still works.
  final controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    formats: const [BarcodeFormat.qrCode],
  );

  bool _picking = false;
  bool _finished = false;
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _handleBarcode(BarcodeCapture capture) {
    if (!mounted ||
        _finished ||
        _picking ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    // ML Kit may classify a custom scheme as text, even for a valid link.
    for (final barcode in capture.barcodes) {
      final link = SubscriptionLink.parse(barcode.rawValue);
      if (link == null) continue;
      _finished = true;
      Navigator.pop<SubscriptionLink>(context, link);
      return;
    }
    if (!_invalid && capture.barcodes.isNotEmpty) {
      setState(() => _invalid = true);
    }
  }

  Future<void> _pick() async {
    if (_finished || _picking) return;
    _picking = true;
    BarcodeCapture? capture;
    try {
      capture = await globalState.safeRun<BarcodeCapture?>(
        () => picker.pickerConfigQRCode(controller),
      );
    } finally {
      _picking = false;
    }
    if (capture != null) _handleBarcode(capture);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (_finished || !controller.value.hasCameraPermission) return;
    switch (state) {
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        return;
      case AppLifecycleState.resumed:
        unawaited(controller.start());
      case AppLifecycleState.inactive:
        unawaited(controller.stop());
    }
  }

  @override
  Widget build(BuildContext context) {
    final double sideLength = min(
      400,
      MediaQuery.of(context).size.width * 0.67,
    );
    final scanWindow = Rect.fromCenter(
      center: MediaQuery.sizeOf(context).center(Offset.zero),
      width: sideLength,
      height: sideLength,
    );
    return ScanViewfinder(
      scanWindow: scanWindow,
      camera: MobileScanner(
        controller: controller,
        scanWindow: scanWindow,
        onDetect: _handleBarcode,
      ),
      torch: ValueListenableBuilder<MobileScannerState>(
        valueListenable: controller,
        builder: (context, state, _) => ScanTorchButton(
          state: state.torchState,
          onTap: controller.toggleTorch,
        ),
      ),
      onPick: _pick,
      invalid: _invalid,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(controller.dispose());
    super.dispose();
  }
}

class ScanTorchButton extends StatelessWidget {
  const ScanTorchButton({super.key, required this.state, required this.onTap});
  final TorchState state;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final active = state == TorchState.on || state == TorchState.auto;
    return IconButton(
      tooltip: Localizations.localeOf(context).languageCode == 'zh'
          ? '手电筒'
          : 'Flashlight',
      isSelected: active,
      style: IconButton.styleFrom(
        backgroundColor: active ? Colors.white : Colors.black54,
        foregroundColor: active ? Colors.black : Colors.white,
        disabledForegroundColor: Colors.white54,
        minimumSize: const Size.square(48),
      ),
      onPressed: state == TorchState.unavailable ? null : onTap,
      icon: SlIcon(
        state == TorchState.auto
            ? SurgeIcons.flashAuto
            : active
            ? SurgeIcons.flashOn
            : SurgeIcons.flashOff,
      ),
    );
  }
}

class ScanViewfinder extends StatelessWidget {
  const ScanViewfinder({
    super.key,
    required this.scanWindow,
    required this.camera,
    required this.torch,
    required this.onPick,
    this.invalid = false,
  });
  final Rect scanWindow;
  final Widget camera;
  final Widget torch;
  final VoidCallback onPick;
  final bool invalid;
  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(child: camera),
          IgnorePointer(child: CustomPaint(painter: _ScanCorners(scanWindow))),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton.filled(
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).closeButtonTooltip,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.square(48),
                        ),
                        onPressed: () => Navigator.pop(context),
                        icon: const SlIcon(SurgeIcons.close),
                      ),
                      torch,
                    ],
                  ),
                  const Spacer(),
                  Text(
                    invalid
                        ? (zh
                              ? '未找到订阅链接，请扫描订阅二维码'
                              : 'Scan a subscription QR code')
                        : (zh ? '将二维码放入框内' : 'Center the QR code in the frame'),
                    textAlign: TextAlign.center,
                    style: context.typography.itemLabel.copyWith(
                      color: Colors.white,
                      shadows: const [
                        Shadow(blurRadius: 6, color: Colors.black),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      minimumSize: const Size(150, 48),
                    ),
                    onPressed: onPick,
                    icon: const SlIcon(SurgeIcons.photoLibrary, size: 20),
                    label: Text(
                      zh ? '从相册选择' : 'Choose from gallery',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanCorners extends CustomPainter {
  const _ScanCorners(this.window);
  final Rect window;
  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(window, const Radius.circular(18));
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(frame),
      Paint()..color = Colors.black54,
    );
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white54
      ..strokeWidth = 1;
    canvas.drawRRect(frame, outline);
    canvas.translate(window.center.dx, window.center.dy);
    final r = window.width / 2;
    outline
      ..color = Colors.white
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      canvas.drawPath(
        Path()
          ..moveTo(-r, -r + 36)
          ..lineTo(-r, -r + 18)
          ..arcToPoint(Offset(-r + 18, -r), radius: const Radius.circular(18))
          ..lineTo(-r + 36, -r),
        outline,
      );
      canvas.rotate(pi / 2);
    }
  }

  @override
  bool shouldRepaint(_ScanCorners oldDelegate) => window != oldDelegate.window;
}

class ScannerOverlay extends CustomPainter {
  const ScannerOverlay({required this.scanWindow, this.borderRadius = 12.0});

  final Rect scanWindow;
  final double borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final backgroundPath = Path()..addRect(Rect.largest);

    final cutoutPath = Path()
      ..addRSuperellipse(
        RSuperellipse.fromRectAndCorners(
          scanWindow,
          topLeft: Radius.circular(borderRadius),
          topRight: Radius.circular(borderRadius),
          bottomLeft: Radius.circular(borderRadius),
          bottomRight: Radius.circular(borderRadius),
        ),
      );

    final backgroundPaint = Paint()
      ..color = Colors.black.opacity50
      ..style = PaintingStyle.fill
      ..blendMode = BlendMode.dstOut;

    final backgroundWithCutout = Path.combine(
      PathOperation.difference,
      backgroundPath,
      cutoutPath,
    );

    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0;

    final border = RSuperellipse.fromRectAndCorners(
      scanWindow,
      topLeft: Radius.circular(borderRadius),
      topRight: Radius.circular(borderRadius),
      bottomLeft: Radius.circular(borderRadius),
      bottomRight: Radius.circular(borderRadius),
    );

    canvas.drawPath(backgroundWithCutout, backgroundPaint);
    canvas.drawRSuperellipse(border, borderPaint);
  }

  @override
  bool shouldRepaint(ScannerOverlay oldDelegate) {
    return scanWindow != oldDelegate.scanWindow ||
        borderRadius != oldDelegate.borderRadius;
  }
}
