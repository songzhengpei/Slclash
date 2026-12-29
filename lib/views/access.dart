import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/services/settings/settings_contract.dart';
import 'dart:async';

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

part 'access_packages.dart';
part 'access_scope.dart';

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

  Future<void> _intelligentSelected() async {
    final packageNames = ref
        .read(packagesProvider)
        .map((item) => item.packageName)
        .toList();
    if (packageNames.isEmpty) {
      return;
    }
    final selectedPackageNames =
        (await globalState.loadingRun<List<String>>(() async {
          return await app?.getChinaPackageNames() ?? [];
        }, tag: LoadingTag.access))?.toSet() ??
        {};
    if (!mounted || selectedPackageNames.isEmpty) {
      return;
    }
    final known = packageNames.toSet();
    final acceptList = packageNames
        .where((item) => !selectedPackageNames.contains(item))
        .toList();
    final rejectList = packageNames
        .where((item) => selectedPackageNames.contains(item))
        .toList();
    ref.read(accessControlStateProvider.notifier).update((state) {
      final hiddenAccept = state.acceptList.where((p) => !known.contains(p));
      final hiddenReject = state.rejectList.where((p) => !known.contains(p));
      return state.copyWith(
        acceptList: {...acceptList, ...hiddenAccept}.toList(),
        rejectList: {...rejectList, ...hiddenReject}.toList(),
      );
    });
  }

  Future<void> _handleToSetting() async {
    await showSheet<int>(
      context: context,
      props: const SheetProps(isScrollControlled: true, materialPreview: true),
      builder: (context) {
        final appLocalizations = context.appLocalizations;
        return AdaptiveSheetScaffold(
          materialPreview: true,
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

  Future<void> _handleBack() async {
    final appLocalizations = context.appLocalizations;
    final res = await globalState.showMessage(
      title: appLocalizations.tip,
      message: TextSpan(text: appLocalizations.saveChanges),
    );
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

  static final _packageNamePattern = RegExp(
    r'^[a-zA-Z0-9_]+(\.[a-zA-Z0-9_]+)+$',
  );

  List<String> _parsePackageNames(String text) {
    return text
        .split(RegExp(r'[\r\n]+'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && _packageNamePattern.hasMatch(line))
        .toSet()
        .toList();
  }

  Future<void> _exportToClipboard() async {
    final exported = await globalState.safeRun<bool>(() async {
      final currentList = ref.read(
        accessControlStateProvider.select((state) => state.currentList),
      );
      await Clipboard.setData(ClipboardData(text: currentList.join('\n')));
      return true;
    });
    if (exported == true && mounted) {
      context.showNotifier(context.appLocalizations.copySuccess);
    }
  }

  Future<void> _importFormClipboard() async {
    await globalState.safeRun(() async {
      final data = await Clipboard.getData('text/plain');
      final text = data?.text;
      if (!mounted || text == null) return;
      final list = _parsePackageNames(text);
      if (list.isEmpty) return;
      ref
          .read(accessControlStateProvider.notifier)
          .update((state) => state.copyWithNewList(list));
    });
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
        label: appLocalizations.clipboardExport,
        onPressed: _exportToClipboard,
      ),
      PopupMenuItemData(
        icon: SurgeIcons.paste,
        label: appLocalizations.clipboardImport,
        onPressed: _importFormClipboard,
      ),
    ];
    return SlAppBarOverflowAction(
      tooltip: appLocalizations.more,
      popup: CommonPopupMenu(items: actions),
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
        if (packages.isNotEmpty) {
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

  void _onSearch(String value) {
    ref.read(queryProvider(QueryTag.access).notifier).value = value;
    _pinedList = null;
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = ref.watch(loadingProvider(LoadingTag.access));
    final query = ref.watch(queryProvider(QueryTag.access));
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
    final normalizedQuery = query.trim().toLowerCase();
    final viewPackages = packages
        .getViewList(
          pinedList: _pinedList ?? [],
          sortType: accessControl.sort,
          isFilterNonInternetApp: accessControl.isFilterNonInternetApp,
          isFilterSystemApp: accessControl.isFilterSystemApp,
        )
        .where(
          (package) =>
              normalizedQuery.isEmpty ||
              package.label.toLowerCase().contains(normalizedQuery) ||
              package.packageName.toLowerCase().contains(normalizedQuery),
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
        searchState: _search,
        title: Localizations.localeOf(context).languageCode == 'zh'
            ? '分应用代理'
            : 'Per-app proxy',
        appBarActions: [
          _buildAction(enable: accessControl.enable, hasChanges: hasChanges),
        ],
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
            ),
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
        floatingActionButton: accessControl.enable
            ? _buildSelectedAllButton(
                isSelectedAll: valueList.length == viewPackageNameList.length,
                allValueList: viewPackageNameList,
              )
            : null,
      ),
    );
  }
}
