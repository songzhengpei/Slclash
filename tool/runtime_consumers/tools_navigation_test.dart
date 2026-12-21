// Run with test_host.sh and READINGS_SHOTS to capture the non-active profile flow.
import 'package:fl_clash/common/measure.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/config/rules.dart';
import 'package:fl_clash/views/config/scripts.dart';
import 'package:fl_clash/views/config/subscription_actions.dart';
import 'package:fl_clash/views/profiles/overwrite/overwrite.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/views/audit_screenshots.dart';

void main() {
  configureAuditFonts();
  for (final dark in [false, true]) {
    testWidgets(
      'Tools opens the selected inactive profile, rules and scripts dark=$dark',
      (tester) async {
        final size = Size(dark ? 320 : 384, 803);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const profiles = [
          Profile(id: 7, label: '备用线路', autoUpdateDuration: Duration.zero),
          Profile(id: 8, label: '日常使用', autoUpdateDuration: Duration.zero),
        ];
        final container = ProviderContainer(
          overrides: [
            profilesProvider.overrideWithBuild((_, _) => profiles),
            currentProfileIdProvider.overrideWithBuild((_, _) => 8),
            viewSizeProvider.overrideWithBuild((_, _) => size),
            clashConfigProvider(
              7,
            ).overrideWith((ref) async => const ClashConfig()),
            profileAddedRulesProvider(
              7,
            ).overrideWithBuild((_, _) => Stream.value([])),
            profileDisabledRuleIdsProvider(
              7,
            ).overrideWithBuild((_, _) => Stream.value([])),
            globalRulesProvider.overrideWithBuild((_, _) => Stream.value([])),
            scriptsProvider.overrideWithBuild((_, _) => Stream.value([])),
          ],
        );
        globalState.container = container;
        addTearDown(container.dispose);
        final text = buildSlclashTextTheme();
        final spec = dark
            ? StaticThemeSpec.grayBlackDark
            : StaticThemeSpec.grayBlackLight;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              navigatorKey: globalState.navigatorKey,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.delegate.supportedLocales,
              locale: const Locale('zh', 'CN'),
              theme: ThemeData(
                colorScheme: spec.colorScheme,
                textTheme: text,
                extensions: [
                  SurgeTypography.fromTextTheme(text),
                  SurgeTheme.fromColors(
                    spec.colors,
                    stateColors: spec.stateColors,
                  ),
                ],
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(dark ? 1.3 : 1)),
                child: child!,
              ),
              home: Builder(
                builder: (context) {
                  globalState.measure = Measure.of(context, dark ? 1.3 : 1);
                  return const SubscriptionActionsView();
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.text('日常使用')).dy,
          lessThan(tester.getTopLeft(find.text('备用线路')).dy),
        );
        await captureAudit(tester, 'actions-${dark ? "dark" : "light"}');
        for (final (label, screen) in [
          ('备用线路', OverwriteView),
          ('全局附加规则', AddedRulesView),
          ('管理脚本', ScriptsView),
        ]) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
          expect(find.byType(screen), findsOneWidget);
          if (screen == OverwriteView) {
            expect(
              tester.widget<OverwriteView>(find.byType(screen)).profileId,
              7,
            );
          }
          expect(container.read(currentProfileIdProvider), 8);
          expect(
            await globalState.navigatorKey.currentState!.maybePop(),
            isTrue,
          );
          await tester.pumpAndSettle();
          expect(find.byType(SubscriptionActionsView), findsOneWidget);
          expect(container.read(currentProfileIdProvider), 8);
          expect(container.read(profilesProvider), profiles);
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
}
