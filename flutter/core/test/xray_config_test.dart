import 'dart:convert';

import 'package:lanflow_core/lanflow_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  group('XrayConfigBuilder.buildResident', () {
    late Map<String, dynamic> doc;
    late Map<String, int> ports;

    setUp(() {
      final nodes = allProtocolNodes();
      ports = PortAllocator.allocate(nodes);
      final result = XrayConfigBuilder.buildResident(nodes, nodePorts: ports);
      expect(result.skipped, isEmpty);
      doc = jsonDecode(result.text) as Map<String, dynamic>;
    });

    test('只含 Xray 节点：VLESS/VMess/Trojan/SS 各一个', () {
      final outbounds = doc['outbounds'] as List;
      final tags =
          outbounds.map((o) => (o as Map)['tag'] as String).toList();
      expect(tags, containsAll(['proxy-21100', 'proxy-21101', 'proxy-21102',
        'proxy-21103', 'direct', 'block']));
      expect(tags.where((t) => t.startsWith('proxy-')).length, 4);
    });

    test('入站与出站一一对应，路由规则指向正确', () {
      final inbounds = doc['inbounds'] as List;
      final rules = (doc['routing'] as Map)['rules'] as List;
      expect(inbounds.length, 4);
      expect(rules.length, 4);
      for (var i = 0; i < 4; i++) {
        final port = 21100 + i;
        expect((inbounds[i] as Map)['tag'], 'mixed-$port');
        expect((inbounds[i] as Map)['port'], port);
        expect((inbounds[i] as Map)['listen'], '127.0.0.1');
        expect((rules[i] as Map)['inboundTag'], ['mixed-$port']);
        expect((rules[i] as Map)['outboundTag'], 'proxy-$port');
      }
    });

    test('Reality 字段完整：security=reality + publicKey + shortId', () {
      final outbounds = doc['outbounds'] as List;
      final vless = outbounds.firstWhere(
          (o) => (o as Map)['tag'] == 'proxy-21100') as Map;
      final stream = vless['streamSettings'] as Map;
      expect(stream['security'], 'reality');
      final reality = stream['realitySettings'] as Map;
      expect(reality['publicKey'],
          'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');
      expect(reality['shortId'], 'a1b2c3');
      expect(reality['serverName'], 'www.example.invalid');
      expect(reality['fingerprint'], 'chrome');
      final user =
          ((vless['settings'] as Map)['vnext'] as List).first as Map;
      expect(
          ((user['users'] as List).first as Map)['flow'], 'xtls-rprx-vision');
    });

    test('VMess WS + TLS 字段完整', () {
      final outbounds = doc['outbounds'] as List;
      final vmess = outbounds.firstWhere(
          (o) => (o as Map)['tag'] == 'proxy-21101') as Map;
      final stream = vmess['streamSettings'] as Map;
      expect(stream['network'], 'ws');
      expect((stream['wsSettings'] as Map)['path'], '/test-path');
      expect((stream['tlsSettings'] as Map)['serverName'],
          'www.example.invalid');
    });

    test('stats + policy + metrics 齐全（流量统计接口）', () {
      expect(doc.containsKey('stats'), isTrue);
      final policy = doc['policy'] as Map;
      expect((policy['system'] as Map)['statsOutboundUplink'], isTrue);
      expect((policy['system'] as Map)['statsOutboundDownlink'], isTrue);
      expect((doc['metrics'] as Map)['listen'], '127.0.0.1:21001');
    });
  });

  test('非法节点被跳过，其余节点照常生成', () {
    final nodes = [vlessRealityNode(), trojanNode().copyWith(password: '')];
    final ports = PortAllocator.allocate(nodes);
    final result = XrayConfigBuilder.buildResident(nodes, nodePorts: ports);
    expect(result.skipped.length, 1);
    expect(result.skipped.first.nodeId, 'node-trojan-1');
    final doc = jsonDecode(result.text) as Map<String, dynamic>;
    expect((doc['outbounds'] as List).length, 3); // vless + direct + block
  });

  test('buildSingle：单节点一个入站一个出站', () {
    final result = XrayConfigBuilder.buildSingle(vlessRealityNode(),
        localPort: 21100);
    expect(result.skipped, isEmpty);
    final doc = jsonDecode(result.text) as Map<String, dynamic>;
    expect((doc['inbounds'] as List).length, 1);
    expect((doc['outbounds'] as List).length, 2);
  });
}
