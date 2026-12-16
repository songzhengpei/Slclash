import 'dart:ui' show Locale;

import 'package:fl_clash/views/profiles/media_check_region.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const zh = Locale('zh', 'CN');
  const en = Locale('en');

  test('Chinese names use the short labels for detected regions', () {
    const names = {
      'SG': '新加坡',
      'HK': '香港',
      'TW': '台湾',
      'MO': '澳门',
      'CN': '中国大陆',
      'US': '美国',
      'GB': '英国',
      'JP': '日本',
      'DE': '德国',
      'BR': '巴西',
      'ZA': '南非',
      'AU': '澳大利亚',
    };
    for (final entry in names.entries) {
      expect(mediaRegionName(entry.key, zh), entry.value);
      expect(mediaRegionName(entry.key, en), entry.key);
    }
    expect(mediaRegionName(' sg ', zh), '新加坡');
    expect(mediaRegionName('hk', en), 'HK');
  });

  test('unknown or empty region values retain their content', () {
    for (final locale in [zh, en]) {
      expect(mediaRegionName('', locale), isEmpty);
      expect(mediaRegionName('  ', locale), isEmpty);
      expect(mediaRegionName('ZZ', locale), 'ZZ');
      expect(mediaRegionName('XX', locale), 'XX');
      expect(mediaRegionName('GL:SG', locale), 'GL:SG');
      expect(mediaRegionName('unavailable', locale), 'unavailable');
    }
  });
}
