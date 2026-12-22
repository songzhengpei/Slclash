import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

part 'settings_icons.dart';

const bool useR43 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R43');

class SettingsGroups extends StatelessWidget {
  const SettingsGroups({super.key, required this.groups, required this.titles})
    : assert(titles.length == groups.length);

  final List<List<Widget>> groups;
  final List<String> titles;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return _GroupedSettings(
      child: ColoredBox(
        color: surge.background,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            32 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            for (final (index, rows) in groups.indexed) ...[
              if (index > 0) const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 7),
                child: Text(
                  titles[index],
                  style: context.typography.sectionTitle.copyWith(
                    color: surge.textSecondary,
                  ),
                ),
              ),
              SurgeListSurface(
                child: Column(
                  children: [
                    for (final (i, row) in rows.indexed) ...[
                      if (i > 0)
                        Divider(
                          height: 0,
                          indent: 48,
                          thickness: surge.spacing.hairline,
                          color: surge.separator,
                        ),
                      row,
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GroupedSettings extends InheritedWidget {
  const _GroupedSettings({required super.child});
  @override
  bool updateShouldNotify(_GroupedSettings oldWidget) => false;
}

// The same switches also appear outside the grouped application settings.
Widget settingsRow<T>(
  BuildContext context,
  SettingsGlyph glyph,
  ListItem<T> tile,
) {
  if (context.dependOnInheritedWidgetOfExactType<_GroupedSettings>() == null) {
    return tile;
  }
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  String copy(String cn, String en) => zh ? cn : en;
  final surge = SurgeTheme.of(context);
  final leading = CustomPaint(
    size: const Size.square(20),
    painter: _SettingsIcon(glyph, surge.textPrimary.withValues(alpha: .85)),
  );
  const padding = EdgeInsets.only(left: 16, right: 12);
  final delegate = tile.delegate as SwitchDelegate<T>;
  final note = switch (glyph) {
    SettingsGlyph.minimize => copy(
      '退出时让应用在后台运行',
      'Keep the app in the background on exit',
    ),
    SettingsGlyph.run => copy(
      '打开应用时自动启动代理',
      'Start the proxy when the app opens',
    ),
    SettingsGlyph.hidden => copy(
      '仅在应用进入后台后隐藏',
      'Hide the app only after it enters the background',
    ),
    SettingsGlyph.close => copy(
      '切换节点后关闭已有连接',
      'Close existing connections after switching nodes',
    ),
    SettingsGlyph.usage => copy(
      '关闭后也统计直连流量',
      'Include direct traffic when off',
    ),
    SettingsGlyph.update => copy(
      '启动应用时检查新版本',
      'Check for a new version at startup',
    ),
    SettingsGlyph.animate => null,
  };
  return MergeSemantics(
    child: Semantics(
      toggled: delegate.value,
      child: ListItem(
        leading: leading,
        title: tile.title,
        subtitle: note == null ? null : Text(note),
        padding: padding,
        minVerticalPadding: 9,
        minTileHeight: note == null ? 51 : 60,
        onTap: () => delegate.onChanged?.call(!delegate.value),
        trailing: ExcludeSemantics(
          child: IgnorePointer(
            child: SurgeSwitch(
              glass: true,
              value: delegate.value,
              onChanged: delegate.onChanged,
            ),
          ),
        ),
      ),
    ),
  );
}
