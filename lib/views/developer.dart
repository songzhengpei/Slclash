import 'local_data_notice.dart';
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
import 'package:fl_clash/widgets/settings_apply_status.dart' show settingsText;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String _crashTitle(BuildContext context) =>
    settingsText(context, '模拟内核崩溃', 'Simulate a core crash');

String _cleanupTitle(BuildContext context) => settingsText(
  context,
  '清理订阅和脚本残留文件',
  'Clean up unused files',
);

class DeveloperView extends ConsumerWidget {
  const DeveloperView({super.key, this.renewal = useR44});
  final bool renewal;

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
      title: _crashTitle(context),
      confirmText: settingsText(context, '开始测试', 'Start test'),
      message: TextSpan(
        text: settingsText(
          context,
          '测试会强制停止代理内核，当前连接可能中断。',
          'This test forcibly stops the proxy core and may interrupt active connections.',
        ),
      ),
    );
    if (res != true) {
      return;
    }
    coreController.crash();
  }

  Future<void> _clearData(BuildContext context) async {
    final res = await globalState.showMessage(
      danger: true,
      title: localDataTitle(context),
      confirmText: settingsText(context, '清除并退出', 'Clear and exit'),
      message: TextSpan(text: localDataWarning(context)),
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

  Widget _getDeveloperList(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    return generateSectionV2(
      title: appLocalizations.options,
      items: [
        ListItem(
          title: Text(appLocalizations.messageTest),
          minVerticalPadding: 12,
          onTap: () => _messageTest(context),
        ),
        ListItem(
          title: Text(appLocalizations.logsTest),
          minVerticalPadding: 12,
          onTap: () => _logsTest(context),
        ),
        if (globalState.isPre)
          ListItem(
            title: Text(_crashTitle(context)),
            minVerticalPadding: 12,
            onTap: () => _crashTest(context),
          ),
        ListItem(
          title: Text(localDataTitle(context)),
          minVerticalPadding: 12,
          onTap: () => _clearData(context),
        ),
        // ListItem(
        //   title: Text(appLocalizations.loadTest),
        //   minVerticalPadding: 12,
        //   onTap: () {
        //     ref.read(loadingProvider.notifier).value = !ref.read(
        //       loadingProvider,
        //     );
        //   },
        // ),
        ListItem(
          title: Text(_cleanupTitle(context)),
          minVerticalPadding: 12,
          onTap: () => _pruneCache(context),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, ref) {
    final appLocalizations = context.appLocalizations;
    final enable = ref.watch(
      appSettingProvider.select((state) => state.developerMode),
    );
    return CommonScaffold(
      title: appLocalizations.developerMode,
      backgroundColor: renewal ? SurgeTheme.of(context).background : null,
      body: renewal
          ? ToolDetailList(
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
                            .update(
                              (state) => state.copyWith(developerMode: value),
                            ),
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
                      _cleanupTitle(context),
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
                        _crashTitle(context),
                        danger: true,
                        onTap: () => _crashTest(context),
                      ),
                    ToolDetailRow(
                      ToolSymbol.clear,
                      localDataTitle(context),
                      danger: true,
                      onTap: () => _clearData(context),
                    ),
                  ],
                ),
              ],
            )
          : SingleChildScrollView(
              padding: baseInfoEdgeInsets,
              child: Column(
                children: [
                  SurgeActionCard(
                    variant: SurgeActionCardVariant.filled,
                    borderRadius: 18,
                    child: ListItem.switchItem(
                      padding: const EdgeInsets.only(left: 16, right: 16),
                      title: Text(appLocalizations.developerMode),
                      delegate: SwitchDelegate(
                        value: enable,
                        onChanged: (value) {
                          ref
                              .read(appSettingProvider.notifier)
                              .update(
                                (state) => state.copyWith(developerMode: value),
                              );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _getDeveloperList(context, ref),
                ],
              ),
            ),
    );
  }
}
