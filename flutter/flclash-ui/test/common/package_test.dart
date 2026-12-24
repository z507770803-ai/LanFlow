import 'package:lan_flow/common/package.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  for (final name in ['clash', 'lan_flow']) {
    test('the User-Agent leads with LanFlow on a build named $name', () {
      final info = PackageInfo(
        appName: name,
        packageName: 'test',
        version: '1.2.3',
        buildNumber: '1',
      );
      expect(info.ua, startsWith('LanFlow/v1.2.3 clash-verge Platform/'));
    });
  }
}
