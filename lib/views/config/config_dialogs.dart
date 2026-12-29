import 'package:fl_clash/state.dart';
import 'package:fl_clash/theme/typography/config_typography.dart';
import 'package:fl_clash/widgets/app_bar/sl_app_bar_buttons.dart';
import 'package:fl_clash/widgets/dialog.dart';
import 'package:fl_clash/widgets/input.dart'
    show
        surgeInputDecoration,
        SurgeDialogActionRow,
        SurgeDialogActionButton,
        SurgeField;
import 'package:fl_clash/widgets/settings_apply_status.dart';
import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/surge/surge_glass.dart';
import 'package:flutter/material.dart';

part 'config_list_dialog.dart';
part 'config_map_dialog.dart';
part 'config_yaml_dialog.dart';

List<Widget> configDialogActions(
  BuildContext context, {
  String? resetLabel,
  VoidCallback? onReset,
  String? confirm,
  VoidCallback? onSave,
}) {
  void close() => Navigator.pop(context);
  final theme = Theme.of(context);
  final surge = SurgeTheme.of(context);
  // The original secondary fill almost disappears against frosted glass.
  final colors = surge.copyWith(
    fill: Color.lerp(surge.card, surge.textPrimary, .23),
  );
  final extensions = theme.extensions.values.where((e) => e is! SurgeTheme);
  final cancel = MaterialLocalizations.of(context).cancelButtonLabel;
  final closeButton = SurgeDialogActionButton(
    label: confirm ?? cancel,
    onPressed: close,
    primary: confirm != null,
  );
  final submit = confirm ?? settingsText(context, '保存', 'Save');
  final bar = onSave == null
      ? Row(children: [closeButton])
      : Builder(
          builder: (context) {
            final width = (MediaQuery.sizeOf(context).width - 96).clamp(0, 276);
            final longest = [cancel, submit]
                .map(
                  (label) => TextPainter.computeWidth(
                    text: TextSpan(
                      text: label,
                      style: context.typography.controlLabel,
                    ),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                  ),
                )
                .reduce((a, b) => a > b ? a : b);
            if (longest * 2 + 64 <= width) {
              return SurgeDialogActionRow(
                cancelLabel: cancel,
                onCancel: close,
                submitLabel: submit,
                onSubmit: onSave,
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Row(
                  children: [
                    SurgeDialogActionButton(label: cancel, onPressed: close),
                  ],
                ),
                Row(
                  children: [
                    SurgeDialogActionButton(
                      label: submit,
                      onPressed: onSave,
                      primary: true,
                    ),
                  ],
                ),
              ],
            );
          },
        );
  void reset() {
    close();
    onReset?.call();
  }

  return [
    Theme(
      data: theme.copyWith(extensions: [...extensions, colors]),
      child: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            if (onReset != null)
              TextButton(
                onPressed: reset,
                child: Text(resetLabel ?? settingsText(context, '恢复订阅默认', 'Reset')),
              ),
            bar,
          ],
        ),
      ),
    ),
  ];
}

class ConfigAddDialog extends StatelessWidget {
  const ConfigAddDialog({
    super.key,
    required this.title,
    required this.onAdd,
    required this.addLabel,
    required this.actions,
    required this.child,
  });
  final String title, addLabel;
  final VoidCallback onAdd;
  final List<Widget> actions;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      constraints: const BoxConstraints(
        minWidth: 0,
        maxWidth: 324,
        maxHeight: 620,
      ),
      backgroundColor: SurgeGlass.neutral(surge.card).withValues(alpha: .8),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: surge.separator, width: surge.spacing.hairline),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    namesRoute: true,
                    header: true,
                    child: Text(
                      title,
                      style: context.typography.dialogTitle.copyWith(
                        color: surge.textPrimary,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: onAdd,
                  tooltip: addLabel,
                  icon: SlIcon(
                    SurgeIcons.add,
                    color: surge.selectionInk(surge.card),
                  ),
                ),
              ],
            ),
            child,
            ...actions,
          ],
        ),
      ),
    );
  }
}

class ConfigOptionDialog<T> extends StatefulWidget {
  const ConfigOptionDialog({
    super.key,
    required this.title,
    required this.options,
    required this.onSelect,
    this.selected,
    this.resetLabel,
    this.onReset,
  });

  final String title;
  final String? resetLabel;
  final List<(String, String, T)> options;
  final T? selected;
  final ValueChanged<T> onSelect;
  final VoidCallback? onReset;

  @override
  State<ConfigOptionDialog<T>> createState() => _ConfigOptionDialogState<T>();
}

class _ConfigOptionDialogState<T> extends State<ConfigOptionDialog<T>> {
  final _selected = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _selected.currentContext;
      if (target != null) Scrollable.ensureVisible(target, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    final index = widget.options.indexWhere((o) => o.$3 == widget.selected);
    final highlight = Color.alphaBlend(
      surge
          .selectionInk(surge.card)
          .withValues(alpha: surge.brightness == Brightness.dark ? .23 : .13),
      surge.card,
    );
    final mark = surge.readableInk(surge.semantic.palette.check, highlight);
    const radius = BorderRadius.all(Radius.circular(14));
    return CommonDialog(
      title: widget.title,

      actions: configDialogActions(
        context,
        resetLabel: widget.resetLabel,
        onReset: widget.onReset,
      ),
      child: SurgeListSurface(
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, (label, detail, value))
                  in widget.options.indexed) ...[
                if (i > 0) const SizedBox(height: 2),
                Semantics(
                  key: i == index ? _selected : null,
                  selected: i == index,
                  inMutuallyExclusiveGroup: true,
                  child: SurgePressable(
                    compact: true,
                    borderRadius: radius,
                    onTap: () {
                      Navigator.pop(context);
                      widget.onSelect(value);
                    },
                    child: ClipRRect(
                      borderRadius: radius,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 50),
                        color: i == index ? highlight : null,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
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
                                        (i == index
                                                ? context.typography.cardTitle
                                                : context.typography.rowTitle)
                                            .copyWith(
                                              color: i == index
                                                  ? surge.selectionInk(
                                                      highlight,
                                                    )
                                                  : surge.textPrimary,
                                            ),
                                  ),
                                  if (detail.trim().isNotEmpty &&
                                      detail != label)
                                    Text(
                                      detail,
                                      style: context.typography.supporting
                                          .copyWith(
                                            color: surge.readableInk(
                                              surge.textSecondary,
                                              i == index
                                                  ? highlight
                                                  : surge.card,
                                            ),
                                          ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox.square(
                              dimension: 22,
                              child: i != index
                                  ? null
                                  : DecoratedBox(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: mark,
                                      ),
                                      child: Center(
                                        child: SlIcon(
                                          SurgeIcons.confirm,
                                          color: surge.readableInk(
                                            highlight,
                                            mark,
                                          ),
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
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

TextStyle _code(BuildContext context) => context.typography.configCode.copyWith(
  color: SurgeTheme.of(context).textPrimary,
);

Widget _entries(
  BuildContext context,
  int count, {
  required String Function(int) title,
  String Function(int)? detail,
  required ValueChanged<int> edit,
  required ValueChanged<int> remove,
  int? selected,
}) {
  final surge = SurgeTheme.of(context);
  return SurgeListSurface(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 250),
      child: ListView.separated(
        primary: false,
        padding: EdgeInsets.zero,
        shrinkWrap: true,
        itemCount: count,
        separatorBuilder: (_, _) =>
            Divider(height: 1, indent: 12, color: surge.separator),
        itemBuilder: (_, i) => ListTile(
          dense: true,
          minTileHeight: 48,
          contentPadding: const EdgeInsets.only(left: 12),
          horizontalTitleGap: 0,
          selected: selected == i,
          selectedTileColor: surge.selectedFill,
          onTap: () => edit(i),
          title: Text(
            title(i),
            style: _code(context),
            maxLines: detail == null ? null : 1,
            overflow: detail == null
                ? TextOverflow.visible
                : TextOverflow.ellipsis,
          ),
          subtitle: detail == null
              ? null
              : Text(
                  detail(i),
                  style: context.typography.supporting.copyWith(
                    color: surge.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
          trailing: IconButton(
            tooltip: settingsText(context, '删除', 'Delete'),
            onPressed: () => remove(i),
            icon: SlIcon(
              SurgeIcons.close,
              size: 18,
              color: surge.textSecondary,
            ),
          ),
        ),
      ),
    ),
  );
}
