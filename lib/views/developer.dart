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

class DeveloperView extends ConsumerWidget {
  const DeveloperView({super.key});

  void _messageTest(BuildContext context) {
    context.showNotifier(context.appLocalizations.messageTestTip);
  }

  void _logsTest(BuildContext context) {
    for (int i = 0; i < 1000; i++) {
      globalState.container
          .read(logsProvider.notifier)
          .add(
            Log.app(
              '[$i]${utils.generateRandomString(maxLength: 200, minLength: 20)}',
            ),
          );
    }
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
    await globalState.container
        .read(storeActionProvider.notifier)
        .shakingStore();
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final enable = ref.watch(
      appSettingProvider.select((state) => state.developerMode),
    );
    return CommonScaffold(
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
