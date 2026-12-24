import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/dashboard/widgets/quick_options.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'VPN shortcut retains its sheet, independent switches and stack picker',
    (tester) async {
      const size = Size(384, 824);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          viewSizeProvider.overrideWithBuild((_, _) => size),
          isMobileViewProvider.overrideWithValue(true),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      globalState.mihomoVersion = '1.19.30';
      final initial = container.read(vpnSettingProvider);
      final network = container.read(networkSettingProvider);
      const spec = StaticThemeSpec.grayBlackLight;
      final text = buildSlclashTextTheme();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: globalState.navigatorKey,
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.delegate.supportedLocales,
            theme: ThemeData(
              colorScheme: spec.colorScheme,
              textTheme: text,
              extensions: [
                SurgeTheme.fromColors(
                  spec.colors,
                  stateColors: spec.stateColors,
                ),
                SurgeTypography.fromTextTheme(text),
              ],
            ),
            home: const Scaffold(body: VpnButton()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('VPN'));
      final labels = AppLocalizations.current;
      final sheet = find.byType(AdaptiveSheetScaffold);
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.byType(SurgeSwitch)),
        findsNWidgets(2),
      );
      await tap(find.text(labels.vpnEnableDesc));
      expect(container.read(vpnSettingProvider).enable, !initial.enable);
      await tap(find.text(labels.systemProxy));
      expect(
        container.read(vpnSettingProvider).systemProxy,
        !initial.systemProxy,
      );
      expect(container.read(networkSettingProvider), network);
      // Simulate a saved choice on a pre-Mips build while the sheet is observing it.
      container
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith.tun(stack: TunStack.mixed));
      await tester.pumpAndSettle();
      expect(find.text('mixed'), findsOneWidget);
      await tap(find.text(labels.stackMode));
      expect(find.text('mips'), findsNothing);
      await tap(find.text('system').last);
      expect(
        container.read(patchClashConfigProvider).tun.stack,
        TunStack.system,
      );
      expect(sheet, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
