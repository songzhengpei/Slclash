part of 'general.dart';

const _portNames = [
  'mixed-port',
  'port',
  'socks-port',
  'redir-port',
  'tproxy-port',
];

enum _PortAction { change, pin, inherit, defaults }

class _PortDialog extends ConsumerStatefulWidget {
  const _PortDialog(this.document, this.patch);
  final RuntimeDocument document;
  final PatchClashConfig patch;

  @override
  ConsumerState<_PortDialog> createState() => _PortDialogState();
}

class _PortDialogState extends ConsumerState<_PortDialog> {
  final _form = GlobalKey<FormState>();
  bool _more = false;
  bool _busy = false;
  late final _original = <int>[
    widget.patch.mixedPort,
    widget.patch.port,
    widget.patch.socksPort,
    widget.patch.redirPort,
    widget.patch.tproxyPort,
  ];
  late final _fields = [
    for (final port in _original) TextEditingController(text: '$port'),
  ];

  String t(String zh, String en) => settingsText(context, zh, en);

  @override
  void dispose() {
    for (final controller in _fields) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit([_PortAction action = _PortAction.change]) async {
    if (_busy) return;
    final doc = widget.document;
    if (!identical(doc, ref.read(basicDocumentProvider))) {
      context.showNotifier(
        t('订阅或设置已改变，请重新打开端口', 'Settings changed. Reopen Ports.'),
      );
      return;
    }
    final draft = RuntimeDraft(doc, ref.read(configProvider));
    switch (action) {
      case _PortAction.inherit:
        draft.reset(['mixed-port']);
      case _PortAction.defaults:
        for (final (i, key) in _portNames.indexed) {
          draft.update([key], i == 0 ? defaultMixedPort : 0);
          draft.pin([key]);
        }
      case _PortAction.pin:
        draft.update(['mixed-port'], widget.patch.mixedPort);
        draft.pin(['mixed-port']);
      case _PortAction.change:
        if (_form.currentState?.validate() != true) return;
        if (!_more && !validPortSet(_fields.map((f) => f.text).toList())) {
          setState(() => _more = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _form.currentState?.validate();
          });
          return;
        }
        for (final (i, key) in _portNames.indexed) {
          final port = int.parse(_fields[i].text, radix: 10);
          if (port == _original[i]) continue;
          draft.update([key], port);
          draft.pin([key]);
        }
    }
    if (!draft.dirty) {
      context.showNotifier(t('端口未改变', 'No port changes'));
      return;
    }
    try {
      draft.resolved;
    } on FormatException {
      context.showNotifier(
        t(
          '端口与配置中的监听冲突，请换一个端口。',
          'Port conflicts with another listener. Choose another port.',
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      if (await reviewBasic(ref, draft) && mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(int i, String label) {
    final l = context.appLocalizations;
    return SurgeField(
      label: label,
      child: TextFormField(
        keyboardType: TextInputType.number,
        controller: _fields[i],
        decoration: surgeInputDecoration(
          context,
          dialogGlass: _renewDialogs,
          hintText: label,
        ),
        onFieldSubmitted: (_) => _submit(),
        validator: (text) {
          if (text == null || text.isEmpty) return l.emptyTip(label);
          final port = int.tryParse(text, radix: 10);
          if (port == null) return l.numberTip(label);
          if (i != 0 && port == 0) return null;
          if (port < 1024 || port > 49151) return l.portTip(label);
          if (_fields
                  .where((c) => int.tryParse(c.text, radix: 10) == port)
                  .length >
              1) {
            return l.portConflictTip;
          }
          return null;
        },
      ),
    );
  }

  String _reason(FieldOrigin origin) {
    final value = widget.patch.mixedPort;
    final automatic =
        origin == FieldOrigin.automaticPort ||
        (widget.document.intent(widget.document.input.store)['mixed-port'] ??
                0) ==
            0;
    if (!automatic) {
      return switch (origin) {
        FieldOrigin.local => t('本订阅已固定', 'Fixed for this subscription'),
        FieldOrigin.global => t('跟随全局设置', 'Following global setting'),
        FieldOrigin.script => t('来自脚本', 'From script'),
        _ => t('来自订阅配置', 'From subscription configuration'),
      };
    }
    if (value <= defaultMixedPort) {
      return t(
        '自动选择端口，实际可用性需应用后确认。',
        'Automatic selection. Check availability after applying.',
      );
    }
    final skips = value == 7891 ? '7890' : '7890–${value - 1}';
    return t(
      '已避开配置中占用的 $skips，实际可用性需应用后确认。',
      'Skipped $skips reserved by the configuration. Check availability after applying.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final doc = widget.document;
    final current = identical(doc, ref.watch(basicDocumentProvider));
    final sample = ref.watch(basicEvidenceProvider);
    final result = current && !sample.isLoading ? sample.asData?.value : null;
    final observed = valueAt(result?.data['live'], ['mixed-port']);
    final reading = result?.previous == true
        ? t('上次配置已读取', 'Previous reading')
        : t('已从内核读取', 'Core reading');
    final origin = fieldOrigin(doc, doc.submitted, ['mixed-port']);
    final vpn = ref.watch(vpnSettingProvider);
    final listeners = doc.submitted['listeners'];
    final style = context.typography.supporting.copyWith(
      color: SurgeTheme.of(context).textSecondary,
    );
    final labels = [l.mixedPort, 'HTTP', 'SOCKS', 'Redir', 'TProxy'];
    return CommonDialog(
      wide: true,
      title: l.port,
      actions: _renewDialogs
          ? [
              DialogActions(
                cancel: l.cancel,
                onCancel: () => Navigator.pop(context),
                confirm: l.save,
                onConfirm: _busy ? null : _submit,
              ),
            ]
          : null,
      child: Form(
        key: _form,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(
              [
                if (!current)
                  t('订阅或设置已改变，请重新打开端口', 'Settings changed. Reopen Ports.')
                else ...[
                  if (observed is int && result != null)
                    '$reading $observed · ${TimeOfDay.fromDateTime(result.sampled).format(context)}'
                  else
                    t('尚未确认端口是否已开启', 'Listener not verified'),
                  _reason(origin),
                  if (vpn.enable && vpn.systemProxy)
                    t(
                      '系统代理计划使用此端口，切换时 VPN 可能重连。',
                      'System proxy requests this port. VPN may reconnect.',
                    ),
                ],
              ].join('\n'),
              style: style,
            ),
            _field(0, t('混合端口 · 预计使用', 'Mixed port · Expected')),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: () => setState(() => _more = !_more),
                  icon: CommonExpandIcon(expand: _more),
                  label: Text(_more ? l.collapse : l.more),
                ),
                TextButton(
                  onPressed: _busy || !current
                      ? null
                      : () => _submit(
                          origin == FieldOrigin.local
                              ? _PortAction.inherit
                              : _PortAction.pin,
                        ),
                  child: Text(
                    origin == FieldOrigin.local
                        ? t('恢复跟随', 'Follow upstream')
                        : t('固定当前值', 'Pin current port'),
                  ),
                ),
              ],
            ),
            if (_more) ...[
              for (var i = 1; i < _fields.length; i++) _field(i, labels[i]),
              Text(
                t(
                  '0 表示关闭。系统占用与 TCP、UDP 绑定需在应用后核实。',
                  '0 disables a port. Check OS conflicts and TCP/UDP after applying.',
                ),
                style: style,
              ),
              if (listeners is List && listeners.isNotEmpty) ...[
                Text(
                  t('额外端口 · 尚未确认是否已开启', 'Additional ports · Not verified'),
                  style: context.typography.rowTitle,
                ),
                Text(
                  t(
                    '关闭局域网代理不会限制这些端口，其他设备仍可能访问。',
                    'Disabling LAN proxy does not restrict independent listeners.',
                  ),
                  style: style,
                ),
                for (final (i, item) in listeners.whereType<Map>().indexed)
                  Text('#${i + 1}  ${listenerRisk(item, t)}', style: style),
              ],
              TextButton(
                onPressed: _busy || !current
                    ? null
                    : () => _submit(_PortAction.defaults),
                child: Text(t('重置这 5 个端口', 'Reset these 5 ports')),
              ),
            ],
            if (!_renewDialogs)
              SurgeDialogActionRow(
                cancelLabel: l.cancel,
                submitLabel: l.submit,
                onCancel: () => Navigator.pop(context),
                onSubmit: _submit,
              ),
          ],
        ),
      ),
    );
  }
}
