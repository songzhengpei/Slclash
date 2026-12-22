import 'package:fl_clash/providers/override_scope.dart';
import 'package:fl_clash/views/config/yaml_override_actions.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/mihomo_config/config_overrides.dart';
import 'package:fl_clash/services/mihomo_config/config_pipeline.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const configTestScope = '9:owner';

Future<ProviderContainer> mountConfigPage(
  WidgetTester tester,
  Widget page, {
  Map<String, dynamic> source = const {},
  YamlDocuments? documents,
  Profiles Function()? profiles,
  AppSettingProps appSettings = const AppSettingProps(),
  bool dark = false,
  double width = 384,
  bool selected = true,
  double height = 824,
  Locale locale = const Locale('zh', 'CN'),
  double scale = 1,
  ConfigOverrides edits = const ConfigOverrides.empty(),
}) async {
  final size = Size(width, height);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      overrideScopeProvider.overrideWith((_) async => selected ? configTestScope : null),
      appSettingProvider.overrideWithBuild((_, _) => appSettings),
      if (profiles != null) profilesProvider.overrideWith(profiles),
      if (documents != null) yamlDocumentsProvider.overrideWithValue(documents),
      viewSizeProvider.overrideWithBuild((_, _) => size),
      currentProfileProvider.overrideWith(
        (ref) => selected ? const Profile(id: 9, label: '日常线路', autoUpdateDuration: Duration.zero) : null,
      ),
      configOverridesProvider.overrideWithBuild((_, _) => edits),
      effectiveConfigProvider.overrideWith(
        (ref) async => synthesizeEffectiveConfig(
          source: source,
          scopeKey: configTestScope,
          overrides: ref.watch(configOverridesProvider),
          appendSystemDns: ref.watch(networkSettingProvider).appendSystemDns,
        ),
      ),
      sharedEffectiveConfigProvider.overrideWith(
        (ref) async => synthesizeEffectiveConfig(
          source: source,
          scopeKey: configTestScope,
          overrides: ConfigOverrides(global: ref.watch(configOverridesProvider).global),
        ),
      ),
    ],
  );
  globalState.container = container;
  addTearDown(container.dispose);
  final text = buildSlclashTextTheme();
  final spec = dark ? StaticThemeSpec.grayBlackDark : StaticThemeSpec.grayBlackLight;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: globalState.navigatorKey,
        locale: locale,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [
            SurgeTypography.fromTextTheme(text),
            SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
          ],
        ),
        home: const SizedBox.shrink(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  globalState.navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => page));
  await tester.pumpAndSettle();
  return container;
}
