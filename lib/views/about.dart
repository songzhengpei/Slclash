import 'tool_detail.dart';
import 'dart:async';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/scaffold.dart';
import 'package:fl_clash/widgets/changelog_dialog.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart' show settingsText;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

List<Widget> aboutUpdateRows(
  BuildContext context, {
  required bool enabled,
  required bool beta,
  required ValueChanged<bool> onCheck,
}) {
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  return [
    if (kDebugMode || enabled)
      ToolDetailRow(
        ToolSymbol.update,
        context.appLocalizations.checkUpdate,
        detail: enabled ? (beta ? 'Beta' : (zh ? '正式版' : 'Stable')) : null,
        onTap: () => onCheck(false),
      ),
    if (enabled)
      ToolDetailRow(
        ToolSymbol.update,
        zh
            ? (beta ? '检查正式版' : '检查 Beta 版')
            : (beta ? 'Check stable channel' : 'Check Beta channel'),
        onTap: () => onCheck(true),
      ),
  ];
}

class AboutView extends StatelessWidget {
  const AboutView({super.key, this.renewal = useR44});
  final bool renewal;

  static const _unknown = 'unknown';

  String? _known(String value) {
    final clean = value.trim();
    return switch (clean.toLowerCase()) {
      '' || 'unknown' || 'vunknown' => null,
      _ => clean,
    };
  }

  String get _coreVersion {
    final version = globalState.mihomoVersion;
    if (version.isEmpty) return _unknown;
    return version.startsWith('v') ? version : 'v$version';
  }

  String get _coreReleaseDate {
    final releaseDate = globalState.mihomoReleaseDate.takeFirstValid([
      globalState.coreBuildTime,
    ]);
    if (releaseDate.isEmpty) return _unknown;
    final dateTime = DateTime.tryParse(releaseDate);
    if (dateTime == null) return releaseDate;
    return dateTime.toLocal().show;
  }

  String get _coreSourceUrl {
    final version = globalState.mihomoVersion;
    if (version.isEmpty) return 'https://github.com/MetaCubeX/mihomo';
    final tag = version.startsWith('v') ? version : 'v$version';
    return 'https://github.com/MetaCubeX/mihomo/tree/$tag';
  }

  Future<void> _checkUpdate(
    BuildContext context, {
    bool switchChannel = false,
  }) async {
    final data = await globalState.safeRun<UpdateCheck>(
      () => request.checkForUpdate(switchChannel: switchChannel),
      title: context.appLocalizations.checkUpdate,
    );
    if (!context.mounted || ModalRoute.isCurrentOf(context) == false) return;
    await globalState.container
        .read(commonActionProvider.notifier)
        .checkUpdateResultHandle(
          data: data,
          isUser: true,
          switchChannel: switchChannel,
        );
  }

  Future<void> _showChangelog(BuildContext context) {
    return globalState.showCommonDialog<bool>(
      child: const AppChangelogDialog(),
    );
  }

  Widget _buildMoreSection(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return SurgeSection(
      title: appLocalizations.more,
      margin: EdgeInsets.zero,
      showDividers: true,
      children: [
        if (kDebugMode || request.updates.enabled)
          _AboutLinkItem(
            icon: SurgeIcons.systemUpdate,
            title: appLocalizations.checkUpdate,
            onTap: () => _checkUpdate(context),
          ),
        _AboutLinkItem(
          icon: SurgeIcons.newRelease,
          title: appLocalizations.changelog,
          onTap: () => _showChangelog(context),
        ),
        _AboutLinkItem(
          icon: SurgeIcons.code,
          title: settingsText(context, '上游项目', 'Upstream project'),
          onTap: () =>
              globalState.openUrl('https://github.com/chen08209/FlClash'),
        ),
        _AboutLinkItem(
          icon: SurgeIcons.proxyGroup,
          title: settingsText(context, '应用项目', 'App project'),
          onTap: () => globalState.openUrl('https://github.com/$repository'),
        ),
        _AboutLinkItem(
          icon: SurgeIcons.memory,
          title: settingsText(context, '代理内核', 'Proxy core'),
          onTap: () => globalState.openUrl(_coreSourceUrl),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final version = _known(globalState.mihomoVersion);
    final core = version == null ? 'Mihomo' : 'Mihomo $_coreVersion';
    final date = _known(_coreReleaseDate);
    return CommonScaffold(
      title: appLocalizations.about,
      backgroundColor: renewal ? surge.background : null,
      body: renewal
          ? ToolDetailList(
              children: [
                Consumer(
                  builder: (_, ref, _) => _DeveloperModeDetector(
                    onEnterDeveloperMode: () {
                      ref
                          .read(appSettingProvider.notifier)
                          .update(
                            (state) => state.copyWith(developerMode: true),
                          );
                      context.showNotifier(
                        appLocalizations.developerModeEnableTip,
                      );
                    },

                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 18, 12, 10),
                      child: Column(
                        children: [
                          Image.asset(
                            'assets/images/icon.png',
                            width: 76,
                            height: 76,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            appName,
                            style: context.typography.screenTitle.copyWith(
                              color: surge.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            globalState.packageInfo.version,
                            style: context.typography.itemLabel.copyWith(
                              color: surge.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            settingsText(
                              context,
                              'SlClash 是基于 FlClash 和 Mihomo 的 Android 代理应用。',
                              'SlClash is an Android proxy app based on FlClash and Mihomo.',
                            ),
                            textAlign: TextAlign.center,
                            style: context.typography.supporting.copyWith(
                              color: surge.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                ToolDetailGroup(
                  children: [
                    ...aboutUpdateRows(
                      context,
                      enabled: request.updates.enabled,
                      beta: request.updates.beta,
                      onCheck: (cross) =>
                          _checkUpdate(context, switchChannel: cross),
                    ),
                    ToolDetailRow(
                      ToolSymbol.changes,
                      appLocalizations.changelog,
                      onTap: () => _showChangelog(context),
                    ),
                  ],
                ),
                ToolDetailGroup(
                  children: [
                    ToolDetailRow(
                      ToolSymbol.code,
                      settingsText(context, '上游项目', 'Upstream project'),
                      detail: 'FlClash',
                      onTap: () => globalState.openUrl(
                        'https://github.com/chen08209/FlClash',
                      ),
                    ),
                    ToolDetailRow(
                      ToolSymbol.project,
                      settingsText(context, '应用项目', 'App project'),
                      detail: appName,
                      onTap: () =>
                          globalState.openUrl('https://github.com/$repository'),
                    ),
                    ToolDetailRow(
                      ToolSymbol.core,
                      settingsText(context, '代理内核', 'Proxy core'),
                      detail: date == null ? core : null,
                      subtitle: date == null ? null : '$core · $date',
                      onTap: () => globalState.openUrl(_coreSourceUrl),
                    ),
                  ],
                ),
              ],
            )
          : ColoredBox(
              color: surge.background,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  16,
                  16,
                  32 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  SurgeCard(
                    borderRadius: 18,
                    shadow: true,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Consumer(
                          builder: (_, ref, _) {
                            return _DeveloperModeDetector(
                              child: Row(
                                children: [
                                  Image.asset(
                                    'assets/images/icon.png',
                                    width: 58,
                                    height: 58,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          appName,
                                          style: context.typography.appBarTitle
                                              .copyWith(
                                                color: surge.textPrimary,
                                              ),
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          globalState.packageInfo.version,
                                          style: context.typography.supporting
                                              .copyWith(
                                                color: surge.textSecondary,
                                              ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          appLocalizations.coreReleaseInfo(
                                            _coreVersion,
                                            _coreReleaseDate,
                                          ),
                                          style: context.typography.supporting
                                              .copyWith(
                                                color: surge.textSecondary,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              onEnterDeveloperMode: () {
                                ref
                                    .read(appSettingProvider.notifier)
                                    .update(
                                      (state) =>
                                          state.copyWith(developerMode: true),
                                    );
                                context.showNotifier(
                                  appLocalizations.developerModeEnableTip,
                                );
                              },
                            );
                          },
                        ),
                        const SizedBox(height: 14),
                        Divider(height: 0, color: surge.separator),
                        const SizedBox(height: 12),
                        Text(
                          settingsText(
                            context,
                            'SlClash 是基于 FlClash 和 Mihomo 的 Android 代理应用。',
                            'SlClash is an Android proxy app based on FlClash and Mihomo.',
                          ),
                          style: context.typography.supporting.copyWith(
                            color: surge.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildMoreSection(context),
                ],
              ),
            ),
    );
  }
}

class _AboutLinkItem extends StatelessWidget {
  const _AboutLinkItem({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox.square(
                  dimension: 28,
                  child: Center(
                    child: SlIcon(icon, size: 20, color: surge.primary),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    style: context.typography.rowTitle.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox.square(
                  dimension: 28,
                  child: Center(
                    child: SlIcon(
                      SurgeIcons.openInNew,
                      size: 18,
                      color: surge.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DeveloperModeDetector extends StatefulWidget {
  final Widget child;
  final VoidCallback onEnterDeveloperMode;

  const _DeveloperModeDetector({
    required this.child,
    required this.onEnterDeveloperMode,
  });

  @override
  State<_DeveloperModeDetector> createState() => _DeveloperModeDetectorState();
}

class _DeveloperModeDetectorState extends State<_DeveloperModeDetector> {
  int _counter = 0;
  Timer? _timer;

  void _handleTap() {
    _counter++;
    if (_counter >= 5) {
      widget.onEnterDeveloperMode();
      _resetCounter();
    } else {
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 1), _resetCounter);
    }
  }

  void _resetCounter() {
    _counter = 0;
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(onTap: _handleTap, child: widget.child);
  }
}
