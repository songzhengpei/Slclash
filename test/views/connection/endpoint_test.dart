import 'package:fl_clash/views/connection/item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('endpoint adds brackets only when IPv6 has a port', () {
    expect(connectionHost('2001:db8::1', '443'), '[2001:db8::1]');
    expect(connectionHost('[::1]', '443'), '[::1]');
    expect(connectionHost('::1', ''), '::1');
    expect(connectionHost('example.org', '443'), 'example.org');
    expect(connectionHost('192.0.2.1', '80'), '192.0.2.1');
  });
}
