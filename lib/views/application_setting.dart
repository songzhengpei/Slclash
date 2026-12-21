import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart' show settingsText;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/settings_groups.dart';

class CloseConnectionsItem extends ConsumerWidget {
  const CloseConnectionsItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final closeConnections = ref.watch(
      appSettingProvider.select((state) => state.closeConnections),
    );
    final tile = ListItem.switchItem(
      title: Text(appLocalizations.autoCloseConnections),
      subtitle: Text(
        settingsText(
          context,
          '切换节点、网络变化或恢复时断开已有连接',
          'Disconnect when switching nodes or when the network changes or recovers',
        ),
      ),
      delegate: SwitchDelegate(
        value: closeConnections,
        onChanged: (value) async {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(closeConnections: value));
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.close, tile);
  }
}

class UsageItem extends ConsumerWidget {
  const UsageItem({super.key});

  @override
  Widget build(BuildContext context, ref) {
    final onlyStatisticsProxy = ref.watch(
      appSettingProvider.select((state) => state.onlyStatisticsProxy),
    );
    final tile = ListItem.switchItem(
      title: Text(settingsText(context, '只统计代理流量', 'Count proxy traffic only')),
      delegate: SwitchDelegate(
        value: onlyStatisticsProxy,
        onChanged: (bool value) async {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(onlyStatisticsProxy: value));
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.usage, tile);
  }
}

class MinimizeItem extends ConsumerWidget {
  const MinimizeItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final minimizeOnExit = ref.watch(
      appSettingProvider.select((state) => state.minimizeOnExit),
    );
    final tile = ListItem.switchItem(
      title: Text(
        settingsText(
          context,
          '退出时转到后台',
          'Keep running in the background on exit',
        ),
      ),
      delegate: SwitchDelegate(
        value: minimizeOnExit,
        onChanged: (bool value) {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(minimizeOnExit: value));
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.minimize, tile);
  }
}

class AutoLaunchItem extends ConsumerWidget {
  const AutoLaunchItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final autoLaunch = ref.watch(
      appSettingProvider.select((state) => state.autoLaunch),
    );
    return ListItem.switchItem(
      title: Text(appLocalizations.autoLaunch),
      subtitle: Text(appLocalizations.autoLaunchDesc),
      delegate: SwitchDelegate(
        value: autoLaunch,
        onChanged: (bool value) {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(autoLaunch: value));
        },
      ),
    );
  }
}

class SilentLaunchItem extends ConsumerWidget {
  const SilentLaunchItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final silentLaunch = ref.watch(
      appSettingProvider.select((state) => state.silentLaunch),
    );
    return ListItem.switchItem(
      title: Text(appLocalizations.silentLaunch),
      subtitle: Text(appLocalizations.silentLaunchDesc),
      delegate: SwitchDelegate(
        value: silentLaunch,
        onChanged: (bool value) {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(silentLaunch: value));
        },
      ),
    );
  }
}

class AutoRunItem extends ConsumerWidget {
  const AutoRunItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final autoRun = ref.watch(
      appSettingProvider.select((state) => state.autoRun),
    );
    final tile = ListItem.switchItem(
      title: Text(
        settingsText(context, '打开应用时启动代理', 'Start proxy when the app opens'),
      ),
      delegate: SwitchDelegate(
        value: autoRun,
        onChanged: (bool value) {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(autoRun: value));
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.run, tile);
  }
}

class HiddenItem extends ConsumerWidget {
  const HiddenItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final hidden = ref.watch(
      appSettingProvider.select((state) => state.hidden),
    );
    final tile = ListItem.switchItem(
      title: Text(appLocalizations.exclude),
      subtitle: Text(
        settingsText(
          context,
          '进入后台后隐藏',
          'Hide when the app goes to the background',
        ),
      ),
      delegate: SwitchDelegate(
        value: hidden,
        onChanged: (value) {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(hidden: value));
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.hidden, tile);
  }
}

class AnimateTabItem extends ConsumerWidget {
  const AnimateTabItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAnimateToPage = ref.watch(
      appSettingProvider.select((state) => state.isAnimateToPage),
    );
    final tile = ListItem.switchItem(
      title: Text(settingsText(context, '页面切换动画', 'Animate tab changes')),
      delegate: SwitchDelegate(
        value: isAnimateToPage,
        onChanged: (value) {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(isAnimateToPage: value));
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.animate, tile);
  }
}

class AutoCheckUpdateItem extends ConsumerWidget {
  const AutoCheckUpdateItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final autoCheckUpdate = ref.watch(
      appSettingProvider.select((state) => state.autoCheckUpdate),
    );
    final tile = ListItem.switchItem(
      title: Text(
        settingsText(context, '启动时检查更新', 'Check for updates at startup'),
      ),
      delegate: SwitchDelegate(
        value: autoCheckUpdate,
        onChanged: (bool value) {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(autoCheckUpdate: value));
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.update, tile);
  }
}

class ApplicationSettingView extends StatelessWidget {
  const ApplicationSettingView({super.key, this.renewal = useR43});

  final bool renewal;

  @override
  Widget build(BuildContext context) {
    final supportsUpdates = kDebugMode || request.updates.enabled;
    if (renewal && system.isAndroid) {
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      return CommonScaffold(
        title: context.appLocalizations.application,
        body: SettingsGroups(
          titles: [
            zh ? '启动与显示' : 'Startup & display',
            zh ? '连接与维护' : 'Connections & maintenance',
          ],
          groups: [
            const [
              MinimizeItem(),
              AutoRunItem(),
              HiddenItem(),
              AnimateTabItem(),
            ],
            [
              const CloseConnectionsItem(),
              const UsageItem(),
              if (supportsUpdates) const AutoCheckUpdateItem(),
            ],
          ],
        ),
      );
    }
    final List<Widget> items = [
      const MinimizeItem(),
      if (system.isDesktop) ...[
        const AutoLaunchItem(),
        const SilentLaunchItem(),
      ],
      const AutoRunItem(),
      if (system.isAndroid) ...[const HiddenItem()],
      const AnimateTabItem(),
      const CloseConnectionsItem(),
      const UsageItem(),
      if (supportsUpdates) const AutoCheckUpdateItem(),
    ];
    return CommonScaffold(
      title: context.appLocalizations.application,
      body: generateListView(items),
    );
  }
}
