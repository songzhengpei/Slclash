import 'dart:async';
import 'dart:io';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:animations/animations.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:fl_clash/common/theme.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart';
import 'package:fl_clash/widgets/list.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_color_utilities/palettes/core_palette.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common/common.dart';
import 'database/database.dart';
import 'enum/enum.dart';
import 'l10n/l10n.dart';
import 'models/models.dart';
import 'providers/providers.dart';
import 'services/backup/restore_service.dart';
import 'services/diagnostics/beta_diagnostics.dart';
import 'services/mihomo_config/config_overrides.dart';
import 'services/profile_source_commit.dart';

// A committed deletion can precede the preference write. Preserve explicit
// non-selection and use the same database ordering as a live deletion.
int? resolveStartupProfileId(int? selected, List<Profile> profiles) {
  if (selected == null || profiles.getProfile(selected) != null) {
    return selected;
  }
  return profiles.firstOrNull?.id;
}

class GlobalState {
  static GlobalState? _instance;
  final navigatorKey = GlobalKey<NavigatorState>();
  bool isPre = true;
  late final String coreSHA256;
  late final String mihomoVersion;
  late final String mihomoCommit;
  late final String mihomoReleaseDate;
  late final String coreBuildTime;
  late final PackageInfo packageInfo;
  Function? updateCurrentDelayDebounce;
  late Measure measure;
  late CommonTheme theme;
  late Color accentColor;
  late ProviderContainer container;
  bool needInitStatus = true;

  // ignore: deprecated_member_use
  CorePalette? corePalette;
  String? lastConfigMd5;
  VpnState? lastVpnState;
  bool isAttach = false;

  final Future<bool> Function()? _initializeOverride;

  GlobalState._internal() : _initializeOverride = null;

  @visibleForTesting
  GlobalState.test(Future<void> Function() initialize)
    : _initializeOverride = (() async {
        await initialize();
        return true;
      });

  @visibleForTesting
  GlobalState.testWithResult(Future<bool> Function() initialize)
    : _initializeOverride = initialize;

  factory GlobalState() {
    _instance ??= GlobalState._internal();
    return _instance!;
  }

  Future<ProviderContainer> init(int version) async {
    coreSHA256 = const String.fromEnvironment('CORE_SHA256');
    mihomoVersion = const String.fromEnvironment('MIHOMO_VERSION');
    mihomoCommit = const String.fromEnvironment('MIHOMO_COMMIT');
    mihomoReleaseDate = const String.fromEnvironment('MIHOMO_RELEASE_DATE');
    coreBuildTime = const String.fromEnvironment('CORE_BUILD_TIME');
    isPre = const String.fromEnvironment('APP_ENV') != 'stable';
    StartupTrace.mark('globalState.init.begin');
    await _initDynamicColor();
    StartupTrace.mark('dynamic_color');
    return _initData(version);
  }

  Future<void> _initDynamicColor() async {
    accentColor = const Color(0xFF0A84FF);
    try {
      corePalette = await DynamicColorPlugin.getCorePalette();
      accentColor =
          await DynamicColorPlugin.getAccentColor() ?? const Color(0xFF0A84FF);
    } catch (_) {}
  }

  String get ua {
    final overrides = container.read(configOverridesProvider);
    final profileId = container.read(currentProfileIdProvider);
    final hasLocal =
        profileId != null &&
        overrides.profiles.keys.any((key) => key.startsWith('$profileId:'));
    final scope = hasLocal ? container.read(activeOverrideScopeProvider) : null;
    final local = scope != null && scope.startsWith('$profileId:')
        ? overrides.profiles[scope]
        : null;
    final raw =
        local?.patchMap?['global-ua'] ??
        local?.fields['global-ua'] ??
        overrides.global['global-ua'];
    final configured = raw is String && isSafeGlobalUa(raw) ? raw.trim() : null;
    return configured.takeFirstValid([packageInfo.ua]);
  }

  Future<ProviderContainer> _initData(int version) async {
    final appState = AppState(
      brightness: WidgetsBinding.instance.platformDispatcher.platformBrightness,
      version: version,
      viewSize: Size.zero,
      requests: FixedList(maxLength),
      logs: FixedList(maxLength),
      traffics: FixedList(30),
      totalTraffic: const Traffic(),
      systemUiOverlayStyle: const SystemUiOverlayStyle(),
    );
    final appStateOverrides = buildAppStateOverrides(appState);
    packageInfo = await PackageInfo.fromPlatform();
    StartupTrace.mark('package_info');
    await recoverProfileSources(database, await appPath.homeDirPath);
    await RestoreService(
      database: database,
      paths: RestorePaths(
        profilesDirectory: await appPath.profilesPath,
        scriptsDirectory: await appPath.scriptsDirPath,
        workerUnifiedArchivePath: await appPath.workerUnifiedArchivePath,
      ),
      readConfig: preferences.getRestoreConfig,
      compareAndSetConfig: preferences.compareAndSetRestoreConfig,
    ).recoverPending();
    final configMap = await preferences.getConfigMap();
    StartupTrace.mark('preferences');
    final migratedConfig = await migration.migrationIfNeeded(
      configMap,
      sync: (data) async {
        final newConfigMap = data.configMap;
        final config = Config.realFromJson(newConfigMap);
        await Future.wait([
          database.restore(
            data.profiles,
            data.scripts,
            data.rules,
            data.links,
            data.proxyGroups,
          ),
          preferences.saveConfig(config),
        ]);
        return config;
      },
    );
    StartupTrace.mark('migration');

    final profiles = await database.profilesDao.query().get();
    StartupTrace.mark('database_profiles');
    var migratedOverrides = migratedConfig.configOverrides;
    if (migratedOverrides.hasLegacyGlobalKeys) {
      if (profiles.isEmpty) {
        migratedOverrides = migratedOverrides.stripLegacyGlobalKeys();
      } else {
        final home = await appPath.homeDirPath;
        final scopes = <String>[];
        for (final profile in profiles) {
          try {
            final existing = await readProfileOwner(home, profile.id);
            final owner =
                existing ?? await captureProfileOwner(home, profile.id);
            scopes.add(profileScopeKey(profile.id, owner));
          } catch (_) {
            // Skip unsettled profiles instead of aborting migration for others.
          }
        }
        if (scopes.isNotEmpty) {
          migratedOverrides = migratedOverrides.migrateLegacyGlobalToScopes(
            scopes,
          );
        }
      }
    }
    final config = migratedConfig.copyWith(
      currentProfileId: resolveStartupProfileId(
        migratedConfig.currentProfileId,
        profiles,
      ),
      themeProps: normalizeThemeProps(migratedConfig.themeProps),
      configOverrides: migratedOverrides,
    );
    if (config != migratedConfig) {
      await preferences.saveConfig(config);
    }

    final configOverrides = buildConfigOverrides(config);
    container = ProviderContainer(
      overrides: [...appStateOverrides, ...configOverrides],
    );
    // Seed the projection without writing the just-recovered rows back.
    container.read(profilesProvider.notifier).resetFromRestore(profiles);
    await AppLocalizations.load(
      utils.getLocaleForString(config.appSettingProps.locale) ??
          WidgetsBinding.instance.platformDispatcher.locale,
    );
    StartupTrace.mark('localization');
    return container;
  }

  Future<T?> loadingRun<T>(
    FutureOr<T> Function() futureFunction, {
    String? title,
    required LoadingTag? tag,
    bool silence = false,
  }) async {
    return globalState.safeRun(
      futureFunction,
      silence: silence,
      title: title,
      onStart: () {
        if (tag != null) {
          container.read(loadingProvider(tag).notifier).start();
        }
      },
      onEnd: () {
        if (tag != null) {
          container.read(loadingProvider(tag).notifier).stop();
        }
      },
    );
  }

  Future<T?> safeRun<T>(
    FutureOr<T> Function() futureFunction, {
    String? title,
    VoidCallback? onStart,
    VoidCallback? onEnd,
    bool silence = true,
  }) async {
    try {
      onStart?.call();
      return await futureFunction();
    } catch (e, s) {
      commonPrint.log('$title ===> $e, $s', logLevel: LogLevel.warning);
      if (silence) {
        showNotifier(e.toString());
      } else {
        showMessage(
          title: title ?? currentAppLocalizations.tip,
          message: TextSpan(text: e.toString()),
        );
      }
      return null;
    } finally {
      onEnd?.call();
    }
  }

  Future<bool?> showMessage({
    required InlineSpan message,
    BuildContext? context,
    String? title,
    String? confirmText,
    String? cancelText,
    bool cancelable = true,
    bool danger = false,
    bool wide = false,
    bool? dismissible,
  }) async {
    return showCommonDialog<bool>(
      context: context,
      dismissible: dismissible,
      child: Builder(
        builder: (context) {
          final appLocalizations = context.appLocalizations;
          return MessageDialog(
            wide: wide,
            title: title ?? appLocalizations.tip,
            message: message,
            confirm: confirmText ?? appLocalizations.confirm,
            cancel: cancelable ? (cancelText ?? appLocalizations.cancel) : null,
            danger: danger,
          );
        },
      ),
    );
  }

  Future<bool?> showAllUpdatingMessagesDialog(
    List<UpdatingMessage> messages,
  ) async {
    return showCommonDialog<bool>(
      child: Builder(
        builder: (context) {
          final appLocalizations = currentAppLocalizations;
          return CommonDialog(
            padding: EdgeInsets.zero,
            title: appLocalizations.tip,
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop(true);
                },
                child: Text(appLocalizations.confirm),
              ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 4),
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView.separated(
                itemBuilder: (_, index) {
                  final message = messages[index];
                  return ListItem(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    title: Text(message.label),
                    subtitle: Text(message.message),
                  );
                },
                itemCount: messages.length,
                separatorBuilder: (_, _) => const Divider(height: 0),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<T?> showCommonDialog<T>({
    required Widget child,
    BuildContext? context,
    bool? dismissible,
    bool filter = true,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final glass = filter;
    final host = context ?? globalState.navigatorKey.currentContext!;
    final result = await showModal<T>(
      useRootNavigator: false,
      context: host,
      configuration: FadeScaleTransitionConfiguration(
        barrierColor: Colors.black.withValues(
          alpha: glass ? .23 : SurgeMotion.modalBarrierOpacity,
        ),
        barrierDismissible: dismissible ?? true,
        transitionDuration: SurgeMotion.container,
        reverseTransitionDuration: SurgeMotion.state,
      ),
      builder: (_) => child,
      filter: glass
          ? SurgeGlass.sheetFilter(Theme.of(host).brightness == Brightness.dark)
          : filter
          ? commonFilter
          : null,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    return result;
  }

  void showNotifier(
    String text, {
    MessageActionState? actionState,
    String? tag,
    bool compact = false,
    Duration? duration,
  }) {
    if (text.isEmpty) {
      return;
    }
    navigatorKey.currentContext?.showNotifier(
      text,
      actionState: actionState,
      tag: tag,
      compact: compact,
      duration: duration,
    );
  }

  Future<void> openUrl(String url) async {
    final res = await showCommonDialog<bool>(
      child: Builder(
        builder: (context) {
          final appLocalizations = context.appLocalizations;
          return CommonDialog(
            title: appLocalizations.externalLink,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                InputDecorator(
                  decoration:
                      surgeInputDecoration(
                        context,
                        dialogGlass: true,
                        hintText: appLocalizations.externalLink,
                        contentPadding: const EdgeInsets.fromLTRB(
                          16,
                          14,
                          8,
                          14,
                        ),
                        suffixIcon: const SlIcon(SurgeIcons.lock),
                      ).copyWith(
                        suffixIconConstraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 44,
                        ),
                      ),
                  child: Transform.translate(
                    offset: const Offset(0, -3),
                    child: Text(
                      url,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.body,
                    ),
                  ),
                ),
                SurgeDialogActionRow(
                  cancelLabel: appLocalizations.cancel,
                  submitLabel: appLocalizations.go,
                  onCancel: () {
                    Navigator.of(context).pop(false);
                  },
                  onSubmit: () {
                    Navigator.of(context).pop(true);
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
    if (res != true) {
      return;
    }
    launchUrl(Uri.parse(url));
  }

  Future<void>? _attachFuture;

  Future<void> attach() async {
    if (isAttach == true) {
      return;
    }
    final running = _attachFuture;
    if (running != null) return running;
    final diagnostics = BetaDiagnostics.scope();
    final elapsed = Stopwatch()..start();
    try {
      final future = (_initializeOverride ?? _initApp)();
      _attachFuture = future;
      final attached = await future;
      if (!attached) {
        return;
      }
      isAttach = true;
      diagnostics.record(
        DiagnosticEvent.appReady,
        durationMs: elapsed.elapsedMilliseconds,
      );
    } catch (_) {
      diagnostics.record(
        DiagnosticEvent.appInitFailed,
        durationMs: elapsed.elapsedMilliseconds,
      );
      rethrow;
    } finally {
      _attachFuture = null;
    }
  }

  Future<bool> _initApp() async {
    FlutterError.onError = (details) {
      BetaDiagnostics.scope().recordIncident(DiagnosticEvent.appFrameworkError);
      commonPrint.log(
        'exception: ${details.exception} stack: ${details.stack}',
        logLevel: LogLevel.warning,
      );
    };
    if (!await _handleFailedPreference()) return false;
    if (!await handleDisclaimer()) return false;
    container.read(profilesActionProvider.notifier).autoUpdateProfiles();
    container.read(commonActionProvider.notifier).autoCheckUpdate();
    // Hydrate proxy groups snapshot before core init for instant first paint
    await container
        .read(proxiesActionProvider.notifier)
        .hydrateProxyGroupsSnapshot();
    StartupTrace.mark('proxy_group_snapshot_hydration');
    await container.read(setupActionProvider.notifier).initStatus();
    StartupTrace.mark('setupAction.initStatus');
    container.read(initProvider.notifier).value = true;
    StartupTrace.finish('main_ready');
    return true;
  }

  Future<bool> _handleFailedPreference() async {
    if (await preferences.isInit) return true;
    BetaDiagnostics.record(DiagnosticEvent.appPreferenceCorrupt);
    final res = await showMessage(
      title: currentAppLocalizations.tip,
      danger: true,
      confirmText: currentAppLocalizations.reset,
      message: TextSpan(text: currentAppLocalizations.cacheCorrupt),
    );
    if (res == true) {
      final file = File(await appPath.sharedPreferencesPath);
      await file.safeDelete();
    }
    await container.read(systemActionProvider.notifier).handleExit();
    return false;
  }

  Future<bool> showDisclaimer() async {
    final strings = currentAppLocalizations;
    final accepted = await showMessage(
      title: strings.disclaimer,
      wide: true,
      message: TextSpan(text: strings.disclaimerDesc),
      cancelText: strings.exit,
      confirmText: strings.agree,
      dismissible: false,
    );
    return accepted == true;
  }

  Future<bool> handleDisclaimer() async {
    if (container.read(
      appSettingProvider.select((state) => state.disclaimerAccepted),
    )) {
      return true;
    }
    if (!await showDisclaimer()) {
      await container.read(systemActionProvider.notifier).handleExit();
      return false;
    }
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(disclaimerAccepted: true));
    return true;
  }
}

final globalState = GlobalState();
