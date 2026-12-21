import 'package:fl_clash/widgets/settings_apply_status.dart' show settingsText;
import 'package:flutter/widgets.dart';

// Backup and developer settings both call the same full local reset.
String localDataTitle(BuildContext context) =>
    settingsText(context, '清除本机数据', 'Clear local data');

String localDataWarning(BuildContext context) => settingsText(
  context,
  '将清除本机订阅、脚本、规则、应用设置、WebDAV 凭据和缓存，并退出应用。外部备份和远端文件不受影响。此操作无法撤销。',
  'This erases local subscriptions, scripts, rules, app settings, WebDAV credentials and cache, then exits the app. External backups and remote files are unaffected. This cannot be undone.',
);
