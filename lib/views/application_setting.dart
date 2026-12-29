import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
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
      subtitle: Text(appLocalizations.autoCloseConnectionsDesc),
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
    final appLocalizations = context.appLocalizations;
    final onlyStatisticsProxy = ref.watch(
      appSettingProvider.select((state) => state.onlyStatisticsProxy),
    );
    final tile = ListItem.switchItem(
      title: Text(appLocalizations.onlyStatisticsProxy),
      subtitle: Text(appLocalizations.onlyStatisticsProxyDesc),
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

class AutoRunItem extends ConsumerWidget {
  const AutoRunItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final autoRun = ref.watch(
      appSettingProvider.select((state) => state.autoRun),
    );
    final tile = ListItem.switchItem(
      title: Text(
        Localizations.localeOf(context).languageCode == 'zh'
            ? '打开应用时启动代理'
            : 'Start proxy when opening the app',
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
      subtitle: Text(appLocalizations.excludeDesc),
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

class KeepVpnOnTaskRemovedItem extends ConsumerWidget {
  const KeepVpnOnTaskRemovedItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final keepVpnOnTaskRemoved = ref.watch(
      appSettingProvider.select((state) => state.keepVpnOnTaskRemoved),
    );
    final tile = ListItem.switchItem(
      title: Text(zh ? '划掉最近任务保持连接' : 'Keep VPN after swipe'),
      subtitle: Text(
        zh
            ? '从最近任务划掉应用后保持代理连接'
            : 'Keep VPN connected after swiping away from Recents',
      ),
      delegate: SwitchDelegate(
        value: keepVpnOnTaskRemoved,
        onChanged: (value) {
          ref
              .read(appSettingProvider.notifier)
              .update((state) => state.copyWith(keepVpnOnTaskRemoved: value));
        },
      ),
    );
    return settingsRow(context, SettingsGlyph.keepVpn, tile);
  }
}

class AutoCheckUpdateItem extends ConsumerWidget {
  const AutoCheckUpdateItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final autoCheckUpdate = ref.watch(
      appSettingProvider.select((state) => state.autoCheckUpdate),
    );
    final tile = ListItem.switchItem(
      title: Text(appLocalizations.autoCheckUpdate),
      subtitle: Text(appLocalizations.autoCheckUpdateDesc),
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
  const ApplicationSettingView({super.key});

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return CommonScaffold(
      title: context.appLocalizations.application,
      body: SettingsGroups(
        titles: [
          zh ? '启动与后台' : 'Startup & background',
          zh ? '连接与统计' : 'Connections & statistics',
          zh ? '更新' : 'Updates',
        ],
        groups: const [
          [AutoRunItem(), HiddenItem(), KeepVpnOnTaskRemovedItem()],
          [CloseConnectionsItem(), UsageItem()],
          [AutoCheckUpdateItem()],
        ],
      ),
    );
  }
}
