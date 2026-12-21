part of 'runtime_view.dart';

typedef _Translate = String Function(String zh, String en);

// Dialog-local values are copied into the shared RuntimeDraft only on Apply.
class _RuntimeControl {
  _RuntimeControl(this.spec, this.value, this.t) {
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
    if (spec.rule) {
      final rule = splitRuntimeRule(text, classical: spec.classical);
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
  final dynamic value;
  final _Translate t;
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
  bool get ready => kind != 'bool' || flag != null;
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
      if (!spec.ruleTypes.contains(type)) {
        return fail(t('请选择规则类型', 'Choose a rule type'));
      }
      final payload = match.trim();
      if (type != 'MATCH' && payload.isEmpty) {
        return fail(t('请输入匹配条件', 'Enter a match'));
      }
      if (!spec.classical && (target.trim().isEmpty || target.contains(','))) {
        return fail(t('请填写有效目标', 'Enter a target'));
      }
      if (spec.fakeIpRule &&
          !{'fake-ip', 'real-ip'}.contains(target.toLowerCase())) {
        return fail(t('请选择地址类型', 'Choose an address type'));
      }
      if (!compositeRules.contains(type) &&
          type != 'MATCH' &&
          payload.contains(',')) {
        return fail(t('匹配条件中不能有逗号', 'Unexpected comma in match'));
      }
      if ({'SRC-PORT', 'DST-PORT', 'IN-PORT'}.contains(type) &&
          payload != '*' &&
          !validRuntimeRanges(payload, min: 0)) {
        return fail(t('端口范围无效', 'Invalid port range'));
      }
      if ({'IP-CIDR', 'IP-CIDR6', 'SRC-IP-CIDR'}.contains(type) &&
          !validRuntimeCidr(payload)) {
        return fail(t('请输入有效的 CIDR 网段', 'Enter a valid CIDR'));
      }
      final next = (type: type, match: match, target: target, flags: flags);
      if (value is String &&
          next == splitRuntimeRule(value, classical: spec.classical)) {
        return value;
      }
      return [
        type,
        if (type != 'MATCH') payload,
        if (!spec.classical) target.trim(),
        if (!compositeRules.contains(type) &&
            type != 'MATCH' &&
            flags.trim().isNotEmpty)
          flags.trim(),
      ].join(',');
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
    if (spec.endpoint && raw.isNotEmpty) {
      final split = raw.lastIndexOf(':');
      final port = int.tryParse(raw.substring(split + 1), radix: 10);
      if (split < 0 ||
          port == null ||
          port < 1 ||
          port > 65535 ||
          (raw.substring(0, split).contains(':') && !raw.startsWith('['))) {
        return fail(
          t('请填写地址和端口，例如 127.0.0.1:1053', 'Use host:port, e.g. 127.0.0.1:1053'),
        );
      }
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
          spec.pattern == 'proxies/*/ports' && raw.contains('/') ||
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
    if ((spec.references != null ||
            spec.namedParent && spec.path.last == 'name') &&
        raw.isEmpty) {
      return fail(_required);
    }
    return text;
  }

  Widget build(BuildContext c, StateSetter redraw) {
    void change(VoidCallback update) => redraw(() {
      update();
      error = null;
    });

    Widget select(
      String label,
      String current,
      Iterable<String> values,
      ValueChanged<String> assign, {
      Map<String, String> labels = const {},
    }) {
      final options = {...values, if (current.isNotEmpty) current};
      return DropdownButton<String>(
        isExpanded: true,
        hint: Text(label, overflow: TextOverflow.ellipsis),
        value: options.contains(current) ? current : null,
        items: [
          for (final option in options)
            DropdownMenuItem(
              value: option,
              child: Text(
                labels[option] ?? (option.isEmpty ? t('关闭', 'Off') : option),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (v) {
          if (v != null) change(() => assign(v));
        },
      );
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
      decoration: InputDecoration(
        labelText: label,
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
                ? t('写入后可逐项编辑列表', 'Edit list items after applying')
                : t('写入后可逐项编辑字段', 'Edit fields after applying'),
            style: c.typography.supporting,
          )
        else if (kind == 'bool' &&
            value is! bool &&
            !(spec.decoder && value is int && spec.schema == 'bool'))
          DropdownButton<bool>(
            isExpanded: true,
            value: flag,
            hint: Text(t('请选择开或关', 'Choose on or off')),
            items: [
              DropdownMenuItem(value: true, child: Text(t('开启', 'On'))),
              DropdownMenuItem(value: false, child: Text(t('关闭', 'Off'))),
            ],
            onChanged: (v) => change(() => flag = v),
          )
        else if (kind == 'bool')
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(flag == true ? t('开启', 'On') : t('关闭', 'Off')),
            value: flag!,
            onChanged: (v) => change(() => flag = v),
          )
        else if (kind != 'null' && spec.rule) ...[
          select(t('规则类型', 'Rule type'), type, spec.ruleTypes, (v) => type = v),
          if (type != 'MATCH')
            input(
              'match-$_selection',
              t('匹配条件', 'Match'),
              match,
              (v) => match = v,
              suggestions: type == 'RULE-SET'
                  ? spec.names('rule-providers')
                  : null,
            ),
          if (spec.fakeIpRule)
            select(t('地址类型', 'Address type'), target, [
              'fake-ip',
              'real-ip',
            ], (v) => target = v)
          else if (!spec.classical)
            input(
              'target-$_selection',
              t('目标', 'Target'),
              target,
              (v) => target = v,
              suggestions: type == 'SUB-RULE'
                  ? spec.names('sub-rules')
                  : spec.targets,
            ),
          if (!spec.fakeIpRule &&
                  type != 'MATCH' &&
                  !compositeRules.contains(type) ||
              flags.isNotEmpty)
            input(
              'flags',
              t('附加参数', 'Parameters'),
              flags,
              (v) => flags = v,
              hint: 'no-resolve',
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
        ] else if (options != null)
          select(t('请选择', 'Select'), text, options, (v) => text = v)
        else if (kind != 'null')
          input(
            'value-$_selection',
            spec.port
                ? t('端口', 'Port')
                : spec.range
                ? t('端口或范围', 'Port or range')
                : spec.endpoint
                ? t('地址与端口', 'Host and port')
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
