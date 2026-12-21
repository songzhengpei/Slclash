import 'package:fl_clash/common/update.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';

/// true retries the same channel, false opens its release page, back dismisses.
Future<bool?> confirmUpdateCheckRetry({
  required String title,
  required bool beta,
  required bool zh,
  required UpdateStatus status,
}) {
  final channel = beta ? (zh ? 'Beta 版' : 'Beta') : (zh ? '正式版' : 'Stable');
  return globalState.showMessage(
    title: '$title · $channel',
    message: TextSpan(
      text: status == UpdateStatus.failed
          ? (zh
                ? '无法核实官方版本信息，请稍后重试。'
                : 'Could not verify the official release. Try again later.')
          : (zh
                ? '无法核实版本码或安装包信息，已暂停应用内下载。'
                : 'The build or APK could not be verified. In-app download is unavailable.'),
    ),
    confirmText: zh ? '重试' : 'Retry',
    cancelText: zh ? '查看发布页' : 'Releases',
  );
}
