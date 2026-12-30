import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/settings_apply.dart';
import 'package:fl_clash/services/resources/resource_update_binding.dart';
import 'package:fl_clash/state.dart';

import 'package:fl_clash/widgets/sheet_glass_controls.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' hide context;

enum ResourceAutoUpdateMode {
  off,
  daily,
  everyThreeDays,
  everySevenDays;

  String title(BuildContext context) {
    return switch (this) {
      ResourceAutoUpdateMode.off => context.appLocalizations.resourceUpdateOff,
      ResourceAutoUpdateMode.daily =>
        context.appLocalizations.resourceUpdateDaily,
      ResourceAutoUpdateMode.everyThreeDays =>
        context.appLocalizations.resourceUpdateEveryThreeDays,
      ResourceAutoUpdateMode.everySevenDays =>
        context.appLocalizations.resourceUpdateEverySevenDays,
    };
  }

  static ResourceAutoUpdateMode fromName(String? name) {
    return ResourceAutoUpdateMode.values.firstWhere(
      (item) => item.name == name,
      orElse: () => ResourceAutoUpdateMode.everySevenDays,
    );
  }
}

@immutable
class GeoItem {
  const GeoItem({
    required this.label,
    required this.key,
    required this.fileName,
    required this.icon,
  });

  final String label;
  final String key;
  final String fileName;
  final IconData icon;
}

const _geoItems = <GeoItem>[
  GeoItem(
    label: 'GEOIP',
    fileName: GEOIP,
    key: 'geoip',
    icon: SurgeIcons.network,
  ),
  GeoItem(
    label: 'GEOSITE',
    fileName: GEOSITE,
    key: 'geosite',
    icon: SurgeIcons.explore,
  ),
  GeoItem(label: 'MMDB', fileName: MMDB, key: 'mmdb', icon: SurgeIcons.map),
  GeoItem(label: 'ASN', fileName: ASN, key: 'asn', icon: SurgeIcons.hub),
];

class ResourcesView extends ConsumerStatefulWidget {
  const ResourcesView({super.key, this.updates});

  final ResourceUpdateBinding? updates;

  @override
  ConsumerState<ResourcesView> createState() => _ResourcesViewState();
}

typedef _FileStamp = ({DateTime modified, int size});

class _ResourcesViewState extends ConsumerState<ResourcesView> {
  ResourceUpdateBinding get _updates => widget.updates ?? resourceUpdates;
  ValueListenable<Set<String>> get _updatingItems => _updates.updating;
  ResourceAutoUpdateMode get _autoUpdateMode =>
      ResourceAutoUpdateMode.fromName(_updates.mode.value);
  String? _homeDirPath;
  var _fileRefreshToken = 0;

  @override
  void initState() {
    super.initState();
    unawaited(
      appPath.homeDirPath.then((path) {
        if (mounted) _homeDirPath = path;
      }),
    );
  }

  Future<void> _setAutoUpdateMode(ResourceAutoUpdateMode mode) async {
    final title = context.appLocalizations.resources;
    await globalState.safeRun<void>(
      () => _updates.setMode(mode.name),
      title: title,
      silence: false,
    );
  }

  Future<void> _handleUpdateItem(GeoItem item) => _manualUpdate(item.key);

  Future<void> _handleUpdateAll() => _manualUpdate();

  Map<String, _FileStamp?>? _snapshotGeoFilesSync(List<GeoItem> items) {
    final homePath = _homeDirPath ?? appPath.homeDirPathSync;
    if (homePath == null) return null;
    _homeDirPath = homePath;
    return _readGeoFileStamps(homePath, items);
  }

  Future<Map<String, _FileStamp?>> _snapshotGeoFilesAsync(
    List<GeoItem> items,
  ) async {
    final homePath = _homeDirPath ?? await appPath.homeDirPath;
    _homeDirPath = homePath;
    return _readGeoFileStamps(homePath, items);
  }

  Map<String, _FileStamp?> _readGeoFileStamps(
    String homePath,
    List<GeoItem> items,
  ) {
    final result = <String, _FileStamp?>{};
    for (final item in items) {
      final stat = File(join(homePath, item.fileName)).statSync();
      result[item.key] = stat.type == FileSystemEntityType.notFound
          ? null
          : (modified: stat.modified, size: stat.size);
    }
    return result;
  }

  bool _didAnyGeoFileChange(
    Map<String, _FileStamp?>? before,
    Map<String, _FileStamp?> after,
  ) {
    if (before == null) return true;
    for (final entry in after.entries) {
      if (before[entry.key] != entry.value) return true;
    }
    return false;
  }

  Future<void> _manualUpdate([String? key]) async {
    final title = context.appLocalizations.resources;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final targets = key == null
        ? _geoItems
        : _geoItems.where((item) => item.key == key).toList(growable: false);
    final before =
        _snapshotGeoFilesSync(targets) ?? await _snapshotGeoFilesAsync(targets);
    if (!mounted) return;
    var succeeded = false;
    await globalState.safeRun<void>(
      () async {
        await _updates.manual(() => mounted, key: key);
        succeeded = true;
      },
      title: title,
      silence: false,
    );
    if (!mounted || !succeeded) return;
    setState(() {
      _fileRefreshToken++;
    });
    final after =
        _snapshotGeoFilesSync(targets) ?? await _snapshotGeoFilesAsync(targets);
    if (!mounted) return;
    final changed = _didAnyGeoFileChange(before, after);
    final label = key == null
        ? (zh ? '资源数据' : 'Geo data')
        : targets.first.label;
    final message = changed
        ? (zh ? '$label 已更新' : '$label updated')
        : (zh ? '$label 已是最新' : '$label is already up to date');
    context.showNotifier(message);
  }

  void _showAutoUpdateSheet() {
    showSheet(
      context: context,
      props: const SheetProps(isScrollControlled: true, materialPreview: true),
      builder: (_) {
        return AdaptiveSheetScaffold(
          title: context.appLocalizations.resourceAutoUpdate,
          materialPreview: true,
          appBarActions: const [],
          body: ResourceSchedulePicker(
            value: _autoUpdateMode,
            onChanged: _setAutoUpdateMode,
            readMode: () => _autoUpdateMode,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return CommonScaffold(
      backgroundColor: surge.background,
      appBar: AppBar(
        backgroundColor: surge.background,
        centerTitle: false,
        titleSpacing: 4,
        leading: SlAppBarIconButton(
          icon: SurgeIcons.back,
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Text(
          context.appLocalizations.resources,
          style: context.typography.appBarTitle,
        ),
        actions: [
          ValueListenableBuilder<Set<String>>(
            valueListenable: _updatingItems,
            builder: (_, updatingItems, _) => ResourceToolbar(
              syncEnabled: updatingItems.isEmpty,
              onSync: _handleUpdateAll,
              onSchedule: _showAutoUpdateSheet,
            ),
          ),
        ],
      ),
      body: ValueListenableBuilder<Set<String>>(
        valueListenable: _updatingItems,
        builder: (_, updatingItems, _) {
          final anyUpdating = updatingItems.isNotEmpty;
          return ListView(
            padding: EdgeInsets.only(
              top: 4,
              bottom: SurgeBottomNavLayout.mainPageBottomPadding(context),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 5, 16, 8),
                child: ValueListenableBuilder<String>(
                  valueListenable: _updates.mode,
                  builder: (context, modeName, _) {
                    final mode = ResourceAutoUpdateMode.fromName(modeName);
                    return SurgeListSurface(
                      child: InkWell(
                        onTap: _showAutoUpdateSheet,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 51),
                          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                          child: Row(
                            spacing: 8,
                            children: [
                              Expanded(
                                child: Text(
                                  context.appLocalizations.autoUpdate,
                                  style: context.typography.rowTitle.copyWith(
                                    color: surge.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                mode.title(context),
                                style: context.typography.supporting.copyWith(
                                  color: surge.textSecondary,
                                ),
                              ),
                              SlIcon(
                                SurgeIcons.chevronRight,
                                size: 18,
                                color: surge.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 5,
                ),
                child: _ResourceListSurface(
                  child: Column(
                    children: [
                      for (var index = 0; index < _geoItems.length; index++)
                        _ResourceItemCard(
                          item: _geoItems[index],
                          updating: updatingItems.contains(
                            _geoItems[index].key,
                          ),
                          syncEnabled: !anyUpdating,
                          showDivider: index != _geoItems.length - 1,
                          refreshToken: _fileRefreshToken,
                          onUpdate: () => _handleUpdateItem(_geoItems[index]),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ResourceListSurface extends StatelessWidget {
  const _ResourceListSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SurgeListSurface(child: child);
  }
}

class _ResourceItemCard extends ConsumerWidget {
  const _ResourceItemCard({
    required this.item,
    required this.updating,
    required this.syncEnabled,
    required this.showDivider,
    required this.refreshToken,
    required this.onUpdate,
  });

  final GeoItem item;
  final bool updating;
  final bool syncEnabled;
  final bool showDivider;
  final int refreshToken;
  final VoidCallback onUpdate;

  Future<void> _updateUrl(
    BuildContext context,
    WidgetRef ref,
    String url, {
    required String patchUrl,
    String? sourceUrl,
  }) async {
    final invalidUrlMessage =
        context.appLocalizations.profileUrlInvalidValidationDesc;
    final defaultMap = defaultGeoXUrl.toJson();
    final appDefaultUrl = (defaultMap[item.key] as String?)?.trim() ?? '';
    final resetValue =
        sourceUrl ?? (appDefaultUrl.isEmpty ? null : appDefaultUrl);
    final newUrl = await globalState.showCommonDialog<String>(
      child: UpdateGeoUrlFormDialog(
        title: item.label,
        url: url,
        defaultValue: resetValue,
      ),
    );
    final trimmedUrl = newUrl?.trim();
    final isResettingOverride =
        resetValue != null &&
        trimmedUrl == resetValue &&
        patchUrl != appDefaultUrl;
    if (trimmedUrl != null && (trimmedUrl != url || isResettingOverride)) {
      try {
        if (!trimmedUrl.isUrl) {
          throw invalidUrlMessage;
        }
        final storedUrl =
            (resetValue != null &&
                    trimmedUrl == resetValue &&
                    appDefaultUrl.isNotEmpty)
                ? appDefaultUrl
                : trimmedUrl;
        ref.read(patchClashConfigProvider.notifier).update((state) {
          final map = state.geoXUrl.toJson();
          map[item.key] = storedUrl;
          return state.copyWith(geoXUrl: GeoXUrl.fromJson(map));
        });
      } catch (e) {
        globalState.showMessage(
          title: item.label,
          message: TextSpan(text: e.toString()),
        );
      }
    }
  }

  Future<FileInfo> _getGeoFileLastModified(String fileName) async {
    final homePath = await appPath.homeDirPath;
    final file = File(join(homePath, fileName));
    final lastModified = await file.lastModified();
    final size = await file.length();
    return FileInfo(size: size, lastModified: lastModified);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patchGeoXUrl = ref.watch(
      patchClashConfigProvider.select((state) => state.geoXUrl),
    );
    final effectiveAsync = ref.watch(effectiveConfigProvider);
    final effectiveConfig = effectiveAsync.isLoading
        ? null
        : effectiveAsync.asData?.value;
    final url = resolveEffectiveGeoXUrl(
      key: item.key,
      patchGeoXUrl: patchGeoXUrl,
      effectiveConfig: effectiveConfig,
    );
    if (url.isEmpty) return const SizedBox();
    final patchUrl = (patchGeoXUrl.toJson()[item.key] as String?)?.trim() ?? '';
    final sourceUrl = readEffectiveSourceGeoUrl(effectiveConfig, item.key);
    return FutureBuilder<FileInfo>(
      key: ValueKey(refreshToken),
      future: _getGeoFileLastModified(item.fileName),
      builder: (_, snapshot) => ResourceDataRow(
        label: item.label,
        description:
            snapshot.data?.getDesc(context) ??
            (snapshot.hasError
                ? context.appLocalizations.noData
                : context.appLocalizations.reading),
        updating: updating,
        showDivider: showDivider,
        onEdit: () => _updateUrl(
          context,
          ref,
          url,
          patchUrl: patchUrl,
          sourceUrl: sourceUrl,
        ),
        onUpdate: syncEnabled ? onUpdate : null,
      ),
    );
  }
}

class UpdateGeoUrlFormDialog extends StatefulWidget {
  final String title;
  final String url;
  final String? defaultValue;

  const UpdateGeoUrlFormDialog({
    super.key,
    required this.title,
    required this.url,
    this.defaultValue,
  });

  @override
  State<UpdateGeoUrlFormDialog> createState() => _UpdateGeoUrlFormDialogState();
}

class _UpdateGeoUrlFormDialogState extends State<UpdateGeoUrlFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.url);
  }

  Future<void> _handleUpdate() async {
    if (_formKey.currentState?.validate() != true) return;
    Navigator.of(context).pop<String>(_urlController.text.trim());
  }

  void _handleReset() {
    final defaultValue = widget.defaultValue;
    if (defaultValue == null) return;
    _urlController.text = defaultValue;
    _urlController.selection = TextSelection.collapsed(
      offset: defaultValue.length,
    );
    _formKey.currentState?.validate();
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return CommonDialog(
      title: widget.title,
      titleAction: widget.defaultValue != null
          ? SlAppBarIconButton(
              icon: SurgeIcons.undo,
              tooltip: appLocalizations.reset,
              onPressed: _handleReset,
            )
          : null,
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            SurgeField(
              label: appLocalizations.url,
              child: TextFormField(
                maxLines: 5,
                minLines: 1,
                keyboardType: TextInputType.url,
                controller: _urlController,
                decoration: surgeInputDecoration(
                  context,
                  hintText: appLocalizations.url,
                ).copyWith(errorMaxLines: 2),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) {
                    return appLocalizations.emptyTip(appLocalizations.url);
                  }
                  if (!text.isUrl) {
                    return appLocalizations.profileUrlInvalidValidationDesc;
                  }
                  return null;
                },
              ),
            ),
            SurgeDialogActionRow(
              cancelLabel: appLocalizations.cancel,
              submitLabel: appLocalizations.submit,
              onCancel: () {
                Navigator.of(context).pop();
              },
              onSubmit: _handleUpdate,
            ),
          ],
        ),
      ),
    );
  }
}

class ResourceDataRow extends StatelessWidget {
  const ResourceDataRow({
    super.key,
    required this.label,
    required this.description,
    required this.updating,
    required this.showDivider,
    required this.onEdit,
    required this.onUpdate,
  });
  final String label;
  final String description;
  final bool updating;
  final bool showDivider;
  final VoidCallback onEdit;
  final VoidCallback? onUpdate;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: context.typography.toolTileTitle.copyWith(
                        color: surge.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: context.typography.supporting.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    left: 2,
                    right: 2,
                    height: 38,
                    child: DecoratedBox(
                      decoration: managementSurfaceDecoration(context),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SoftOsDockButton(
                        tooltip: context.appLocalizations.edit,
                        icon: SurgeIcons.edit,
                        onTap: onEdit,
                        iconSize: 18,
                      ),
                      const SoftOsDockDivider(height: 16),
                      SoftOsDockButton(
                        tooltip: context.appLocalizations.sync,
                        icon: SurgeIcons.sync,
                        loading: updating,
                        foregroundAlpha: onUpdate == null && !updating
                            ? 0.35
                            : null,
                        onTap: onUpdate,
                        iconSize: 18,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        if (showDivider)
          Divider(
            indent: 16,
            height: 0,
            thickness: surge.spacing.hairline,
            color: surge.separator.withValues(alpha: .6),
          ),
      ],
    );
  }
}

class ResourceToolbar extends StatelessWidget {
  const ResourceToolbar({
    super.key,
    required this.onSync,
    required this.onSchedule,
    this.syncEnabled = true,
  });
  final VoidCallback onSync;
  final VoidCallback onSchedule;
  final bool syncEnabled;

  @override
  Widget build(BuildContext context) => SurgeManagementToolbar(
    label: context.appLocalizations.resourceAutoUpdate,
    onManage: onSchedule,
    leading: (ink) => ManagementButton(
      tooltip: context.appLocalizations.sync,
      enabled: syncEnabled,
      icon: CustomPaint(
        size: const Size.square(20),
        painter: ManagementSync(
          syncEnabled ? ink : ink.withValues(alpha: .35),
        ),
      ),
      onTap: onSync,
    ),
  );
}

class ResourceSchedulePicker extends StatefulWidget {
  const ResourceSchedulePicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.readMode,
  });
  final ResourceAutoUpdateMode value;
  final FutureOr<void> Function(ResourceAutoUpdateMode) onChanged;
  final ResourceAutoUpdateMode Function()? readMode;
  @override
  State<ResourceSchedulePicker> createState() => _ResourceSchedulePickerState();
}

class _ResourceSchedulePickerState extends State<ResourceSchedulePicker> {
  late var _value = widget.value;
  var _selection = 0;

  Future<void> _select(ResourceAutoUpdateMode mode) async {
    final selection = ++_selection;
    setState(() => _value = mode);
    await widget.onChanged(mode);
    if (!mounted || selection != _selection) return;
    final saved = widget.readMode?.call() ?? mode;
    if (_value != saved) setState(() => _value = saved);
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final radius = BorderRadius.circular(20);
    final selectedSurface =
        sheetGlassDecoration(
          context,
          radius: radius,
          borderWidth: surge.spacing.hairline,
          accent: surge.primary,
        ) ??
        BoxDecoration(color: surge.card, borderRadius: radius);
    Widget option(ResourceAutoUpdateMode mode) {
      final selected = mode == _value;
      final style = selected
          ? context.typography.selectedModeTabLabel
          : context.typography.modeTabLabel;
      return Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: SurgePressable(
          scaleFeedback: false,
          borderRadius: radius,
          onTap: () => _select(mode),
          child: Container(
            alignment: Alignment.center,
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            decoration: selected ? selectedSurface : null,
            child: Text(
              mode.title(context),
              textAlign: TextAlign.center,
              style: style.copyWith(
                color: surge.textPrimary.withValues(alpha: selected ? 1 : .76),
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
      child: DecoratedBox(
        decoration: managementSurfaceDecoration(
          context,
        ).copyWith(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: LayoutBuilder(
            builder: (context, bounds) {
              const modes = ResourceAutoUpdateMode.values;
              final width = bounds.maxWidth / modes.length;
              final vertical = modes.any((mode) {
                final painter = TextPainter(
                  text: TextSpan(
                    text: mode.title(context),
                    style: context.typography.selectedModeTabLabel,
                  ),
                  textScaler: MediaQuery.textScalerOf(context),
                  textDirection: Directionality.of(context),
                )..layout();
                final tooWide = painter.width + 12 > width;
                painter.dispose();
                return tooWide;
              });
              return vertical
                  ? Column(children: modes.map(option).toList())
                  : Row(
                      children: [
                        for (final mode in modes) Expanded(child: option(mode)),
                      ],
                    );
            },
          ),
        ),
      ),
    );
  }
}
