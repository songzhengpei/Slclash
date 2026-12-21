library;

import 'package:fl_clash/widgets/sl_icon.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/models/state.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:fl_clash/widgets/dialog.dart' as dialogs;
import 'package:fl_clash/widgets/settings_apply_status.dart' show settingsText;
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
        return VM2(
          false,
          Colors.green.harmonizeWith(context.colorScheme.primary),
        );
      } else if (ruleTarget.toUpperCase() == 'REJECT') {
        return VM2(
          false,
          Colors.orange.harmonizeWith(context.colorScheme.primary),
        );
      } else if (hasMatch && ruleTarget.toUpperCase() == 'MATCH') {
        return VM2(false, context.colorScheme.tertiary);
      }
    }
    bool invalid = true;
    if (checkInvalidHandler != null) {
      invalid = checkInvalidHandler!(rule);
    }
    return VM2(
      invalid,
      invalid ? context.colorScheme.error : context.colorScheme.tertiary,
    );
  }

  Widget _buildInfoWidget(BuildContext context) {
    return CommonMinIconButtonTheme(
      child: IconButton(
        onPressed: () {
          globalState.showMessage(
            message: TextSpan(
              text: rule.targetErrorTip(
                context.appLocalizations.invalidSubRule(rule.subRule ?? ''),
                context.appLocalizations.invalidPolicy(rule.ruleTarget ?? ''),
              ),
            ),
          );
        },
        icon: SlIcon(
          SurgeIcons.info,
          size: 16,
          color: context.colorScheme.error,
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
                                  color: context.colorScheme.onSurfaceVariant,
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
      trailing: Switch(value: status, onChanged: onChange),
      onPressed: () {
        onChange(!status);
      },
    );
  }
}

String _matchType(BuildContext context, RuleAction action) {
  final label = switch (action) {
    RuleAction.DOMAIN => settingsText(context, '完整域名', 'Exact domain'),
    RuleAction.DOMAIN_SUFFIX => settingsText(context, '域名后缀', 'Domain suffix'),
    RuleAction.DOMAIN_KEYWORD => settingsText(
      context,
      '域名关键词',
      'Domain keyword',
    ),
    RuleAction.DOMAIN_REGEX => settingsText(context, '域名正则表达式', 'Domain regex'),
    RuleAction.DOMAIN_WILDCARD => settingsText(
      context,
      '域名通配符',
      'Domain wildcard',
    ),
    RuleAction.GEOSITE => settingsText(context, '域名分类', 'Domain category'),
    RuleAction.IP_CIDR => settingsText(context, 'IPv4 网段', 'IPv4 range'),
    RuleAction.IP_CIDR6 => settingsText(context, 'IPv6 网段', 'IPv6 range'),
    RuleAction.IP_SUFFIX => settingsText(context, 'IP 后缀', 'IP suffix'),
    RuleAction.IP_ASN => settingsText(context, '网络编号', 'Network number'),
    RuleAction.GEOIP => settingsText(context, 'IP 归属地', 'IP region'),
    RuleAction.SRC_GEOIP => settingsText(context, '来源地区', 'Source region'),
    RuleAction.SRC_IP_ASN => settingsText(
      context,
      '来源网络编号',
      'Source network number',
    ),
    RuleAction.SRC_IP_CIDR => settingsText(context, '来源网段', 'Source IP range'),
    RuleAction.SRC_IP_SUFFIX => settingsText(
      context,
      '来源 IP 后缀',
      'Source IP suffix',
    ),
    RuleAction.DST_PORT => settingsText(context, '目标端口', 'Destination port'),
    RuleAction.SRC_PORT => settingsText(context, '来源端口', 'Source port'),
    RuleAction.IN_PORT => settingsText(context, '入站端口', 'Inbound port'),
    RuleAction.IN_TYPE => settingsText(context, '入站协议', 'Inbound protocol'),
    RuleAction.IN_USER => settingsText(context, '入站用户', 'Inbound user'),
    RuleAction.IN_NAME => settingsText(context, '入站名称', 'Inbound name'),
    RuleAction.PROCESS_PATH => settingsText(context, '进程路径', 'Process path'),
    RuleAction.PROCESS_PATH_REGEX => settingsText(
      context,
      '进程路径正则表达式',
      'Process path regex',
    ),
    RuleAction.PROCESS_PATH_WILDCARD => settingsText(
      context,
      '进程路径通配符',
      'Process path wildcard',
    ),
    RuleAction.PROCESS_NAME => settingsText(
      context,
      '应用包名或进程名',
      'App package or process',
    ),
    RuleAction.PROCESS_NAME_REGEX => settingsText(
      context,
      '进程名正则表达式',
      'Process name regex',
    ),
    RuleAction.PROCESS_NAME_WILDCARD => settingsText(
      context,
      '进程名通配符',
      'Process name wildcard',
    ),
    RuleAction.UID => settingsText(context, '用户编号', 'User ID'),
    RuleAction.NETWORK => settingsText(context, '传输协议', 'Transport protocol'),
    RuleAction.DSCP => settingsText(context, '流量标记', 'Traffic class'),
    RuleAction.AND => settingsText(context, '全部符合', 'All conditions'),
    RuleAction.OR => settingsText(context, '任一符合', 'Any condition'),
    RuleAction.NOT => settingsText(context, '不符合', 'Negated condition'),
    RuleAction.REMATCH_NAME => settingsText(context, '重新分流名称', 'Rematch name'),
    RuleAction.SUB_RULE => settingsText(context, '子规则', 'Subrule'),
    RuleAction.RULE_SET => settingsText(context, '规则集', 'Rule set'),
    RuleAction.MATCH => settingsText(context, '其余请求', 'All other requests'),
  };
  return '$label · ${action.value}';
}

String? _matchExample(RuleAction action) => switch (action) {
  RuleAction.DOMAIN || RuleAction.DOMAIN_SUFFIX => 'example.com',
  RuleAction.DOMAIN_WILDCARD => '*.example.com',
  RuleAction.DOMAIN_KEYWORD => 'example',
  RuleAction.IP_CIDR || RuleAction.SRC_IP_CIDR => '192.0.2.0/24',
  RuleAction.IP_CIDR6 => '2001:db8::/32',
  RuleAction.SRC_PORT || RuleAction.DST_PORT || RuleAction.IN_PORT => '443',
  RuleAction.NETWORK => 'TCP',
  RuleAction.PROCESS_NAME => 'com.example.app',
  _ => null,
};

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
  List<DropdownMenuEntry> _targetItems = [];
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    _initState();
    super.initState();
  }

  void _initState() {
    _targetItems = [
      ...RuleTarget.values.map(
        (item) => DropdownMenuEntry(value: item.name, label: item.name),
      ),
      const DropdownMenuEntry(value: 'MATCH', label: 'MATCH'),
    ];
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
    if (_targetItems.isNotEmpty) {
      _ruleTargetController.text = _targetItems.first.value;
    }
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
      content: _contentController.text,
      ruleTarget: _ruleTargetController.text,
      noResolve: _noResolve,
      src: _src,
    );
    Navigator.of(context).pop(rule);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(surge.radii.card),
      borderSide: BorderSide.none,
    );
    return CommonDialog(
      wide: true,
      title: widget.rule != null
          ? appLocalizations.editRule
          : appLocalizations.addRule,
      child: DropdownMenuTheme(
        data: DropdownMenuThemeData(
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: widget.renewal
                ? CommonDialog.fieldFill(context)
                : surge.fill,
            border: inputBorder,
            enabledBorder: inputBorder,
            focusedBorder: inputBorder.copyWith(
              borderSide: BorderSide(
                color: surge.primary.withValues(alpha: 0.42),
                width: 1.2,
              ),
            ),
            labelStyle: context.typography.controlLabel.copyWith(
              color: surge.textSecondary,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        child: Form(
          key: _formKey,
          child: LayoutBuilder(
            builder: (_, constraints) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FilledButton.tonal(
                    style: widget.renewal
                        ? FilledButton.styleFrom(
                            side: CommonDialog.secondaryEdge(context),
                          )
                        : null,
                    onPressed: () async {
                      _ruleAction =
                          await globalState.showCommonDialog<RuleAction>(
                            filter: false,
                            child: OptionsDialog<RuleAction>(
                              backgroundColor: surge.card.withValues(alpha: 1),
                              title: settingsText(context, '匹配方式', 'Match by'),
                              options: RuleAction.addedRuleActions,
                              textBuilder: (item) => _matchType(context, item),
                              value: _ruleAction,
                            ),
                          ) ??
                          _ruleAction;
                      if (mounted) setState(() {});
                    },
                    child: widget.renewal
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(_matchType(context, _ruleAction)),
                              ),
                              const SizedBox(width: 8),
                              const SlIcon(SurgeIcons.expand, size: 18),
                            ],
                          )
                        : Text(_matchType(context, _ruleAction)),
                  ),
                  SizedBox(height: widget.renewal ? 14 : 24),
                  TextFormField(
                    keyboardType: TextInputType.text,
                    onFieldSubmitted: (_) {
                      _handleSubmit();
                    },
                    controller: _contentController,
                    decoration: surgeInputDecoration(
                      context,
                      dialogGlass: widget.renewal,
                      useFloatingLabel: true,
                      labelText: settingsText(context, '匹配内容', 'Match value'),
                      hintText: _matchExample(_ruleAction),
                    ),
                    validator: (_) {
                      if (_contentController.text.isEmpty) {
                        return settingsText(
                          context,
                          '请输入匹配内容',
                          'Enter a match value',
                        );
                      }
                      return null;
                    },
                  ),
                  SizedBox(height: widget.renewal ? 14 : 24),
                  FormField<String>(
                    validator: (_) {
                      if (_ruleTargetController.text.isEmpty) {
                        return settingsText(
                          context,
                          '请选择匹配后的处理方式',
                          'Choose what happens on a match',
                        );
                      }
                      return null;
                    },
                    builder: (filed) {
                      return DropdownMenu(
                        controller: _ruleTargetController,
                        label: Text(
                          settingsText(context, '匹配后使用', 'On match, use'),
                        ),
                        width: widget.renewal ? constraints.maxWidth : 200,
                        menuHeight: 250,
                        enableFilter: false,
                        enableSearch: false,
                        dropdownMenuEntries: _targetItems,
                        errorText: filed.errorText,
                      );
                    },
                  ),
                  if (_ruleAction.hasParams) ...[
                    const SizedBox(height: 20),
                    if (widget.renewal) ...[
                      for (final (label, value, change) in [
                        (
                          settingsText(context, '匹配来源 IP', 'Match source IP'),
                          _src,
                          (bool v) => _src = v,
                        ),
                        (
                          settingsText(context, '不主动解析域名', 'Skip DNS lookup'),
                          _noResolve,
                          (bool v) => _noResolve = v,
                        ),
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
                    ] else
                      Wrap(
                        spacing: 8,
                        children: [
                          CommonCard(
                            radius: 8,
                            isSelected: _src,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                              child: Text(
                                settingsText(
                                  context,
                                  '匹配来源 IP',
                                  'Match source IP',
                                ),
                                style: context.textTheme.bodyMedium,
                              ),
                            ),
                            onPressed: () {
                              setState(() {
                                _src = !_src;
                              });
                            },
                          ),
                          CommonCard(
                            radius: 8,
                            isSelected: _noResolve,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                              child: Text(
                                settingsText(
                                  context,
                                  '不主动解析域名',
                                  'Skip DNS lookup',
                                ),
                                style: context.textTheme.bodyMedium,
                              ),
                            ),
                            onPressed: () {
                              setState(() {
                                _noResolve = !_noResolve;
                              });
                            },
                          ),
                        ],
                      ),
                  ],
                  const SizedBox(height: 20),
                  if (widget.renewal)
                    dialogs.DialogActions(
                      confirm: appLocalizations.confirm,
                      cancel: appLocalizations.cancel,
                      onConfirm: _handleSubmit,
                      onCancel: () => Navigator.of(context).pop(),
                    )
                  else
                    SurgeDialogActionRow(
                      cancelLabel: appLocalizations.cancel,
                      submitLabel: appLocalizations.confirm,
                      onCancel: () {
                        Navigator.of(context).pop();
                      },
                      onSubmit: _handleSubmit,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
