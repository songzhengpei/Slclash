import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';

part 'settings_icons.dart';

const bool useR43 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R43');

class SettingsGroups extends StatelessWidget {
  const SettingsGroups({super.key, required this.groups, this.titles})
    : assert(titles == null || titles.length == groups.length);

  final List<List<Widget>> groups;
  final List<String>? titles;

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
              if (titles != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 7),
                  child: Text(
                    titles![index],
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

String _testOrigin(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return '•••';
  }
  return uri.origin;
}

String _hostLabel(String value) {
  final trimmed = value.trim();
  return RegExp(r'^[a-zA-Z0-9.+*:_-]+$').hasMatch(trimmed) ? trimmed : '•••';
}

// Only adapt the settings landing pages. Shared rows retain their original
// delegates and remain unchanged when embedded on other screens.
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
  const chevron = SlIcon(SurgeIcons.chevronRight, size: 18);
  final delegate = tile.delegate;
  final title = switch (glyph) {
    SettingsGlyph.ipv6 => Text(copy('内核 IPv6', 'Core IPv6')),
    SettingsGlyph.tcp => Text(copy('TCP 并发', 'Concurrent TCP')),
    SettingsGlyph.geo => Text(copy('地理数据低内存模式', 'Low-memory geodata')),
    SettingsGlyph.dns => Text(copy('追加系统 DNS', 'Append system DNS')),
    _ => tile.title,
  };
  if (delegate is SwitchDelegate) {
    final controller = ExternalControllerStatus.open.value;
    final note = switch (glyph) {
      SettingsGlyph.lan => copy(
        '允许局域网内的设备使用此代理',
        'Allow devices on your local network to use this proxy',
      ),
      SettingsGlyph.controller => copy(
        '通过 $controller 控制内核',
        'Control the core at $controller',
      ),
      SettingsGlyph.ipv6 => copy('使用 IPv6 节点时需开启', 'Required for IPv6 nodes'),
      SettingsGlyph.dns => copy(
        '向最终配置追加系统解析器',
        'Include system resolvers in the final configuration',
      ),
      SettingsGlyph.delay => copy(
        '测速时扣除握手等额外耗时',
        'Exclude handshake overhead from latency tests',
      ),
      SettingsGlyph.process => copy(
        '始终匹配进程，可能增加性能开销',
        'Always match processes, which can increase resource use',
      ),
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
        '切换节点、网络变化或恢复时清理已有连接',
        'Clear connections when switching nodes or when the network changes or recovers',
      ),
      SettingsGlyph.usage => copy(
        '关闭后也统计直连流量',
        'Include direct traffic when off',
      ),
      SettingsGlyph.update => copy(
        '启动应用时检查新版本',
        'Check for a new version at startup',
      ),
      _ => null,
    };
    return MergeSemantics(
      child: Semantics(
        toggled: delegate.value,
        child: ListItem(
          leading: leading,
          title: title,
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
  if (delegate is OpenDelegate) {
    String hostsPreview() {
      final hosts = (delegate.widget as MapInputPage).map;
      if (hosts.isEmpty) return copy('未设置', 'Not set');
      final entry = hosts.entries.first;
      return '${_hostLabel(entry.key)} → ${_hostLabel(entry.value)}${hosts.length > 1 ? ' …' : ''}';
    }

    final description = switch (glyph) {
      SettingsGlyph.hosts => hostsPreview(),
      SettingsGlyph.access => copy(
        '选择哪些应用的流量进入 VPN',
        'Choose which apps use the VPN',
      ),
      SettingsGlyph.rules => copy(
        '为所有订阅添加分流规则',
        'Add routing rules across profiles',
      ),
      SettingsGlyph.script => copy(
        '通过脚本覆写订阅配置',
        'Override profile settings with scripts',
      ),
      _ => '',
    };
    return ListItem<T>.open(
      leading: leading,
      title: title,
      subtitle: glyph == SettingsGlyph.hosts
          ? Text(description, maxLines: 1, overflow: TextOverflow.ellipsis)
          : Text(description),
      padding: padding,
      minVerticalPadding: 9,
      minTileHeight: 60,
      trailing: chevron,
      delegate: delegate,
    );
  }
  if (delegate is InputDelegate) {
    return ListItem<T>.input(
      leading: leading,
      title: title,
      subtitle: Text(
        _testOrigin(delegate.value),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      padding: padding,
      minVerticalPadding: 9,
      minTileHeight: 60,
      trailing: chevron,
      delegate: delegate,
    );
  }
  final value =
      delegate is OptionsDelegate<T> &&
          !delegate.options.contains(delegate.value)
      ? Text(copy('自定义', 'Custom'))
      : tile.subtitle!;
  final below =
      glyph == SettingsGlyph.ua &&
      delegate is OptionsDelegate<T> &&
      delegate.value != null;
  final label = below
      ? title
      : LayoutBuilder(
          builder: (context, constraints) {
            final detail = DefaultTextStyle.merge(
              style: context.typography.supporting.copyWith(
                color: surge.textSecondary,
              ),
              child: value,
            );
            if (constraints.maxWidth <
                MediaQuery.textScalerOf(context).scale(15) * 13) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, const SizedBox(height: 3), detail],
              );
            }
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: title),
                const SizedBox(width: 8),
                Flexible(child: detail),
              ],
            );
          },
        );
  if (delegate is OptionsDelegate<T>) {
    return ListItem<T>.options(
      leading: leading,
      title: label,
      subtitle: below ? value : null,
      padding: padding,
      minVerticalPadding: 9,
      minTileHeight: below ? 60 : 51,
      trailing: const SlIcon(SurgeIcons.expand, size: 18),
      delegate: delegate,
    );
  }
  return ListItem(
    leading: leading,
    title: label,
    padding: padding,
    minVerticalPadding: 9,
    minTileHeight: 51,
    trailing: chevron,
    onTap: tile.onTap,
  );
}
