import 'package:fl_clash/common/ui_renewal.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/advanced_renewal.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Android application IDs use ASCII segments. The framework package
// "android" alone does not require a separator. Do not require installation:
// the user may be restoring a list before reinstalling those applications.
final _applicationId = RegExp(
  r'^[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z][A-Za-z0-9_]*)+$',
);

List<String>? parseAccessClipboard(String? text) {
  if (text == null) return null;
  final names = <String>{};
  for (final line in LineSplitter.split(text)) {
    final value = line.trim();
    if (value.isEmpty) continue;
    // FrameworkParsingPackageUtils.validateName requires at most 223
    // characters for a package name used as a filename.
    if (value.length > 223 ||
        (value != 'android' && !_applicationId.hasMatch(value))) {
      return null;
    }
    names.add(value);
  }
  return names.isEmpty ? null : names.toList();
}

AccessControlProps classifyAccessPackages(
  AccessControlProps initial,
  Set<String> installed,
  Set<String> excluded,
) {
  // An absent package is outside the classifier's input, not a deselection.
  return initial.copyWith(
    acceptList: [
      ...initial.acceptList.where((name) => !installed.contains(name)),
      ...installed.where((name) => !excluded.contains(name)),
    ],
    rejectList: [
      ...initial.rejectList.where((name) => !installed.contains(name)),
      ...installed.where(excluded.contains),
    ],
  );
}

String _accessModeLabel(BuildContext context, bool selectedOnly) => selectedOnly
    ? settingsText(context, '仅所选应用', 'Only selected apps')
    : settingsText(context, '排除所选应用', 'Exclude selected apps');

String _accessModeNote(BuildContext context, bool selectedOnly) => selectedOnly
    ? settingsText(context, '只有选中的应用使用 VPN', 'Only selected apps use the VPN')
    : settingsText(context, '选中的应用不使用 VPN', 'Selected apps bypass the VPN');

class AccessView extends ConsumerStatefulWidget {
  const AccessView({super.key});

  @override
  ConsumerState<AccessView> createState() => _AccessViewState();
}

class _AccessViewState extends ConsumerState<AccessView> {
  final GlobalKey<CommonScaffoldState> _scaffoldKey = GlobalKey();
  late ScrollController _controller;
  List<String>? _pinedList;
  bool _isInit = false;
  AccessControlMode? _lastMode;

  final _completer = Completer();
  late final _search = AppBarSearchState(onSearch: _onSearch);

  @override
  void initState() {
    super.initState();
    _controller = ScrollController();
    _completer.complete(ref.read(systemActionProvider.notifier).getPackages());
    final accessControl = ref
        .read(vpnSettingProvider.select((state) => state.accessControlProps))
        .copyWith();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(accessControlStateProvider.notifier).value = accessControl;
      _isInit = true;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildSelectedAllButton({
    required bool isSelectedAll,
    required List<String> allValueList,
  }) {
    void onPressed() {
      ref.read(accessControlStateProvider.notifier).update((state) {
        final newSet = Set<String>.from(state.currentList);
        final isSelectedAll = newSet.containsAll(allValueList);
        if (isSelectedAll) {
          newSet.removeAll(allValueList);
        } else {
          newSet.addAll(allValueList);
        }
        return state.copyWithNewList(newSet.toList());
      });
    }

    final appLocalizations = context.appLocalizations;
    if (useR46) {
      if (allValueList.isEmpty) return const SizedBox.shrink();
      return Material(
        color: SurgeTheme.of(context).card,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onPressed,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: managementSurfaceDecoration(
              context,
            ).copyWith(borderRadius: BorderRadius.circular(28)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SlIcon(
                  isSelectedAll ? SurgeIcons.deselect : SurgeIcons.selectAll,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    isSelectedAll
                        ? appLocalizations.cancelSelectAll
                        : appLocalizations.selectAll,
                    style: context.typography.itemLabel,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return FadeRotationScaleBox(
      alignment: Alignment.centerRight,
      child: isSelectedAll
          ? FloatingActionButton.extended(
              key: const ValueKey(true),
              onPressed: onPressed,
              label: Text(appLocalizations.cancelSelectAll),
              icon: const SlIcon(SurgeIcons.deselect),
            )
          : FloatingActionButton.extended(
              key: const ValueKey(false),
              tooltip: appLocalizations.selectAll,
              onPressed: onPressed,
              label: Text(appLocalizations.selectAll),
              icon: const SlIcon(SurgeIcons.selectAll),
            ),
    );
  }

  Future<void> _intelligentSelected() async {
    final packageNames = ref.read(
      packagesProvider.select((state) => state.map((item) => item.packageName)),
    );
    if (packageNames.isEmpty) {
      return;
    }
    final initial = ref.read(accessControlStateProvider);
    final selected = await globalState.loadingRun<List<String>>(() async {
      return await app?.getChinaPackageNames() ?? [];
    }, tag: LoadingTag.access);
    if (!mounted ||
        selected == null ||
        initial != ref.read(accessControlStateProvider)) {
      return;
    }
    ref.read(accessControlStateProvider.notifier).value =
        classifyAccessPackages(initial, packageNames.toSet(), selected.toSet());
  }

  Future<void> _handleToSetting() async {
    await showSheet<int>(
      context: context,
      props: const SheetProps(
        isScrollControlled: true,
        materialPreview: useR46,
      ),
      builder: (context) {
        final appLocalizations = context.appLocalizations;
        return AdaptiveSheetScaffold(
          materialPreview: useR46,
          body: const AccessControlPanel(),
          title: appLocalizations.accessControlSettings,
          appBarActions: const [],
        );
      },
    );
  }

  void _handleSelected(String packageName) {
    ref.read(accessControlStateProvider.notifier).update((state) {
      final newSet = Set<String>.from(state.currentList)
        ..addOrRemove(packageName);
      return state.copyWithNewList(newSet.toList());
    });
  }

  void _handleToggle() {
    ref.read(accessControlStateProvider.notifier).update((state) {
      return state.copyWith(enable: !state.enable);
    });
  }

  void _handleSearch() {
    _scaffoldKey.currentState?.handleToSearch();
  }

  Future<void> _handleBack() async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(text: appLocalizations.saveChanges),
      cancelText: Localizations.localeOf(context).languageCode == 'zh'
          ? '放弃修改'
          : 'Discard',
    );
    if (!mounted || res == null) return;
    if (res == true) {
      _handleSave();
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  AccessControlProps _getRealAccessControlProps(
    AccessControlProps accessControl,
  ) {
    return preserveAccessSelection(accessControl);
  }

  void _handleSave() {
    final accessControl = ref.read(accessControlStateProvider);
    final realAccessControl = _getRealAccessControlProps(accessControl);
    ref
        .read(vpnSettingProvider.notifier)
        .update(
          (state) => state.copyWith(accessControlProps: realAccessControl),
        );
    ref.read(accessControlStateProvider.notifier).value = realAccessControl;
  }

  Future<void> _exportToClipboard() async {
    final current = ref.read(accessControlStateProvider).currentList;
    try {
      await Clipboard.setData(ClipboardData(text: current.join('\n')));
    } catch (_) {
      // The platform error may include the clipboard contents.
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      context.showNotifier(zh ? '复制失败，请重试' : 'Could not copy. Try again.');
    }
  }

  bool _importing = false;

  Future<void> _importFromClipboard() async {
    if (_importing) return;
    _importing = true;
    final draft = ref.read(accessControlStateProvider);
    final saved = ref.read(vpnSettingProvider).accessControlProps;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final modeLabel = _accessModeLabel(context, draft.mode == AccessControlMode.acceptSelected);
    final importTitle = zh ? '从剪贴板导入' : 'Import from clipboard';
    bool stillCurrent() =>
        mounted &&
        ModalRoute.isCurrentOf(context) == true &&
        identical(draft, ref.read(accessControlStateProvider)) &&
        saved == ref.read(vpnSettingProvider).accessControlProps;
    try {
      final ClipboardData? data;
      try {
        data = await Clipboard.getData(Clipboard.kTextPlain);
      } catch (_) {
        if (mounted && stillCurrent()) {
          context.showNotifier(
            zh ? '无法读取剪贴板，请重试' : 'Could not read the clipboard. Try again.',
          );
        }
        return;
      }
      if (!stillCurrent()) return;
      final packages = parseAccessClipboard(data?.text);
      if (packages == null) {
        await globalState.showMessage(
          title: importTitle,
          cancelable: false,
          message: TextSpan(
            text: zh
                ? '请每行填写一个有效的 Android 包名。本次未导入，原列表不变。'
                : 'Use one valid Android package name per line. Nothing was imported.',
          ),
        );
        return;
      }
      final mode = modeLabel;
      final count = draft.currentList.toSet().length;
      final total = packages.length;
      final replace = await globalState.showMessage(
        title: importTitle,
        confirmText: zh ? '替换列表' : 'Replace list',
        danger: true,
        message: TextSpan(
          text: zh
              ? '将「$mode」的 $count 项替换为 $total 项，包括隐藏或未安装的应用。另一模式不变，点保存后生效。'
              : 'Replace all $count entries in $mode with $total, including hidden or uninstalled apps. The other mode is unchanged. Save to keep this edit.',
        ),
      );
      if (replace != true || !stillCurrent()) return;
      ref.read(accessControlStateProvider.notifier).value =
          draft.copyWithNewList(packages);
    } finally {
      _importing = false;
    }
  }

  SlAppBarAction _buildAction({
    required bool enable,
    required bool hasChanges,
  }) {
    final appLocalizations = context.appLocalizations;
    if (hasChanges) {
      return SlAppBarIconAction(
        icon: SurgeIcons.confirm,
        tooltip: appLocalizations.save,
        onPressed: _handleSave,
      );
    }
    final actions = [
      PopupMenuItemData(
        icon: SurgeIcons.autoAwesome,
        label: appLocalizations.intelligentSelected,
        onPressed: _intelligentSelected,
      ),
      PopupMenuItemData(
        icon: SurgeIcons.copy,
        label: settingsText(context, '复制到剪贴板', 'Copy to clipboard'),
        onPressed: _exportToClipboard,
      ),
      PopupMenuItemData(
        icon: SurgeIcons.paste,
        label: settingsText(context, '从剪贴板导入', 'Import from clipboard'),
        onPressed: _importFromClipboard,
      ),
    ];
    return SlAppBarOverflowAction(
      tooltip: appLocalizations.more,
      popup: CommonPopupMenu(
        items: useR46
            ? actions
            : [
                PopupMenuItemData(
                  icon: SurgeIcons.swap,
                  label: enable
                      ? appLocalizations.turnOff
                      : appLocalizations.turnOn,
                  onPressed: _handleToggle,
                ),
                PopupMenuItemData(
                  icon: SurgeIcons.search,
                  label: appLocalizations.search,
                  onPressed: _handleSearch,
                ),
                PopupMenuItemData(
                  icon: SurgeIcons.tune,
                  label: appLocalizations.settings,
                  onPressed: _handleToSetting,
                ),
                PopupMenuItemData(
                  icon: SurgeIcons.emergency,
                  label: appLocalizations.action,
                  subItems: actions,
                ),
              ],
      ),
    );
  }

  Widget _buildContent({
    required List<Package> packages,
    required bool filtered,
    required List<String> valueList,
  }) {
    return FutureBuilder(
      future: _completer.future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (useR46 && packages.isNotEmpty) {
          return AccessPackageList(
            controller: _controller,
            packages: packages,
            selected: valueList,
            onToggle: _handleSelected,
          );
        }
        return packages.isEmpty
            ? ApplicationsEmpty(filtered: filtered)
            : PackageSelectionList(
                controller: _controller,
                packages: packages,
                selected: valueList,
                onChanged: (packageName, _) => _handleSelected(packageName),
              );
      },
    );
  }

  Widget _buildBannerBar(
    AccessControlMode mode,
    int count, {
    required bool hasChanges,
  }) {
    final appLocalizations = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final describe = _accessModeNote(context, mode == AccessControlMode.acceptSelected);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: SurgeActionCard(
        variant: SurgeActionCardVariant.filled,
        borderRadius: surge.radii.list,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                describe,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.typography.controlLabel.copyWith(
                  color: surge.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            _SelectedPill(label: '${appLocalizations.selected} $count'),
          ],
        ),
      ),
    );
  }

  void _onSearch(String value) {
    ref.read(queryProvider(QueryTag.access).notifier).value = value;
    _pinedList = null;
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = ref.watch(loadingProvider(LoadingTag.access));
    final query = ref
        .watch(queryProvider(QueryTag.access))
        .trim()
        .toLowerCase();
    final packages = ref.watch(packagesProvider);
    final accessControl = ref.watch(accessControlStateProvider);
    if (_isInit) {
      if (_lastMode != accessControl.mode) {
        _lastMode = accessControl.mode;
        _pinedList = accessControl.currentList;
      } else {
        _pinedList ??= accessControl.currentList;
      }
    }
    final viewPackages = packages
        .getViewList(
          pinedList: _pinedList ?? [],
          sortType: accessControl.sort,
          isFilterNonInternetApp: accessControl.isFilterNonInternetApp,
          isFilterSystemApp: accessControl.isFilterSystemApp,
        )
        .where(
          (package) =>
              package.label.toLowerCase().contains(query) ||
              package.packageName.toLowerCase().contains(query),
        )
        .toList();
    final mode = accessControl.mode;
    final currentList = accessControl.currentList;
    final viewPackageNameList = viewPackages.map((e) => e.packageName).toList();
    final valueList = currentList.intersection(viewPackageNameList);
    final savedAccessControl = ref.watch(
      vpnSettingProvider.select((state) => state.accessControlProps),
    );
    final hasChanges =
        _getRealAccessControlProps(savedAccessControl) !=
        _getRealAccessControlProps(accessControl);
    return CommonPopScope(
      onPop: (_) async {
        if (!hasChanges) {
          return true;
        }
        await _handleBack();
        return false;
      },
      child: CommonScaffold(
        key: _scaffoldKey,
        isLoading: isLoading,
        backgroundColor: SurgeTheme.of(context).background,
        searchState: useR46
            ? _search
            : AppBarSearchState(onSearch: _onSearch, autoAddSearch: false),
        title: settingsText(context, '应用范围', 'App scope'),
        appBarActions: [
          _buildAction(enable: accessControl.enable, hasChanges: hasChanges),
        ],
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (useR46)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight:
                      (MediaQuery.sizeOf(context).height -
                          MediaQuery.viewInsetsOf(context).bottom) *
                      .32,
                ),
                child: SingleChildScrollView(
                  child: AccessScopeHeader(
                    enabled: accessControl.enable,
                    mode: mode,
                    count: valueList.length,
                    hidden: hiddenAccessSelectionCount(
                      accessControl,
                      viewPackageNameList,
                    ),
                    onToggle: _handleToggle,
                    onFilter: _handleToSetting,
                  ),
                ),
              )
            else ...[
              _buildBannerBar(mode, valueList.length, hasChanges: hasChanges),
              if (hiddenAccessSelectionCount(
                    accessControl,
                    viewPackageNameList,
                  ) >
                  0)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Text(
                    Localizations.localeOf(context).languageCode == 'zh'
                        ? '另有 ${hiddenAccessSelectionCount(accessControl, viewPackageNameList)} 个已选应用未显示'
                        : '${hiddenAccessSelectionCount(accessControl, viewPackageNameList)} hidden selections retained',
                  ),
                ),
              const SizedBox(height: 6),
            ],
            Expanded(
              child: DisabledMask(
                status: !accessControl.enable,
                child: _buildContent(
                  packages: viewPackages,
                  filtered: packages.isNotEmpty,
                  valueList: valueList,
                ),
              ),
            ),
          ],
        ),
        floatingActionButton: _buildSelectedAllButton(
          isSelectedAll: valueList.length == viewPackageNameList.length,
          allValueList: viewPackageNameList,
        ),
      ),
    );
  }
}

class _SelectedPill extends StatelessWidget {
  final String label;

  const _SelectedPill({required this.label});

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = Color.alphaBlend(
      surge.primary.withValues(alpha: isDark ? 0.22 : 0.12),
      surge.card,
    );
    final borderColor = surge.primary.withValues(alpha: isDark ? 0.34 : 0.22);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(surge.radii.button),
        border: Border.all(color: borderColor, width: surge.spacing.hairline),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: context.typography.badgeLabel.copyWith(color: surge.primary),
      ),
    );
  }
}

class ApplicationsEmpty extends StatelessWidget {
  const ApplicationsEmpty({
    super.key,
    required this.filtered,
    this.renewed = useR54,
  });

  final bool filtered;
  final bool renewed;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return NullStatus(
      renewed: renewed,
      compact: true,
      emptyIcon: renewed && filtered ? SurgeIcons.search : SurgeIcons.apps,
      label: !renewed
          ? context.appLocalizations.noData
          : filtered
          ? (zh ? '没有匹配的应用' : 'No matching apps')
          : (zh ? '暂无应用' : 'No apps available'),
    );
  }
}

/// The same grouped app list surface is used by access control and smart pause.
class PackageSelectionList extends StatelessWidget {
  final bool filtered;
  const PackageSelectionList({
    this.filtered = false,
    super.key,
    required this.controller,
    required this.packages,
    required this.selected,
    required this.onChanged,
  });

  final ScrollController controller;
  final List<Package> packages;
  final List<String> selected;
  final void Function(String packageName, bool? checked) onChanged;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    if (packages.isEmpty) {
      return ApplicationsEmpty(filtered: filtered);
    }
    return CommonScrollBar(
      controller: controller,
      child: ListView.separated(
        controller: controller,
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: packages.length,
        separatorBuilder: (_, _) => ColoredBox(
          color: surge.card,
          child: Divider(height: 0, color: surge.separator),
        ),
        itemBuilder: (_, index) {
          final package = packages[index];
          return ClipRRect(
            borderRadius: BorderRadius.vertical(
              top: index == 0 ? Radius.circular(surge.radii.list) : Radius.zero,
              bottom: index == packages.length - 1
                  ? Radius.circular(surge.radii.list)
                  : Radius.zero,
            ),
            child: ColoredBox(
              color: surge.card,
              child: PackageListItem(
                key: Key(package.packageName),
                package: package,
                value: selected.contains(package.packageName),
                onChanged: (checked) => onChanged(package.packageName, checked),
              ),
            ),
          );
        },
      ),
    );
  }
}

class PackageListItem extends StatelessWidget {
  final Package package;
  final bool value;
  final void Function(bool?) onChanged;

  const PackageListItem({
    super.key,
    required this.package,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListItem.checkbox(
      leading: SizedBox(
        width: 48,
        height: 48,
        child: FutureBuilder<ImageProvider?>(
          future: app?.getPackageIcon(package.packageName),
          builder: (_, snapshot) {
            if (!snapshot.hasData && snapshot.data == null) {
              return Container();
            } else {
              return Image(
                image: snapshot.data!,
                gaplessPlayback: true,
                width: 48,
                height: 48,
              );
            }
          },
        ),
      ),
      title: Text(package.label, maxLines: 1),
      subtitle: Text(package.packageName, maxLines: 1),
      delegate: CheckboxDelegate(value: value, onChanged: onChanged),
    );
  }
}

class AccessControlPanel extends ConsumerStatefulWidget {
  const AccessControlPanel({super.key});

  @override
  ConsumerState createState() => _AccessControlPanelState();
}

class _AccessControlPanelState extends ConsumerState<AccessControlPanel> {
  IconData _getIconWithAccessControlMode(AccessControlMode mode) {
    return switch (mode) {
      AccessControlMode.acceptSelected => SurgeIcons.selector,
      AccessControlMode.rejectSelected => SurgeIcons.block,
    };
  }

  String _getTextWithAccessControlMode(AccessControlMode mode) {
    return _accessModeLabel(context, mode == AccessControlMode.acceptSelected);
  }

  String _getTextWithAccessSortType(AccessSortType type) {
    final appLocalizations = context.appLocalizations;
    return switch (type) {
      AccessSortType.none => appLocalizations.defaultText,
      AccessSortType.name => appLocalizations.name,
      AccessSortType.time => appLocalizations.time,
    };
  }

  IconData _getIconWithProxiesSortType(AccessSortType type) {
    return switch (type) {
      AccessSortType.none => SurgeIcons.sort,
      AccessSortType.name => SurgeIcons.sortAlphabetically,
      AccessSortType.time => SurgeIcons.timeline,
    };
  }

  List<Widget> _buildModeSetting() {
    final appLocalizations = context.appLocalizations;
    return [
      Consumer(
        builder: (_, ref, _) {
          final accessControlMode = ref.watch(
            accessControlStateProvider.select((state) => state.mode),
          );
          return SurgeSettingSection(
            title: appLocalizations.mode,
            children: [
              for (
                var index = 0;
                index < AccessControlMode.values.length;
                index++
              )
                SurgeSettingOption(
                  leading: SlIcon(
                    _getIconWithAccessControlMode(
                      AccessControlMode.values[index],
                    ),
                  ),
                  title: _getTextWithAccessControlMode(
                    AccessControlMode.values[index],
                  ),
                  selected:
                      accessControlMode == AccessControlMode.values[index],
                  showDivider: false,
                  dense: true,
                  onTap: () {
                    ref
                        .read(accessControlStateProvider.notifier)
                        .update(
                          (state) => state.copyWith(
                            mode: AccessControlMode.values[index],
                          ),
                        );
                  },
                ),
            ],
          );
        },
      ),
    ];
  }

  List<Widget> _buildSortSetting() {
    final appLocalizations = context.appLocalizations;
    return [
      Consumer(
        builder: (_, ref, _) {
          final accessSortType = ref.watch(
            accessControlStateProvider.select((state) => state.sort),
          );
          return SurgeSettingSection(
            title: appLocalizations.sort,
            children: [
              for (var index = 0; index < AccessSortType.values.length; index++)
                SurgeSettingOption(
                  leading: SlIcon(
                    _getIconWithProxiesSortType(AccessSortType.values[index]),
                  ),
                  title: _getTextWithAccessSortType(
                    AccessSortType.values[index],
                  ),
                  selected: accessSortType == AccessSortType.values[index],
                  showDivider: false,
                  dense: true,
                  onTap: () {
                    ref
                        .read(accessControlStateProvider.notifier)
                        .update(
                          (state) => state.copyWith(
                            sort: AccessSortType.values[index],
                          ),
                        );
                  },
                ),
            ],
          );
        },
      ),
    ];
  }

  List<Widget> _buildSourceSetting() {
    final appLocalizations = context.appLocalizations;
    return [
      Consumer(
        builder: (_, ref, _) {
          final vm2 = ref.watch(
            accessControlStateProvider.select(
              (state) =>
                  VM2(state.isFilterSystemApp, state.isFilterNonInternetApp),
            ),
          );
          return SurgeSettingSection(
            title: appLocalizations.source,
            children: [
              SurgeSettingOption(
                leading: const SlIcon(SurgeIcons.apps),
                title: appLocalizations.systemApp,
                selected: vm2.a == false,
                showDivider: false,
                dense: true,
                onTap: () {
                  ref
                      .read(accessControlStateProvider.notifier)
                      .update(
                        (state) => state.copyWith(isFilterSystemApp: !vm2.a),
                      );
                },
              ),
              SurgeSettingOption(
                leading: const SlIcon(SurgeIcons.wifiDisabled),
                title: settingsText(context, '无联网权限的应用', 'Apps without internet permission'),
                selected: vm2.b == false,
                showDivider: false,
                dense: true,
                onTap: () {
                  ref
                      .read(accessControlStateProvider.notifier)
                      .update(
                        (state) =>
                            state.copyWith(isFilterNonInternetApp: !vm2.b),
                      );
                },
              ),
            ],
          );
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ..._buildModeSetting(),
            ..._buildSortSetting(),
            ..._buildSourceSetting(),
          ],
        ),
      ),
    );
  }
}

class AccessScopeHeader extends StatelessWidget {
  const AccessScopeHeader({
    super.key,
    required this.enabled,
    required this.mode,
    required this.count,
    required this.hidden,
    required this.onToggle,
    required this.onFilter,
  });
  final bool enabled;
  final AccessControlMode mode;
  final int count;
  final int hidden;
  final VoidCallback onToggle;
  final VoidCallback onFilter;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final strings = context.appLocalizations;
    final accept = mode == AccessControlMode.acceptSelected;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final secondary = context.typography.supporting.copyWith(
      color: surge.textSecondary,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: SurgeListSurface(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OverflowBar(
                      alignment: MainAxisAlignment.start,
                      spacing: 10,
                      children: [
                        Text(
                          _accessModeLabel(context, accept),
                          style: context.typography.toolTileTitle.copyWith(
                            color: surge.textPrimary,
                          ),
                        ),
                        Text('${strings.selected} $count', style: secondary),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: strings.accessControlSettings,
                    onPressed: onFilter,
                    icon: SlIcon(
                      SurgeIcons.tune,
                      size: 21,
                      color: surge.textPrimary,
                    ),
                  ),
                  Semantics(
                    label: settingsText(context, '应用范围', 'App scope'),
                    child: SurgeSwitch(
                      value: enabled,
                      onChanged: (_) => onToggle(),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
              Text(
                _accessModeNote(context, accept),
                style: secondary,
              ),
              if (hidden > 0)
                Text(
                  zh
                      ? '另有 $hidden 个已选应用未显示'
                      : '$hidden hidden selections retained',
                  style: secondary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class AccessPackageList extends StatelessWidget {
  const AccessPackageList({
    super.key,
    required this.controller,
    required this.packages,
    required this.selected,
    required this.onToggle,
  });
  final ScrollController controller;
  final List<Package> packages;
  final List<String> selected;
  final ValueChanged<String> onToggle;
  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final selection = selected.toSet();
    return CommonScrollBar(
      controller: controller,
      child: ListView.builder(
        controller: controller,
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          88 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: packages.length,
        itemBuilder: (_, index) {
          final package = packages[index];
          final checked = selection.contains(package.packageName);
          return AdvancedListRow(
            key: ValueKey(package.packageName),
            index: index,
            count: packages.length,
            indent: 62,
            child: Semantics(
              checked: checked,
              child: SurgePressable(
                onTap: () => onToggle(package.packageName),
                scaleFeedback: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      _PackageIcon(
                        key: ValueKey(package.packageName),
                        name: package.packageName,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              package.label,
                              style: context.typography.toolTileTitle.copyWith(
                                color: surge.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              package.packageName,
                              style: context.typography.techLabel.copyWith(
                                color: surge.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      SurgeSelectIndicator(
                        selected: checked,
                        size: 22,
                        iconSize: 14,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PackageIcon extends StatefulWidget {
  const _PackageIcon({super.key, required this.name});
  final String name;
  @override
  State<_PackageIcon> createState() => _PackageIconState();
}

class _PackageIconState extends State<_PackageIcon> {
  late final _icon = app?.getPackageIcon(widget.name);
  @override
  Widget build(BuildContext context) {
    final fallback = SlIcon(
      SurgeIcons.apps,
      color: SurgeTheme.of(context).textSecondary,
    );
    return SizedBox.square(
      dimension: 36,
      child: FutureBuilder<ImageProvider?>(
        future: _icon,
        builder: (_, snapshot) => snapshot.data == null
            ? fallback
            : Image(image: snapshot.data!, errorBuilder: (_, _, _) => fallback),
      ),
    );
  }
}
