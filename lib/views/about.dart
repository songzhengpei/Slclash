import 'launcher_icon.dart';
import 'tool_detail.dart';
import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/scaffold.dart';
import 'package:fl_clash/widgets/changelog_dialog.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AboutView extends StatefulWidget {
  const AboutView({super.key, this.checkForUpdate});

  final Future<UpdateCheck?> Function()? checkForUpdate;

  @override
  State<AboutView> createState() => _AboutViewState();
}

class _AboutViewState extends State<AboutView> {
  static const _unknown = 'unknown';
  bool _checkingUpdate = false;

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

  Future<void> _checkUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final data = await globalState.safeRun<UpdateCheck?>(
        widget.checkForUpdate ?? request.checkForUpdate,
        title: context.appLocalizations.checkUpdate,
      );
      if (!mounted) return;
      globalState.container
          .read(commonActionProvider.notifier)
          .checkUpdateResultHandle(data: data, isUser: true);
    } finally {
      if (mounted) {
        setState(() => _checkingUpdate = false);
      }
    }
  }

  Future<void> _showChangelog(BuildContext context) {
    return globalState.showCommonDialog<bool>(
      child: const AppChangelogDialog(),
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
      isLoading: _checkingUpdate,
      title: appLocalizations.about,
      backgroundColor: surge.background,
      body: ToolDetailList(
        children: [
          Consumer(
            builder: (_, ref, _) => _DeveloperModeDetector(
              onEnterDeveloperMode: () {
                ref
                    .read(appSettingProvider.notifier)
                    .update((state) => state.copyWith(developerMode: true));
                context.showNotifier(appLocalizations.developerModeEnableTip);
              },

              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 18, 12, 10),
                child: Column(
                  children: [
                    const CurrentLauncherIcon(size: 76),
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
                      appLocalizations.aboutDescription,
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
              ToolDetailRow(
                ToolSymbol.update,
                appLocalizations.checkUpdate,
                onTap: _checkingUpdate ? null : _checkUpdate,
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
                appLocalizations.upstreamProject,
                detail: 'FlClash',
                onTap: () =>
                    globalState.openUrl('https://github.com/chen08209/FlClash'),
              ),
              ToolDetailRow(
                ToolSymbol.project,
                appLocalizations.project,
                detail: appName,
                onTap: () =>
                    globalState.openUrl('https://github.com/$repository'),
              ),
              ToolDetailRow(
                ToolSymbol.core,
                appLocalizations.core,
                detail: date == null ? core : null,
                subtitle: date == null ? null : '$core · $date',
                onTap: () => globalState.openUrl(_coreSourceUrl),
              ),
            ],
          ),
        ],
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
