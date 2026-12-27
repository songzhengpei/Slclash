import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/manager/manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/plugins/phase4_perf.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/services/agent/mcp_controller.dart';
import 'package:fl_clash/services/resources/resource_update_scheduler.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/static_theme.dart';
import 'package:fl_clash/theme/typography/text_theme.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/changelog_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';

import 'pages/pages.dart';

class Application extends ConsumerStatefulWidget {
  const Application({super.key});

  @override
  ConsumerState<Application> createState() => ApplicationState();
}

class ApplicationState extends ConsumerState<Application> {
  Timer? _autoUpdateProfilesTaskTimer;
  DateTime? _lastCloseConnectionsTime;

  final _pageTransitionsTheme = const PageTransitionsTheme(
    builders: <TargetPlatform, PageTransitionsBuilder>{
      TargetPlatform.android: CommonPageTransitionsBuilder(),
      TargetPlatform.windows: CommonPageTransitionsBuilder(),
      TargetPlatform.linux: CommonPageTransitionsBuilder(),
      TargetPlatform.macOS: CommonPageTransitionsBuilder(),
    },
  );

  (ColorScheme, SurgeTheme) _resolveTheme(
    Brightness brightness,
    ThemeProps themeProps,
  ) {
    if (!themeProps.dynamicColor) {
      // Decode the saved preset only here. Painters can use SurgeTheme.family
      // even when the primary is interpolating or matches a wallpaper color.
      final spec = StaticThemeSpec.resolve(
        themeProps.primaryColor == legacyGraySeedColor
            ? StaticThemePreset.grayBlack
            : StaticThemePreset.blueWhite,
        brightness,
      );
      return (
        spec.colorScheme,
        SurgeTheme.fromColors(spec.colors, stateColors: spec.stateColors),
      );
    }
    final base = ref.read(genColorSchemeProvider(brightness, color: null));
    final scheme = brightness == Brightness.dark
        ? base.toPureBlack(themeProps.pureBlack)
        : base;
    return (scheme, SurgeTheme.fromColorScheme(scheme));
  }

  SystemUiOverlayStyle _getSystemUiOverlayStyle(SurgeTheme surge) {
    final brightness = ThemeData.estimateBrightnessForColor(surge.background);
    final iconBrightness = brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: surge.background,
      statusBarIconBrightness: iconBrightness,
      statusBarBrightness: brightness,
      systemNavigationBarColor: surge.background,
      systemNavigationBarIconBrightness: iconBrightness,
      systemNavigationBarDividerColor: surge.separator,
    );
  }

  NavigationBarThemeData _getNavigationBarTheme(
    SurgeTheme surge,
    SurgeTypography typography,
  ) {
    return NavigationBarThemeData(
      backgroundColor: surge.card,
      indicatorColor: surge.selectedFill,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return typography.navigationLabel.copyWith(
          color: selected ? surge.primary : surge.textSecondary,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          color: selected ? surge.primary : surge.textSecondary,
          size: 22,
        );
      }),
    );
  }

  SwitchThemeData _getSwitchTheme(SurgeTheme surge) {
    return SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return surge.textSecondary.withValues(alpha: 0.45);
        }
        if (states.contains(WidgetState.selected)) {
          return surge.semantic.state.onToggleActive;
        }
        return surge.elevatedCard;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return surge.textSecondary.withValues(alpha: 0.1);
        }
        if (states.contains(WidgetState.selected)) {
          return surge.semantic.state.toggleActive;
        }
        return surge.fill;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return Colors.transparent;
        }
        return surge.separator;
      }),
    );
  }

  RadioThemeData _getRadioTheme(SurgeTheme surge) {
    return RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return surge.primary;
        }
        return surge.textSecondary.withValues(alpha: 0.78);
      }),
    );
  }

  CheckboxThemeData _getCheckboxTheme(SurgeTheme surge) {
    return CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return surge.primary;
        }
        return Colors.transparent;
      }),
      checkColor: WidgetStateProperty.all(surge.onPrimary),
      side: BorderSide(color: surge.separator, width: 1.2),
    );
  }

  ThemeData _buildTheme({
    required Brightness brightness,
    required ThemeProps themeProps,
  }) {
    final (colorScheme, surge) = _resolveTheme(brightness, themeProps);
    final textTheme = buildSlclashTextTheme();
    final typography = SurgeTypography.fromTextTheme(textTheme);
    return ThemeData(
      useMaterial3: true,
      pageTransitionsTheme: _pageTransitionsTheme,
      textTheme: textTheme,
      extensions: [surge, typography],
      scaffoldBackgroundColor: surge.background,
      canvasColor: surge.background,
      appBarTheme: AppBarTheme(
        backgroundColor: surge.background,
        surfaceTintColor: Colors.transparent,
        foregroundColor: surge.textPrimary,
        elevation: 0,
        shadowColor: Colors.transparent,
        iconTheme: IconThemeData(color: surge.textPrimary),
        actionsIconTheme: IconThemeData(color: surge.textPrimary),
        titleTextStyle: typography.appBarTitle.copyWith(
          color: surge.textPrimary,
        ),
      ),
      navigationBarTheme: _getNavigationBarTheme(surge, typography),
      switchTheme: _getSwitchTheme(surge),
      radioTheme: _getRadioTheme(surge),
      checkboxTheme: _getCheckboxTheme(surge),
      colorScheme: colorScheme,
    );
  }

  @override
  Widget build(context) {
    return Consumer(
      builder: (_, ref, child) {
        final locale = ref.watch(
          appSettingProvider.select((state) => state.locale),
        );
        final themeProps = ref.watch(themeSettingProvider);
        final currentBrightness = ref.watch(currentBrightnessProvider);
        final light = _buildTheme(
          brightness: Brightness.light,
          themeProps: themeProps,
        );
        final dark = _buildTheme(
          brightness: Brightness.dark,
          themeProps: themeProps,
        );
        app?.syncLaunchTheme(
          themeProps.themeMode,
          themeProps.pureBlack,
          light.scaffoldBackgroundColor,
          dark.scaffoldBackgroundColor,
        );
        final overlaySurge =
            (currentBrightness == Brightness.dark ? dark : light)
                .extension<SurgeTheme>()!;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: globalState.navigatorKey,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          builder: (_, child) {
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: _getSystemUiOverlayStyle(overlaySurge),
              child: AppEnvManager(
                child: _buildApp(
                  child: _buildPlatformState(
                    child: _buildState(child: _buildPlatformApp(child: child!)),
                  ),
                ),
              ),
            );
          },
          scrollBehavior: BaseScrollBehavior(),
          title: appName,
          locale: utils.getLocaleForString(locale),
          supportedLocales: AppLocalizations.delegate.supportedLocales,
          themeMode: themeProps.themeMode,
          theme: light,
          darkTheme: dark,
          home: child!,
        );
      },
      child: const HomePage(),
    );
  }

  @override
  void initState() {
    super.initState();
    Phase4PerfCommands.attach();
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) async {
      if (globalState.navigatorKey.currentContext != null) {
        StartupTrace.mark('globalState.attach.begin');
        await globalState.attach();
        StartupTrace.mark('globalState.attach');
        if (!mounted || !globalState.isAttach) return;
        // The application owns the listener. Closing the settings page keeps
        // MCP running, while disposal releases the auto-disposed provider.
        ref.listenManual(mcpControllerProvider, (_, _) {});
        ref.listenManual(resourceUpdateSchedulerProvider, (_, _) {});
      } else {
        exit(0);
      }
      await _showChangelogAfterUpdate();
      if (!mounted) return;
      _autoUpdateProfilesTask();
      _initLink();
      app?.initShortcuts();
    });
  }

  Future<void> _showChangelogAfterUpdate() async {
    const entries = appChangelogEntries;
    if (entries.isEmpty) return;
    final wasUpdated = await app?.wasUpdated() ?? false;
    final lastShownVersion = await preferences.getString(
      lastShownChangelogVersionKey,
    );
    if (!shouldShowChangelogAfterUpdate(
      wasUpdated: wasUpdated,
      lastShownVersion: lastShownVersion,
      entries: entries,
    )) {
      return;
    }
    final confirmed = await globalState.showCommonDialog<bool>(
      child: const AppChangelogDialog(
        entries: entries,
        requireConfirmation: true,
      ),
      dismissible: false,
    );
    if (confirmed == true) {
      await preferences.setString(
        lastShownChangelogVersionKey,
        entries.first.version,
      );
    }
  }

  @visibleForTesting
  static TextSpan buildInstallConfigMessageSpan(
    BuildContext context,
    String url,
  ) {
    final themeContext = globalState.navigatorKey.currentContext ?? context;
    final primary = Theme.of(themeContext).colorScheme.primary;
    return TextSpan(
      children: [
        TextSpan(text: currentAppLocalizations.doYouWantToPass),
        TextSpan(
          text: ' ${Uri.parse(url).host} ',
          style: TextStyle(
            color: primary,
            decoration: TextDecoration.underline,
            decorationColor: primary,
          ),
        ),
        TextSpan(text: currentAppLocalizations.createProfile),
      ],
    );
  }

  void _initLink() {
    linkManager.initAppLinksListen((link) async {
      if (!mounted || globalState.navigatorKey.currentContext == null) return;
      final res = await globalState.showMessage(
        title: currentAppLocalizations.addProfile,
        message: buildInstallConfigMessageSpan(context, link.url),
      );
      if (res != true) return;
      if (!mounted) return;
      await ref
          .read(profilesActionProvider.notifier)
          .addProfileFormURL(link.url, label: link.name);
    });
  }

  void _autoUpdateProfilesTask() {
    _autoUpdateProfilesTaskTimer?.cancel();
    _autoUpdateProfilesTaskTimer = Timer(const Duration(minutes: 20), () async {
      if (!mounted) return;
      StartupTrace.mark('profile_auto_update_begin');
      try {
        await ref.read(profilesActionProvider.notifier).autoUpdateProfiles();
      } catch (e, s) {
        commonPrint.log(
          'autoUpdateProfiles task failed: $e\n$s',
          logLevel: LogLevel.warning,
        );
      } finally {
        StartupTrace.mark('profile_auto_update_end');
        if (mounted) {
          _autoUpdateProfilesTask();
        }
      }
    });
  }

  Widget _buildPlatformState({required Widget child}) {
    return AndroidManager(child: TileManager(child: child));
  }

  Widget _buildState({required Widget child}) {
    return AppStateManager(
      child: CoreManager(
        child: ConnectivityManager(
          onConnectivityChanged: (results) async {
            commonPrint.log('connectivityChanged ${results.toString()}');
            ref.read(connectivityResultsProvider.notifier).set(results);
            // Always update local IP — network has changed.
            ref.read(systemActionProvider.notifier).updateLocalIp();
            final hasVpn = results.contains(ConnectivityResult.vpn);

            // Close stale connections on network change (Wi-Fi ↔ 5G).
            // Reuses the existing appSetting.closeConnections toggle —
            // no separate setting is introduced.
            final isStart = ref.read(isStartProvider);
            final isSmartStopped = ref.read(isSmartStoppedProvider);
            final autoCloseConnections = ref.read(
              appSettingProvider.select((state) => state.closeConnections),
            );
            if (!system.isAndroid &&
                !hasVpn &&
                (isStart || isSmartStopped) &&
                autoCloseConnections) {
              final now = DateTime.now();
              final last = _lastCloseConnectionsTime;
              if (last == null || now.difference(last).inMilliseconds > 1000) {
                _lastCloseConnectionsTime = now;
                try {
                  final closed = await coreController.closeConnections();
                  if (!closed) {
                    commonPrint.log(
                      'some connections could not be closed after network change',
                      logLevel: LogLevel.warning,
                    );
                  }
                } catch (e) {
                  commonPrint.log(
                    'closeConnections on connectivity changed failed: $e',
                    logLevel: LogLevel.warning,
                  );
                }
              }
            }

            // Always trigger IP check so the UI reflects the new network.
            ref.read(checkIpNumProvider.notifier).add();
          },
          child: child,
        ),
      ),
    );
  }

  Widget _buildPlatformApp({required Widget child}) {
    return VpnManager(child: child);
  }

  Widget _buildApp({required Widget child}) {
    return StatusManager(child: ThemeManager(child: child));
  }

  @override
  void dispose() {
    StartupTrace.mark(
      'application_dispose',
      extras: {
        'scope': 'flutter_resources',
        'proxy_lifecycle': 'retained',
        'core_lifecycle': 'retained',
      },
    );
    linkManager.destroy();
    _autoUpdateProfilesTaskTimer?.cancel();
    _autoUpdateProfilesTaskTimer = null;
    super.dispose();
  }
}
