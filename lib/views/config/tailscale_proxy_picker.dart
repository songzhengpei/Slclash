import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config_dialogs.dart';
import 'config_field_tile.dart';

const _excludedNames = {'GLOBAL', 'DIRECT', 'REJECT', 'REJECT-DROP', 'PASS'};

bool _isExcludedProxyName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return true;
  if (_excludedNames.contains(trimmed.toUpperCase())) return true;
  if (trimmed.toLowerCase().startsWith('sl-home-')) return true;
  return false;
}

typedef _ProxyEntry = ({String name, String detail});

({List<_ProxyEntry> groups, List<_ProxyEntry> nodes, Set<String> available})
_collectProxyEntries(List<Group> groups) {
  final allGroupNames = <String>{for (final group in groups) group.name};
  final groupEntries = <_ProxyEntry>[];
  final seenGroups = <String>{};
  for (final group in groups) {
    if (group.hidden == true || _isExcludedProxyName(group.name)) continue;
    if (!seenGroups.add(group.name)) continue;
    final now = group.now?.trim() ?? '';
    final detail = now.isNotEmpty &&
            now != group.name &&
            !_isExcludedProxyName(now)
        ? now
        : '';
    groupEntries.add((name: group.name, detail: detail));
  }
  final nodeEntries = <_ProxyEntry>[];
  final seenNodes = <String>{};
  for (final group in groups) {
    for (final proxy in group.all) {
      final name = proxy.name;
      if (_isExcludedProxyName(name) || allGroupNames.contains(name)) continue;
      if (!seenNodes.add(name)) continue;
      nodeEntries.add((name: name, detail: proxy.type.trim()));
    }
  }
  return (
    groups: groupEntries,
    nodes: nodeEntries,
    available: {...seenGroups, ...seenNodes},
  );
}

class TailscaleDialerTile extends ConsumerWidget {
  const TailscaleDialerTile({
    super.key,
    required this.scope,
    required this.selected,
    required this.onSelected,
  });

  final String? scope;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final groups = ref.watch(groupsProvider);
    final entries = _collectProxyEntries(groups);
    final directLabel = t('直连', 'Direct');
    final missing =
        scope != null &&
        selected.isNotEmpty &&
        groups.isNotEmpty &&
        !entries.available.contains(selected);
    return ConfigSelectTile(
      title: t('连接通道', 'Connection via'),
      value: scope == null || selected.isEmpty
          ? directLabel
          : missing
          ? null
          : selected,
      subtitle: missing
          ? t('$selected（未找到，已直连）', '$selected (not found, direct)')
          : null,
      readOnly: scope == null,
      onTap: () => showTailscaleProxyPicker(
        context: context,
        groups: groups,
        selected: selected,
        onSelected: onSelected,
      ),
    );
  }
}

void showTailscaleProxyPicker({
  required BuildContext context,
  required List<Group> groups,
  required String selected,
  required ValueChanged<String> onSelected,
}) {
  globalState.showCommonDialog<void>(
    context: context,
    child: _TailscaleProxyPickerDialog(
      groups: groups,
      selected: selected,
      onSelected: onSelected,
    ),
  );
}

class _TailscaleProxyPickerDialog extends StatefulWidget {
  const _TailscaleProxyPickerDialog({
    required this.groups,
    required this.selected,
    required this.onSelected,
  });

  final List<Group> groups;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  State<_TailscaleProxyPickerDialog> createState() =>
      _TailscaleProxyPickerDialogState();
}

class _TailscaleProxyPickerDialogState
    extends State<_TailscaleProxyPickerDialog> {
  final _selectedKey = GlobalKey();
  late bool _showNodes;

  @override
  void initState() {
    super.initState();
    final entries = _collectProxyEntries(widget.groups);
    _showNodes =
        entries.groups.isEmpty ||
        entries.nodes.length <= 12 ||
        entries.nodes.any((e) => e.name == widget.selected);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _selectedKey.currentContext;
      if (target != null) Scrollable.ensureVisible(target, alignment: .5);
    });
  }

  void _pick(String value) {
    Navigator.pop(context);
    if (value != widget.selected) widget.onSelected(value);
  }

  Widget _sectionHeader(BuildContext context, String label) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
    child: Text(
      label,
      style: context.typography.sectionTitle.copyWith(
        color: SurgeTheme.of(context).textSecondary,
      ),
    ),
  );

  Widget _optionRow(
    BuildContext context, {
    required String label,
    required String value,
    String detail = '',
  }) {
    final surge = SurgeTheme.of(context);
    final isSelected = widget.selected == value;
    final highlight = Color.alphaBlend(
      surge
          .selectionInk(surge.card)
          .withValues(alpha: surge.brightness == Brightness.dark ? .23 : .13),
      surge.card,
    );
    final mark = surge.readableInk(surge.semantic.palette.check, highlight);
    const radius = BorderRadius.all(Radius.circular(14));
    return Semantics(
      key: isSelected ? _selectedKey : null,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      child: SurgePressable(
        compact: true,
        borderRadius: radius,
        onTap: () => _pick(value),
        child: ClipRRect(
          borderRadius: radius,
          child: Container(
            constraints: const BoxConstraints(minHeight: 50),
            color: isSelected ? highlight : null,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        label,
                        style:
                            (isSelected
                                    ? context.typography.cardTitle
                                    : context.typography.rowTitle)
                                .copyWith(
                                  color: isSelected
                                      ? surge.selectionInk(highlight)
                                      : surge.textPrimary,
                                ),
                      ),
                      if (detail.isNotEmpty && detail != label)
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.typography.supporting.copyWith(
                            color: surge.readableInk(
                              surge.textSecondary,
                              isSelected ? highlight : surge.card,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox.square(
                  dimension: 22,
                  child: !isSelected
                      ? null
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: mark,
                          ),
                          child: Center(
                            child: SlIcon(
                              SurgeIcons.confirm,
                              color: surge.readableInk(highlight, mark),
                              size: 15,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _optionGroup(BuildContext context, List<Widget> rows) {
    final surge = SurgeTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0)
            Divider(
              height: 0,
              indent: 14,
              endIndent: 14,
              thickness: surge.spacing.hairline,
              color: surge.separator.withValues(alpha: .65),
            ),
          row,
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    String t(String zh, String en) => settingsText(context, zh, en);
    final surge = SurgeTheme.of(context);
    final entries = _collectProxyEntries(widget.groups);
    return CommonDialog(
      title: t('连接通道', 'Connection via'),
      wide: true,
      actions: configDialogActions(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              t(
                '仅通过所选代理连接控制服务器与中继（DERP），直连打洞仍走本机网络。',
                'Only control and DERP traffic use this proxy; direct peer-to-peer UDP stays direct.',
              ),
              style: context.typography.supporting.copyWith(
                color: surge.textSecondary,
              ),
            ),
          ),
          _optionGroup(context, [
            _optionRow(context, label: t('直连', 'Direct'), value: ''),
          ]),
          if (entries.groups.isNotEmpty) ...[
            _sectionHeader(context, t('策略组', 'Proxy groups')),
            _optionGroup(context, [
              for (final group in entries.groups)
                _optionRow(
                  context,
                  label: group.name,
                  detail: group.detail,
                  value: group.name,
                ),
            ]),
          ],
          if (entries.nodes.isNotEmpty) ...[
            if (entries.groups.isNotEmpty && entries.nodes.length > 12)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => _showNodes = !_showNodes),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            t(
                              '节点 (${entries.nodes.length})',
                              'Nodes (${entries.nodes.length})',
                            ),
                            style: context.typography.sectionTitle.copyWith(
                              color: surge.textSecondary,
                            ),
                          ),
                        ),
                        SlIcon(
                          _showNodes
                              ? SurgeIcons.expandLess
                              : SurgeIcons.expandMore,
                          size: 18,
                          color: surge.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              _sectionHeader(context, t('节点', 'Nodes')),
            if (_showNodes)
              _optionGroup(context, [
                for (final node in entries.nodes)
                  _optionRow(
                    context,
                    label: node.name,
                    detail: node.detail,
                    value: node.name,
                  ),
              ]),
          ],
          if (entries.groups.isEmpty && entries.nodes.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
              child: Text(
                t(
                  '当前暂无可用代理组，加载或启动订阅后可选择。',
                  'No proxy groups loaded yet. Load or start a profile to choose one.',
                ),
                style: context.typography.supporting.copyWith(
                  color: surge.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
