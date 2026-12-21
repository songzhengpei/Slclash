import 'dart:async';
import 'dart:io';

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart' show settingsText;
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/services/resources/resource_update_binding.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/activity.dart';
import 'package:fl_clash/views/tools_shortcuts.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/widgets/selection_check.dart' show useR53;
import 'package:fl_clash/widgets/sheet_glass_controls.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_management_toolbar.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' hide context;

import 'config/general.dart' show canEditProfileSetting;

String _scheduleTitle(BuildContext context) =>
    settingsText(context, '分流数据更新频率', 'Routing data updates');
String _scheduleHint(BuildContext context) => settingsText(
  context,
  '打开这一页时，自动更新到期的文件。',
  'Files due for an update refresh when you open this page.',
);

typedef _GeoLabel = ({String purpose, String name});
_GeoLabel _resourceName(BuildContext context, String key) => switch (key) {
  'GEOIP' => (
    purpose: settingsText(context, 'IP 归属', 'IP location'),
    name: 'GeoIP',
  ),
  'GEOSITE' => (
    purpose: settingsText(context, '域名分类', 'Domain lists'),
    name: 'GeoSite',
  ),
  'MMDB' => (
    purpose: settingsText(context, 'IP 归属', 'IP location'),
    name: 'MMDB',
  ),
  'ASN' => (purpose: settingsText(context, '网络编号', 'Network ID'), name: 'ASN'),
  _ => (purpose: key, name: ''),
};

enum ResourceAutoUpdateMode {
  off,
  daily,
  everyThreeDays,
  everySevenDays;

  String title(BuildContext context) => switch (this) {
    off => settingsText(context, '手动', 'Manual'),
    daily => settingsText(context, '每天', 'Daily'),
    everyThreeDays => settingsText(context, '每 3 天', 'Every 3 days'),
    everySevenDays => settingsText(context, '每 7 天', 'Every 7 days'),
  };

  String subtitle(BuildContext context) => this == off
      ? settingsText(context, '仅手动更新文件', 'Update files manually')
      : settingsText(
          context,
          '${title(context)} · 打开时检查',
          '${title(context)} · Check on open',
        );

  String statusText(BuildContext context) => title(context);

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

  @override
  void initState() {
    super.initState();
    resourceUpdates.mode.addListener(_modeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      resourceUpdates.checkOnOpen(() => mounted);
    });
  }

  @override
  void dispose() {
    resourceUpdates.mode.removeListener(_modeChanged);
    super.dispose();
  }

  void _modeChanged() => setState(() {});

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
          title: _scheduleTitle(context),
          materialPreview: useR45,
          appBarActions: const [],
          body: useR45
              ? ResourceSchedulePicker(
                  value: _autoUpdateMode,
                  onChanged: _setAutoUpdateMode,
                  readMode: () => _autoUpdateMode,
                )
              : _ResourceAutoUpdateSheet(
                  value: _autoUpdateMode,
                  onChanged: _setAutoUpdateMode,
                ),
        );
      },
    );
  }

  List<SlAppBarAction> _buildActions() {
    if (useR45) return [resourceSyncAction(context, () => _handleUpdateAll())];
    return [
      SlAppBarOverflowAction(
        tooltip: context.appLocalizations.more,
        popup: CommonPopupMenu(
          items: [
            PopupMenuItemData(
              icon: SurgeIcons.sync,
              label: settingsText(context, '全部更新', 'Update all'),
              onPressed: () => _handleUpdateAll(),
            ),
            PopupMenuItemData(
              icon: SurgeIcons.schedule,
              label: _scheduleTitle(context),
              onPressed: _showAutoUpdateSheet,
            ),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return CommonScaffold(
      title: context.appLocalizations.resources,
      backgroundColor: surge.background,
      appBarActions: _buildActions(),
      body: ValueListenableBuilder(
        valueListenable: _updatingItems,
        builder: (_, updatingItems, _) {
          return ListView(
            padding: EdgeInsets.only(
              top: 4,
              bottom: SurgeBottomNavLayout.mainPageBottomPadding(context),
            ),
            children: [
              if (useR45)
                ResourceScheduleRow(
                  description: _autoUpdateMode.subtitle(context),
                  onTap: _showAutoUpdateSheet,
                )
              else
                _ResourceStatusCard(
                  mode: _autoUpdateMode,
                  onTap: _showAutoUpdateSheet,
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

class _ResourceStatusCard extends StatelessWidget {
  const _ResourceStatusCard({required this.mode, required this.onTap});

  final ResourceAutoUpdateMode mode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: SurgeCard(
        shadow: false,
        padding: EdgeInsets.zero,
        child: SurgePressable(
          onTap: onTap,
          semanticLabel:
              context.appLocalizations.openResourceAutoUpdateSettings,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: useR49
                      ? null
                      : BoxDecoration(
                          color: surge.textSecondary.withValues(alpha: 0.055),
                          borderRadius: BorderRadius.circular(
                            surge.radii.button,
                          ),
                        ),
                  child: SlIcon(
                    mode == ResourceAutoUpdateMode.off
                        ? SurgeIcons.pause
                        : SurgeIcons.update,
                    size: useR49 ? 20 : 15,
                    color: surge.textPrimary.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        mode.statusText(context),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.typography.rowTitle.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                      if (mode != ResourceAutoUpdateMode.off) ...[
                        const SizedBox(height: 4),
                        Text(
                          mode.subtitle(context),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.typography.supporting.copyWith(
                            color: surge.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SlIcon(
                  SurgeIcons.chevronRight,
                  size: 22,
                  color: surge.textSecondary.withValues(alpha: 0.7),
                ),
              ],
            ),
          ),
        ),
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
    final scope = ref.read(activeScopeProvider);
    if (!canEditProfileSetting(context, ref, scope)) return;
    final defaultMap = defaultGeoXUrl.toJson();
    final resource = _resourceName(context, item.label);
    final title = '${resource.purpose} · ${resource.name}';
    final newUrl = await globalState.showCommonDialog<String>(
      child: UpdateGeoUrlFormDialog(
        title: title,
        url: url,
        defaultValue: defaultMap[item.key],
      ),
    );
    if (newUrl != null &&
        newUrl != url &&
        context.mounted &&
        canEditProfileSetting(context, ref, scope)) {
      try {
        ref.read(patchClashConfigProvider.notifier).update((state) {
          final map = state.geoXUrl.toJson();
          map[item.key] = newUrl;
          return state.copyWith(geoXUrl: GeoXUrl.fromJson(map));
        });
      } catch (_) {
        globalState.showMessage(
          title: title,
          message: TextSpan(
            text: Localizations.localeOf(context).languageCode == 'zh'
                ? '无法保存资源地址'
                : 'Could not save the resource URL',
          ),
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
      effectivePatchProvider.select(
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
                                tooltip: settingsText(
                                  context,
                                  '修改下载地址',
                                  'Edit download URL',
                                ),
                                icon: SurgeIcons.edit,
                                onTap: () => _updateUrl(context, ref, url),
                              ),
                              const SoftOsDockDivider(height: 15),
                              SoftOsDockButton(
                                tooltip: settingsText(
                                  context,
                                  '更新此文件',
                                  'Update this file',
                                ),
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

class _ResourceAutoUpdateSheet extends StatefulWidget {
  const _ResourceAutoUpdateSheet({
    required this.value,
    required this.onChanged,
  });

  final ResourceAutoUpdateMode value;
  final Future<void> Function(ResourceAutoUpdateMode) onChanged;

  @override
  State<_ResourceAutoUpdateSheet> createState() =>
      _ResourceAutoUpdateSheetState();
}

class _ResourceAutoUpdateSheetState extends State<_ResourceAutoUpdateSheet> {
  late var _value = widget.value;
  var _selection = 0;

  Future<void> _select(ResourceAutoUpdateMode mode) async {
    final selection = ++_selection;
    setState(() => _value = mode);
    await widget.onChanged(mode);
    if (!mounted || selection != _selection) return;
    final saved = ResourceAutoUpdateMode.fromName(resourceUpdates.mode.value);
    if (_value != saved) setState(() => _value = saved);
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        28 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              context.appLocalizations.updateFrequency,
              style: context.typography.rowTitle.copyWith(
                color: surge.textPrimary,
              ),
            ),
          ),
          Text(
            _scheduleHint(context),
            style: context.typography.supporting.copyWith(
              color: surge.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          SurgeCard(
            padding: EdgeInsets.zero,
            borderRadius: 18,
            shadow: true,
            child: Column(
              children: [
                for (final mode in ResourceAutoUpdateMode.values)
                  _ResourceSheetOption(
                    icon: mode == ResourceAutoUpdateMode.off
                        ? SurgeIcons.pause
                        : SurgeIcons.update,
                    title: mode.title(context),
                    subtitle: mode.subtitle(context),
                    selected: mode == _value,
                    onTap: () => _select(mode),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ResourceSheetOption extends StatelessWidget {
  const _ResourceSheetOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final foreground = selected ? surge.textPrimary : surge.textSecondary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: useR49
                    ? null
                    : BoxDecoration(
                        color: selected
                            ? surge.primary.withValues(alpha: 0.1)
                            : surge.textSecondary.withValues(alpha: 0.055),
                        borderRadius: BorderRadius.circular(surge.radii.button),
                        border: Border.all(
                          color: surge.separator.withValues(alpha: 0.38),
                          width: surge.spacing.hairline,
                        ),
                      ),
                child: SlIcon(icon, size: useR49 ? 20 : 15, color: foreground),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.rowTitle.copyWith(
                        color: surge.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.supporting.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SurgeSelectIndicator(
                selected: selected,
                size: 18,
                iconSize: 12,
                showCheck: false,
              ),
            ],
          ),
        ),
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
  late final TextEditingController _urlController;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.url);
  }

  String? _error;

  void _handleUpdate() {
    final url = _urlController.text.trim();
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      setState(
        () => _error = Localizations.localeOf(context).languageCode == 'zh'
            ? '请输入不含账号密码的 HTTP 或 HTTPS 地址'
            : 'Enter an HTTP or HTTPS URL without credentials',
      );
      return;
    }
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
              ).copyWith(errorText: _error, errorMaxLines: 3),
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

class ResourceScheduleRow extends StatelessWidget {
  const ResourceScheduleRow({
    super.key,
    required this.description,
    required this.onTap,
  });
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 11),
      child: SurgeListSurface(
        child: SurgePressable(
          onTap: onTap,
          scaleFeedback: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                CustomPaint(
                  size: const Size.square(24),
                  painter: ToolsShortcutGlyph(
                    PageLabel.resources,
                    surge.textPrimary,
                    ToolsShortcutGlyph.accentOf(context, PageLabel.resources)!,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _scheduleTitle(context),
                        style: context.typography.toolTileTitle.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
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
                SlIcon(
                  SurgeIcons.chevronRight,
                  size: 19,
                  color: surge.textSecondary,
                ),
              ],
            ),
          ),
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
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final resource = _resourceName(context, label);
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
                    Text.rich(
                      TextSpan(
                        text: resource.purpose,
                        children: [
                          if (resource.name.isNotEmpty)
                            TextSpan(
                              text: ' · ${resource.name}',
                              style: context.typography.techLabel.copyWith(
                                color: surge.textSecondary,
                              ),
                            ),
                        ],
                      ),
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
                        tooltip: settingsText(
                          context,
                          '修改下载地址',
                          'Edit download URL',
                        ),
                        icon: SurgeIcons.edit,
                        onTap: onEdit,
                        iconSize: 18,
                      ),
                      const SoftOsDockDivider(height: 16),
                      SoftOsDockButton(
                        tooltip: settingsText(
                          context,
                          '更新此文件',
                          'Update this file',
                        ),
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

SlAppBarIconAction resourceSyncAction(
  BuildContext context,
  VoidCallback onSync,
) => SlAppBarIconAction(
  icon: SurgeIcons.sync,
  tooltip: settingsText(context, '全部更新', 'Update all'),
  onPressed: onSync,
);

class ResourceSchedulePicker extends StatefulWidget {
  const ResourceSchedulePicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.readMode,
    this.renewal = useR53,
  });
  final bool renewal;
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
    final strings = context.appLocalizations;
    final secondary = context.typography.supporting.copyWith(
      color: surge.textSecondary,
    );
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
        hint: mode.subtitle(context),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              spacing: 8,
              overflowSpacing: 4,
              children: [
                Text(
                  strings.updateFrequency,
                  style: context.typography.rowTitle.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
                Text(_scheduleHint(context), style: secondary),
              ],
            ),
          ),
          DecoratedBox(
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
                            for (final mode in modes)
                              Expanded(child: option(mode)),
                          ],
                        );
                },
              ),
            ),
          ),
          if (!widget.renewal)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 10, 6, 0),
              child: Text(_value.subtitle(context), style: secondary),
            ),
        ],
      ),
    );
  }
}
