import 'package:fl_clash/models/clash_config.dart';
import 'package:fl_clash/views/profiles/overwrite/custom/custom.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'quick fill preserves nested content and does not strip src from names',
    () {
      final raw = {
        'rules': [
          'AND,((DOMAIN,a.invalid),(NETWORK,TCP)),DIRECT',
          'SUB-RULE,(OR,((DOMAIN,b.invalid),(DOMAIN,c.invalid))),media',
          'DOMAIN,src.example,src-group',
          'RULE-SET,src-list,DIRECT,src,no-resolve',
          'DOMAIN-WILDCARD,*.example,DIRECT',
          'PROCESS-NAME-WILDCARD,app*,DIRECT',
          'PROCESS-PATH-WILDCARD,/opt/*,DIRECT',
          'REMATCH-NAME,local,DIRECT',
          'match, DIRECT',
        ],
        'proxy-groups': [
          {
            'name': 'src-group',
            'type': 'select',
            'proxies': ['DIRECT'],
          },
        ],
      };
      final source = ClashConfig.fromJson(raw);
      expect(canFillCustomData(source, raw), isTrue);
      expect(source.rules.first.content, '((DOMAIN,a.invalid),(NETWORK,TCP))');
      expect(source.rules[2].ruleTarget, 'src-group');
      expect(source.rules[3].ruleProvider, 'src-list');
      expect(
        canFillCustomData(source, {
          ...raw,
          'rules': ['MATCH,REJECT'],
        }),
        isFalse,
      );
    },
  );

  test(
    'unsupported actions and unmodeled group options never silently drop',
    () {
      for (final raw in [
        {
          'rules': ['UNKNOWN-NEW,*.example,DIRECT'],
        },
        {
          'proxy-groups': [
            {'name': 'test', 'type': 'load-balance', 'strategy': 'round-robin'},
          ],
        },
      ]) {
        expect(canFillCustomData(ClashConfig.fromJson(raw), raw), isFalse);
      }
    },
  );
}
