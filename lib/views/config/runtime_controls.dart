part of 'runtime_view.dart';

typedef RuntimeTranslate = String Function(String zh, String en);

// The same scalar accepts a file path or an inline certificate / key.
// Do not enable multi-line input for ordinary passwords or HTTP headers.
bool _headerValue(RuntimeFieldSpec spec) => spec.parent
    .split('/')
    .any(
      (part) => const {
        'header',
        'headers',
        'ws-headers',
      }.contains(part.toLowerCase().replaceAll('_', '-').replaceAll('ſ', 's')),
    );

bool _blockSecret(RuntimeFieldSpec spec) {
  if (!_secret(spec.path) || _headerValue(spec)) return false;
  final name = spec.path.last
      .toLowerCase()
      .replaceAll('_', '-')
      .replaceAll('ſ', 's');
  // User-named members (e.g. a listener account named "key") are
  // not certificates. Only statically declared options may accept PEM.
  final declared = runtimeFieldsFor(
    spec.root,
    spec.path.sublist(0, spec.path.length - 1),
  );
  return declared[name] == 'string' &&
      const {
        'ca',
        'cert',
        'certificate',
        'client-auth-cert',
        'private-key',
        'public-key',
        'local-private-key',
        'local-public-key',
        'key',
        'ech-key',
        'tls-auth',
        'tls-crypt',
        'tls-crypt-v2',
      }.contains(name);
}

bool _hasBreak(String value) => value.contains('\n') || value.contains('\r');

/// Dialog-local values are copied into the shared RuntimeDraft only on Apply.
class RuntimeFieldControl {
  RuntimeFieldControl(
    this.spec,
    this.value,
    this.t, {
    this.predicateDepth = 0,
  }) {
    final schema = spec.schema;
    kind = switch (value) {
      bool _ => 'bool',
      int _ => 'int',
      num _ => 'number',
      Map _ => 'map',
      List _ => 'list',
      String _ => 'string',
      _ => schema == null || schema == 'any' ? 'string' : schema,
    };
    if ((schema == null || schema == 'any') &&
        value == null &&
        !spec.multiple &&
        containsPath(spec.root, spec.path)) {
      kind = 'null';
    }
    if (value is bool) flag = value;
    // Protocol decoders permit numeric booleans and quoted integers. Keep
    // their original YAML representation until the user actually changes it.
    if (spec.decoder && schema == 'bool' && value is int) {
      kind = 'bool';
      flag = value != 0;
    }
    if (spec.decoder && schema == 'int' && value is String) kind = 'int';
    if (spec.decoder && schema == 'string' && value is num) kind = 'string';
    if (value != null && value is! Map && value is! List) {
      text = value.toString();
    }
    if (_packetChoice) {
      // Even a weak or unknown scalar must go through the same safe menu.
      kind = spec.packetVersion ? 'int' : 'string';
      if (spec.packetVersion && !_hasPacketValue) text = '0';
    }
    if (spec.rule) {
      final rule = splitRuntimeRule(text, classical: noTarget);
      type = rule.type;
      match = rule.match;
      target = rule.target;
      flags = rule.flags;
    }
    if (spec.resolver) {
      final split = text.indexOf('://');
      if (split >= 0) {
        scheme = text.substring(0, split);
        text = text.substring(split + 3);
      }
    }
  }
  static const _factors = {
    'ns': 1,
    'µs': 1000,
    'ms': 1000000,
    's': 1000000000,
    'min': 60000000000,
    'h': 3600000000000,
  };
  late String? timeUnit = spec.unit;
  int get factor => _factors[timeUnit]! ~/ _factors[spec.unit]!;
  final RuntimeFieldSpec spec;
  final int predicateDepth;
  bool get noTarget => predicateDepth > 0 || spec.classical;
  Iterable<String> get ruleTypes =>
      predicateDepth == 0 ? spec.ruleTypes : spec.conditionTypes;
  RuntimeRuleError? get unsupported {
    if (!spec.rule || value is! String) return null;
    final rule = splitRuntimeRule(value, classical: noTarget);
    final reason = runtimeRuleError(spec, rule, depth: predicateDepth);
    return reason == RuntimeRuleError.unsupported ||
            reason == RuntimeRuleError.parameters
        ? reason
        : null;
  }

  final _ruleDrafts = <String, RuntimeRule>{};
  void selectRule(String next) {
    _ruleDrafts[type] = (
      type: type,
      match: match,
      target: target,
      flags: flags,
    );
    final previous = _ruleDrafts[next];
    match = previous?.match ?? '';
    flags = previous?.flags ?? '';
    target =
        previous?.target ??
        (type == 'SUB-RULE' || next == 'SUB-RULE' ? '' : target);
    type = next;
    _selection++;
  }

  final dynamic value;
  final RuntimeTranslate t;
  late String kind;
  bool? flag;
  bool hidden = true;
  String text = '', type = '', match = '', target = '', flags = '', scheme = '';
  String? error;
  final errorKey = GlobalKey();
  void revealError() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (errorKey.currentContext case final c?) {
        Scrollable.ensureVisible(c, alignment: 0.7);
      }
    });
  }

  bool get create =>
      kind == 'map' && value == null && (spec.named || spec.provider);

  // The menu never contains the literal value of an unknown option.
  // A stored null, an absent key and an explicit empty encoding are distinct.
  static const _keepPacket = 'keep-original';
  late final bool _packetChoice =
      value is! Map &&
      value is! List &&
      (spec.packetVersion || spec.packetEncoding || spec.packetRelay);
  late final bool _hasPacketValue =
      value != null || containsPath(spec.root, spec.path);
  late final bool _opaquePacketFlag =
      value is! bool &&
      value is! int &&
      value is! Map &&
      value is! List &&
      spec.packetFlag &&
      _hasPacketValue;
  bool _pickedPacket = false;
  bool get _packetUnchanged =>
      _hasPacketValue &&
      (value == null
          ? !_pickedPacket && text.isEmpty
          : value.toString() == text);
  bool get _waitingForPacketChoice =>
      _packetChoice &&
      !spec.packetVersion &&
      !_hasPacketValue &&
      !_pickedPacket &&
      text.isEmpty;
  bool get ready =>
      unsupported == null &&
      (kind != 'bool' || flag != null || _opaquePacketFlag) &&
      !_waitingForPacketChoice;
  String get _required => t('请填写此项', 'Required');
  String get _invalidPort =>
      t('请输入 1 至 65535 的端口', 'Enter a port from 1 to 65535');

  static const _schemes = [
    '',
    'udp',
    'tcp',
    'tls',
    'https',
    'quic',
    'http',
    'system',
    'dhcp',
    'rcode',
    'tailscale',
    'ts',
    'easytier',
    'et',
  ];
  static const _rcodes = [
    'success',
    'format_error',
    'server_failure',
    'name_error',
    'not_implemented',
    'refused',
  ];

  dynamic parse() {
    error = null;
    dynamic fail(String message) {
      error = message;
      return null;
    }

    if (_opaquePacketFlag) return flag ?? value;
    if (_packetChoice) {
      if (_packetUnchanged) return value;
      if (_waitingForPacketChoice || !spec.choices!.contains(text)) {
        return fail(t('请选择一项', 'Select an option'));
      }
      return spec.packetVersion ? int.parse(text) : text;
    }
    if (create) {
      if (type.isEmpty) return fail(t('请选择类型', 'Choose a type'));
      final name = text.trim();
      if (spec.named) {
        if (name.isEmpty) return fail(t('请输入名称', 'Enter a name'));
        final list = valueAt(spec.root, spec.path.take(spec.path.length - 1));
        if (list is List &&
            list.whereType<Map>().any((e) => e['name'] == name)) {
          return fail(t('名称已存在', 'Name already exists'));
        }
      }
      return <String, dynamic>{if (spec.named) 'name': name, 'type': type};
    }
    if (kind == 'list') {
      if (value is List) return value;
      return <dynamic>[
        if (spec.multiple && value is String && value.isNotEmpty) value,
      ];
    }
    if (kind == 'map') return value is Map ? value : <String, dynamic>{};
    if (kind == 'null') return null;
    if (kind == 'bool') {
      if (spec.decoder && value is int && flag == (value != 0)) return value;
      return flag;
    }
    if (spec.decoder &&
        (spec.schema == 'int' && value is String ||
            spec.schema == 'string' && value is num) &&
        text == value?.toString() &&
        (spec.unit == null || factor == 1)) {
      return value;
    }
    if (spec.rule) {
      if (unsupported case final issue?) return fail(_ruleMessage(t, issue));
      if (!ruleTypes.contains(type)) {
        return fail(t('请选择规则类型', 'Choose a rule type'));
      }
      final next = (
        type: type,
        match: match.trim(),
        target: target.trim(),
        flags: flags.trim(),
      );
      final issue = runtimeRuleError(spec, next, depth: predicateDepth);
      if (issue != null) return fail(_ruleMessage(t, issue));
      if (value is String &&
          next == splitRuntimeRule(value, classical: noTarget)) {
        return value;
      }
      return [
        type,
        if (type != 'MATCH') next.match,
        if (!noTarget) next.target,
        if (next.flags.isNotEmpty) next.flags,
      ].join(',');
    }
    if (kind == 'string' &&
        text != value &&
        _hasBreak(text) &&
        _headerValue(spec)) {
      return fail(t('请求头不能含换行。', 'Headers must not contain line breaks.'));
    }
    // Some IMEs commit pasted text as a single keyboard update, bypassing
    // the paste action. A single-line password field filters LF first.
    // Never accept a newly flattened PEM as if it were a file path.
    if (kind == 'string' &&
        text != value &&
        _blockSecret(spec) &&
        text.contains('-----BEGIN ') &&
        !text.contains('\n')) {
      return fail(
        t(
          '缺少换行。请用“粘贴原文”重新粘贴，或显示后逐行编辑。',
          'Missing line breaks. Use Paste original or show the text to edit multiple lines.',
        ),
      );
    }
    final raw = text.trim();
    if (spec.resolver) {
      if (!_schemes.contains(scheme)) {
        return fail(t('请选择解析协议', 'Choose a DNS transport'));
      }
      if (scheme == 'rcode' && !_rcodes.contains(raw.split('#').first)) {
        return fail(t('请选择返回码', 'Choose a response code'));
      }
      if (!{'system', 'dhcp', 'rcode'}.contains(scheme)) {
        final uri = Uri.tryParse('udp://$raw');
        if (uri == null ||
            uri.host.isEmpty ||
            raw.split('#').first.contains(RegExp(r'\s')) ||
            (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
          return fail(t('请输入有效的解析地址', 'Enter a DNS address'));
        }
      }
      return scheme.isEmpty ? raw : '$scheme://$raw';
    }
    if (spec.choices case final options?) {
      if (!options.contains(text) && text != value) {
        return fail(t('请选择有效选项', 'Choose an option'));
      }
      return text;
    }
    if (spec.endpoint && raw.isNotEmpty && !validRuntimeEndpoint(raw)) {
      return fail(
        t('请填写地址和端口，例如 127.0.0.1:1053', 'Use host:port, e.g. 127.0.0.1:1053'),
      );
    }
    if (spec.pattern == 'proxies/*/server' && !validRuntimeHost(raw)) {
      return fail(t('请输入主机名或 IP 地址', 'Enter a hostname or IP address'));
    }
    if (spec.pattern == 'listeners/*/listen' &&
        raw.isNotEmpty &&
        !validRuntimeIp(raw)) {
      return fail(t('请输入监听 IP 地址', 'Enter a listen IP address'));
    }
    if (spec.tunRange) {
      if (!RegExp(r'^\d+:\d+$').hasMatch(raw) ||
          !validRuntimeRanges(raw.replaceAll(':', '-'), min: 0)) {
        return fail(t('请输入起止端口，例如 8000:8100', 'Use start:end, e.g. 8000:8100'));
      }
      return raw;
    }
    if (spec.pattern == 'proxies/*/port-range' &&
        !RegExp(r'^\d+-\d+$').hasMatch(raw)) {
      return fail(t('请输入起止端口，例如 8000-8100', 'Use start-end, e.g. 8000-8100'));
    }
    if (spec.range) {
      if (!validRuntimeRanges(raw) ||
          spec.pattern == 'proxies/*/ports' &&
              spec.datagramType != 'hysteria2' &&
              raw.contains('/') ||
          spec.pattern.startsWith('sniffer/') && raw.contains(RegExp('[,/]'))) {
        final hint = spec.rangeHint;
        return fail(t('端口范围无效，例如 $hint', 'Invalid port range. Use $hint'));
      }
      return kind == 'int' ? int.tryParse(raw, radix: 10) ?? raw : raw;
    }
    if (spec.port) {
      final number = int.tryParse(raw, radix: 10);
      final min =
          spec.path.length == 1 ||
              spec.pattern == 'proxies/*/port' &&
                  const {'mieru', 'hysteria2'}.contains(spec.datagramType) ||
              {
                'proxies/*/primary-port',
                'proxies/*/secondary-port',
              }.contains(spec.pattern)
          ? 0
          : 1;
      if (number == null || number < min || number > 65535) {
        return fail(
          min == 1
              ? _invalidPort
              : t('端口范围为 0 至 65535', 'Port must be 0 to 65535'),
        );
      }
      return number;
    }
    if (spec.behavior == 'ipcidr' ||
        {
          'dns/fake-ip-range',
          'dns/fake-ip-range6',
          'dns/fallback-filter/ipcidr/*',
          'lan-allowed-ips/*',
          'lan-disallowed-ips/*',
          'skip-auth-prefixes/*',
        }.contains(spec.pattern)) {
      final version = switch (spec.pattern) {
        'dns/fake-ip-range' => 4,
        'dns/fake-ip-range6' => 6,
        _ => null,
      };
      if (!validRuntimeCidr(raw, version: version)) {
        return fail(t('请输入有效的 CIDR 网段', 'Enter a valid CIDR'));
      }
    }
    if (spec.pattern == 'proxies/*/hop-interval' && spec.schema == 'string') {
      if (!validRuntimeRanges(raw, min: 0, max: 9223372036) ||
          raw.contains(RegExp('[,/]'))) {
        return fail(
          t('请输入秒数或范围，例如 10-30', 'Enter seconds or a range such as 10-30'),
        );
      }
      return raw;
    }
    if (kind == 'int' || spec.unit != null) {
      final number = int.tryParse(raw, radix: 10);
      if (number == null) return fail(t('请输入整数', 'Enter an integer'));
      if (spec.unit != null && number < 0) {
        return fail(t('时间不能小于零', 'Time cannot be negative'));
      }
      if (spec.unit != null &&
          number > 9223372036854775807 ~/ _factors[timeUnit]!) {
        return fail(t('时间超出范围', 'Time is out of range'));
      }
      final result = spec.unit == null ? number : number * factor;
      if (spec.pattern == 'proxy-groups/*/tolerance' && result > 65535) {
        return fail(t('容差不能超过 65535 毫秒', 'Maximum tolerance is 65535 ms'));
      }
      return result;
    }
    if (kind == 'number') {
      final number = double.tryParse(raw);
      if (number == null || !number.isFinite) {
        return fail(t('请输入有效数字', 'Enter a finite number'));
      }
      return number;
    }
    if (groupReferenceProblem(spec, text) case final problem?) {
      return fail(
        problem == ProtocolProblem.cycle
            ? t('成员会使代理组循环引用', 'This member creates a group cycle')
            : t('请从草稿中选择有效引用', 'Choose an available reference from this draft'),
      );
    }
    if ((spec.references != null ||
            spec.namedParent && spec.path.last == 'name') &&
        raw.isEmpty) {
      return fail(_required);
    }
    return text;
  }

  Widget build(
    BuildContext c,
    StateSetter redraw, {
    String? switchLabel,
    bool negativeFlag = false,
    bool simple = false,
  }) {
    void change(VoidCallback update) => redraw(() {
      update();
      error = null;
    });

    Widget menu<T extends Object>(
      String hint,
      T? current,
      Map<T, String> labels,
      ValueChanged<T> assign,
    ) {
      final theme = SurgeTheme.of(c);
      final wrap = simple || _packetChoice;
      Widget option(String text, {bool selected = false}) {
        final label = Text(
          text,
          overflow: wrap ? TextOverflow.clip : TextOverflow.ellipsis,
          style: selected ? const TextStyle(fontWeight: FontWeight.w600) : null,
        );
        if (!selected) return label;
        return Semantics(
          selected: true,
          child: Row(
            children: [
              Flexible(child: label),
              const SizedBox(width: 6),
              ExcludeSemantics(
                child: SlIcon(
                  SurgeIcons.confirm,
                  size: 16,
                  color: theme.textPrimary,
                ),
              ),
            ],
          ),
        );
      }

      return ButtonTheme(
        alignedDropdown: true,
        child: DropdownButton<T>(
          isExpanded: true,
          borderRadius: BorderRadius.circular(16),
          dropdownColor: theme.card,
          itemHeight: wrap ? null : kMinInteractiveDimension,
          hint: Text(hint, overflow: TextOverflow.ellipsis),
          value: current,
          selectedItemBuilder: simple
              ? (context) => [
                  for (final label in labels.values)
                    DropdownMenuItem<T>(child: option(label)),
                ]
              : null,
          items: [
            for (final entry in labels.entries)
              DropdownMenuItem<T>(
                value: entry.key,
                child: option(
                  entry.value,
                  selected: simple && current == entry.key,
                ),
              ),
          ],
          onChanged: (v) {
            if (v != null) change(() => assign(v));
          },
        ),
      );
    }

    Widget select(
      String label,
      String? current,
      Iterable<String> values,
      ValueChanged<String> assign, {
      Map<String, String> labels = const {},
    }) {
      final options = {
        ...values,
        if (current != null && current.isNotEmpty) current,
      };
      return menu<String>(label, options.contains(current) ? current : null, {
        for (final option in options)
          option: labels[option] ?? (option.isEmpty ? t('关闭', 'Off') : option),
      }, assign);
    }

    Widget input(
      String key,
      String label,
      String current,
      ValueChanged<String> assign, {
      bool numeric = false,
      bool secret = false,
      String? hint,
      String? unit,
      List<String>? suggestions,
    }) => TextFormField(
      key: ValueKey('runtime-$key'),
      initialValue: current,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      obscureText: secret && hidden,
      enableSuggestions: false,
      autocorrect: false,
      enableIMEPersonalizedLearning: !secret,
      decoration: InputDecoration(
        labelText: simple && key.startsWith('value-') ? null : label,
        hintText: hint,
        suffixText: unit,
        suffixIcon: secret
            ? IconButton(
                tooltip: hidden ? t('显示', 'Show') : t('隐藏', 'Hide'),
                icon: SlIcon(
                  hidden ? SurgeIcons.visibility : SurgeIcons.visibilityOff,
                ),
                onPressed: () => change(() => hidden = !hidden),
              )
            : suggestions != null && suggestions.isNotEmpty
            ? IconButton(
                tooltip: t('从草稿选择', 'Choose from draft'),
                icon: const SlIcon(SurgeIcons.down),
                onPressed: () async {
                  final name = await _chooseReference(c, label, suggestions);
                  if (name == null || !c.mounted) return;
                  change(() {
                    assign(name);
                    _selection++;
                  });
                },
              )
            : null,
      ),
      onChanged: assign,
    );

    if (unsupported case final reason?) {
      return Text(_ruleMessage(t, reason), style: c.typography.supporting);
    }
    final types = {
      'string': t('文本', 'String'),
      'bool': t('开关', 'Boolean'),
      'int': t('整数', 'Integer'),
      'number': t('小数', 'Number'),
      'list': t('列表', 'List'),
      'map': t('对象', 'Map'),
      'null': 'null',
    };
    final generic = spec.schema == null || spec.schema == 'any';
    final newMulti = spec.multiple && value is! List;
    final options = spec.choices;
    final opaquePacket =
        _packetChoice &&
        _hasPacketValue &&
        !options!.contains(value?.toString());
    final unit = switch (timeUnit) {
      'ns' => t('纳秒', 'ns'),
      'µs' => t('微秒', 'µs'),
      'ms' => t('毫秒', 'ms'),
      's' => t('秒', 's'),
      'min' => t('分钟', 'min'),
      'h' => t('小时', 'h'),
      _ => spec.unit,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (newMulti)
          select(
            t('值类型', 'Value type'),
            kind,
            ['string', 'list'],
            (v) => kind = v,
            labels: types,
          )
        else if (generic && !spec.multiple)
          select(
            t('值类型', 'Value type'),
            kind,
            types.keys,
            (v) => kind = v,
            labels: types,
          ),
        if (create) ...[
          if (spec.named) input('name', t('名称', 'Name'), text, (v) => text = v),
          select(
            t('请选择类型', 'Choose a type'),
            type,
            spec.protocols,
            (v) => type = v,
          ),
        ] else if (kind == 'list' || kind == 'map')
          Text(
            kind == 'list'
                ? t('确定后可逐项编辑列表。', 'Choose OK to edit the list.')
                : t('确定后可逐项编辑设置。', 'Choose OK to edit these settings.'),
            style: c.typography.supporting,
          )
        else if (_opaquePacketFlag)
          select(
            t('请选择', 'Select'),
            flag?.toString() ?? _keepPacket,
            const [_keepPacket, 'true', 'false'],
            (v) => flag = bool.tryParse(v),
            labels: {
              _keepPacket: t('保留原值', 'Keep original'),
              'true': t('开启', 'On'),
              'false': t('关闭', 'Off'),
            },
          )
        else if (kind == 'bool' &&
            value is! bool &&
            !(spec.decoder && value is int && spec.schema == 'bool'))
          menu<bool>(
            negativeFlag ? t('请选择', 'Select') : t('请选择开或关', 'Choose on or off'),
            flag,
            {
              true: negativeFlag ? t('禁用', 'Disable') : t('开启', 'On'),
              false: negativeFlag ? t('允许', 'Allow') : t('关闭', 'Off'),
            },
            (v) => flag = v,
          )
        else if (kind == 'bool')
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              inactiveTrackColor: simple
                  ? SurgeTheme.of(c).textSecondary.withValues(alpha: 0.36)
                  : null,
              inactiveThumbColor: simple
                  ? SurgeTheme.of(c).textSecondary
                  : null,
              title: Text(
                switchLabel ?? (flag == true ? t('开启', 'On') : t('关闭', 'Off')),
              ),
              value: flag!,
              onChanged: (v) => change(() => flag = v),
            ),
          )
        else if (kind != 'null' && spec.rule) ...[
          select(t('规则类型', 'Rule type'), type, ruleTypes, selectRule),
          if (logicalRules.contains(type) && predicateDepth < 64)
            TextButton(
              onPressed: () async {
                final children = runtimeConditions(type, match);
                if (match.isNotEmpty && children == null) {
                  redraw(
                    () => error = _ruleMessage(t, RuntimeRuleError.unsupported),
                  );
                  return;
                }
                final updated = await Navigator.of(c).push<String>(
                  MaterialPageRoute(
                    builder: (_) => _ConditionPage(this, children ?? []),
                  ),
                );
                if (updated == null || !c.mounted) return;
                change(() {
                  match = updated;
                  _selection++;
                });
              },
              child: Text(t('编辑条件', 'Edit conditions')),
            ),
          if (type == 'NETWORK')
            select(t('网络', 'Network'), match, ['TCP', 'UDP'], (v) => match = v)
          else if (type != 'MATCH')
            input(
              'match-$_selection',
              switch (type) {
                'IN-PORT' ||
                'SRC-PORT' ||
                'DST-PORT' => t('端口或范围', 'Port or range'),
                'IP-CIDR' ||
                'IP-CIDR6' ||
                'SRC-IP-CIDR' ||
                'IP-SUFFIX' ||
                'SRC-IP-SUFFIX' => t('CIDR 网段', 'CIDR'),
                'RULE-SET' => t('规则提供方', 'Rule provider'),
                'DOMAIN-REGEX' ||
                'PROCESS-PATH-REGEX' ||
                'PROCESS-NAME-REGEX' => t('正则表达式', 'Regular expression'),
                'DSCP' => 'DSCP · 0–63',
                _ => t('匹配条件', 'Match'),
              },
              match,
              (v) => match = v,
              suggestions: type == 'RULE-SET'
                  ? spec.names('rule-providers')
                  : type == 'IN-TYPE'
                  ? runtimeInboundTypes
                  : null,
            ),
          if (spec.fakeIpRule)
            select(t('地址类型', 'Address type'), target, [
              'fake-ip',
              'real-ip',
            ], (v) => target = v)
          else if (!noTarget)
            input(
              'target-$_selection',
              t('目标', 'Target'),
              target,
              (v) => target = v,
              suggestions: type == 'SUB-RULE'
                  ? spec.names('sub-rules')
                  : spec.targets,
            ),
          if (!spec.fakeIpRule && parameterRules.contains(type))
            for (final option in const ['no-resolve', 'src'])
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: flags.split(',').contains(option),
                title: Text(option),
                onChanged: (enabled) => change(() {
                  final options = flags
                      .split(',')
                      .where((s) => s.isNotEmpty)
                      .toSet();
                  if (enabled == true) {
                    options.add(option);
                  } else {
                    options.remove(option);
                  }
                  flags = options.join(',');
                }),
              ),
        ] else if (kind != 'null' && spec.resolver) ...[
          select(
            t('解析协议', 'DNS transport'),
            scheme,
            _schemes,
            (v) => scheme = v,
            labels: {'': t('默认 UDP', 'Default UDP')},
          ),
          input(
            'resolver-$_selection',
            t('地址与参数', 'Address and options'),
            text,
            (v) => text = v,
            suggestions: scheme == 'rcode' ? _rcodes : null,
            secret: scheme != 'rcode',
          ),
        ] else if (_packetChoice && options != null)
          select(
            t('请选择', 'Select'),
            _waitingForPacketChoice
                ? null
                : opaquePacket && _packetUnchanged
                ? _keepPacket
                : text,
            [...options, if (opaquePacket) _keepPacket],
            (v) {
              _pickedPacket = v != _keepPacket;
              text = _pickedPacket ? v : value?.toString() ?? '';
            },
            labels: {
              for (final v in options)
                v:
                    spec.packetChoiceLabel(v, t) ??
                    (v.isEmpty ? t('自动', 'Auto') : v),
              if (opaquePacket) _keepPacket: t('保留原值', 'Keep original'),
            },
          )
        else if (options != null)
          select(
            t('请选择', 'Select'),
            text,
            options,
            (v) => text = v,
            labels: {
              for (final v in options) v: ?_settingOption(spec.pattern, v, t),
              if (spec.datagramObfs) '': t('无', 'None'),
              if ((_secret(spec.path) ||
                      spec.datagramChoice ||
                      spec.accountChoices != null) &&
                  text.isNotEmpty &&
                  !options.contains(text))
                text: t('保留原值', 'Keep original'),
            },
          )
        else if (kind == 'string' && _blockSecret(spec))
          _RuntimeSecretBlock(
            key: ValueKey('runtime-value-$_selection'),
            initialValue: text,
            t: t,
            onChanged: (v) {
              text = v;
              if (error != null) change(() {});
            },
          )
        else if (kind != 'null')
          input(
            'value-$_selection',
            spec.port
                ? t('端口', 'Port')
                : spec.range
                ? t('端口或范围', 'Port or range')
                : spec.endpoint
                ? t('地址与端口', 'Host and port')
                : spec.pattern == 'proxies/*/server'
                ? t('主机名或 IP 地址', 'Hostname or IP')
                : spec.pattern == 'listeners/*/listen'
                ? t('监听 IP 地址', 'Listen IP address')
                : t('设置值', 'Value'),
            text,
            (v) => text = v,
            unit: unit,
            suggestions: spec.references,
            numeric: spec.port || kind == 'int' && !spec.range,
            hint: spec.rangeHint,
            secret: _secret(spec.path),
          ),
        if (timeUnit != null && spec.unit != 'h' && spec.schema == 'int')
          select(
            t('输入单位', 'Input unit'),
            timeUnit!,
            _factors.keys.where(
              (key) => _factors[key]! >= _factors[spec.unit]!,
            ),
            (v) => timeUnit = v,
          ),
        if (spec.path.length == 1 && spec.port)
          Text(
            spec.pattern == 'mixed-port'
                ? t('0 表示自动分配', '0 selects a free port')
                : t('0 表示关闭监听', '0 disables this listener'),
            style: c.typography.supporting,
          ),
        if (error != null)
          Text(
            error!,
            key: errorKey,
            style: c.typography.supporting.copyWith(
              color: Theme.of(c).colorScheme.error,
            ),
          ),
      ],
    );
  }

  // Large provider sets should not create thousands of menu widgets.
  Future<String?> _chooseReference(
    BuildContext context,
    String title,
    List<String> choices,
  ) {
    final names = choices.toSet().toList();
    var matches = names;
    return showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, refresh) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: double.maxFinite,
            height: MediaQuery.sizeOf(c).height * 0.45,
            child: Column(
              children: [
                TextField(
                  decoration: InputDecoration(
                    hintText: t('搜索名称', 'Search names'),
                  ),
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  autocorrect: false,
                  onChanged: (text) => refresh(() {
                    final query = text.trim().toLowerCase();
                    matches = names
                        .where((name) => name.toLowerCase().contains(query))
                        .toList();
                  }),
                ),
                Expanded(
                  child: matches.isEmpty
                      ? Center(child: Text(t('没有匹配项', 'No matches')))
                      : ListView.builder(
                          itemCount: matches.length,
                          itemBuilder: (c, i) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              matches[i],
                              style: c.typography.rowTitle,
                            ),
                            onTap: () => Navigator.pop(c, matches[i]),
                          ),
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(t('取消', 'Cancel')),
            ),
          ],
        ),
      ),
    );
  }

  int _selection = 0;
}

// Flutter requires obscureText fields to be single-line, and runs its LF
// filter before custom formatters. Route paste through the local controller.
// A masked multiline block is never sent to the IME as an editable path.
class _RuntimeSecretBlock extends StatefulWidget {
  const _RuntimeSecretBlock({
    super.key,
    required this.initialValue,
    required this.t,
    required this.onChanged,
  });

  final String initialValue;
  final RuntimeTranslate t;
  final ValueChanged<String> onChanged;

  @override
  State<_RuntimeSecretBlock> createState() => _RuntimeSecretBlockState();
}

class _RuntimeSecretBlockState extends State<_RuntimeSecretBlock> {
  bool _hidden = true;
  String? _notice;
  late String _raw = widget.initialValue;
  bool get _maskedBlock => _hidden && _hasBreak(_raw);
  String get _display => _maskedBlock ? '••••••' : _raw;
  late final _controller = TextEditingController(text: _display);
  int _revision = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _show(bool visible) {
    setState(() {
      _revision++;
      _hidden = !visible;
      _notice = null;
      _controller.value = TextEditingValue(
        text: _display,
        selection: TextSelection.collapsed(offset: _display.length),
      );
    });
  }

  Future<void> _paste({bool replaceAll = false}) async {
    // Read only after a user gesture. Discard late responses if the sheet
    // closed, the user moved the cursor, or a newer edit won the race.
    final revision = ++_revision;
    final selection = _controller.selection;
    String? data;
    try {
      data = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {
      // An OS denial must not replace the previous value or expose details.
    }
    if (!mounted ||
        revision != _revision ||
        _controller.selection != selection ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    if (data == null || data.isEmpty) {
      setState(
        () => _notice = widget.t(
          '未读取到文本，原值保留。',
          'No text available. Original retained.',
        ),
      );
      return;
    }
    final replace = replaceAll || _maskedBlock || !selection.isValid;
    _raw = replace
        ? data
        : _raw.replaceRange(selection.start, selection.end, data);
    widget.onChanged(_raw);
    if (replaceAll || _hidden) {
      _show(false);
    } else {
      _controller.value = TextEditingValue(
        text: _raw,
        selection: TextSelection.collapsed(
          offset: replace ? _raw.length : selection.start + data.length,
        ),
      );
      setState(() => _notice = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Actions(
          actions: {
            PasteTextIntent: CallbackAction<PasteTextIntent>(
              onInvoke: (_) {
                unawaited(_paste());
                return null;
              },
            ),
          },
          child: TextField(
            controller: _controller,
            key: ValueKey((_hidden, _maskedBlock)),
            obscureText: _hidden,
            readOnly: _maskedBlock,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            smartDashesType: SmartDashesType.disabled,
            smartQuotesType: SmartQuotesType.disabled,
            maxLines: _hidden ? 1 : 6,
            minLines: _hidden ? 1 : 2,
            keyboardType: _hidden
                ? TextInputType.text
                : TextInputType.multiline,
            decoration: InputDecoration(
              labelText: t('设置值', 'Value'),
              helperText:
                  _notice ??
                  (_maskedBlock
                      ? t(
                          '已保留换行，显示后可编辑。',
                          'Line breaks preserved. Show to edit.',
                        )
                      : null),
              helperMaxLines: 3,
              suffixIcon: IconButton(
                tooltip: _hidden ? t('显示', 'Show') : t('隐藏', 'Hide'),
                icon: SlIcon(
                  _hidden ? SurgeIcons.visibility : SurgeIcons.visibilityOff,
                ),
                onPressed: () => _show(_hidden),
              ),
            ),
            contextMenuBuilder: (c, state) =>
                AdaptiveTextSelectionToolbar.buttonItems(
                  anchors: state.contextMenuAnchors,
                  buttonItems: [
                    for (final item in state.contextMenuButtonItems)
                      if (item.type == ContextMenuButtonType.paste)
                        item.copyWith(
                          onPressed: () {
                            state.hideToolbar();
                            unawaited(_paste());
                          },
                        )
                      else
                        item,
                  ],
                ),
            onChanged: (value) {
              _revision++;
              _raw = value;
              widget.onChanged(value);
              if (_notice != null) setState(() => _notice = null);
            },
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            onPressed: () => _paste(replaceAll: true),
            child: Text(t('粘贴原文', 'Paste original')),
          ),
        ),
      ],
    );
  }
}
