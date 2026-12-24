import 'dart:async';

import 'package:fl_clash/common/subscription_link.dart';
import 'package:fl_clash/pages/scan.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class _Camera extends MobileScannerPlatform {
  final frames = StreamController<BarcodeCapture>.broadcast();
  final starts = <StartOptions>[];
  @override
  Stream<BarcodeCapture> get barcodesStream => frames.stream;
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    starts.add(startOptions);
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(480, 640),
    );
  }

  @override
  Widget buildCameraView() => const SizedBox.expand();
  @override
  Future<void> updateScanWindow(Rect? window) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets(
    'the camera retries, ignores invalid frames and accepts a text QR only once',
    (tester) async {
      final previous = MobileScannerPlatform.instance;
      final camera = _Camera();
      MobileScannerPlatform.instance = camera;
      addTearDown(() async {
        MobileScannerPlatform.instance = previous;
        await camera.frames.close();
      });
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: ThemeData(
            extensions: [
              SurgeTypography.fromTextTheme(buildSlclashTextTheme()),
            ],
          ),
          home: const Scaffold(),
        ),
      );
      final result = navigator.currentState!.push<SubscriptionLink>(
        MaterialPageRoute(builder: (_) => const ScanPage()),
      );
      await tester.pumpAndSettle();
      expect(camera.starts.single.detectionSpeed, DetectionSpeed.normal);
      const noise = Barcode(rawValue: 'unrelated');
      camera.frames.add(const BarcodeCapture());
      camera.frames.add(const BarcodeCapture(barcodes: [noise]));
      await tester.pumpAndSettle();
      expect(find.byType(ScanPage), findsOneWidget);
      const valid = BarcodeCapture(
        barcodes: [
          noise,
          Barcode(
            type: BarcodeType.text,
            rawValue:
                'clash://install-config?url=https%3A%2F%2Fvault.example%2Fconfig%2Fmain%2Ftest&name=Connect',
          ),
        ],
      );
      camera.frames.add(valid);
      camera.frames.add(valid);
      await tester.pumpAndSettle();
      expect(find.byType(ScanPage), findsNothing);
      final link = await result;
      expect(link?.name, 'Connect');
      expect(link?.url, 'https://vault.example/config/main/test');
      expect(navigator.currentState!.canPop(), isFalse);
    },
  );
}
