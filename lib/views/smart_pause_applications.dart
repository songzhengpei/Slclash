import 'package:fl_clash/widgets/surge/surge_feedback.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/service.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/access.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/common/ui_renewal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SmartAutoStopApplicationsItem extends ConsumerWidget {
  const SmartAutoStopApplicationsItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vpn = ref.watch(vpnSettingProvider);
    if (!vpn.smartAutoStop) return const SizedBox.shrink();
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return ListItem.open(
      title: Text(zh ? '打开这些应用时暂停' : 'Pause for selected apps'),
      subtitle: Text(
        vpn.smartAutoStopApplications.isEmpty
            ? (zh ? '未选择应用' : 'No apps selected')
            : (zh
                  ? '已选择 ${vpn.smartAutoStopApplications.length} 个应用'
                  : '${vpn.smartAutoStopApplications.length} apps selected'),
      ),
      delegate: const OpenDelegate(
        blur: false,
        widget: SmartPauseApplicationsPage(),
      ),
    );
  }
}

class SmartPauseApplicationsPage extends ConsumerStatefulWidget {
  const SmartPauseApplicationsPage({
    super.key,
    this.renewal =
        uiRenewalEnabled && const bool.fromEnvironment('SLCLASH_R41'),
  });

  final bool renewal;

  @override
  ConsumerState<SmartPauseApplicationsPage> createState() =>
      _SmartPauseApplicationsPageState();
}

class _SmartPauseApplicationsPageState
    extends ConsumerState<SmartPauseApplicationsPage>
    with WidgetsBindingObserver {
  late Future<List<Package>> _packages;
  bool? _permission;
  String _query = '';
  final _controller = ScrollController();
  late final Set<String> _pinned;
  // Keep CommonScaffold's active search field across filter and selection changes.
  late final _search = AppBarSearchState(
    onSearch: (query) {
      if (_controller.hasClients) _controller.jumpTo(0);
      setState(() => _query = query.trim().toLowerCase());
    },
  );

  final _messenger = GlobalKey<ScaffoldMessengerState>();
  bool _openingSettings = false;
  int _permissionRequest = 0;

  Future<void> _authorize() async {
    if (_openingSettings) return;
    _openingSettings = true;
    _messenger.currentState?.removeCurrentSnackBar();
    var opened = false;
    try {
      opened = await service?.openUsageAccessSettings() ?? false;
    } catch (_) {
      // Some Android builds do not expose a usage access settings activity.
    } finally {
      _openingSettings = false;
    }
    if (opened || !mounted || ModalRoute.isCurrentOf(context) == false) return;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    showPageFeedback(
      context,
      _messenger.currentState!,
      renewal: widget.renewal,
      tone: SurgeFeedbackTone.error,
      message: zh
          ? '无法打开授权页。请在系统设置中搜索“使用情况访问权限”，选择 SlClash。'
          : 'Could not open settings. In Android Settings, search for Usage access and select SlClash.',
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pinned = ref.read(vpnSettingProvider).smartAutoStopApplications.toSet();
    _packages = ref.read(systemActionProvider.notifier).getPackages();
    _refreshPermission();
  }

  Future<void> _refreshPermission() async {
    final request = ++_permissionRequest;
    var granted = false;
    try {
      granted = await service?.hasUsageAccess() ?? false;
    } catch (_) {
      /* Show the unavailable state. */
    }
    if (!mounted || request != _permissionRequest) return;
    setState(() => _permission = granted);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final selected = ref.watch(
      vpnSettingProvider.select((vpn) => vpn.smartAutoStopApplications),
    );
    final surge = SurgeTheme.of(context);
    final page = CommonScaffold(
      title: zh ? '打开这些应用时暂停' : 'Pause for selected apps',
      backgroundColor: SurgeTheme.of(context).background,
      searchState: widget.renewal
          ? _search
          : AppBarSearchState(
              onSearch: (query) => setState(() => _query = query.trim().toLowerCase()),
            ),
      body: LayoutBuilder(
        builder: (_, constraints) => Column(
          children: [
            if (widget.renewal)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * 0.56,
                ),
                child: SingleChildScrollView(
                  primary: false,
                  child: _UsageHeader(
                    permission: _permission,
                    onAuthorize: _authorize,
                    count: selected.length,
                    searching:
                        _query.isNotEmpty ||
                        MediaQuery.viewInsetsOf(context).bottom > 0,
                  ),
                ),
              )
            else ...[
              Padding(
                padding: EdgeInsets.fromLTRB(
                  surge.spacing.pagePadding,
                  12,
                  surge.spacing.pagePadding,
                  8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        zh ? '使用情况访问权限' : 'Usage access',
                        style: context.typography.cardTitle.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Tooltip(
                      message: _permission == true
                          ? (zh ? '管理授权' : 'Manage access')
                          : (zh
                                ? '打开系统授权设置'
                                : 'Open Android usage access settings'),
                      child: SurgeStatusButton(
                        key: const Key('usage-access-button'),
                        isActive: _permission == true,
                        activeLabel: zh ? '已授权' : 'Granted',
                        inactiveLabel: zh ? '授权' : 'Authorize',
                        loading: _permission == null,
                        compact: true,
                        height: 28,
                        horizontalPadding: 10,
                        minWidth: 76,
                        scaleMetrics: false,
                        textStyle: context.typography.mediaRunButtonLabel
                            .copyWith(
                              leadingDistribution: TextLeadingDistribution.even,
                            ),
                        onPressed: _authorize,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  surge.spacing.pagePadding,
                  0,
                  surge.spacing.pagePadding,
                  8,
                ),
                child: DefaultTextStyle(
                  style: context.typography.supporting.copyWith(
                    color: surge.textSecondary,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        zh
                            ? '打开所选应用时，整台设备的代理都会暂停。'
                            : 'Using a selected app pauses the proxy for the entire device.',
                      ),
                      const SizedBox(height: 4),
                      Text(
                        zh
                            ? '选择后自动保存。离开所选应用 30 秒后恢复，仍在可信网络时继续暂停。'
                            : 'Changes save automatically. Resume 30 seconds after leaving selected apps, unless on a trusted network.',
                      ),
                    ],
                  ),
                ),
              ),
            ],
            Expanded(
              child: FutureBuilder<List<Package>>(
                future: _packages,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: TextButton(
                        onPressed: () => setState(() {
                          _packages = ref
                              .read(systemActionProvider.notifier)
                              .getPackages();
                        }),
                        child: Text(zh ? '重试加载应用' : 'Retry loading apps'),
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final packages = [...snapshot.data!];
                  final installed = packages.map((p) => p.packageName).toSet();
                  // Keep uninstalled selections visible and removable.
                  for (final name in selected.where(
                    (name) => !installed.contains(name),
                  )) {
                    packages.add(
                      Package(
                        packageName: name,
                        label: name,
                        system: false,
                        internet: false,
                        lastUpdateTime: 0,
                      ),
                    );
                  }
                  packages.sort((a, b) {
                    final priority =
                        (_pinned.contains(b.packageName) ? 1 : 0) -
                        (_pinned.contains(a.packageName) ? 1 : 0);
                    return priority != 0
                        ? priority
                        : a.label.compareTo(b.label);
                  });
                  final visible = packages
                      .where(
                        (p) =>
                            p.label.toLowerCase().contains(_query) ||
                            p.packageName.toLowerCase().contains(_query),
                      )
                      .toList();
                  return PackageSelectionList(
                    controller: _controller,
                    packages: visible,
                    filtered: packages.isNotEmpty && _query.isNotEmpty,
                    selected: selected,
                    onChanged: (packageName, checked) =>
                        ref.read(vpnSettingProvider.notifier).update((vpn) {
                          final names = vpn.smartAutoStopApplications.toSet();
                          if (checked == true) {
                            names.add(packageName);
                          } else {
                            names.remove(packageName);
                          }
                          return vpn.copyWith(
                            smartAutoStopApplications: names.toList(),
                          );
                        }),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    return ScaffoldMessenger(key: _messenger, child: page);
  }
}

class _UsageHeader extends StatelessWidget {
  const _UsageHeader({
    required this.permission,
    required this.onAuthorize,
    required this.count,
    required this.searching,
  });

  final bool? permission;
  final VoidCallback onAuthorize;
  final int count;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final type = context.typography;
    final accent = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xff5ed9bd)
        : const Color(0xff167b68);
    final status = switch (permission) {
      true => zh ? '已授权' : 'Granted',
      false => zh ? '未授权' : 'Not granted',
      null => zh ? '检查中' : 'Checking',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!searching)
          Semantics(
            hint: zh ? '打开系统授权设置' : 'Open Android usage access settings',
            child: SurgeCard(
              key: const Key('usage-access-button'),
              onTap: onAuthorize,
              margin: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      CustomPaint(
                        size: const Size.square(24),
                        painter: _UsageGlyph(
                          surge.textPrimary.withValues(alpha: 0.88),
                          accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OverflowBar(
                          alignment: MainAxisAlignment.spaceBetween,
                          spacing: 8,
                          overflowSpacing: 6,
                          children: [
                            Text(
                              zh ? '使用情况访问权限' : 'Usage access',
                              style: type.cardTitle.copyWith(
                                color: surge.textPrimary,
                              ),
                            ),
                            Text(
                              status,
                              style: type.itemLabel.copyWith(
                                color: permission == true
                                    ? accent
                                    : surge.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 3),
                      SlIcon(
                        SurgeIcons.chevronRight,
                        size: 19,
                        color: surge.textSecondary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    zh
                        ? '打开所选应用时暂停整台设备的代理。离开 30 秒后恢复，仍在可信网络时继续暂停。'
                        : 'Pause the entire device’s proxy while using selected apps. Resume 30 seconds after leaving, unless on a trusted network.',
                    style: type.supporting.copyWith(color: surge.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            spacing: 8,
            overflowSpacing: 4,
            children: [
              Text(
                zh ? '已选 $count 个应用' : '$count selected',
                style: type.sectionTitle.copyWith(color: surge.textPrimary),
              ),
              Text(
                zh ? '选择自动保存' : 'Changes save automatically',
                style: type.supporting.copyWith(color: surge.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _UsageGlyph extends CustomPainter {
  const _UsageGlyph(this.ink, this.accent);
  final Color ink;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = ink;
    canvas.drawPath(
      Path()
        ..moveTo(12, 2.25)
        ..cubicTo(14, 3.65, 17, 4.6, 20, 5.15)
        ..lineTo(20, 10.4)
        ..cubicTo(20, 16, 16.7, 19.5, 12, 21.75)
        ..cubicTo(7.3, 19.5, 4, 16, 4, 10.4)
        ..lineTo(4, 5.15)
        ..cubicTo(7, 4.6, 10, 3.65, 12, 2.25)
        ..close(),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(12, 7.8)
        ..lineTo(12, 11.9)
        ..lineTo(15, 13.7),
      stroke..color = accent,
    );
  }

  @override
  bool shouldRepaint(_UsageGlyph oldDelegate) =>
      ink != oldDelegate.ink || accent != oldDelegate.accent;
}
