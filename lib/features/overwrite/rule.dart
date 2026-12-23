library;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/models/state.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/dialog.dart' as dialogs;
import 'package:flutter/material.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/glass.dart'
    show useR51;

final ruleItemHeight =
    globalState.measure.bodyLargeHeight +
    globalState.measure.bodyMediumHeight +
    12;

class RuleItem extends StatelessWidget {
  final bool isSelected;
  final bool isEditing;
  final Rule rule;
  final bool hasMatch;
  final void Function() onSelected;
  final void Function(Rule rule) onEdit;
  final bool Function(Rule rule)? checkInvalidHandler;

  const RuleItem({
    super.key,
    required this.isSelected,
    required this.rule,
    required this.onSelected,
    required this.onEdit,
    this.checkInvalidHandler,
    this.isEditing = false,
    this.hasMatch = false,
  });

  VM2<bool, Color?> _checkInvalid(BuildContext context) {
    if (rule.ruleAction != RuleAction.SUB_RULE) {
      final ruleTarget = rule.ruleTarget ?? '';
      if (ruleTarget.toUpperCase() == 'DIRECT') {
        return VM2(false, SurgeTheme.of(context).semantic.palette.latencyGood);
      } else if (ruleTarget.toUpperCase() == 'REJECT') {
        return VM2(
          false,
          SurgeTheme.of(context).semantic.palette.latencyFailed,
        );
      } else if (hasMatch && ruleTarget.toUpperCase() == 'MATCH') {
        return VM2(false, SurgeTheme.of(context).semantic.palette.check);
      }
    }
    bool invalid = true;
    if (checkInvalidHandler != null) {
      invalid = checkInvalidHandler!(rule);
    }
    return VM2(
      invalid,
      invalid
          ? SurgeTheme.of(context).red
          : SurgeTheme.of(context).semantic.palette.check,
    );
  }

  Widget _buildInfoWidget(BuildContext context) {
    return SizedBox.square(
      dimension: 40,
      child: SurgePressable(
        semanticLabel: context.appLocalizations.tip,
        onTap: () {
          globalState.showMessage(
            message: TextSpan(
              text: rule.targetErrorTip(
                context.appLocalizations.invalidSubRule(rule.subRule ?? ''),
                context.appLocalizations.invalidPolicy(rule.ruleTarget ?? ''),
              ),
            ),
          );
        },
        child: SlIcon(
          SurgeIcons.info,
          size: 16,
          color: SurgeTheme.of(context).red,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm2 = _checkInvalid(context);
    final invalid = vm2.a;
    return SelectedDecorationListItem(
      minVerticalPadding: 0,
      isSelected: isSelected,
      isEditing: isEditing,
      horizontalTitleGap: 0,
      invalid: invalid,
      onSelected: () {
        onSelected();
      },
      title: Center(
        child: Row(
          mainAxisSize: MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Builder(
                builder: (context) {
                  final style = context.typography.technical;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(rule.ruleAction.name, style: style),
                      Flexible(
                        child: Builder(
                          builder: (context) {
                            return TooltipText(
                              text: Text(
                                rule.realContent ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: style.copyWith(
                                  color: SurgeTheme.of(context).textSecondary,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (invalid) _buildInfoWidget(context),
                if (rule.realTarget != null)
                  Text(
                    rule.realTarget!,
                    style: context.typography.technical.copyWith(color: vm2.b),
                  ),
              ],
            ),
          ],
        ),
      ),
      onPressed: () {
        onEdit(rule);
      },
    );
  }
}

class RuleStatusItem extends StatelessWidget {
  final bool status;
  final Rule rule;
  final void Function(bool) onChange;

  const RuleStatusItem({
    super.key,
    required this.status,
    required this.rule,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    return DecorationListItem(
      title: TooltipText(
        text: Text(
          rule.rawValue,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: context.typography.technical,
        ),
      ),
      trailing: SurgeSwitch(value: status, onChanged: onChange, glass: true),
      onPressed: () {
        onChange(!status);
      },
    );
  }
}

class AddOrEditRuleDialog extends StatefulWidget {
  final Rule? rule;

  const AddOrEditRuleDialog({super.key, this.rule, this.renewal = useR51});
  final bool renewal;

  @override
  State<AddOrEditRuleDialog> createState() => _AddOrEditRuleDialogState();
}

class _AddOrEditRuleDialogState extends State<AddOrEditRuleDialog> {
  late RuleAction _ruleAction;
  final _ruleTargetController = TextEditingController();
  final _contentController = TextEditingController();
  bool _noResolve = false;
  bool _src = false;

  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    _initState();
    super.initState();
  }

  void _initState() {
    _src = _noResolve = false;
    final rule = widget.rule;
    if (rule != null) {
      _ruleAction = rule.ruleAction;
      _contentController.text = rule.content ?? '';
      _ruleTargetController.text = rule.ruleTarget ?? '';
      _noResolve = rule.noResolve;
      _src = rule.src;
      return;
    }
    _ruleAction = RuleAction.addedRuleActions.first;
    _contentController.clear();
    _ruleTargetController.text = RuleTarget.values.first.name;
  }

  @override
  void didUpdateWidget(AddOrEditRuleDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rule != widget.rule) {
      _initState();
    }
  }

  @override
  void dispose() {
    _ruleTargetController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  void _handleSubmit() {
    final res = _formKey.currentState?.validate();
    if (res == false) {
      return;
    }
    final rule = Rule(
      id: widget.rule?.id ?? -1,
      ruleAction: _ruleAction,
      content: _ruleAction == RuleAction.MATCH ? null : _contentController.text,
      ruleTarget: _ruleTargetController.text.trim(),
      noResolve: _ruleAction.hasParams && _noResolve,
      src: _ruleAction.hasParams && _src,
    );
    Navigator.of(context).pop(rule);
  }

  Future<T?> _pick<T>(
    String title,
    List<T> options,
    T value,
    String Function(T) label,
  ) {
    FocusScope.of(context).unfocus();
    return showDialog<T>(
      context: context,
      builder: (_) => OptionsDialog<T>(
        renewal: true,
        title: title,
        options: options,
        value: value,
        textBuilder: label,
      ),
    );
  }

  Future<void> _pickTarget() async {
    final value = _ruleTargetController.text.trim();
    final target = await _pick<String>(
      context.appLocalizations.ruleTarget,
      {
        ...RuleTarget.baseTargets,
        'MATCH',
        if (value.isNotEmpty) value,
      }.toList(),
      value,
      (v) => v,
    );
    if (!mounted || target == null) return;
    _ruleTargetController.value = TextEditingValue(
      text: target,
      selection: TextSelection.collapsed(offset: target.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    return CommonDialog(
      wide: true,
      title: widget.rule != null ? l.editRule : l.addRule,
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SurgePressable(
              borderRadius: BorderRadius.circular(surge.radii.card),
              onTap: () async {
                final next = await _pick<RuleAction>(
                  l.ruleName,
                  RuleAction.addedRuleActions,
                  _ruleAction,
                  (v) => v.value,
                );
                if (mounted && next != null) setState(() => _ruleAction = next);
              },
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: CommonDialog.fieldFill(context),
                  borderRadius: BorderRadius.circular(surge.radii.card),
                ),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        l.ruleName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.typography.supporting.copyWith(
                          color: surge.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: Text(
                        _ruleAction.value,
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.typography.controlLabel,
                      ),
                    ),
                    const SizedBox(width: 6),
                    SlIcon(
                      SurgeIcons.expand,
                      size: 18,
                      color: surge.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
            if (_ruleAction != RuleAction.MATCH) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _contentController,
                onFieldSubmitted: (_) => _handleSubmit(),
                decoration: surgeInputDecoration(
                  context,
                  dialogGlass: true,
                  labelText: l.content,
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? l.emptyTip(l.content) : null,
              ),
            ],
            const SizedBox(height: 14),
            TextFormField(
              controller: _ruleTargetController,
              onFieldSubmitted: (_) => _handleSubmit(),
              autocorrect: false,
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? l.emptyTip(l.ruleTarget) : null,
              decoration: surgeInputDecoration(
                context,
                dialogGlass: true,
                useFloatingLabel: true,
                labelText: l.ruleTarget,
                suffixIcon: SurgePressable(
                  key: const ValueKey('rule-target-options'),
                  semanticLabel: l.ruleTarget,
                  onTap: _pickTarget,
                  child: const SizedBox.square(
                    dimension: 44,
                    child: Center(child: SlIcon(SurgeIcons.expand, size: 18)),
                  ),
                ),
              ).copyWith(floatingLabelBehavior: FloatingLabelBehavior.always),
            ),
            if (_ruleAction.hasParams) ...[
              const SizedBox(height: 12),
              for (final (label, value, change) in [
                (l.sourceIp, _src, (bool v) => _src = v),
                (l.noResolve, _noResolve, (bool v) => _noResolve = v),
              ])
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Expanded(child: Text(label)),
                      SurgeSwitch(
                        value: value,
                        glass: true,
                        onChanged: (v) => setState(() {
                          change(v);
                        }),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 20),
            dialogs.DialogActions(
              confirm: l.confirm,
              cancel: l.cancel,
              onConfirm: _handleSubmit,
              onCancel: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
