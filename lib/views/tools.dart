import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/mihomo_config/runtime_schema.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/views/about.dart';
import 'package:fl_clash/views/application_setting.dart';
import 'package:fl_clash/views/backup_and_restore.dart';
import 'package:fl_clash/views/config/config.dart';
import 'package:fl_clash/views/config/dns.dart';
import 'package:fl_clash/views/config/dns_source.dart';
import 'package:fl_clash/views/config/network.dart';
import 'package:fl_clash/views/hotkey.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'config/advanced.dart';
import 'config/advanced_renewal.dart';
import 'config/rules.dart';
import 'config/runtime_view.dart';
import 'config/scripts.dart';
import 'developer.dart';
import 'theme.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';

import 'tools_shortcuts.dart';

part 'tools_settings.dart';

const bool useR40 = uiRenewalEnabled && bool.fromEnvironment('SLCLASH_R40');

class ToolsView extends ConsumerStatefulWidget {
  const ToolsView({super.key, this.renewal = useR40});

  final bool renewal;

  @override
  ConsumerState<ToolsView> createState() => _ToolViewState();
}

class _ToolViewState extends ConsumerState<ToolsView> {
  String _query = '';
  int _searchRevision = 0;
  late final _search = AppBarSearchState(
    onSearch: (value) => setState(() {
      _query = value.trim().toLowerCase();
      _searchRevision++;
    }),
  );

  Widget _buildNavigationMenuItem(NavigationItem navigationItem) {
    return _SurgeOpenTile(
      leading: navigationItem.icon,
      title: Intl.message(navigationItem.label.name),
      subtitle: navigationItem.description != null
          ? Intl.message(navigationItem.description!)
          : null,
      child: navigationItem.builder(context),
    );
  }

  List<Widget> _buildNavigationMenu(List<NavigationItem> navigationItems) {
    return [
      for (var index = 0; index < navigationItems.length; index++)
        _SurgeTilePosition(
          isLast: index == navigationItems.length - 1,
          child: _buildNavigationMenuItem(navigationItems[index]),
        ),
    ];
  }

  Widget _getSettingList(bool enableDeveloperMode) {
    final items = [
      const _LocaleItem(),
      const _ThemeItem(),
      const _RuntimeItem(),
      const _NetworkItem(),
      const _DnsItem(),
      const _BackupItem(),
      if (system.isDesktop) const _HotkeyItem(),
      const _ConfigItem(),
      const _AdvancedConfigItem(),
      const _SettingItem(),
      if (enableDeveloperMode) const _DeveloperItem(),
      const _InfoItem(),
    ];
    return SurgeSection(
      title: context.appLocalizations.settings,
      children: [
        for (var index = 0; index < items.length; index++)
          _SurgeTilePosition(
            isLast: index == items.length - 1,
            child: items[index],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm2 = ref.watch(
      appSettingProvider.select(
        (state) => VM2(state.locale, state.developerMode),
      ),
    );
    final items = widget.renewal
        ? _settings(ref, vm2.b, _query)
        : [
            Consumer(
              builder: (_, ref, _) {
                final state = ref.watch(moreToolsSelectorStateProvider);
                if (state.navigationItems.isEmpty) {
                  return Container();
                }
                return SurgeSection(
                  title: context.appLocalizations.more,
                  children: _buildNavigationMenu(state.navigationItems),
                );
              },
            ),
            _getSettingList(vm2.b),
          ];
    final surge = SurgeTheme.of(context);
    return CommonScaffold(
      backgroundColor: surge.background,
      title: context.appLocalizations.tools,
      searchState: widget.renewal ? _search : null,
      titleVariant: SlAppBarTitleVariant.root,
      body: ListView.builder(
        key: widget.renewal && _query.isNotEmpty
            ? ValueKey(_searchRevision)
            : toolsStoreKey,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: items.length,
        itemBuilder: (_, index) => items[index],
        padding: EdgeInsets.only(
          top: widget.renewal ? 8 : 12,
          bottom: SurgeBottomNavLayout.mainPageBottomPadding(context),
        ),
      ),
    );
  }
}

class _SurgeTilePosition extends StatelessWidget {
  const _SurgeTilePosition({required this.child, required this.isLast});

  final Widget child;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return _SurgeTileDividerProvider(showDivider: !isLast, child: child);
  }
}

class _SurgeTileDividerProvider extends InheritedWidget {
  const _SurgeTileDividerProvider({
    required this.showDivider,
    required super.child,
  });

  final bool showDivider;

  static bool of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_SurgeTileDividerProvider>()
            ?.showDivider ??
        true;
  }

  @override
  bool updateShouldNotify(_SurgeTileDividerProvider oldWidget) {
    return showDivider != oldWidget.showDivider;
  }
}

class _SurgeOpenTile extends StatelessWidget {
  const _SurgeOpenTile({
    required this.leading,
    required this.title,
    required this.child,
    this.subtitle,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void open() => showExtend(context, builder: (_) => child);
    final entry = _ToolsEntry.of(context);
    if (entry != null) {
      return _ToolsRow(entry: entry, title: title, onTap: open);
    }
    return SurgeListTile(
      leading: leading,
      title: title,
      subtitle: subtitle,
      showChevron: true,
      showDivider: _SurgeTileDividerProvider.of(context),
      titleTextStyle: context.typography.toolTileTitle,
      subtitleTextStyle: context.typography.toolTileSubtitle,
      onTap: open,
    );
  }
}

class _SurgeActionTile extends StatelessWidget {
  const _SurgeActionTile({
    required this.leading,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SurgeListTile(
      leading: leading,
      title: title,
      subtitle: subtitle,
      showDivider: _SurgeTileDividerProvider.of(context),
      titleTextStyle: context.typography.toolTileTitle,
      subtitleTextStyle: context.typography.toolTileSubtitle,
      onTap: onTap,
    );
  }
}

class _LocaleItem extends ConsumerWidget {
  const _LocaleItem();

  String _getLocaleString(BuildContext context, Locale? locale) {
    if (locale == null) return context.appLocalizations.defaultText;
    return switch (locale.toString()) {
      'zh_CN' => context.appLocalizations.zh_CN,
      _ => context.appLocalizations.en,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(
      appSettingProvider.select((state) => state.locale),
    );
    final supported = AppLocalizations.delegate.supportedLocales;
    final currentLocale = locale == null || locale.isEmpty
        ? null
        : basicLocaleListResolution([
            utils.getLocaleForString(locale) ?? supported.first,
          ], supported);
    Future<void> chooseLanguage() async {
      final choice = await globalState.showCommonDialog<(Locale?,)>(
        child: OptionsDialog<(Locale?,)>(
          title: context.appLocalizations.language,
          options: [(null,), for (final item in supported) (item,)],
          textBuilder: (item) => _getLocaleString(context, item.$1),
          value: (currentLocale,),
        ),
      );
      if (choice == null || !context.mounted) return;
      ref
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(locale: choice.$1?.toString()));
    }

    final entry = _ToolsEntry.of(context);
    if (entry != null) {
      return _ToolsRow(
        entry: entry,
        title: context.appLocalizations.language,
        localeLabel: _getLocaleString(context, currentLocale),
        onTap: chooseLanguage,
      );
    }
    return _SurgeActionTile(
      leading: const SlIcon(SurgeIcons.language),
      title: context.appLocalizations.language,
      subtitle: _getLocaleString(context, currentLocale),
      onTap: chooseLanguage,
    );
  }
}

class _RuntimeItem extends StatelessWidget {
  const _RuntimeItem();

  @override
  Widget build(BuildContext context) => _SurgeOpenTile(
    leading: const SlIcon(SurgeIcons.settings),
    title: settingsText(context, '运行配置', 'Runtime config'),
    subtitle: settingsText(context, '来源、覆写与回读', 'Sources, edits & readback'),
    child: const RuntimeView(),
  );
}

class _ThemeItem extends StatelessWidget {
  const _ThemeItem();

  @override
  Widget build(BuildContext context) {
    return _SurgeOpenTile(
      leading: const SlIcon(SurgeIcons.style),
      title: context.appLocalizations.theme,
      subtitle: context.appLocalizations.themeDesc,
      child: const ThemeView(),
    );
  }
}

class _BackupItem extends StatelessWidget {
  const _BackupItem();

  @override
  Widget build(BuildContext context) {
    return _SurgeOpenTile(
      leading: const SlIcon(SurgeIcons.cloudSync),
      title: context.appLocalizations.backupAndRestore,
      subtitle: context.appLocalizations.backupAndRestoreDesc,
      child: const BackupAndRestore(),
    );
  }
}

class _HotkeyItem extends StatelessWidget {
  const _HotkeyItem();

  @override
  Widget build(BuildContext context) {
    return _SurgeOpenTile(
      leading: const SlIcon(SurgeIcons.keyboard),
      title: context.appLocalizations.hotkeyManagement,
      subtitle: context.appLocalizations.hotkeyManagementDesc,
      child: const HotKeyView(),
    );
  }
}

class _NetworkItem extends StatelessWidget {
  const _NetworkItem();

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return _SurgeOpenTile(
      leading: const SlIcon(SurgeIcons.vpnKey),
      title: appLocalizations.network,
      subtitle: appLocalizations.networkDesc,
      child: CommonScaffold(
        title: appLocalizations.network,
        body: const NetworkListView(),
      ),
    );
  }
}

class _DnsItem extends StatelessWidget {
  const _DnsItem();

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return _SurgeOpenTile(
      leading: const SlIcon(SurgeIcons.dns),
      title: 'DNS',
      subtitle: appLocalizations.dnsDesc,
      child: const _DnsPage(),
    );
  }
}

class _DnsPage extends ConsumerWidget {
  const _DnsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final editable = !useR42 || ref.watch(dnsPanelSourceProvider).editable;
    return CommonScaffold(
      title: 'DNS',
      appBarActions: [
        if (editable)
          SlAppBarIconAction(
            icon: SurgeIcons.replay,
            tooltip: appLocalizations.reset,
            onPressed: () async {
              final container = ProviderScope.containerOf(
                context,
                listen: false,
              );
              if (useR42 && !container.read(dnsPanelSourceProvider).editable) {
                return;
              }
              final profileId = container.read(currentProfileIdProvider);
              final source = container
                  .read(dnsSettingsSourceProvider)
                  .asData
                  ?.value;
              if (source == null || source == DnsSettingsSource.subscription) {
                globalState.showNotifier(
                  settingsText(
                    context,
                    '当前未采用 APP DNS，请先确认来源或开启覆写。',
                    'APP DNS is not active; resolve the source or enable override first.',
                  ),
                );
                return;
              }
              final res = await globalState.showMessage(
                danger: true,
                confirmText: useR50 ? appLocalizations.reset : null,
                title: appLocalizations.reset,
                message: TextSpan(text: appLocalizations.resetTip),
              );
              if (res != true || !context.mounted) return;
              if (useR42 &&
                  (profileId != container.read(currentProfileIdProvider) ||
                      !container.read(dnsPanelSourceProvider).editable)) {
                return;
              }
              container
                  .read(patchClashConfigProvider.notifier)
                  .update((state) => state.copyWith(dns: defaultDns));
            },
          ),
      ],
      body: const DnsListView(),
    );
  }
}

class _ConfigItem extends StatelessWidget {
  const _ConfigItem();

  @override
  Widget build(BuildContext context) {
    return _SurgeOpenTile(
      leading: const SlIcon(SurgeIcons.edit),
      title: context.appLocalizations.basicConfig,
      subtitle: context.appLocalizations.basicConfigDesc,
      child: const ConfigView(),
    );
  }
}

class _AdvancedConfigItem extends StatelessWidget {
  const _AdvancedConfigItem();

  @override
  Widget build(BuildContext context) {
    return _SurgeOpenTile(
      leading: const SlIcon(SurgeIcons.build),
      title: context.appLocalizations.advancedConfig,
      subtitle: context.appLocalizations.advancedConfigDesc,
      child: const AdvancedConfigView(),
    );
  }
}

class _SettingItem extends StatelessWidget {
  const _SettingItem();

  @override
  Widget build(BuildContext context) {
    return _SurgeOpenTile(
      leading: const SlIcon(SurgeIcons.settings),
      title: context.appLocalizations.application,
      subtitle: context.appLocalizations.applicationDesc,
      child: const ApplicationSettingView(),
    );
  }
}

class _InfoItem extends StatelessWidget {
  const _InfoItem();

  @override
  Widget build(BuildContext context) {
    return _SurgeOpenTile(
      leading: const SlIcon(SurgeIcons.info),
      title: context.appLocalizations.about,
      subtitle: context.appLocalizations.versionAndProjectLinks,
      child: const AboutView(),
    );
  }
}

class _DeveloperItem extends StatelessWidget {
  const _DeveloperItem();

  @override
  Widget build(BuildContext context) {
    return _SurgeOpenTile(
      leading: const SlIcon(SurgeIcons.developer),
      title: context.appLocalizations.developerMode,
      child: const DeveloperView(),
    );
  }
}
