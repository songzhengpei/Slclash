import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/widgets/null_status.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(StaticThemeSpec spec, Widget child) {
  final text = buildSlclashTextTheme();
  final surge = SurgeTheme.fromColors(
    spec.colors,
    stateColors: spec.stateColors,
  );
  return MaterialApp(
    locale: const Locale('zh', 'CN'),
    supportedLocales: AppLocalizations.delegate.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: ThemeData(
      scaffoldBackgroundColor: surge.background,
      colorScheme: spec.colorScheme,
      textTheme: text,
      extensions: [SurgeTypography.fromTextTheme(text), surge],
    ),
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets(
    'compact empty pages fill available space unless the sheet wraps content',
    (tester) async {
      for (final wrap in [false, true]) {
        await tester.pumpWidget(
          _host(
            StaticThemeSpec.grayBlackLight,
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: NullStatus(
                  label: 'No entries',
                  compact: true,
                  shrinkWrap: wrap,
                ),
              ),
            ),
          ),
        );
        final height = tester.getSize(find.byType(NullStatus)).height;
        expect(height, wrap ? lessThan(200) : equals(420));
      }
    },
  );

  for (final spec in [
    StaticThemeSpec.grayBlackLight,
    StaticThemeSpec.grayBlackDark,
  ]) {
    group(spec.colorScheme.brightness.name, () {
      testWidgets('empty profile action opens existing management sheet', (
        tester,
      ) async {
        const size = Size(384, 854);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final container = ProviderContainer(
          overrides: [
            viewSizeProvider.overrideWithBuild((_, _) => size),
            profilesStateProvider.overrideWithValue(
              const ProfilesState(
                profiles: [],
                currentProfileId: null,
                columns: 1,
              ),
            ),
          ],
        );
        globalState.container = container;
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _host(spec, const ProfilesView()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ProfilesToolbar), findsOneWidget);
        expect(
          tester.widget<NullStatus>(find.byType(NullStatus)).emptyIcon,
          SurgeIcons.profiles,
        );
        expect(find.text('暂无订阅'), findsOneWidget);
        expect(find.text('添加订阅'), findsOneWidget);
        await tester.tap(find.text('添加订阅'));
        await tester.pumpAndSettle();
        final sheet = find.byType(ProfilesManageSheet);
        expect(sheet, findsOneWidget);
        for (final label in ['二维码', '文件', 'URL']) {
          expect(
            find.descendant(of: sheet, matching: find.text(label)),
            findsOneWidget,
          );
        }
        for (final label in ['订阅排序', '0', '暂无订阅']) {
          expect(
            find.descendant(of: sheet, matching: find.text(label)),
            findsNothing,
          );
        }
        expect(find.byType(ReorderableDragStartListener), findsNothing);
      });

      testWidgets('app source empty and no matches use distinct symbols', (
        tester,
      ) async {
        for (final filtered in [false, true]) {
          await tester.pumpWidget(
            _host(spec, ApplicationsEmpty(filtered: filtered)),
          );
          await tester.pumpAndSettle();
          expect(find.text(filtered ? '没有匹配的应用' : '暂无应用'), findsOneWidget);
          final status = tester.widget<NullStatus>(find.byType(NullStatus));
          expect(
            status.emptyIcon,
            filtered ? SurgeIcons.search : SurgeIcons.apps,
          );
          expect(status.compact, isTrue);
        }
      });
    });
  }
}
