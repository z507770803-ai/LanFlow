import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_flow/core/multi/desktop_transport.dart';

void main() {
  late Directory tempDir;
  late DesktopCoreTransport transport;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('lanflow-desktop-test');
    transport = DesktopCoreTransport(
      configDir: Directory('${tempDir.path}/configs'),
      executableDir: '${tempDir.path}/bin',
    );
  });

  tearDown(() async {
    await transport.close();
    await tempDir.delete(recursive: true);
  });

  test('初始状态：三核都是 stopped', () async {
    final status = await transport.invoke('getCoreStatus');
    expect(status, {
      'xray': 'stopped',
      'singbox': 'stopped',
      'mihomo': 'stopped',
    });
  });

  test('缺 exe 时 startAllCores 不抛错，三个核都记失败', () async {
    final reply = await transport.invoke('startAllCores', {
      'configs': {'xray': '{}', 'singbox': '{}', 'mihomo': 'proxies: []\n'},
    });
    expect(reply['started'], isEmpty);
    final failed = reply['failed'] as Map;
    expect(failed.keys.toSet(), {'xray', 'singbox', 'mihomo'});
    expect((failed['xray'] as String).toLowerCase(), contains('not found'));
  });

  test('setActiveNode 记录分发目标，clearActiveNode 清掉', () async {
    var reply = await transport.invoke('setActiveNode', {
      'nodeId': 'node-1',
      'core': 'xray',
      'localPort': 21100,
    });
    expect(reply['ok'], isTrue);
    expect(transport.currentTarget.toString(), 'Xray 127.0.0.1:21100');
    reply = await transport.invoke('clearActiveNode');
    expect(reply['ok'], isTrue);
    expect(transport.currentTarget, isNull);
  });

  test('testDelay：没有跑起来的核返回 -1', () async {
    final reply = await transport.invoke('testDelay', {
      'nodeId': 'node-1',
      'core': 'xray',
      'localPort': 21100,
      'url': 'https://www.google.com/generate_204',
      'timeoutMs': 100,
    });
    expect(reply['delayMs'], -1);
  });

  test('stopAllCores 与 getLogs 在没有进程时也能调', () async {
    final stopped = await transport.invoke('stopAllCores');
    expect(stopped['stopped'], ['xray', 'singbox', 'mihomo']);
    final logs = await transport.invoke('getLogs', {
      'core': 'all',
      'limit': 10,
    });
    expect(logs['lines'], isEmpty);
  });

  test('未知方法抛 UnsupportedError', () async {
    await expectLater(transport.invoke('noSuchMethod'), throwsUnsupportedError);
  });
}
