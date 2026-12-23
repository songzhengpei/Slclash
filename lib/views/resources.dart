import 'dart:async';
import 'dart:io';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/services/resources/resource_update_binding.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/activity.dart';
import 'package:fl_clash/widgets/sheet_glass_controls.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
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
  const ResourcesView({super.key});

  @override
  ConsumerState<ResourcesView> createState() => _ResourcesViewState();
}

class _ResourcesViewState extends ConsumerState<ResourcesView> {
  final _updatingItems = resourceUpdates.updating;
  ResourceAutoUpdateMode get _autoUpdateMode =>
      ResourceAutoUpdateMode.fromName(resourceUpdates.mode.value);

  Future<void> _setAutoUpdateMode(ResourceAutoUpdateMode mode) async {
    await globalState.safeRun<void>(
      () => resourceUpdates.setMode(mode.name),
      silence: false,
    );
  }

  Future<void> _handleUpdateItem(GeoItem item) => _manualUpdate(item.key);

  Future<void> _handleUpdateAll() => _manualUpdate();

  Future<void> _manualUpdate([String? key]) async {
    await globalState.safeRun<void>(
      () => resourceUpdates.manual(() => mounted, key: key),
      silence: false,
    );
  }

  void _showAutoUpdateSheet() {
    showSheet(
      context: context,
      props: const SheetProps(
        isScrollControlled: true,
        materialPreview: useR45,
      ),
      builder: (_) {
        return AdaptiveSheetScaffold(
          title: context.appLocalizations.resourceAutoUpdate,
          materialPreview: useR45,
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
          ResourceToolbar(
            onSync: _handleUpdateAll,
            onSchedule: _showAutoUpdateSheet,
          ),
        ],
      ),
      body: ValueListenableBuilder(
        valueListenable: _updatingItems,
        builder: (_, updatingItems, _) {
          return ListView(
            padding: EdgeInsets.only(
              top: 4,
              bottom: SurgeBottomNavLayout.mainPageBottomPadding(context),
            ),
            children: [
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
                          showDivider: index != _geoItems.length - 1,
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
    required this.showDivider,
    required this.onUpdate,
  });

  final GeoItem item;
  final bool updating;
  final bool showDivider;
  final VoidCallback onUpdate;

  Future<void> _updateUrl(
    BuildContext context,
    WidgetRef ref,
    String url,
  ) async {
    final defaultMap = defaultGeoXUrl.toJson();
    final newUrl = await globalState.showCommonDialog<String>(
      child: UpdateGeoUrlFormDialog(
        title: item.label,
        url: url,
        defaultValue: defaultMap[item.key],
      ),
    );
    if (newUrl != null && newUrl != url) {
      try {
        if (!newUrl.isUrl) throw 'Invalid url';
        ref.read(patchClashConfigProvider.notifier).update((state) {
          final map = state.geoXUrl.toJson();
          map[item.key] = newUrl;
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
    final surge = SurgeTheme.of(context);
    final url = ref.watch(
      patchClashConfigProvider.select(
        (state) => state.geoXUrl.toJson()[item.key],
      ),
    );
    if (url == null) return const SizedBox();
    if (useR45) {
      return FutureBuilder<FileInfo>(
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
          onEdit: () => _updateUrl(context, ref, url),
          onUpdate: onUpdate,
        ),
      );
    }

    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: useR49
                      ? null
                      : BoxDecoration(
                          color: surge.textSecondary.withValues(alpha: 0.055),
                          borderRadius: BorderRadius.circular(
                            surge.radii.menuRow,
                          ),
                          border: Border.all(
                            color: surge.separator.withValues(alpha: 0.38),
                            width: surge.spacing.hairline,
                          ),
                        ),
                  child: SlIcon(
                    item.icon,
                    size: useR49 ? 21 : 17,
                    color: surge.textPrimary.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.typography.rowTitle.copyWith(
                                    color: surge.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                FutureBuilder<FileInfo>(
                                  future: _getGeoFileLastModified(
                                    item.fileName,
                                  ),
                                  builder: (_, snapshot) {
                                    final text =
                                        snapshot.data?.getDesc(context) ??
                                        context.appLocalizations.reading;
                                    return Text(
                                      text,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.typography.supporting
                                          .copyWith(color: surge.textSecondary),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          SoftOsControlDock(
                            height: 34,
                            tapHeight: 44,
                            children: [
                              SoftOsDockButton(
                                tooltip: context.appLocalizations.edit,
                                icon: SurgeIcons.edit,
                                onTap: () => _updateUrl(context, ref, url),
                              ),
                              const SoftOsDockDivider(height: 15),
                              SoftOsDockButton(
                                tooltip: context.appLocalizations.sync,
                                icon: SurgeIcons.sync,
                                loading: updating,
                                onTap: onUpdate,
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        url,
                        style: context.typography.supporting.copyWith(
                          color: surge.textSecondary.withValues(alpha: 0.82),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Positioned(
            left: 16,
            right: 16,
            bottom: 0,
            child: Divider(
              height: 0,
              thickness: surge.spacing.hairline,
              color: surge.separator.withValues(alpha: 0.56),
            ),
          ),
      ],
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
  late final TextEditingController _urlController;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.url);
  }

  Future<void> _handleUpdate() async {
    final url = _urlController.value.text;
    if (url.isEmpty) return;
    Navigator.of(context).pop<String>(url);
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 18,
        children: [
          SurgeField(
            label: appLocalizations.url,
            child: TextField(
              maxLines: 5,
              minLines: 1,
              keyboardType: TextInputType.url,
              controller: _urlController,
              decoration: surgeInputDecoration(
                context,
                hintText: appLocalizations.url,
              ),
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
  final VoidCallback onUpdate;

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
  });
  final VoidCallback onSync;
  final VoidCallback onSchedule;

  @override
  Widget build(BuildContext context) => SurgeManagementToolbar(
    label: context.appLocalizations.resourceAutoUpdate,
    onManage: onSchedule,
    leading: (ink) => ManagementButton(
      tooltip: context.appLocalizations.sync,
      icon: CustomPaint(
        size: const Size.square(20),
        painter: ManagementSync(ink),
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
