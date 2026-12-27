import 'tool_detail.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/models/common.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DeveloperView extends ConsumerStatefulWidget {
  const DeveloperView({super.key});

  @override
  ConsumerState<DeveloperView> createState() => _DeveloperViewState();
}

class _DeveloperViewState extends ConsumerState<DeveloperView> {
  bool _pruning = false;

  void _messageTest(BuildContext context) {
    context.showNotifier(context.appLocalizations.messageTestTip);
  }

  void _logsTest(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final logs = ref.read(logsProvider.notifier);
    for (int i = 0; i < 100; i++) {
      logs.add(
        Log.app(
          '[$i]${utils.generateRandomString(maxLength: 200, minLength: 20)}',
        ),
      );
    }
    context.showNotifier(zh ? '已生成测试日志' : 'Test logs generated');
  }

  Future<void> _crashTest(BuildContext context) async {
    final res = await globalState.showMessage(
      danger: true,
      confirmText: context.appLocalizations.crashTest,
      message: TextSpan(text: context.appLocalizations.confirmForceCrashCore),
    );
    if (res != true) {
      return;
    }
    coreController.crash();
  }

  Future<void> _clearData(BuildContext context) async {
    final res = await globalState.showMessage(
      danger: true,
      confirmText: context.appLocalizations.clearData,
      message: TextSpan(text: context.appLocalizations.confirmClearAllData),
    );
    if (res != true) {
      return;
    }
    await globalState.container
        .read(storeActionProvider.notifier)
        .handleClear();
  }

  Future<void> _pruneCache(BuildContext context) async {
    if (_pruning) return;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final title = context.appLocalizations.pruneCache;
    setState(() => _pruning = true);
    try {
      final pruned = await globalState.safeRun<bool>(
        () async {
          await ref.read(storeActionProvider.notifier).shakingStore();
          return true;
        },
        title: title,
        silence: false,
      );
      if (pruned == true && mounted) {
        this.context.showNotifier(zh ? '缓存清理完成' : 'Cache pruned');
      }
    } finally {
      if (mounted) {
        setState(() => _pruning = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final enable = ref.watch(
      appSettingProvider.select((state) => state.developerMode),
    );
    return CommonScaffold(
      isLoading: _pruning,
      title: appLocalizations.developerMode,
      backgroundColor: SurgeTheme.of(context).background,
      body: ToolDetailList(
        children: [
          ToolDetailGroup(
            children: [
              ToolDetailRow(
                ToolSymbol.terminal,
                appLocalizations.developerMode,
                toggle: SwitchDelegate(
                  value: enable,
                  onChanged: (value) => ref
                      .read(appSettingProvider.notifier)
                      .update((state) => state.copyWith(developerMode: value)),
                ),
              ),
            ],
          ),
          ToolDetailGroup(
            title: Localizations.localeOf(context).languageCode == 'zh'
                ? '功能测试'
                : 'Tests',
            children: [
              ToolDetailRow(
                ToolSymbol.message,
                appLocalizations.messageTest,
                onTap: () => _messageTest(context),
              ),
              ToolDetailRow(
                ToolSymbol.log,
                appLocalizations.logsTest,
                onTap: () => _logsTest(context),
              ),
            ],
          ),
          ToolDetailGroup(
            children: [
              ToolDetailRow(
                ToolSymbol.clear,
                appLocalizations.pruneCache,
                onTap: () => _pruneCache(context),
              ),
            ],
          ),
          ToolDetailGroup(
            title: Localizations.localeOf(context).languageCode == 'zh'
                ? '谨慎操作'
                : 'Use with care',
            children: [
              if (globalState.isPre)
                ToolDetailRow(
                  ToolSymbol.warning,
                  appLocalizations.crashTest,
                  danger: true,
                  onTap: () => _crashTest(context),
                ),
              ToolDetailRow(
                ToolSymbol.clear,
                appLocalizations.clearData,
                danger: true,
                onTap: () => _clearData(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
