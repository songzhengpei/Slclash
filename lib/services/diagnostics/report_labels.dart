part of 'report.dart';

String _taskName(DiagnosticOperation task, bool zh) => switch (task) {
  DiagnosticOperation.ip => zh ? '出口查询' : 'Exit lookup',
  DiagnosticOperation.profile => zh ? '订阅更新' : 'Profile update',
  DiagnosticOperation.selection => zh ? '节点选择' : 'Selection',
  DiagnosticOperation.config => zh ? '配置应用' : 'Configuration',
  DiagnosticOperation.backup => zh ? '生成备份' : 'Archive',
  DiagnosticOperation.restore => zh ? '备份恢复' : 'Restore',
  DiagnosticOperation.provider => zh ? '来源准备' : 'Provider check',
  DiagnosticOperation.resource => zh ? '资源更新' : 'Resources',
  DiagnosticOperation.probe => zh ? '检测' : 'Checks',
  DiagnosticOperation.core => zh ? '内核' : 'Core',
  DiagnosticOperation.providerRefresh => zh ? '手动刷新来源' : 'Provider refresh',
  DiagnosticOperation.providerImport => zh ? '导入来源' : 'Provider import',
  DiagnosticOperation.settings => zh ? '设置变更' : 'Settings',
  DiagnosticOperation.backupSave => zh ? '备份保存' : 'Backup save',
  DiagnosticOperation.backupUpload => zh ? '备份上传' : 'Backup upload',
  DiagnosticOperation.restoreRead => zh ? '备份读取' : 'Backup read',
  DiagnosticOperation.restoreDownload => zh ? '备份下载' : 'Backup download',
  DiagnosticOperation.healthProbe => zh ? '健康检测' : 'Health check',
  DiagnosticOperation.gptProbe => zh ? 'GPT检测' : 'GPT check',
  DiagnosticOperation.youtubeProbe => zh ? 'YouTube检测' : 'YouTube check',
};

(String, String) _labels(DiagnosticEvent event, bool zh) {
  final ipGroup = zh ? '出口信息查询' : 'Exit lookup';
  final vpnGroup = zh ? '代理与内核' : 'VPN and core';
  final recoveryGroup = zh ? '代理恢复' : 'VPN recovery';
  final networkGroup = zh ? '智能暂停与切网' : 'Smart pause and handover';
  final nodesGroup = zh ? '节点来源与选择' : 'Providers and selection';
  final profilesGroup = zh ? '订阅与配置' : 'Profiles and configuration';
  final backupGroup = zh ? '备份与恢复' : 'Backup and restore';
  final activityGroup = zh ? '资源与健康检测' : 'Resources and checks';
  final settingsGroup = zh ? '设置变更' : 'Settings';
  final diagnosticsGroup = zh ? '体检记录状态' : 'Recorder status';
  final processGroup = zh ? '应用运行与退出' : 'App activity and exits';
  return switch (event) {
    DiagnosticEvent.configMaterialization => (
      profilesGroup,
      zh ? '配置读取或合成阶段失败' : 'Read or compose failed',
    ),
    DiagnosticEvent.configOwnership => (
      profilesGroup,
      zh ? '配置提交条件未确认' : 'Commit eligibility unconfirmed',
    ),
    DiagnosticEvent.configInput => (
      profilesGroup,
      zh ? '配置输入被拒绝' : 'Input rejected',
    ),
    DiagnosticEvent.configParse => (
      profilesGroup,
      zh ? '内核解析配置失败' : 'Core parsing failed',
    ),
    DiagnosticEvent.configDependencies => (
      profilesGroup,
      zh ? '配置依赖准备失败' : 'Dependency preparation failed',
    ),
    DiagnosticEvent.configListeners => (
      profilesGroup,
      zh ? '配置监听建立失败' : 'Listener setup failed',
    ),
    DiagnosticEvent.configCommit => (
      profilesGroup,
      zh ? '配置写入或回执失败' : 'Write or acknowledgement failed',
    ),
    DiagnosticEvent.configStart => (
      profilesGroup,
      zh ? '配置后启动未确认' : 'Startup unconfirmed after apply',
    ),
    DiagnosticEvent.configProjection => (
      profilesGroup,
      zh ? '配置后分组或来源同步失败' : 'Post-apply synchronization failed',
    ),
    DiagnosticEvent.ipSourceHttp => (
      ipGroup,
      zh ? '来源返回异常状态' : 'Source HTTP error',
    ),
    DiagnosticEvent.ipSourceTls => (
      ipGroup,
      zh ? '来源安全连接失败' : 'Source TLS failure',
    ),
    DiagnosticEvent.ipSourceRateLimit => (
      ipGroup,
      zh ? '来源限流' : 'Source rate limited',
    ),
    DiagnosticEvent.providerRuleFailed => (
      nodesGroup,
      zh ? '规则来源手动刷新失败' : 'Rule refresh failed',
    ),
    DiagnosticEvent.providerProxyFailed => (
      nodesGroup,
      zh ? '代理来源手动刷新失败' : 'Proxy refresh failed',
    ),
    DiagnosticEvent.coreMissingProvider => (
      vpnGroup,
      zh ? '来源调用未确认' : 'Provider call unconfirmed',
    ),
    DiagnosticEvent.coreMissingStats => (
      vpnGroup,
      zh ? '统计调用未确认' : 'Statistics call unconfirmed',
    ),
    DiagnosticEvent.coreMissingOther => (
      vpnGroup,
      zh ? '其他调用未确认' : 'Other call unconfirmed',
    ),
    DiagnosticEvent.ipWinner1 => (
      ipGroup,
      zh ? '来源 1 首个有效响应' : 'First valid reply from source 1',
    ),
    DiagnosticEvent.ipWinner2 => (
      ipGroup,
      zh ? '来源 2 首个有效响应' : 'First valid reply from source 2',
    ),
    DiagnosticEvent.ipWinner3 => (
      ipGroup,
      zh ? '来源 3 首个有效响应' : 'First valid reply from source 3',
    ),
    DiagnosticEvent.ipWinner4 => (
      ipGroup,
      zh ? '来源 4 首个有效响应' : 'First valid reply from source 4',
    ),
    DiagnosticEvent.ipWinner5 => (
      ipGroup,
      zh ? '来源 5 首个有效响应' : 'First valid reply from source 5',
    ),
    DiagnosticEvent.ipWinner6 => (
      ipGroup,
      zh ? '来源 6 首个有效响应' : 'First valid reply from source 6',
    ),
    DiagnosticEvent.smartUserResume => (
      networkGroup,
      zh ? '手动恢复运行' : 'Manual resume',
    ),
    DiagnosticEvent.smartPolicyResume => (
      networkGroup,
      zh ? '条件解除后恢复' : 'Policy resume',
    ),
    DiagnosticEvent.smartManualPause => (
      networkGroup,
      zh ? '手动暂停' : 'Manual pause',
    ),
    DiagnosticEvent.smartWifiPause => (
      networkGroup,
      zh ? '可信网络触发暂停' : 'Trusted network pause',
    ),
    DiagnosticEvent.smartAppPause => (
      networkGroup,
      zh ? '前台应用触发暂停' : 'Foreground app pause',
    ),
    DiagnosticEvent.smartBothPause => (
      networkGroup,
      zh ? '网络与应用同时触发暂停' : 'Network and app pause',
    ),
    DiagnosticEvent.smartOverrideSet => (
      networkGroup,
      zh ? '手动恢复保护已启用' : 'Manual override enabled',
    ),
    DiagnosticEvent.smartOverrideMoved => (
      networkGroup,
      zh ? '切换配置后保留保护' : 'Override retained across configuration change',
    ),
    DiagnosticEvent.smartOverrideExpired => (
      networkGroup,
      zh ? '触发条件不再连续' : 'Trigger continuity ended',
    ),
    DiagnosticEvent.smartRulesChanged => (
      networkGroup,
      zh ? '暂停规则变更后解除保护' : 'Override cleared by policy change',
    ),
    DiagnosticEvent.smartOverrideLost => (
      networkGroup,
      zh ? '配置切换未能延续保护' : 'Could not transfer override',
    ),
    DiagnosticEvent.listenerPortBusy => (
      vpnGroup,
      zh ? '监听端口占用尝试' : 'Listener port busy attempts',
    ),
    DiagnosticEvent.providerRefreshed => (
      nodesGroup,
      zh ? '手动刷新来源成功' : 'Provider refresh succeeded',
    ),
    DiagnosticEvent.providerRefreshFailed => (
      nodesGroup,
      zh ? '手动刷新来源失败' : 'Provider refresh failed',
    ),
    DiagnosticEvent.providerImported => (
      nodesGroup,
      zh ? '导入来源成功' : 'Provider imported',
    ),
    DiagnosticEvent.providerImportFailed => (
      nodesGroup,
      zh ? '导入来源失败' : 'Provider import failed',
    ),
    DiagnosticEvent.providerRefreshUnknown => (
      nodesGroup,
      zh ? '手动刷新结果未确认' : 'Provider refresh unconfirmed',
    ),
    DiagnosticEvent.providerImportUnknown => (
      nodesGroup,
      zh ? '导入来源结果未确认' : 'Provider import unconfirmed',
    ),
    DiagnosticEvent.selectionMirrorFailed => (
      nodesGroup,
      zh ? '选择已生效，本地记录未同步' : 'Selection applied but local copy not synced',
    ),
    DiagnosticEvent.providerStreak => (
      nodesGroup,
      zh ? '同一来源连续刷新失败' : 'Same-provider refresh failures in a row',
    ),
    DiagnosticEvent.providerRecovered => (
      nodesGroup,
      zh ? '失败后刷新成功' : 'Refresh succeeded after failures',
    ),
    DiagnosticEvent.profileAutomatic => (
      profilesGroup,
      zh ? '自动更新订阅' : 'Automatic profile update',
    ),
    DiagnosticEvent.profileManual => (
      profilesGroup,
      zh ? '手动更新订阅' : 'Manual profile update',
    ),
    DiagnosticEvent.profileUrlImport => (
      profilesGroup,
      zh ? '通过链接导入订阅' : 'Profile import from URL',
    ),
    DiagnosticEvent.profileFileImport => (
      profilesGroup,
      zh ? '从文件导入订阅' : 'Profile import from file',
    ),
    DiagnosticEvent.profileEdit => (
      profilesGroup,
      zh ? '编辑订阅' : 'Profile edited',
    ),
    DiagnosticEvent.profileDownloadFailed => (
      profilesGroup,
      zh ? '订阅下载失败' : 'Profile download failed',
    ),
    DiagnosticEvent.profileValidationFailed => (
      profilesGroup,
      zh ? '订阅校验失败' : 'Profile validation failed',
    ),
    DiagnosticEvent.profileWriteFailed => (
      profilesGroup,
      zh ? '订阅写入失败' : 'Profile write failed',
    ),
    DiagnosticEvent.profileApplied => (
      profilesGroup,
      zh ? '订阅保存后新配置生效' : 'Updated profile applied',
    ),
    DiagnosticEvent.profileApplyFailed => (
      profilesGroup,
      zh ? '订阅保存后新配置未生效' : 'Updated profile not applied',
    ),
    DiagnosticEvent.profileStreak => (
      profilesGroup,
      zh ? '同一订阅连续更新失败' : 'Same-profile update failures in a row',
    ),
    DiagnosticEvent.profileRecovered => (
      profilesGroup,
      zh ? '失败后更新成功' : 'Update succeeded after failures',
    ),
    DiagnosticEvent.settingsApplied => (
      settingsGroup,
      zh ? '设置已生效' : 'Settings applied',
    ),
    DiagnosticEvent.settingsRejected => (
      settingsGroup,
      zh ? '设置未获接受' : 'Settings rejected',
    ),
    DiagnosticEvent.settingsRolledBack => (
      settingsGroup,
      zh ? '设置未生效，已恢复旧设置' : 'Previous settings restored',
    ),
    DiagnosticEvent.settingsRollbackFailed => (
      settingsGroup,
      zh ? '设置失败，恢复旧设置也失败' : 'Settings and rollback failed',
    ),
    DiagnosticEvent.settingsDeferred => (
      settingsGroup,
      zh ? '设置已暂缓' : 'Settings deferred',
    ),
    DiagnosticEvent.preferenceRestoreFailed => (
      settingsGroup,
      zh ? '本地偏好恢复失败' : 'Local preference restore failed',
    ),
    DiagnosticEvent.backupSaved => (backupGroup, zh ? '备份已保存' : 'Backup saved'),
    DiagnosticEvent.backupSaveFailed => (
      backupGroup,
      zh ? '备份保存失败' : 'Backup save failed',
    ),
    DiagnosticEvent.backupSaveCancelled => (
      backupGroup,
      zh ? '备份保存已取消' : 'Backup save cancelled',
    ),
    DiagnosticEvent.backupSaveUnknown => (
      backupGroup,
      zh ? '备份保存结果未确认' : 'Backup save unconfirmed',
    ),
    DiagnosticEvent.backupUploaded => (
      backupGroup,
      zh ? '备份上传成功' : 'Backup uploaded',
    ),
    DiagnosticEvent.backupUploadFailed => (
      backupGroup,
      zh ? '备份上传失败' : 'Backup upload failed',
    ),
    DiagnosticEvent.restoreRead => (backupGroup, zh ? '备份读取完成' : 'Backup read'),
    DiagnosticEvent.restoreReadFailed => (
      backupGroup,
      zh ? '备份读取失败' : 'Backup read failed',
    ),
    DiagnosticEvent.restoreDownloaded => (
      backupGroup,
      zh ? '备份下载完成' : 'Backup downloaded',
    ),
    DiagnosticEvent.restoreDownloadFailed => (
      backupGroup,
      zh ? '备份下载失败' : 'Backup download failed',
    ),
    DiagnosticEvent.resourceUnconfirmed => (
      activityGroup,
      zh ? '资源更新结果未确认' : 'Resource update unconfirmed',
    ),
    DiagnosticEvent.probeHealth => (
      activityGroup,
      zh ? '健康检测批次' : 'Health checks',
    ),
    DiagnosticEvent.probeGpt => (activityGroup, zh ? 'GPT检测批次' : 'GPT checks'),
    DiagnosticEvent.probeYoutube => (
      activityGroup,
      zh ? 'YouTube检测批次' : 'YouTube checks',
    ),
    DiagnosticEvent.probeAutomatic => (
      activityGroup,
      zh ? '自动检测' : 'Automatic checks',
    ),
    DiagnosticEvent.probeManual => (
      activityGroup,
      zh ? '手动检测' : 'Manual checks',
    ),
    DiagnosticEvent.probePreparationFailed => (
      activityGroup,
      zh ? '检测准备失败' : 'Check preparation failed',
    ),
    DiagnosticEvent.probeNoSamples => (
      activityGroup,
      zh ? '没有有效检测结果' : 'No valid check results',
    ),
    DiagnosticEvent.probeNonePassed => (
      activityGroup,
      zh ? '有效结果均未通过' : 'All valid checks failed',
    ),
    DiagnosticEvent.probeCacheReadFailed => (
      activityGroup,
      zh ? '检测缓存读取失败' : 'Check cache read failed',
    ),
    DiagnosticEvent.probeCacheWriteFailed => (
      activityGroup,
      zh ? '检测缓存写入失败' : 'Check cache write failed',
    ),
    DiagnosticEvent.probeHealthAttempted => (
      activityGroup,
      zh ? '健康检测尝试数' : 'Health attempts',
    ),
    DiagnosticEvent.probeHealthValid => (
      activityGroup,
      zh ? '健康检测有效数' : 'Valid health results',
    ),
    DiagnosticEvent.probeHealthPassed => (
      activityGroup,
      zh ? '健康检测通过数' : 'Health checks passed',
    ),
    DiagnosticEvent.probeGptAttempted => (
      activityGroup,
      zh ? 'GPT检测尝试数' : 'GPT attempts',
    ),
    DiagnosticEvent.probeGptValid => (
      activityGroup,
      zh ? 'GPT检测有效数' : 'Valid GPT results',
    ),
    DiagnosticEvent.probeGptPassed => (
      activityGroup,
      zh ? 'GPT检测通过数' : 'GPT checks passed',
    ),
    DiagnosticEvent.probeYoutubeAttempted => (
      activityGroup,
      zh ? 'YouTube检测尝试数' : 'YouTube attempts',
    ),
    DiagnosticEvent.probeYoutubeValid => (
      activityGroup,
      zh ? 'YouTube检测有效数' : 'Valid YouTube results',
    ),
    DiagnosticEvent.probeYoutubePassed => (
      activityGroup,
      zh ? 'YouTube检测通过数' : 'YouTube checks passed',
    ),
    DiagnosticEvent.coreTransportUnknown => (
      vpnGroup,
      zh ? '内核调用未收到确认' : 'Core reply missing',
    ),
    DiagnosticEvent.coreRejected => (
      vpnGroup,
      zh ? '内核明确返回错误' : 'Core returned an error',
    ),
    DiagnosticEvent.coreParseFailed => (
      vpnGroup,
      zh ? '内核结果解析失败' : 'Core reply parsing failed',
    ),
    DiagnosticEvent.coreInitFailed => (
      vpnGroup,
      zh ? '内核初始化未成功（含无回执）' : 'Core initialization unsuccessful or unconfirmed',
    ),
    DiagnosticEvent.coreConnectFailed => (
      vpnGroup,
      zh ? '内核连接失败' : 'Core connection failed',
    ),
    DiagnosticEvent.appFrameworkError => (
      processGroup,
      zh ? '应用框架异常' : 'App framework error',
    ),
    DiagnosticEvent.appReady => (
      processGroup,
      zh ? '应用初始化完成' : 'App initialized',
    ),
    DiagnosticEvent.appInitFailed => (
      processGroup,
      zh ? '应用初始化失败' : 'App initialization failed',
    ),
    DiagnosticEvent.appPreferenceCorrupt => (
      processGroup,
      zh ? '本地偏好读取异常' : 'Local preferences unreadable',
    ),
    DiagnosticEvent.vpnServiceLost => (
      vpnGroup,
      zh ? '代理服务意外断开' : 'Unexpected VPN service disconnect',
    ),
    DiagnosticEvent.vpnStateMismatch => (
      vpnGroup,
      zh ? '显示运行时服务不可用' : 'Service unavailable despite running state',
    ),
    DiagnosticEvent.vpnStartRejected => (
      vpnGroup,
      zh ? '启动请求被拒绝' : 'Start request rejected',
    ),
    DiagnosticEvent.vpnCommandUnknown => (
      vpnGroup,
      zh ? '启停结果未确认' : 'Start or stop unconfirmed',
    ),
    DiagnosticEvent.recoveryProtectionLost => (
      recoveryGroup,
      zh ? '自动恢复保障未建立' : 'Automatic recovery protection unavailable',
    ),
    DiagnosticEvent.recoveryProtectionRestored => (
      recoveryGroup,
      zh ? '自动恢复保障已恢复' : 'Automatic recovery protection restored',
    ),
    DiagnosticEvent.networkChanged => (
      networkGroup,
      zh ? '有效网络变化' : 'Active network changed',
    ),
    DiagnosticEvent.smartRetryExhausted => (
      networkGroup,
      zh ? '智能暂停或恢复重试耗尽' : 'Smart pause or resume retries exhausted',
    ),
    DiagnosticEvent.manualResumeSaveFailed => (
      networkGroup,
      zh ? '手动恢复状态保存失败' : 'Manual resume state not saved',
    ),
    DiagnosticEvent.providerAutoSuccess => (
      nodesGroup,
      zh ? '来源后台拉取成功尝试' : 'Successful background fetch attempts',
    ),
    DiagnosticEvent.providerAutoFailed => (
      nodesGroup,
      zh
          ? '来源后台拉取失败尝试（可能继续重试）'
          : 'Unsuccessful background fetch attempts (may retry)',
    ),
    DiagnosticEvent.remoteExitCrash => (
      processGroup,
      zh ? '代理进程崩溃' : 'VPN process crash',
    ),
    DiagnosticEvent.remoteExitAnr => (
      processGroup,
      zh ? '代理进程无响应' : 'VPN process unresponsive',
    ),
    DiagnosticEvent.remoteExitLowMemory => (
      processGroup,
      zh ? '代理进程因内存不足被回收' : 'VPN process reclaimed for low memory',
    ),
    DiagnosticEvent.remoteExitRequested => (
      processGroup,
      zh ? '代理进程按请求退出' : 'VPN process requested exit',
    ),
    DiagnosticEvent.remoteExitUnknown => (
      processGroup,
      zh ? '代理进程退出原因未知' : 'VPN process exit cause unknown',
    ),
    DiagnosticEvent.remoteConfirmed => (
      diagnosticsGroup,
      zh ? '代理进程已核对本次记录' : 'VPN recorder synchronized',
    ),
    DiagnosticEvent.remoteCoverageGap => (
      diagnosticsGroup,
      zh ? '代理进程存在未确认覆盖时段' : 'Possible VPN recorder coverage gap',
    ),
    DiagnosticEvent.diagnosticWrite => (
      diagnosticsGroup,
      zh ? '记录批次写入（耗时来自先前已完成的写入）' : 'Batch writes (timing from prior writes)',
    ),
    DiagnosticEvent.diagnosticQueue => (
      diagnosticsGroup,
      zh ? '批次等待' : 'Batch queue delay',
    ),
    DiagnosticEvent.diagnosticWriteFailed => (
      diagnosticsGroup,
      zh ? '体检记录写入失败' : 'Diagnostic write failed',
    ),
    DiagnosticEvent.ipSuccess => (ipGroup, zh ? '成功' : 'Succeeded'),
    DiagnosticEvent.ipPartial => (
      ipGroup,
      zh ? '来源异常后成功' : 'Succeeded with source errors',
    ),
    DiagnosticEvent.ipFailed => (ipGroup, zh ? '全部来源失败' : 'All sources failed'),
    DiagnosticEvent.ipTimeout => (
      ipGroup,
      zh ? '整轮超时' : 'All sources timed out',
    ),
    DiagnosticEvent.ipCancelled => (ipGroup, zh ? '取消' : 'Cancelled'),
    DiagnosticEvent.ipSource1 => (ipGroup, zh ? '来源 1 失败' : 'Source 1 failed'),
    DiagnosticEvent.ipSource2 => (ipGroup, zh ? '来源 2 失败' : 'Source 2 failed'),
    DiagnosticEvent.ipSource3 => (ipGroup, zh ? '来源 3 失败' : 'Source 3 failed'),
    DiagnosticEvent.ipSource4 => (ipGroup, zh ? '来源 4 失败' : 'Source 4 failed'),
    DiagnosticEvent.ipSource5 => (ipGroup, zh ? '来源 5 失败' : 'Source 5 failed'),
    DiagnosticEvent.ipSource6 => (ipGroup, zh ? '来源 6 失败' : 'Source 6 failed'),
    DiagnosticEvent.ipSourceTimeout => (
      ipGroup,
      zh ? '来源超时' : 'Source timeout',
    ),
    DiagnosticEvent.ipSourceNetwork => (
      ipGroup,
      zh ? '来源网络异常' : 'Source network error',
    ),
    DiagnosticEvent.ipSourceInvalid => (
      ipGroup,
      zh ? '来源数据无效' : 'Invalid source data',
    ),
    DiagnosticEvent.ipSourceUnknown => (
      ipGroup,
      zh ? '来源原因未知' : 'Unknown source error',
    ),
    DiagnosticEvent.vpnStarted => (
      vpnGroup,
      zh
          ? '进入运行状态（含恢复与重新配置）'
          : 'Entered running state, including recovery and reloads',
    ),
    DiagnosticEvent.vpnStartFailed => (vpnGroup, zh ? '启动失败' : 'Start failed'),
    DiagnosticEvent.vpnStopped => (vpnGroup, zh ? '已断开' : 'Disconnected'),
    DiagnosticEvent.vpnUnexpectedRestart => (
      vpnGroup,
      zh
          ? '确认停止后又运行（同一代理进程内未观察到新启动请求，跨进程无法判断）'
          : 'Running again after a confirmed stop (no new start request observed in the same VPN process, unknown across processes)',
    ),
    DiagnosticEvent.vpnStopFailed => (
      vpnGroup,
      zh ? '最终清理未确认' : 'Final cleanup unconfirmed',
    ),
    DiagnosticEvent.vpnRevokePending => (
      vpnGroup,
      zh
          ? '已停止，撤销恢复权限待确认'
          : 'Stopped, removal of recovery permission unconfirmed',
    ),
    DiagnosticEvent.vpnRevoked => (
      vpnGroup,
      zh ? '系统撤权' : 'Permission revoked',
    ),
    DiagnosticEvent.vpnPermissionDenied => (
      vpnGroup,
      zh ? '授权未通过' : 'Permission denied',
    ),
    DiagnosticEvent.coreNotReady => (
      vpnGroup,
      zh ? '调用前内核未就绪' : 'Core unavailable before call',
    ),
    DiagnosticEvent.coreListenerFailed => (
      vpnGroup,
      zh ? '监听失败尝试（含重试）' : 'Failed listener attempts, including retries',
    ),
    DiagnosticEvent.vpnRecovered => (recoveryGroup, zh ? '恢复成功' : 'Recovered'),
    DiagnosticEvent.vpnRecoveryFailed => (
      recoveryGroup,
      zh ? '恢复失败' : 'Recovery failed',
    ),
    DiagnosticEvent.vpnRecoveryRetry => (
      recoveryGroup,
      zh ? '恢复尝试未成功' : 'Unsuccessful recovery attempt',
    ),
    DiagnosticEvent.smartPaused => (networkGroup, zh ? '暂停合计' : 'Pauses'),
    DiagnosticEvent.smartResumed => (networkGroup, zh ? '恢复运行' : 'Resumed'),
    DiagnosticEvent.smartTransitionFailed => (
      networkGroup,
      zh ? '暂停或恢复失败' : 'Pause or resume failed',
    ),
    DiagnosticEvent.handoverCleaned => (
      networkGroup,
      zh ? '切网清理完成' : 'Handover cleanup completed',
    ),
    DiagnosticEvent.handoverFailed => (
      networkGroup,
      zh ? '切网清理失败' : 'Handover cleanup failed',
    ),
    DiagnosticEvent.providerReady => (
      nodesGroup,
      zh ? '来源已就绪' : 'Provider ready',
    ),
    DiagnosticEvent.providerFailed => (
      nodesGroup,
      zh ? '来源准备失败' : 'Provider failed',
    ),
    DiagnosticEvent.providerTimeout => (
      nodesGroup,
      zh ? '来源准备超时' : 'Provider timed out',
    ),
    DiagnosticEvent.providerUnavailable => (
      nodesGroup,
      zh ? '来源准备时内核不可用' : 'Core unavailable for provider',
    ),
    DiagnosticEvent.providerCancelled => (
      nodesGroup,
      zh ? '来源准备取消' : 'Provider check cancelled',
    ),
    DiagnosticEvent.selectionApplied => (
      nodesGroup,
      zh ? '选择已生效' : 'Selection applied',
    ),
    DiagnosticEvent.selectionFailed => (
      nodesGroup,
      zh ? '选择失败' : 'Selection failed',
    ),
    DiagnosticEvent.selectionUnconfirmed => (
      nodesGroup,
      zh ? '选择结果未确认' : 'Selection unconfirmed',
    ),
    DiagnosticEvent.profileUpdated => (
      profilesGroup,
      zh ? '订阅已保存' : 'Profile saved',
    ),
    DiagnosticEvent.profileFailed => (
      profilesGroup,
      zh ? '订阅更新失败' : 'Profile update failed',
    ),
    DiagnosticEvent.profileCancelled => (
      profilesGroup,
      zh ? '订阅更新取消' : 'Profile update cancelled',
    ),
    DiagnosticEvent.configApplied => (
      profilesGroup,
      zh ? '配置已生效' : 'Configuration applied',
    ),
    DiagnosticEvent.configFailed => (
      profilesGroup,
      zh ? '配置应用失败' : 'Configuration failed',
    ),
    DiagnosticEvent.configFallback => (
      profilesGroup,
      zh ? '已回退至旧配置' : 'Reverted to prior configuration',
    ),
    DiagnosticEvent.configDegraded => (
      profilesGroup,
      zh ? '已启用降级配置' : 'Degraded configuration applied',
    ),
    DiagnosticEvent.backupCreated => (
      backupGroup,
      zh ? '已生成备份包' : 'Archive prepared',
    ),
    DiagnosticEvent.backupFailed => (
      backupGroup,
      zh ? '生成备份失败' : 'Archive failed',
    ),
    DiagnosticEvent.restoreSuccess => (backupGroup, zh ? '恢复完成' : 'Restored'),
    DiagnosticEvent.restorePartial => (
      backupGroup,
      zh ? '已恢复但未激活' : 'Restored but inactive',
    ),
    DiagnosticEvent.restoreFailed => (
      backupGroup,
      zh ? '恢复失败' : 'Restore failed',
    ),
    DiagnosticEvent.resourceSuccess => (
      activityGroup,
      zh ? '资源更新成功' : 'Resource updated',
    ),
    DiagnosticEvent.resourceFailed => (
      activityGroup,
      zh ? '资源更新失败' : 'Resource failed',
    ),
    DiagnosticEvent.probeFinished => (
      activityGroup,
      zh ? '有效检测已保存' : 'Valid samples saved',
    ),
    DiagnosticEvent.probeFailed => (
      activityGroup,
      zh ? '检测未完成' : 'Check unsuccessful',
    ),
    DiagnosticEvent.probeCancelled => (
      activityGroup,
      zh ? '检测取消' : 'Check cancelled',
    ),
    DiagnosticEvent.mainStarted => (processGroup, zh ? '主程序启动' : 'App started'),
    DiagnosticEvent.remoteStarted => (
      processGroup,
      zh ? '代理进程启动' : 'Service process started',
    ),
    DiagnosticEvent.exitCrash => (processGroup, zh ? '主程序崩溃' : 'App crash'),
    DiagnosticEvent.exitAnr => (
      processGroup,
      zh ? '主程序无响应' : 'App unresponsive',
    ),
    DiagnosticEvent.mainMemory => (
      processGroup,
      zh ? '主程序内存采样' : 'App PSS samples',
    ),
    DiagnosticEvent.remoteMemory => (
      processGroup,
      zh ? '代理进程内存采样' : 'Service PSS samples',
    ),
    DiagnosticEvent.vpnRecoveryCancelledByStop => (
      recoveryGroup,
      zh ? '停止时请求取消恢复' : 'Recovery cancellation requested on stop',
    ),
    DiagnosticEvent.operationInterrupted => (
      processGroup,
      zh ? '重启时发现操作未结束' : 'Unfinished at restart',
    ),
    DiagnosticEvent.operationPending => (
      processGroup,
      zh ? '等待超过 60 秒，结果未确认' : 'Pending for over 60 seconds',
    ),
    DiagnosticEvent.exitLowMemory => (
      processGroup,
      zh ? '主程序因内存不足被回收' : 'App reclaimed for low memory',
    ),
    DiagnosticEvent.exitRequested => (
      processGroup,
      zh ? '主程序按请求退出' : 'App requested exit',
    ),
    DiagnosticEvent.exitUnknown => (
      processGroup,
      zh ? '主程序退出原因未知' : 'App exit cause unknown',
    ),
  };
}
