import 'dart:convert';

import 'package:lanflow_core/lanflow_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  group('SingboxConfigBuilder.buildResident', () {
    late Map<String, dynamic> doc;

    setUp(() {
      final nodes = allProtocolNodes();
      final ports = PortAllocator.allocate(nodes);
      final result =
          SingboxConfigBuilder.buildResident(nodes, nodePorts: ports);
      expect(result.skipped, isEmpty);
      doc = jsonDecode(result.text) as Map<String, dynamic>;
    });

    test('只含 sing-box 节点：HY2/TUIC/WG 各一个', () {
      final outbounds = doc['outbounds'] as List;
      final tags =
          outbounds.map((o) => (o as Map)['tag'] as String).toList();
      expect(tags, containsAll(
          ['proxy-22100', 'proxy-22101', 'proxy-22102', 'direct', 'block']));
      expect(tags.where((t) => t.startsWith('proxy-')).length, 3);
    });

    test('HY2 字段完整：version 2 + salamander + 上下行', () {
      final outbounds = doc['outbounds'] as List;
      final hy2 = outbounds.firstWhere(
          (o) => (o as Map)['tag'] == 'proxy-22100') as Map;
      expect(hy2['type'], 'hysteria2');
      expect(hy2['version'], 2);
      expect((hy2['obfs'] as Map)['type'], 'salamander');
      expect(hy2['up_mbps'], 100);
      expect(hy2['down_mbps'], 200);
      expect((hy2['tls'] as Map)['alpn'], ['h3']);
    });

    test('TUIC 字段完整', () {
      final outbounds = doc['outbounds'] as List;
      final tuic = outbounds.firstWhere(
          (o) => (o as Map)['tag'] == 'proxy-22101') as Map;
      expect(tuic['type'], 'tuic');
      expect(tuic['congestion_control'], 'bbr');
    });

    test('WireGuard 字段完整', () {
      final outbounds = doc['outbounds'] as List;
      final wg = outbounds.firstWhere(
          (o) => (o as Map)['tag'] == 'proxy-22102') as Map;
      expect(wg['type'], 'wireguard');
      expect(wg['system_interface'], isFalse);
      expect(wg['local_address'], ['10.0.0.2/32']);
      expect(wg['mtu'], 1280);
      expect(wg['reserved'], [0, 0, 0]);
    });

    test('clash_api 挂在 22001，默认无 TUN 入站', () {
      final experimental = doc['experimental'] as Map;
      expect((experimental['clash_api'] as Map)['external_controller'],
          '127.0.0.1:22001');
      final inbounds = doc['inbounds'] as List;
      expect(
          inbounds.any((i) => (i as Map)['type'] == 'tun'), isFalse);
    });

    test('路由规则 inbound->outbound 一一对应', () {
      final rules = (doc['route'] as Map)['rules'] as List;
      expect(rules.length, 3);
      for (var i = 0; i < 3; i++) {
        final port = 22100 + i;
        expect((rules[i] as Map)['inbound'], 'socks-$port');
        expect((rules[i] as Map)['outbound'], 'proxy-$port');
      }
    });
  });

  test('tunEnabled=true 时加 tun 入站', () {
    final nodes = [hy2Node()];
    final ports = PortAllocator.allocate(nodes);
    final result = SingboxConfigBuilder.buildResident(nodes,
        nodePorts: ports, tunEnabled: true);
    final doc = jsonDecode(result.text) as Map<String, dynamic>;
    final inbounds = doc['inbounds'] as List;
    expect(inbounds.any((i) => (i as Map)['type'] == 'tun'), isTrue);
  });

  test('coreOverride 到 sing-box 的 VLESS 能生成 transport/tls', () {
    final forced = vlessRealityNode()
        .copyWith(id: 'node-vless-sb', coreOverride: CoreId.singbox);
    final nodes = [forced];
    final ports = PortAllocator.allocate(nodes);
    expect(ports['node-vless-sb'], 22100);
    final result =
        SingboxConfigBuilder.buildResident(nodes, nodePorts: ports);
    expect(result.skipped, isEmpty);
    final doc = jsonDecode(result.text) as Map<String, dynamic>;
    final outbound = (doc['outbounds'] as List).first as Map;
    expect(outbound['type'], 'vless');
    expect((outbound['tls'] as Map)['reality'], isNotNull);
  });
}
