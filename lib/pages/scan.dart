import 'dart:async';
import 'dart:math';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/color.dart';
import 'package:fl_clash/common/icons.dart';
import 'package:fl_clash/common/picker.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/views/profiles/profile_form.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/activate_box.dart';
import 'package:fl_clash/widgets/editor_renewal.dart';
import 'package:fl_clash/theme/typography/typography_context.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

String? scannedProfileUrl(Iterable<Barcode> barcodes) {
  for (final barcode in barcodes) {
    final value = barcode.rawValue?.trim();
    if (value != null && validProfileUrl(value)) return value;
  }
  return null;
}

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> with WidgetsBindingObserver {
  MobileScannerController controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );

  bool _picking = false;
  bool _returned = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _complete(String? value) {
    if (!mounted || _returned || ModalRoute.isCurrentOf(context) != true) return;
    if (value == null || !validProfileUrl(value)) {
      globalState.showNotifier(AppLocalizations.of(context).pleaseUploadValidQrcode);
      return;
    }
    _returned = true;
    Navigator.pop<String>(context, value);
  }

  void _handleBarcode(BarcodeCapture capture) {
    if (_picking || capture.barcodes.isEmpty) return;
    _complete(scannedProfileUrl(capture.barcodes));
  }

  Future<void> _pick() async {
    if (_picking || _returned) return;
    _picking = true;
    try {
      final value = await picker.pickerConfigQRCode();
      if (value != null) _complete(value.trim());
    } catch (_) {
      _complete(null);
    } finally {
      _picking = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // MobileScanner owns the initial start and barcode subscription. Permission
    // prompts can emit inactive/resumed before that first start completes.
    if (_returned || !controller.value.hasCameraPermission ||
        controller.value.isStarting) {
      return;
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(controller.start());
    } else if (state == AppLifecycleState.inactive) {
      unawaited(controller.stop());
    }
  }

  Widget _camera(Rect scanWindow) => MobileScanner(
    controller: controller,
    scanWindow: scanWindow,
    onDetect: _handleBarcode,
    errorBuilder: (context, error) {
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
      return Center(
        child: FractionallySizedBox(
          widthFactor: .6,
          child: Text(
            denied
                ? (zh ? '请在系统设置中允许使用相机，或从相册选择' : 'Allow camera access in Settings or choose from the gallery.')
                : (zh ? '相机不可用，请从相册选择' : 'Camera unavailable. Choose from the gallery.'),
            textAlign: TextAlign.center,
            style: context.typography.itemLabel.copyWith(color: Colors.white),
          ),
        ),
      );
    },
  );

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
    if (useR48) {
      return ScanViewfinder(
        scanWindow: scanWindow,
        camera: _camera(scanWindow),
        torch: ValueListenableBuilder<MobileScannerState>(
          valueListenable: controller,
          builder: (context, state, _) => ScanTorchButton(
            state: state.torchState,
            onTap: controller.toggleTorch,
          ),
        ),
        onPick: _pick,
      );
    }
    return Scaffold(
      body: Stack(
        children: [
          Center(
            child: _camera(scanWindow),
          ),
          CustomPaint(painter: ScannerOverlay(scanWindow: scanWindow)),
          AppBar(
            backgroundColor: Colors.transparent,
            automaticallyImplyLeading: false,
            leading: IconButton(
              style: IconButton.styleFrom(
                iconSize: 32,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.of(context).pop();
              },
              icon: const SlIcon(SurgeIcons.close),
            ),
            actions: [
              ValueListenableBuilder<MobileScannerState>(
                valueListenable: controller,
                builder: (context, state, _) {
                  var icon = const SlIcon(SurgeIcons.flashOff);
                  var backgroundColor = Colors.black12;
                  switch (state.torchState) {
                    case TorchState.off:
                      icon = const SlIcon(SurgeIcons.flashOff);
                      backgroundColor = Colors.black12;
                    case TorchState.on:
                      icon = const SlIcon(SurgeIcons.flashOn);
                      backgroundColor = Colors.orange;
                    case TorchState.unavailable:
                      icon = const SlIcon(SurgeIcons.flashOff);
                      backgroundColor = Colors.transparent;
                    case TorchState.auto:
                      icon = const SlIcon(SurgeIcons.flashAuto);
                      backgroundColor = Colors.orange;
                  }
                  return Container(
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    child: ActivateBox(
                      active: state.torchState != TorchState.unavailable,
                      child: IconButton(
                        color: Colors.white,
                        icon: icon,
                        style: IconButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor: backgroundColor,
                        ),
                        onPressed: () => controller.toggleTorch(),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          Container(
            margin: const EdgeInsets.only(bottom: 32),
            alignment: Alignment.bottomCenter,
            child: IconButton(
              color: Colors.white,
              style: IconButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.grey,
              ),
              padding: const EdgeInsets.all(16),
              iconSize: 32.0,
              onPressed: _pick,
              icon: const SlIcon(SurgeIcons.camera),
            ),
          ),
        ],
      ),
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
  });
  final Rect scanWindow;
  final Widget camera;
  final Widget torch;
  final VoidCallback onPick;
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
                    zh ? '将二维码放入框内' : 'Center the QR code in the frame',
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
