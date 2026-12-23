part of 'network_overview_card.dart';

class OverviewModuleBlock extends StatelessWidget {
  const OverviewModuleBlock({
    super.key,
    required this.layout,
    required this.module,
    this.preview = false,
    this.sample = false,
  }) : assert(!sample || preview);

  final DashboardResponsiveLayout layout;
  final DashboardModule module;
  final bool preview, sample;

  @override
  Widget build(BuildContext context) {
    if (module == DashboardModule.traffic) {
      return OverviewTrafficBlock(layout: layout, sample: preview && sample);
    }
    if (module == DashboardModule.exit) {
      return _ExitTile(layout: layout, preview: preview, sample: sample);
    }
    if (module == DashboardModule.latency) {
      return sample
          ? _StationGrid(
              layout: layout,
              results: {
                for (final (i, t) in NetworkDiagnosticTarget.all.indexed)
                  t.name: NetworkDiagnosticTargetState(
                    target: t,
                    latencyStatus: NetworkDiagnosticLatencyStatus.fresh,
                    latencyMs: const [68, 142, 103][i],
                    countryCode: const ['HK', 'JP', 'SG'][i],
                  ),
              },
              onRetest: null,
              direct: false,
            )
          : _OverviewLatencyHost(
              layout: layout,
              stationRow: true,
              modern: true,
              preview: preview,
            );
    }
    final padding = module.span == BentoSpan.half
        ? DashboardTileGrid.padding(layout)
        : EdgeInsets.symmetric(
            horizontal: layout.geometry(16),
            vertical: layout.geometry(14),
          );
    return Padding(
      padding: padding,
      child: DashboardModuleRow(
        module: module,
        layout: layout,
        preview: preview,
        sample: sample,
      ),
    );
  }
}

class OverviewTrafficBlock extends ConsumerWidget {
  const OverviewTrafficBlock({
    super.key,
    required this.layout,
    this.sample = false,
  });
  final DashboardResponsiveLayout layout;
  final bool sample;

  // This series is confined to the component library. Its preview uses the
  // actual dashboard chart, without listening to the session or its samples.
  static final _example = [
    for (final (up, down) in const [
      (4, 12),
      (28, 92),
      (12, 38),
      (8, 310),
      (63, 512),
      (38, 219),
      (9, 40),
      (16, 180),
      (24, 680),
      (57, 251),
      (84, 460),
      (24, 98),
      (13, 86),
      (25, 240),
      (78, 900),
      (258, 2450),
      (184, 1286),
      (39, 480),
      (13, 190),
      (18, 620),
      (12, 270),
      (40, 70),
      (6, 20),
      (9, 63),
      (5, 136),
      (10, 89),
      (39, 125),
      (64, 89),
      (7, 180),
      (9, 600),
      (23, 1650),
      (92, 1160),
      (79, 150),
      (40, 240),
      (62, 130),
      (18, 580),
      (128, 1843),
    ])
      Traffic(up: up * 1024, down: down * 1024),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active =
        sample ||
        (ref.watch(isStartProvider) && !ref.watch(isSmartStoppedProvider));
    final totals = sample
        ? const Traffic(up: 90596966, down: 1857574666)
        : ref.watch(totalTrafficProvider);
    final bool only = sample
        ? true
        : ref.watch(overviewTotalScopeProvider) ??
              ref.watch(
                appSettingProvider.select(
                  (settings) => settings.onlyStatisticsProxy,
                ),
              );
    final labels = context.appLocalizations;
    final surge = SurgeTheme.of(context);
    final palette = surge.semantic.palette;
    final up = palette.latencySlow;
    final down = palette.latencyGood;
    Widget amount(num n, bool upload, {bool rate = false}) {
      final v = n.traffic;
      final ink = rate && !active
          ? surge.textSecondary
          : upload
          ? up
          : down;
      return Expanded(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: upload ? Alignment.centerLeft : Alignment.centerRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SlIcon(
                upload ? SurgeIcons.arrowUp : SurgeIcons.arrowDown,
                size: rate ? 18 : 15,
                color: ink,
              ),
              const SizedBox(width: 2),
              overviewMetricText(
                number: v.value,
                unit: rate ? '${v.unit}/s' : v.unit,
                gap: 2.5,
                style: context.typography
                    .dashboardTraffic(rate: rate)
                    .copyWith(color: ink),
                unitStyle: context.typography
                    .dashboardTrafficUnit(rate: rate)
                    .copyWith(color: ink),
              ),
            ],
          ),
        ),
      );
    }

    final scope = Text(
      only ? labels.onlyStatisticsProxy : labels.includesDirectTraffic,
      style: context.typography.overviewTrafficNote.copyWith(
        color: surge.textSecondary,
      ),
    );
    final stack =
        layout.separateReadings ||
        Localizations.localeOf(context).languageCode != 'zh' ||
        layout.isCompact;
    final namedTile =
        DashboardBentoTileScope.present(context) &&
        !DashboardBentoTileScope.browsingOf(context);
    Widget trend(List<Traffic> samples, {required bool bounded}) {
      final speed = active && samples.isNotEmpty
          ? samples.last
          : const Traffic();
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      final chart = OverviewTrafficChart(
        samples: samples,
        connected: active,
        uploadColor: active ? up : surge.inactive,
        downloadColor: active ? down : surge.inactive,
      );
      return Column(
        mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Row(
            spacing: 10,
            children: [
              amount(speed.up, true, rate: true),
              if (namedTile && (bounded || !sample))
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      DashboardModule.traffic.label(zh),
                      style: context.typography.detailLabel.copyWith(
                        color: surge.textSecondary,
                      ),
                    ),
                  ),
                ),

              amount(speed.down, false, rate: true),
            ],
          ),
          if (bounded)
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: layout.geometry(stack ? 2 : 3),
                ),
                child: chart,
              ),
            )
          else
            Padding(
              padding: EdgeInsets.symmetric(vertical: layout.geometry(7)),
              child: SizedBox(height: layout.geometry(56), child: chart),
            ),
        ],
      );
    }

    final card = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: layout.geometry(16),
        vertical: layout.geometry(11),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bounded = constraints.hasTightHeight;
          final trendBlock = sample
              ? trend(_example, bounded: bounded)
              : ValueListenableBuilder<List<Traffic>>(
                  valueListenable: overviewTrafficHistory,
                  builder: (context, samples, _) =>
                      trend(samples, bounded: bounded),
                );
          return Column(
            mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
            children: [
              if (sample &&
                  !bounded &&
                  !DashboardBentoTileScope.browsingOf(context)) ...[
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    DashboardModule.traffic.label(
                      Localizations.localeOf(context).languageCode == 'zh',
                    ),
                    style: context.typography.cardTitle.copyWith(
                      color: surge.textPrimary,
                    ),
                  ),
                ),
                SizedBox(height: layout.geometry(10)),
                trendBlock,
              ] else if (bounded)
                Expanded(child: trendBlock)
              else
                trendBlock,
              Row(
                spacing: 6,
                children: [
                  amount(totals.up, true),
                  if (!stack)
                    scope
                  else if (bounded)
                    Flexible(
                      child: FittedBox(fit: BoxFit.scaleDown, child: scope),
                    ),
                  amount(totals.down, false),
                ],
              ),
              if (stack && !bounded)
                Padding(
                  padding: EdgeInsets.only(top: layout.geometry(4)),
                  child: scope,
                ),
            ],
          );
        },
      ),
    );
    if (sample) return card;
    return dashboardDetailTarget(
      context,
      DashboardModule.traffic,
      card,
      () {
        final zh = Localizations.localeOf(context).languageCode == 'zh';
        final window = visibleOverviewSamples(overviewTrafficHistory.value);
        String amountText(num bytes) =>
            '${bytes.traffic.value} ${bytes.traffic.unit}';
        return [
          (
            zh ? '统计范围' : 'Scope',
            only ? labels.onlyStatisticsProxy : labels.includesDirectTraffic,
          ),
          (zh ? '累计上传' : 'Uploaded', amountText(totals.up)),
          (zh ? '累计下载' : 'Downloaded', amountText(totals.down)),
          if (active && window.isNotEmpty) ...[
            for (final upload in [true, false])
              (
                upload
                    ? (zh ? '峰值上传' : 'Peak upload')
                    : (zh ? '峰值下载' : 'Peak download'),
                '${amountText(window.fold<num>(0, (n, t) => math.max(n, upload ? t.up : t.down)))}/s',
              ),
            (zh ? '图内样本' : 'Visible samples', '${window.length}'),
            for (final upload in [true, false])
              (
                upload
                    ? (zh ? '平均上传' : 'Mean upload')
                    : (zh ? '平均下载' : 'Mean download'),
                '${amountText((window.fold<num>(0, (n, t) => n + (upload ? t.up : t.down)) / window.length).round())}/s',
              ),
          ],
        ];
      },
      detail: () {
        final history = overviewTrafficHistory;
        final samples = visibleOverviewSamples(history.value);
        return _TrafficDetails(
          active: active,
          samples: samples,
          generation: history.generation,
          times: history.times.length == history.value.length
              ? history.times
                    .skip(history.times.length - samples.length)
                    .toList()
              : const [],
        );
      },
    );
  }
}

class _TrafficDetails extends ConsumerStatefulWidget {
  const _TrafficDetails({
    required this.active,
    required this.generation,
    required this.samples,
    required this.times,
  });
  final bool active;
  final int generation;
  final List<Traffic> samples;
  final List<DateTime> times;
  @override
  ConsumerState<_TrafficDetails> createState() => _TrafficDetailsState();
}

class _TrafficDetailsState extends ConsumerState<_TrafficDetails> {
  int? selected;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final palette = surge.semantic.palette;
    final samples = widget.samples;
    final index = selected ?? samples.length - 1;
    final style = context.typography.detailLabel.copyWith(
      fontFeatures: SlclashTypeScale.tabularFigures,
      color: surge.textSecondary,
    );
    String bytes(num n) => '${n.traffic.value} ${n.traffic.unit}';
    final stats =
        widget.active && widget.generation == overviewTrafficHistory.generation
        ? ref.watch(dashboardTrafficCompositionProvider)
        : null;
    final data = stats?.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.active && samples.isNotEmpty) ...[
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              void select(Offset local) {
                final next = overviewSampleIndex(
                  local.dx,
                  width,
                  samples.length,
                );
                if (next != selected) setState(() => selected = next);
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPressStart: (e) => select(e.localPosition),
                onLongPressMoveUpdate: (e) => select(e.localPosition),
                child: SizedBox(
                  height: 128,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      OverviewTrafficChart(
                        samples: samples,
                        connected: true,
                        uploadColor: palette.latencySlow,
                        downloadColor: palette.latencyGood,
                      ),
                      if (selected != null)
                        Positioned(
                          left: overviewSampleX(index, width, samples.length),
                          top: 0,
                          bottom: 0,
                          width: 1,
                          child: ColoredBox(color: surge.textSecondary),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          Wrap(
            spacing: 12,
            children: [
              if (widget.times.isNotEmpty)
                Text(
                  widget.times[index].toIso8601String().substring(11, 19),
                  style: style,
                ),
              Text(
                '↑ ${bytes(samples[index].up)}/s',
                style: style.copyWith(color: palette.latencySlow),
              ),
              Text(
                '↓ ${bytes(samples[index].down)}/s',
                style: style.copyWith(color: palette.latencyGood),
              ),
            ],
          ),
          if (selected == null)
            Text(zh ? '按住曲线查看采样点' : 'Hold to inspect a sample', style: style),
        ],
        const SizedBox(height: 16),
        Text(
          zh ? '流量构成' : 'Traffic breakdown',
          style: context.typography.rowTitle,
        ),
        if (data == null || data.proxy < 0 || data.total < data.proxy)
          Text(
            stats?.isLoading == true ? context.appLocalizations.loading : '—',
            style: style,
          )
        else
          Wrap(
            spacing: 12,
            children: [
              Text('${zh ? '代理' : 'Proxy'} ${bytes(data.proxy)}', style: style),
              Text(
                '${zh ? '直连' : 'Direct'} ${bytes(data.total - data.proxy)}',
                style: style,
              ),
              Text(
                '${zh ? '代理占比' : 'Proxy share'} ${data.total == 0 ? '—' : '${(100 * data.proxy / data.total).toStringAsFixed(1)}%'}',
                style: style,
              ),
            ],
          ),
      ],
    );
  }
}

String _region(String code, bool zh) {
  final c = code.toUpperCase();
  if (!zh) return c;
  return const {
        'HK': '香港',
        'MO': '澳门',
        'JP': '日本',
        'SG': '新加坡',
        'US': '美国',
        'KR': '韩国',
        'TW': '台湾',
        'CN': '中国',
        'DE': '德国',
        'GB': '英国',
        'FR': '法国',
        'CA': '加拿大',
        'AU': '澳大利亚',
        'IN': '印度',
        'NL': '荷兰',
      }[c] ??
      c;
}

// Simplified Chinese CLDR names with short local labels.
const _exitCountries = {
  'AD': '安道尔',
  'AE': '阿拉伯联合酋长国',
  'AF': '阿富汗',
  'AG': '安提瓜和巴布达',
  'AI': '安圭拉',
  'AL': '阿尔巴尼亚',
  'AM': '亚美尼亚',
  'AO': '安哥拉',
  'AQ': '南极洲',
  'AR': '阿根廷',
  'AS': '美属萨摩亚',
  'AT': '奥地利',
  'AU': '澳大利亚',
  'AW': '阿鲁巴',
  'AX': '奥兰群岛',
  'AZ': '阿塞拜疆',
  'BA': '波斯尼亚和黑塞哥维那',
  'BB': '巴巴多斯',
  'BD': '孟加拉国',
  'BE': '比利时',
  'BF': '布基纳法索',
  'BG': '保加利亚',
  'BH': '巴林',
  'BI': '布隆迪',
  'BJ': '贝宁',
  'BL': '圣巴泰勒米',
  'BM': '百慕大',
  'BN': '文莱',
  'BO': '玻利维亚',
  'BQ': '荷属加勒比区',
  'BR': '巴西',
  'BS': '巴哈马',
  'BT': '不丹',
  'BV': '布韦岛',
  'BW': '博茨瓦纳',
  'BY': '白俄罗斯',
  'BZ': '伯利兹',
  'CA': '加拿大',
  'CC': '科科斯（基林）群岛',
  'CD': '刚果（金）',
  'CF': '中非共和国',
  'CG': '刚果（布）',
  'CH': '瑞士',
  'CI': '科特迪瓦',
  'CK': '库克群岛',
  'CL': '智利',
  'CM': '喀麦隆',
  'CN': '中国',
  'CO': '哥伦比亚',
  'CR': '哥斯达黎加',
  'CU': '古巴',
  'CV': '佛得角',
  'CW': '库拉索',
  'CX': '圣诞岛',
  'CY': '塞浦路斯',
  'CZ': '捷克',
  'DE': '德国',
  'DJ': '吉布提',
  'DK': '丹麦',
  'DM': '多米尼克',
  'DO': '多米尼加共和国',
  'DZ': '阿尔及利亚',
  'EC': '厄瓜多尔',
  'EE': '爱沙尼亚',
  'EG': '埃及',
  'EH': '西撒哈拉',
  'ER': '厄立特里亚',
  'ES': '西班牙',
  'ET': '埃塞俄比亚',
  'EU': '欧盟',
  'FI': '芬兰',
  'FJ': '斐济',
  'FK': '福克兰群岛',
  'FM': '密克罗尼西亚',
  'FO': '法罗群岛',
  'FR': '法国',
  'GA': '加蓬',
  'GB': '英国',
  'GD': '格林纳达',
  'GE': '格鲁吉亚',
  'GF': '法属圭亚那',
  'GG': '根西岛',
  'GH': '加纳',
  'GI': '直布罗陀',
  'GL': '格陵兰',
  'GM': '冈比亚',
  'GN': '几内亚',
  'GP': '瓜德罗普',
  'GQ': '赤道几内亚',
  'GR': '希腊',
  'GS': '南乔治亚和南桑威奇群岛',
  'GT': '危地马拉',
  'GU': '关岛',
  'GW': '几内亚比绍',
  'GY': '圭亚那',
  'HK': '香港',
  'HM': '赫德岛和麦克唐纳群岛',
  'HN': '洪都拉斯',
  'HR': '克罗地亚',
  'HT': '海地',
  'HU': '匈牙利',
  'ID': '印度尼西亚',
  'IE': '爱尔兰',
  'IL': '以色列',
  'IM': '马恩岛',
  'IN': '印度',
  'IO': '英属印度洋领地',
  'IQ': '伊拉克',
  'IR': '伊朗',
  'IS': '冰岛',
  'IT': '意大利',
  'JE': '泽西岛',
  'JM': '牙买加',
  'JO': '约旦',
  'JP': '日本',
  'KE': '肯尼亚',
  'KG': '吉尔吉斯斯坦',
  'KH': '柬埔寨',
  'KI': '基里巴斯',
  'KM': '科摩罗',
  'KN': '圣基茨和尼维斯',
  'KP': '朝鲜',
  'KR': '韩国',
  'KW': '科威特',
  'KY': '开曼群岛',
  'KZ': '哈萨克斯坦',
  'LA': '老挝',
  'LB': '黎巴嫩',
  'LC': '圣卢西亚',
  'LI': '列支敦士登',
  'LK': '斯里兰卡',
  'LR': '利比里亚',
  'LS': '莱索托',
  'LT': '立陶宛',
  'LU': '卢森堡',
  'LV': '拉脱维亚',
  'LY': '利比亚',
  'MA': '摩洛哥',
  'MC': '摩纳哥',
  'MD': '摩尔多瓦',
  'ME': '黑山',
  'MF': '法属圣马丁',
  'MG': '马达加斯加',
  'MH': '马绍尔群岛',
  'MK': '北马其顿',
  'ML': '马里',
  'MM': '缅甸',
  'MN': '蒙古',
  'MO': '澳门',
  'MP': '北马里亚纳群岛',
  'MQ': '马提尼克',
  'MR': '毛里塔尼亚',
  'MS': '蒙特塞拉特',
  'MT': '马耳他',
  'MU': '毛里求斯',
  'MV': '马尔代夫',
  'MW': '马拉维',
  'MX': '墨西哥',
  'MY': '马来西亚',
  'MZ': '莫桑比克',
  'NA': '纳米比亚',
  'NC': '新喀里多尼亚',
  'NE': '尼日尔',
  'NF': '诺福克岛',
  'NG': '尼日利亚',
  'NI': '尼加拉瓜',
  'NL': '荷兰',
  'NO': '挪威',
  'NP': '尼泊尔',
  'NR': '瑙鲁',
  'NU': '纽埃',
  'NZ': '新西兰',
  'OM': '阿曼',
  'PA': '巴拿马',
  'PE': '秘鲁',
  'PF': '法属波利尼西亚',
  'PG': '巴布亚新几内亚',
  'PH': '菲律宾',
  'PK': '巴基斯坦',
  'PL': '波兰',
  'PM': '圣皮埃尔和密克隆群岛',
  'PN': '皮特凯恩群岛',
  'PR': '波多黎各',
  'PS': '巴勒斯坦领土',
  'PT': '葡萄牙',
  'PW': '帕劳',
  'PY': '巴拉圭',
  'QA': '卡塔尔',
  'RE': '留尼汪',
  'RO': '罗马尼亚',
  'RS': '塞尔维亚',
  'RU': '俄罗斯',
  'RW': '卢旺达',
  'SA': '沙特阿拉伯',
  'SB': '所罗门群岛',
  'SC': '塞舌尔',
  'SD': '苏丹',
  'SE': '瑞典',
  'SG': '新加坡',
  'SH': '圣赫勒拿',
  'SI': '斯洛文尼亚',
  'SJ': '斯瓦尔巴和扬马延',
  'SK': '斯洛伐克',
  'SL': '塞拉利昂',
  'SM': '圣马力诺',
  'SN': '塞内加尔',
  'SO': '索马里',
  'SR': '苏里南',
  'SS': '南苏丹',
  'ST': '圣多美和普林西比',
  'SV': '萨尔瓦多',
  'SX': '荷属圣马丁',
  'SY': '叙利亚',
  'SZ': '斯威士兰',
  'TC': '特克斯和凯科斯群岛',
  'TD': '乍得',
  'TF': '法属南部领地',
  'TG': '多哥',
  'TH': '泰国',
  'TJ': '塔吉克斯坦',
  'TK': '托克劳',
  'TL': '东帝汶',
  'TM': '土库曼斯坦',
  'TN': '突尼斯',
  'TO': '汤加',
  'TR': '土耳其',
  'TT': '特立尼达和多巴哥',
  'TV': '图瓦卢',
  'TW': '台湾',
  'TZ': '坦桑尼亚',
  'UA': '乌克兰',
  'UG': '乌干达',
  'UK': '英国',
  'UM': '美国本土外小岛屿',
  'US': '美国',
  'UY': '乌拉圭',
  'UZ': '乌兹别克斯坦',
  'VA': '梵蒂冈',
  'VC': '圣文森特和格林纳丁斯',
  'VE': '委内瑞拉',
  'VG': '英属维尔京群岛',
  'VI': '美属维尔京群岛',
  'VN': '越南',
  'VU': '瓦努阿图',
  'WF': '瓦利斯和富图纳',
  'WS': '萨摩亚',
  'XK': '科索沃',
  'YE': '也门',
  'YT': '马约特',
  'ZA': '南非',
  'ZM': '赞比亚',
  'ZW': '津巴布韦',
};

String exitCountryName(String code) {
  final key = code.trim().toUpperCase();
  return _exitCountries[key] ?? (key.isEmpty ? '—' : key);
}

final _legalSuffix = RegExp(
  r'(?:[,，]?\s+|[,，])(?:LLC|Inc|Limited|Ltd|Corporation|Corp|Co|PLC|GmbH)\.?$',
  caseSensitive: false,
);

String exitNetworkName(String? raw) {
  var name = raw?.trim() ?? '';
  while (name.isNotEmpty) {
    final shorter = name.replaceFirst(_legalSuffix, '').trimRight();
    if (shorter.isEmpty || shorter == name) break;
    name = shorter;
  }
  return name.isEmpty ? '—' : name;
}

// Only translate known city/country pairs. An unknown name remains the
// provider's own spelling; the flag already identifies the country.
const _exitCities = {
  'CN': {
    'beijing': '北京',
    'shanghai': '上海',
    'nanjing': '南京',
    'guangzhou': '广州',
    'shenzhen': '深圳',
    'hangzhou': '杭州',
    'suzhou': '苏州',
    'wuxi': '无锡',
    'ningbo': '宁波',
    'wuhan': '武汉',
    'chengdu': '成都',
    'chongqing': '重庆',
    'tianjin': '天津',
    'changsha': '长沙',
    'hefei': '合肥',
    'xiamen': '厦门',
    'fuzhou': '福州',
    'zhengzhou': '郑州',
    'jinan': '济南',
    'qingdao': '青岛',
    'shenyang': '沈阳',
    'dalian': '大连',
    'dongguan': '东莞',
    'foshan': '佛山',
    'xian': '西安',
    "xi'an": '西安',
  },
  'JP': {'tokyo': '东京', 'osaka': '大阪', 'yokohama': '横滨'},
  'TW': {'taipei': '台北', 'new taipei': '新北', 'kaohsiung': '高雄'},
  'US': {
    'seattle': '西雅图',
    'los angeles': '洛杉矶',
    'san jose': '圣何塞',
    'san francisco': '旧金山',
    'new york': '纽约',
    'chicago': '芝加哥',
    'dallas': '达拉斯',
    'portland': '波特兰',
    'ashburn': '阿什本',
  },
  'GB': {'london': '伦敦'},
  'NL': {'amsterdam': '阿姆斯特丹'},
  'DE': {'frankfurt': '法兰克福', 'frankfurt am main': '法兰克福'},
  'KR': {'seoul': '首尔', 'busan': '釜山'},
  'CA': {'toronto': '多伦多', 'vancouver': '温哥华'},
  'AU': {'sydney': '悉尼', 'melbourne': '墨尔本'},
  'FR': {'paris': '巴黎'},
};

String exitRegionLabel(String code, String? city, bool zh) {
  final place = city?.trim() ?? '';
  final country = code.toUpperCase();
  if (place.isEmpty || place.toUpperCase() == country) {
    return _region(country, zh);
  }
  if (!zh) return place;
  final key = place.toLowerCase();
  if (country == 'SG' && key == 'singapore' ||
      country == 'HK' && key == 'hong kong' ||
      country == 'MO' && (key == 'macau' || key == 'macao')) {
    return _region(country, true);
  }
  return _exitCities[country]?[key] ?? place;
}

class _ExitTile extends ConsumerStatefulWidget {
  const _ExitTile({
    required this.layout,
    required this.preview,
    required this.sample,
  });

  final DashboardResponsiveLayout layout;
  final bool preview, sample;

  @override
  ConsumerState<_ExitTile> createState() => _ExitTileState();
}

class _ExitTileState extends ConsumerState<_ExitTile> {
  IpInfo? _previous;
  bool _routeChanged = false;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    if (widget.sample) return;
    NetworkDiagnosticsRevision.addListener(_revision);
    ref.listenManual(currentProfileIdProvider, (_, _) => _invalidate());
    ref.listenManual(isStartProvider, (_, _) => _invalidate());
    ref.listenManual(isSmartStoppedProvider, (_, _) => _invalidate());
    ref.listenManual(connectivityResultsProvider, (old, next) {
      if (old != null && !setEquals(old.toSet(), next.toSet())) _invalidate();
    });
    ref.listenManual(modeAndPortProvider, (_, _) => _revision());
  }

  void _revision() {
    if (ref.read(isStartProvider) && !ref.read(isSmartStoppedProvider)) {
      _invalidate();
    }
  }

  void _invalidate() {
    if (!mounted || _routeChanged) return;
    setState(() {
      _previous = null;
      _routeChanged = true;
    });
  }

  @override
  void dispose() {
    NetworkDiagnosticsRevision.removeListener(_revision);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _ExitTile(:layout, :sample, :preview) = widget;
    final visible =
        !sample &&
        !preview &&
        ref.watch(appForegroundProvider) &&
        ref.watch(currentPageLabelProvider) == PageLabel.dashboard;
    if (_routeChanged && visible && !_scheduled && ref.watch(initProvider)) {
      _scheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scheduled = false;
        if (!mounted ||
            widget.preview ||
            !ref.read(appForegroundProvider) ||
            ref.read(currentPageLabelProvider) != PageLabel.dashboard) {
          return;
        }
        // Cancel the previous path's in-flight request before accepting data.
        ref.invalidate(networkDetectionProvider);
        setState(() => _routeChanged = false);
        ref.read(networkDetectionProvider.notifier).startCheck(force: true);
      });
    }
    final surge = SurgeTheme.of(context);
    final labels = context.appLocalizations;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final fullTitle = DashboardModule.exit.label(zh);
    final shortTitle = zh ? '出口' : 'Exit';

    final result = sample ? null : ref.watch(networkDetectionProvider);
    final current = _routeChanged ? null : result?.ipInfo;
    if (current != null) _previous = current;
    final loading = !_routeChanged && result?.isLoading == true;
    final hasChecked = !_routeChanged && result?.hasChecked == true;
    final info = current ?? (loading || hasChecked ? _previous : null);
    final historical = current == null && info != null;
    final historyLabel = zh ? '上次检测' : 'Last check';
    final hasIp = sample || info != null;
    final countryCode = sample ? 'SG' : info?.countryCode;
    final hasFlag = countryCode != null && countryCode.length == 2;
    final headerText = preview ? fullTitle : shortTitle;

    final organization = sample ? 'Oracle Corporation' : info?.organization;
    final asn = sample ? 'AS31898' : info?.asn;
    final family = hasIp
        ? ((info?.ip ?? '').contains(':') ? 'IPv6' : 'IPv4')
        : null;
    final timeZone = sample ? 'UTC+8' : info?.timeZoneLabel;
    final city = info == null || info.city == null
        ? null
        : exitRegionLabel(info.countryCode, info.city, zh);
    final regionText = countryCode != null
        ? exitCountryName(countryCode)
        : loading
        ? labels.loading
        : hasChecked
        ? labels.timeout
        : (zh ? '点按检测' : 'Tap to check');

    final ipText = sample
        ? '203.0.113.27'
        : info?.ip ??
              (loading
                  ? (zh ? '正在检测出口' : 'Checking exit')
                  : hasChecked
                  ? (zh ? '点按重试' : 'Tap to retry')
                  : labels.networkDetection);

    final leadingIcon = hasFlag
        ? SizedBox.square(
            key: const ValueKey('dashboard-exit-flag'),
            dimension: layout.geometry(26),
            child: FittedBox(
              child: _RouteFlagBadge(
                countryCode: countryCode,
                layout: layout,
                preview: true,
              ),
            ),
          )
        : SlIcon(
            SurgeIcons.network,
            size: 18,
            color: hasIp
                ? surge.semantic.palette.connected
                : surge.textSecondary,
          );

    final regionWidget = DashboardTileLabel(
      regionText,
      style: context.typography.featuredTitle.copyWith(
        color: hasIp ? surge.textPrimary : surge.textSecondary,
      ),
    );

    final shorten = family == 'IPv6' && ipText.length > 17;
    final address = Text(
      shorten
          ? '${ipText.substring(0, 9)}…${ipText.substring(ipText.length - 5)}'
          : ipText,
      semanticsLabel: hasIp ? ipText : null,
      textDirection: hasIp ? TextDirection.ltr : null,
      textAlign: TextAlign.start,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: hasIp
          ? context.typography.dashboardModuleSummary.copyWith(
              color: surge.textPrimary,
              fontFeatures: SlclashTypeScale.tabularFigures,
            )
          : context.typography.detailLabel.copyWith(color: surge.textSecondary),
    );

    final ipWidget = hasIp
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: address,
          )
        : address;
    final detail = context.typography.detailLabel.copyWith(
      color: surge.textSecondary,
      fontFeatures: SlclashTypeScale.tabularFigures,
    );
    final browsing = DashboardBentoTileScope.browsingOf(context);
    final ids = [?asn, ?family].join(' · ');
    final body = Padding(
      padding: DashboardTileGrid.padding(layout),
      child: DashboardTileGrid(
        rows: [
          // Share the count line's 24 sp × 1.25 rhythm with Connections.
          SizedBox(
            height: 30 * math.max(1.0, layout.textScale),
            child: Row(
              children: [
                leadingIcon,
                const SizedBox(width: 6),
                Expanded(
                  child:
                      browsing ||
                          (!preview &&
                              !DashboardBentoTileScope.present(context))
                      ? regionWidget
                      : DashboardTileLabel(
                          headerText,
                          style: context.typography.sectionTitle.copyWith(
                            color: surge.textSecondary,
                          ),
                        ),
                ),
                if (visible && loading)
                  SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: surge.semantic.palette.check,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 24 * math.max(1.0, layout.textScale),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ipWidget,
            ),
          ),
          SizedBox(
            height: 18 * math.max(1.0, layout.textScale),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: DashboardTileLabel(
                exitNetworkName(organization),
                style: detail,
              ),
            ),
          ),
          if (historical)
            Row(
              children: [
                Expanded(
                  child: DashboardTileLabel(historyLabel, style: detail),
                ),
                if (!loading) Text(zh ? '重试' : 'Retry', style: detail),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: DashboardTileLabel(timeZone ?? '—', style: detail),
                ),
                if (family != null) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(family, style: detail),
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
    if (sample || preview) return body;
    void refresh() {
      if (mounted &&
          !widget.preview &&
          ref.read(appForegroundProvider) &&
          ref.read(currentPageLabelProvider) == PageLabel.dashboard) {
        ref.read(networkDetectionProvider.notifier).startCheck(force: true);
      }
    }

    if (info == null || historical || !browsing) {
      return SurgePressable(
        compact: true,
        borderRadius: BorderRadius.circular(18),
        enabled: visible && !loading,
        onTap: refresh,
        semanticLabel: labels.networkDetection,
        child: body,
      );
    }
    return dashboardDetailTarget(
      context,
      DashboardModule.exit,
      body,
      () => [
        (zh ? '地区' : 'Region', regionText),
        if (city != null && city != regionText) (zh ? '城市' : 'City', city),
        (zh ? '时区' : 'Time zone', timeZone ?? '—'),
        (zh ? '公网 IP' : 'Public IP', info.ip),
        (zh ? '网络机构' : 'Organization', info.organization ?? '—'),
        (zh ? '网络标识' : 'Network', ids),
      ],
      detail: () => Builder(
        builder: (sheet) => Wrap(
          spacing: 12,
          children: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: info.ip));
                if (sheet.mounted) Navigator.of(sheet).pop();
              },
              child: Text(zh ? '复制 IP' : 'Copy IP'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(sheet).pop();
                refresh();
              },
              child: Text(zh ? '重新检测' : 'Check again'),
            ),
          ],
        ),
      ),
    );
  }
}

class _StationGrid extends StatelessWidget {
  const _StationGrid({
    required this.layout,
    required this.results,
    required this.onRetest,
    required this.direct,
  });
  final DashboardResponsiveLayout layout;
  final Map<String, NetworkDiagnosticTargetState> results;
  final VoidCallback? onRetest;
  final bool direct;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final surge = SurgeTheme.of(context);
    final palette = surge.semantic.palette;
    final labels = context.appLocalizations;
    final busy = results.values.any((r) => r.refreshing);
    final enabled = !busy && onRetest != null;
    final detail = context.typography.detailLabel.copyWith(
      color: surge.textSecondary,
    );

    final browsing = DashboardBentoTileScope.browsingOf(context);
    final iconExtent = layout.geometry(browsing ? 23 : 20);
    final flagExtent = layout.geometry(browsing ? 21 : 18);
    Widget station(NetworkDiagnosticTarget t) {
      final r = results[t.name];
      final code = r?.countryCode;
      final path = code != null && code.isNotEmpty
          ? _region(code, zh)
          : direct
          ? (zh ? '直连' : 'Direct')
          : (zh ? '未知' : 'Unknown');
      final refreshing = r?.refreshing == true;
      final timeout =
          r?.latencyStatus == NetworkDiagnosticLatencyStatus.timeout;
      final ms = timeout || refreshing ? null : r?.latencyMs;
      final fallback = refreshing
          ? labels.checking
          : timeout
          ? labels.timeout
          : r?.latencyStatus == NetworkDiagnosticLatencyStatus.unavailable
          ? labels.unavailable
          : zh
          ? '未测'
          : 'Untested';
      final color = ms == null
          ? timeout && !refreshing
                ? palette.latencyFailed
                : surge.textSecondary
          : ms < 250
          ? palette.latencyGood
          : ms < 550
          ? palette.latencySlow
          : palette.latencyFailed;
      return Semantics(
        label: '${t.name}, $path, ${ms == null ? fallback : '$ms ms'}',
        excludeSemantics: true,
        child: Row(
          children: [
            SizedBox.square(
              dimension: iconExtent,
              child: FittedBox(
                child: TooltipVisibility(
                  visible: false,
                  child: _PlatformBrandIcon(target: t, layout: layout),
                ),
              ),
            ),
            SizedBox(width: layout.geometry(10)),
            SizedBox.square(
              key: const ValueKey('dashboard-station-flag'),
              dimension: flagExtent,
              child: FittedBox(
                child: _RouteFlagBadge(
                  countryCode: code,
                  layout: layout,
                  preview: true,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: ms == null
                    ? Text(
                        fallback,
                        maxLines: 1,
                        style: detail.copyWith(color: color),
                      )
                    : overviewMetricText(
                        number: '$ms',
                        unit: 'ms',
                        gap: 3,
                        style: context.typography.dashboardModuleMetric
                            .copyWith(
                              color: color,
                              fontFeatures: SlclashTypeScale.tabularFigures,
                            ),
                        unitStyle: detail,
                      ),
              ),
            ),
          ],
        ),
      );
    }

    final grid = Padding(
      padding: DashboardTileGrid.padding(layout),
      child: DashboardTileGrid(
        rows: [
          if (!DashboardBentoTileScope.browsingOf(context))
            Text(
              DashboardModule.latency.label(zh),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.typography.sectionTitle.copyWith(
                color: surge.textSecondary,
              ),
            ),
          for (final t in NetworkDiagnosticTarget.all) station(t),
        ],
      ),
    );
    if (onRetest == null) return grid;
    return SurgePressable(
      enabled: enabled,
      compact: true,
      behavior: HitTestBehavior.opaque,
      onTap: onRetest,
      semanticLabel: labels.testLatency,
      child: grid,
    );
  }
}
