part of 'runtime_view.dart';

String _selectorAliasWarning(RuntimeTranslate t) => t(
  '检测到兼容键名。请在 YAML 中一并修改模式和关联设置，避免沿用旧凭据。',
  'Legacy keys detected. Edit the mode and its settings together in YAML to avoid reusing credentials.',
);

enum _ProtocolAction { follow }

typedef _ProtocolGroup = ({String title, String hint, List<String> keys});

extension _RuntimeProtocolEditing on _RuntimeViewState {
  Future<void> _editProtocol(List<String> path) async {
    final origin = draft;
    final scope = origin.scope;
    if (runtimeManaged(origin.values, path) ||
        valueAt(origin.values, path) is! Map) {
      return;
    }
    final model = RuntimeProtocolDraft(origin.values, path);
    final expected = _detailValue([...path, 'type'], projection.saved);
    final mapped = correspondingPath(origin.values, origin.inherited, path);
    final inherited = mapped == null ? null : valueAt(origin.inherited, mapped);
    final name = namedRow(origin.values, path);
    final rows = origin.inherited[path.first];
    final unique =
        name != null &&
        (rows is! List ||
            rows.whereType<Map>().where((e) => e['name'] == name).length <= 1);
    final canFollow =
        path.length == 2 &&
        (model.spec.provider || unique) &&
        (fieldOrigin(origin.document, origin.values, path) ==
                (origin.global ? FieldOrigin.global : FieldOrigin.local) ||
            !deepConfigEquals(model.original, inherited) ||
            origin.pinned
                .map(pathOf)
                .any((p) => deepConfigEquals(p.take(2).toList(), path)));
    final result = await Navigator.of(context).push<Object>(
      MaterialPageRoute(
        builder: (c) => RuntimeProtocolEditor(
          model: model,
          expected: expected,
          onFollow: !canFollow
              ? null
              : () async {
                  final ok = await _confirm(
                    t('整项恢复跟随？', 'Restore the whole item?'),
                    inherited is Map
                        ? t(
                            '将撤销对这一项的修改，恢复跟随。',
                            'Discard all changes to this item and follow the inherited settings.',
                          )
                        : t(
                            '这是新添加的项目，恢复后将移除。',
                            'No inherited item exists. Restoring removes it from the draft.',
                          ),
                    t('恢复跟随', 'Restore'),
                  );
                  if (ok && c.mounted) Navigator.pop(c, _ProtocolAction.follow);
                },
        ),
      ),
    );
    if (result == null || !_current(origin, scope)) return;
    if (!deepConfigEquals(model.original, valueAt(origin.values, path)) ||
        changesManagedFields(origin.values, model.root)) {
      _message(
        t('配置或托管字段已变化，请重新打开', 'Configuration changed. Reopen this editor.'),
      );
      return;
    }
    if (result == _ProtocolAction.follow) {
      _update(() => origin.reset(path));
      if (inherited is! Map &&
          deepConfigEquals(this.path.take(2).toList(), path)) {
        _open([path.first]);
      }
      return;
    }
    if (result is! Document) return;
    _update(() {
      if (model.original['type'] != result['type'] ||
          model.original['name'] != result['name']) {
        origin.update(path, result);
        return;
      }
      // A sibling-only edit must not clear an explicit same-value pin.
      for (final change in diffStructuralChanges(model.original, result)) {
        origin.update(
          [...path, ...change.path],
          change.value,
          remove: change.type == StructuralChangeType.remove,
        );
      }
    });
  }
}

class RuntimeProtocolEditor extends StatefulWidget {
  const RuntimeProtocolEditor({
    super.key,
    required this.model,
    this.section,
    this.expected,
    this.onFollow,
  });
  final RuntimeProtocolDraft model;
  final List<String>? section;
  final String? expected;
  final VoidCallback? onFollow;
  @override
  State<RuntimeProtocolEditor> createState() => _RuntimeProtocolEditorState();
}

class _RuntimeProtocolEditorState extends State<RuntimeProtocolEditor> {
  RuntimeProtocolDraft get model => widget.model;
  List<String> get path => widget.section ?? model.path;
  dynamic get current => valueAt(model.root, path);
  bool get main => widget.section == null;
  String t(String zh, String en) => settingsText(context, zh, en);

  bool get snell =>
      !main &&
      model.row['type'] == 'snell' &&
      runtimePattern(path) == 'proxies/*/obfs-opts';
  bool get plugin =>
      !main &&
      model.row['type'] == 'ss' &&
      runtimePattern(path) == 'proxies/*/plugin-opts';
  Object? get selectedPlugin =>
      snell ? (current as Map)['mode'] : model.row['plugin'];
  bool _available(String key) {
    if (main) return model.available(key);
    if ((plugin || snell) && current is Map) {
      return pluginAvailable(key, current as Map, selectedPlugin, snell: snell);
    }
    return true;
  }

  // Alternatives belong together without becoming individually mandatory.
  // Reordering the visible keys must never add/remove values in the draft.
  _ProtocolGroup? get _alternatives {
    if (!main) return null;
    if (model.accountGroup(t) case final group?) return group;
    return switch ((model.pattern, model.row['type'])) {
      ('proxies/*', 'hysteria2') => (
        title: t('连接端口', 'Server ports'),
        hint: t('端口和跳跃端口至少填一项，可同时设置。', 'Set a port, hopping ports, or both.'),
        keys: const ['port', 'ports', 'hop-interval'],
      ),
      ('proxies/*', 'mieru') => (
        title: t('连接端口', 'Server ports'),
        hint: t('端口和端口范围只能选一项。', 'Choose either a port or a port range.'),
        keys: const ['port', 'port-range'],
      ),
      ('proxies/*', 'tuic') => (
        title: t('身份验证', 'Authentication'),
        hint: t(
          'v4 使用令牌，v5 使用 UUID 和密码。',
          'Use a token for v4 or a UUID and password for v5.',
        ),
        keys: const ['token', 'uuid', 'password'],
      ),
      ('listeners/*', 'tuic') => (
        title: t('客户端认证', 'Client authentication'),
        hint: t(
          '两种认证可同时配置。均为空时，即使端口已监听也无法验证客户端。',
          'Both methods can be used together. With neither configured, a bound listener cannot authenticate clients.',
        ),
        keys: const ['token', 'users'],
      ),
      _ => null,
    };
  }

  String _label(List<String> p) {
    final key = p.last;
    if (main && p.length == path.length + 1) {
      final label = switch ((model.pattern, model.row['type'], key)) {
        ('proxies/*', 'hysteria2', 'ports') => t('跳跃端口', 'Hopping ports'),
        ('proxies/*', 'hysteria2', 'hop-interval') => t('跳跃间隔', 'Hop interval'),
        ('proxies/*', 'mieru', 'port-range') => t('端口范围', 'Port range'),
        ('proxies/*', 'mieru', 'transport') => t('传输协议', 'Transport'),
        ('proxies/*', 'tuic', 'token') ||
        ('listeners/*', 'tuic', 'token') => t('v4 令牌', 'v4 token'),
        ('proxies/*', 'tuic', 'uuid') => 'v5 UUID',
        ('proxies/*', 'tuic', 'password') => t('v5 密码', 'v5 password'),
        ('listeners/*', 'tuic', 'users') => t('v5 用户', 'v5 users'),
        ('listeners/*', 'tuic', 'certificate') => t(
          '服务端证书',
          'Server certificate',
        ),
        ('listeners/*', 'tuic', 'private-key') => t('证书私钥', 'Private key'),
        _ => null,
      };
      if (label != null) return label;
    }
    switch (runtimePattern(p)) {
      case 'proxies/*/obfs-opts':
        return t('混淆设置', 'Obfuscation');
      case 'proxies/*/plugin-opts':
        return t('插件设置', 'Plugin settings');
      case 'proxies/*/plugin':
        return t('插件', 'Plugin');
      case 'proxies/*/obfs-opts/mode':
        return t('混淆模式', 'Obfuscation mode');
      case 'proxies/*/plugin-opts/mode':
        return t('插件模式', 'Plugin mode');
      case 'proxies/*/xhttp-opts/mode':
        return t('传输模式', 'Transport mode');
      case 'proxies/*/mode':
        if (model.row['type'] == 'snell') return t('流量整形', 'Traffic shaping');
    }
    if (_secret(p.take(p.length - 1).toList()) &&
        !runtimeFieldsFor(
          model.root,
          p.sublist(0, p.length - 1),
        ).containsKey(key)) {
      return t('私密条目', 'Private item');
    }
    if (plugin || snell) {
      final name = const {
        'host': '主机名',
        'path': '路径',
        'headers': '请求头',
        'mux': '多路复用',
        'username': '用户名',
        'password': '密码',
        'version-hint': 'TLS 版本提示',
        'version': '版本',
        'v2ray-http-upgrade': 'HTTP 升级',
        'v2ray-http-upgrade-fast-open': '升级时快速打开',
        'certificate': '客户端证书',
        'private-key': '私钥',
        'fingerprint': '证书指纹',
        'name-cert-verify': '证书校验名称',
        'ech-opts': 'ECH 设置',
        'force-tls12': '强制 TLS 1.2',
        'restls-script': 'Restls 脚本',
      }[key];
      if (name != null) return t(name, key);
    }
    if (key == 'payload' && model.fallbackPayload) {
      return t('本地备用内容', 'Local fallback');
    }
    if (key == 'udp') return 'UDP';
    if (key == 'tfo') return 'TCP Fast Open';
    if (key == 'mptcp') return 'Multipath TCP';
    if (key == 'smux') return t('多路复用', 'Multiplexing');
    if (key == 'skip-cert-verify') {
      return t('跳过证书验证', 'Skip certificate verification');
    }
    if (key == 'rule' && model.pattern == 'listeners/*') {
      return t('指定子规则', 'Sub-rules');
    }
    if (key == 'port') return t('端口', 'Port');
    if (key == 'proxies' && p.first == 'proxy-groups') {
      return t('组内成员', 'Members');
    }
    final spec = RuntimeFieldSpec(model.root, p);
    return _accountLabel(spec, t) ??
        _datagramLabel(spec, t) ??
        t(_names[key] ?? key, key);
  }

  String _summary(List<String> p, dynamic value) {
    if (value == null) return t('未设置', 'Unset');
    if (value is Map || value is List) {
      return t(
        '${value.length} 项',
        value.length == 1 ? '1 item' : '${value.length} items',
      );
    }
    if (snell &&
        p.last == 'mode' &&
        RuntimeFieldSpec(model.root, p).choices?.contains(value) == true) {
      return value.toString();
    }
    if (_datagramSummary(RuntimeFieldSpec(model.root, p), value, t)
        case final summary?) {
      return summary;
    }
    if (_secret(p) || value.toString().contains('://')) return '••••';
    if (value is bool) return value ? t('开启', 'On') : t('关闭', 'Off');
    final unit = RuntimeFieldSpec(model.root, p).unit;
    if (unit != null) return '$value $unit';
    return value.toString();
  }

  ProtocolIssue? _pluginIssue() {
    if (!snell && !plugin) return null;
    final issue = validatePlugin(model.row);
    if (issue == null || !issue.field.startsWith('${path.last}.')) return null;
    return (
      field: _label([...path, issue.field.substring(path.last.length + 1)]),
      problem: issue.problem,
    );
  }

  String _issue(ProtocolIssue issue) {
    if (main && model.ambiguousAuth) {
      return t(
        '存在多个同名认证字段，请在 YAML 中核对并只保留一项。',
        'Duplicate authentication fields. Review the YAML and keep only one spelling of each field.',
      );
    }
    if (main &&
        model.pattern == 'proxies/*' &&
        issue.problem == ProtocolProblem.invalid) {
      switch ((model.row['type'], issue.field)) {
        case ('http', 'headers'):
          return t(
            '代理请求头的名称和值不能含换行。',
            'Proxy header names and values cannot contain line breaks.',
          );
        case ('socks5' || 'gost-relay', 'username'):
          return t(
            '用户名不能超过 255 个 UTF-8 字节。',
            'The username cannot exceed 255 UTF-8 bytes.',
          );
        case ('socks5' || 'gost-relay', 'password'):
          return t(
            '密码不能超过 255 个 UTF-8 字节。',
            'The password cannot exceed 255 UTF-8 bytes.',
          );
        case ('trusttunnel', 'alpn'):
          return t(
            '自定义 ALPN 列表在开启 QUIC 时须包含 h3，关闭时须包含 h2。',
            'A custom ALPN list must include h3 with QUIC enabled, or h2 with QUIC disabled.',
          );
        case (_, 'certificate / private-key'):
          return t(
            'TLS 客户端证书和私钥需成对填写，或同时留空。',
            'Provide both a TLS client certificate and its private key, or leave both unset.',
          );
      }
    }
    if (main && model.row['type'] == 'tuic') {
      switch (issue.field) {
        case 'token / uuid + password':
          return t(
            '请填 v4 令牌，或同时填 v5 UUID 和密码',
            'Enter a v4 token or both a v5 UUID and password.',
          );
        case 'token / uuid':
          return t('v4 和 v5 认证只能选一种', 'Choose either v4 or v5 authentication.');
        case 'uuid':
          return t('请检查 v5 UUID 格式', 'Check the v5 UUID format.');
        case 'users':
          return t(
            '请检查 v5 用户的 UUID 是否有效且唯一，密码不能为空',
            'Use a valid, unique UUID and a nonempty password for each v5 user.',
          );
        case 'token':
          return t('请检查 v4 令牌，不能包含空值', 'Check v4 tokens for empty values.');
      }
    }
    if (main && issue.field == 'port / port-range') {
      return issue.problem == ProtocolProblem.conflict
          ? t('端口和端口范围不能同时使用', 'Choose either a port or a range.')
          : t('请填端口或端口范围', 'Enter a port or a port range.');
    }
    if (main && issue.field == 'port / ports') {
      return t('请填端口或跳跃端口', 'Enter a port or hopping ports.');
    }
    final field = main && model.fields.containsKey(issue.field)
        ? _label([...path, issue.field])
        : issue.field;
    return switch (issue.problem) {
      ProtocolProblem.missing => t('请填写 $field', 'Required · $field'),
      ProtocolProblem.conflict => t('$field 不能同时使用', 'Incompatible · $field'),
      ProtocolProblem.alternative => t(
        '至少选择一项 · $field',
        'Choose at least one · $field',
      ),
      ProtocolProblem.duplicate => t('名称已占用', 'Name already in use'),
      ProtocolProblem.tls => t('$field 需要开启 TLS', 'Enable TLS for $field'),
      ProtocolProblem.cycle => t(
        '成员会使代理组循环引用',
        'This member creates a group cycle',
      ),
      ProtocolProblem.reference => t(
        '$field 引用已失效',
        'Reference unavailable · $field',
      ),
      ProtocolProblem.invalid => t('请检查 $field', 'Check $field'),
    };
  }

  Future<void> _open(List<String> p, {bool justAdded = false}) async {
    if (model.managed(p)) return;
    if (selectorNeedsYaml(model.root, p)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_selectorAliasWarning(t))));
      return;
    }
    final value = valueAt(model.root, p);
    final spec = RuntimeFieldSpec(model.root, p);
    if (value is Map || value is List) {
      final copy = RuntimeProtocolDraft(
        model.root,
        spec.named ? p : model.path,
      );
      final result = await Navigator.of(context).push<dynamic>(
        MaterialPageRoute(
          builder: (_) => RuntimeProtocolEditor(
            model: copy,
            section: spec.named ? null : p,
          ),
        ),
      );
      if (!mounted) return;
      if (result != null) {
        _assign(p, result);
      } else if (justAdded) {
        _assign(p, null, remove: true);
      }
      return;
    }
    final control = RuntimeFieldControl(spec, value, t);
    final existing = containsPath(model.root, p);
    final result = await showSheet<(String, dynamic)>(
      context: context,
      props: const SheetProps(materialPreview: true, isScrollControlled: true),
      builder: (_) => StatefulBuilder(
        builder: (c, redraw) {
          void finish() {
            final parsed = control.parse();
            if (control.error != null) {
              redraw(() {});
              control.revealError();
              return;
            }
            Navigator.pop(c, ('set', parsed));
          }

          return AdaptiveSheetScaffold(
            title: _label(p),
            materialPreview: true,
            body: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  control.build(c, redraw),
                  if (existing && !{'type', 'name'}.contains(p.last))
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(c).colorScheme.error,
                      ),
                      onPressed: () => Navigator.pop(c, ('remove', null)),
                      child: Text(t('移除', 'Remove')),
                    ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: control.ready ? finish : null,
                    child: Text(t('确定', 'Done')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || result == null) return;
    final remove = result.$1 == 'remove';
    if (snell && p.last == 'mode' || main && spec.protocolSelector) {
      final next = result.$2;
      if (!remove && next is! String) {
        if (next != value) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(t('请选择有效选项', 'Choose a valid option'))),
          );
        }
        return;
      }
      final choice = next is String && !remove ? next : null;
      setState(() {
        if (snell) {
          model.selectSnellMode(choice);
        } else {
          model.select(p.last, choice);
        }
      });
      return;
    }
    _assign(p, result.$2, remove: remove);
    if (!remove && !existing && (result.$2 is List || result.$2 is Map)) {
      await _open(p, justAdded: true);
    }
  }

  void _assign(List<String> p, dynamic value, {bool remove = false}) {
    setState(() {
      final parent = current;
      if (parent is List) {
        final index = int.parse(p.last);
        if (remove) {
          parent.removeAt(index);
        } else if (index == parent.length) {
          parent.add(value);
        } else {
          parent[index] = value;
        }
      } else if (parent is Map) {
        if (remove) {
          parent.remove(p.last);
        } else {
          parent[p.last] = value;
        }
      }
    });
  }

  Future<void> _add() async {
    final parent = current;
    if (parent is List) {
      await _open([...path, '${parent.length}']);
      return;
    }
    if (parent is! Map) return;
    String key = '';
    final next = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, redraw) => AlertDialog(
          title: Text(t('新字段', 'New field')),
          content: TextField(
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            obscureText: _secret(path),
            onChanged: (v) => redraw(() => key = v.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(t('取消', 'Cancel')),
            ),
            FilledButton(
              onPressed: key.isEmpty || parent.containsKey(key)
                  ? null
                  : () => Navigator.pop(c, key),
              child: Text(t('下一步', 'Next')),
            ),
          ],
        ),
      ),
    );
    if (next != null && mounted) await _open([...path, next]);
  }

  Widget _row(String key, int index, int length, Set<int> starts) {
    final p = [...path, key];
    final parent = current;
    final value = valueAt(model.root, p);
    final locked = model.managed(p);
    final colors = SurgeTheme.of(context);
    final list = parent is List;
    final nested = value is Map || value is List;
    final title = list && !nested && !_secret(p)
        ? _summary(p, value)
        : list
        ? '#${index + 1}'
        : _label(p);
    final note = RuntimeFieldSpec(model.root, p).decoderNote(t);
    final subtitle = locked
        ? t('由应用托管', 'Managed by app')
        : note ??
              (!_available(key)
                  ? t('此分支未使用，保留原值', 'Inactive. Original retained')
                  : null);
    // An omitted option already has its decoder seed on the left. Let
    // that explanation use the full width instead of repeating "Unset".
    final summary =
        list && !nested && !_secret(p) ||
            note != null && value == null && !locked
        ? ''
        : _summary(p, value);
    final groupStart = starts.contains(index);
    final groupEnd = index == length - 1 || starts.contains(index + 1);
    final radius = BorderRadius.vertical(
      top: Radius.circular(groupStart ? 19 : 0),
      bottom: Radius.circular(groupEnd ? 19 : 0),
    );
    final menu = !locked && (list || nested);
    return Material(
      color: colors.card,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('protocol-field-$key'),
        onTap: locked ? null : () => _open(p),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 16, end: 6),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: context.typography.rowTitle.copyWith(
                              color: locked
                                  ? colors.textSecondary
                                  : colors.textPrimary,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle,
                              style: context.typography.supporting.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (summary.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Expanded(
                      flex: 2,
                      child: Text(
                        summary,
                        textAlign: TextAlign.end,
                        maxLines: _secret(p) || key == 'sni' || key == 'server'
                            ? 1
                            : 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.typography.supporting.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                  if (menu)
                    PopupMenuButton<String>(
                      icon: const SlIcon(SurgeIcons.more),
                      tooltip: t('更多操作', 'More actions'),
                      itemBuilder: (_) => [
                        if (list && index > 0)
                          PopupMenuItem(
                            value: 'up',
                            child: Text(t('上移', 'Move up')),
                          ),
                        if (list && index + 1 < length)
                          PopupMenuItem(
                            value: 'down',
                            child: Text(t('下移', 'Move down')),
                          ),
                        PopupMenuItem(
                          value: 'remove',
                          child: Text(t('移除', 'Remove')),
                        ),
                      ],
                      onSelected: (command) {
                        if (command == 'remove') {
                          _assign(p, null, remove: true);
                        } else if (parent is List) {
                          setState(
                            () => parent.insert(
                              index + (command == 'up' ? -1 : 1),
                              parent.removeAt(index),
                            ),
                          );
                        }
                      },
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: SlIcon(
                        locked ? SurgeIcons.lock : SurgeIcons.chevronRight,
                        size: 17,
                        color: colors.textSecondary,
                      ),
                    ),
                ],
              ),
              if (!groupEnd)
                Divider(
                  height: 1,
                  thickness: colors.spacing.hairline,
                  color: colors.separator,
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = current;
    final required = main
        ? model.requiredFields.toSet()
        : <String>{if (snell || plugin) ...pluginRequired(selectedPlugin)};
    final fields = runtimeFieldsFor(model.root, path);
    final leading = {...required};
    final groups = <int, _ProtocolGroup>{};
    // A protocol may have both authentication and transport settings.
    // Only suggestions are conditional. Keep existing values reachable.
    for (final group in [_alternatives, if (main) model.packetGroup(t)]) {
      if (group == null) continue;
      final start = leading.length;
      for (final key in group.keys) {
        if (model.row.containsKey(key) ||
            fields.containsKey(key) && _available(key)) {
          leading.add(key);
        }
      }
      if (leading.length > start) groups[start] = group;
    }
    final starts = <int>{0, ...groups.keys, leading.length};
    final keys = <String>{
      ...leading,
      if (snell) 'mode',
      if (data is Map) ...data.keys.cast<String>(),
      if (data is Map) ...fields.keys.where(_available),
    }.toList();
    final count = data is List ? data.length : keys.length;
    final issue = main ? model.validate() : _pluginIssue();
    final colors = SurgeTheme.of(context);
    final excluded = model.excluded;
    final known = runtimeFieldsFor(
      {
        path.first: [model.original],
      },
      [path.first, '0'],
    );
    final names = excluded.where(
      (k) => fields.containsKey(k) || known.containsKey(k),
    );
    final excludedNames = [
      ...names,
      if (names.length < excluded.length)
        t('其他私密或扩展字段', 'Private or extension fields'),
    ].join(', ');
    final notes = [
      if (snell && model.hasObfsDrafts)
        t(
          '完成前可切回原模式。仅保存当前模式的设置。',
          'Only the selected mode will be kept. Switch back before finishing to review other drafts.',
        ),
      if (plugin && !model.field('plugin').choices!.contains(selectedPlugin))
        t(
          '未识别此插件，仅显示已有字段。',
          'Unrecognized plugin. Showing existing fields only.',
        ),
      if (widget.expected case final expected?)
        t('保存后   $expected', 'After saving   $expected'),
      if (main && excluded.isNotEmpty)
        t(
          '离开本页将清除旧稿。未迁移字段 · $excludedNames',
          'Leaving discards previous drafts. Fields left behind · $excludedNames',
        ),
      if (main && model.spec.provider)
        t(
          '只编辑本地声明，不读取远端内容。',
          'Local declaration only. Remote content is not fetched.',
        ),
      if (main &&
          model.pattern == 'listeners/*' &&
          model.row['type'] != 'tun' &&
          (model.row['listen'] ?? '') == '')
        t('未指定监听地址时可能对外开放。', 'An unset listen address may expose the service.'),
      if (main &&
          model.pattern == 'proxy-groups/*' &&
          model.row['type'] != 'select')
        t(
          '使用静态成员且间隔为零或未指定时，默认每 300 秒检查一次。',
          'With static members, a zero or unset interval defaults to 300 seconds.',
        ),
    ];
    return CommonScaffold(
      backgroundColor: colors.background,
      appBarActions: [
        if (widget.onFollow case final follow?)
          SlAppBarIconAction(
            icon: SurgeIcons.undo,
            tooltip: t('整项恢复跟随', 'Restore whole item'),
            onPressed: follow,
          ),
      ],
      title: main
          ? switch (model.pattern) {
              'proxies/*' => t('节点设置', 'Node settings'),
              'listeners/*' => t('入站设置', 'Inbound settings'),
              'proxy-groups/*' => t('策略组设置', 'Group settings'),
              'rule-providers/*' => t('规则来源', 'Rule source'),
              'proxy-providers/*' => t('节点来源', 'Node source'),
              _ => t('编辑设置', 'Edit settings'),
            }
          : _label(path),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                itemCount: count + 2,
                itemBuilder: (c, i) {
                  if (i == 0) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final line in notes)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
                            child: Text(
                              line,
                              style: c.typography.supporting.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    );
                  }
                  if (i == count + 1) {
                    return main
                        ? const SizedBox.shrink()
                        : TextButton(
                            onPressed: _add,
                            child: Text(t('添加条目', 'Add item')),
                          );
                  }
                  final index = i - 1;
                  final row = _row(
                    data is List ? '$index' : keys[index],
                    index,
                    count,
                    starts,
                  );
                  if ((!main && required.isEmpty) || !starts.contains(index)) {
                    return row;
                  }
                  final group = groups[index];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          12,
                          index == 0 ? 0 : 18,
                          12,
                          8,
                        ),
                        child: Semantics(
                          header: true,
                          child: Text(
                            index == 0
                                ? t('必填项', 'Required')
                                : group?.title ?? t('其他设置', 'Options'),
                            style: c.typography.sectionTitle.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      if (group != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                          child: Text(
                            group.hint,
                            style: c.typography.supporting.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      row,
                    ],
                  );
                },
              ),
            ),
            if (issue != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
                child: Text(
                  _issue(issue),
                  style: context.typography.supporting.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: issue == null
                      ? () => Navigator.pop(context, current)
                      : null,
                  child: Text(t('完成', 'Done')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
