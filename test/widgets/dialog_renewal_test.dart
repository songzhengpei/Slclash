import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> mount(
  WidgetTester tester,
  Widget child, {
  bool popup = false,
  double width = 384,
  double height = 660,
  double scale = 1,
  ValueChanged<Object?>? result,
  bool dismissible = true,
}) async {
  await tester.binding.setSurfaceSize(Size(width, height));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  const spec = StaticThemeSpec.grayBlackLight;
  final text = buildSlclashTextTheme();
  final surge = SurgeTheme.fromColors(
    spec.colors,
    stateColors: spec.stateColors,
  );
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.delegate.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: ThemeData(
          colorScheme: spec.colorScheme,
          textTheme: text,
          extensions: [surge, SurgeTypography.fromTextTheme(text)],
        ),
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            padding: const EdgeInsets.only(top: 28),
            viewPadding: const EdgeInsets.only(top: 28),
          ),
          child: page!,
        ),
        home: Builder(
          builder: (context) {
            Widget target(VoidCallback open) => IconButton(
              icon: const Icon(SurgeIcons.moreVertical),
              onPressed: open,
            );
            return Scaffold(
              backgroundColor: surge.background,
              appBar: AppBar(
                title: const Text('设置'),
                actions: [
                  popup
                      ? CommonPopupBox(
                          popup: child,
                          targetBuilder: (open) => target(() => open()),
                        )
                      : target(() async {
                          final value = await globalState
                              .showCommonDialog<Object?>(
                                context: context,
                                child: child,
                                dismissible: dismissible,
                              );
                          result?.call(value);
                        }),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(SurgeIcons.moreVertical));
  await tester.pumpAndSettle();
}

Widget menu(VoidCallback onTap) => CommonPopupMenu(
  renewal: true,
  items: [
    PopupMenuItemData(label: '编辑', icon: SurgeIcons.edit, onPressed: onTap),
    PopupMenuItemData(label: '复制', icon: SurgeIcons.copy, onPressed: onTap),
    PopupMenuItemData(
      label: '更多操作',
      icon: SurgeIcons.tune,
      subItems: [
        PopupMenuItemData(
          label: '导出',
          icon: SurgeIcons.upload,
          onPressed: onTap,
        ),
      ],
    ),
    const PopupMenuItemData(label: '同步', icon: SurgeIcons.sync),
    PopupMenuItemData(
      label: '删除',
      icon: SurgeIcons.delete,
      danger: true,
      onPressed: onTap,
    ),
  ],
);
const language = OptionsDialog<String>(
  renewal: true,
  title: '语言',
  options: ['跟随系统', '简体中文', 'English'],
  value: '简体中文',
  textBuilder: identity,
);
String identity(String value) => value;
const form = AddDialog(
  renewal: true,
  title: '添加映射',
  keyField: Field(label: '域名', value: 'example.org'),
  valueField: Field(label: '地址', value: ''),
);
const danger = MessageDialog(
  title: '提示',
  message: TextSpan(text: '确定删除这条规则吗？'),
  cancel: '取消',
  confirm: '删除',
  danger: true,
);
void main() {
  testWidgets('language stays compact and selection returns the option', (
    tester,
  ) async {
    Object? result;
    await mount(tester, language, result: (value) => result = value);
    expect(find.byIcon(SurgeIcons.confirm), findsNothing);
    final dialog = tester.widget<Dialog>(find.byType(Dialog));
    expect(dialog.constraints!.maxWidth, 312);
    expect(dialog.backgroundColor!.a, lessThan(1));
    expect(tester.widget<Text>(find.text('语言')).textAlign, TextAlign.center);
    expect(
      tester
          .getSize(
            find
                .descendant(
                  of: find.byType(Dialog),
                  matching: find.byType(Material),
                )
                .first,
          )
          .height,
      lessThan(300),
    );
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(result, 'English');
  });
  testWidgets('menu keeps disabled rows inert and submenus can return', (
    tester,
  ) async {
    int calls = 0;
    await mount(tester, menu(() => calls++), popup: true);
    final trigger = tester.getBottomRight(find.byType(CommonPopupBox));
    expect(
      tester.getTopLeft(find.byType(CommonPopupMenu)).dy,
      closeTo(trigger.dy + 4, .01),
    );
    await tester.tap(find.text('同步'));
    expect(calls, 0);
    expect(find.byType(Divider), findsOneWidget);
    await tester.tap(find.text('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('导出'), findsOneWidget);
    await tester.tap(find.byIcon(SurgeIcons.back));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byType(CommonPopupMenu), findsNothing);
  });
  testWidgets('key/value validation stays visible and returns the pair', (
    tester,
  ) async {
    Object? result;
    await mount(tester, form, result: (value) => result = value);
    final dialog = tester.widget<Dialog>(find.byType(Dialog));
    expect(dialog.constraints!.maxWidth, 324);
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect(find.byType(AddDialog), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, '192.0.2.1');
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect((result as MapEntry).key, 'example.org');
    expect((result as MapEntry).value, '192.0.2.1');
  });
  testWidgets(
    'dismissible false keeps the prompt and explicit cancel returns false',
    (tester) async {
      Object? result;
      await mount(
        tester,
        danger,
        dismissible: false,
        result: (value) => result = value,
      );
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.byType(MessageDialog), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(result, false);
    },
  );
  testWidgets('long selectable content scrolls on short screens', (
    tester,
  ) async {
    await mount(
      tester,
      MessageDialog(
        title: '提示',
        message: TextSpan(text: '内容 ' * 160),
        confirm: '确认',
      ),
      width: 320,
      height: 270,
      scale: 1.5,
    );
    expect(find.byType(SelectableText), findsOneWidget);
    await tester.ensureVisible(find.text('确认'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.byType(MessageDialog), findsNothing);
  });
}
