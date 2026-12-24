import 'package:lanflow_core/lanflow_core.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'fixtures.dart';

const _mihomo = CoreId.mihomo;

void main() {
  group('ClashConfigBuilder.buildResident', () {
    late Map<dynamic, dynamic> doc;
    late String yamlText;

    setUp(() {
      // VLESS/VMess/Trojan/SS 默认走 Xray；强制指定到 Mihomo 才能进本配置。
      final nodes = [
        vlessRealityNode().copyWith(coreOverride: _mihomo),
        vmessWsTlsNode().copyWith(coreOverride: _mihomo),
        trojanNode().copyWith(coreOverride: _mihomo),
        ssNode().copyWith(coreOverride: _mihomo),
      ];
      final ports = PortAllocator.allocate(nodes);
      final result = ClashConfigBuilder.buildResident(nodes, nodePorts: ports);
      expect(result.skipped, isEmpty);
      yamlText = result.text;
      doc = loadYaml(yamlText) as Map;
    });

    test('生成的 YAML 能被标准解析器解析', () {
      expect(doc, isNotNull);
    });

    test('顶层字段齐全：mixed-port / mode / external-controller', () {
      expect(doc['mixed-port'], 23098);
      expect(doc['mode'], 'rule');
      expect(doc['external-controller'], '127.0.0.1:23001');
      expect(doc['log-level'], 'warning');
    });

    test('4 个 proxy + select 组 + MATCH 规则', () {
      final proxies = doc['proxies'] as List;
      expect(proxies.length, 4);
      expect((proxies[0] as Map)['type'], 'vless');
      expect((proxies[1] as Map)['type'], 'vmess');
      expect((proxies[2] as Map)['type'], 'trojan');
      expect((proxies[3] as Map)['type'], 'ss');
      final groups = doc['proxy-groups'] as List;
      expect(groups.length, 1);
      expect((groups[0] as Map)['name'], 'LanFlow');
      expect((groups[0] as Map)['type'], 'select');
      expect(doc['rules'], ['MATCH,LanFlow']);
    });

    test('VLESS Reality 字段：tls + reality-opts', () {
      final proxies = doc['proxies'] as List;
      final vless = proxies[0] as Map;
      expect(vless['tls'], isTrue);
      expect(vless['servername'], 'www.example.invalid');
      expect(vless['fingerprint'], 'chrome');
      final reality = vless['reality-opts'] as Map;
      expect(
          reality['public-key'], 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');
      expect(reality['short-id'], 'a1b2c3');
      expect(vless['flow'], 'xtls-rprx-vision');
    });

    test('VMess WS 字段：network ws + ws-opts', () {
      final proxies = doc['proxies'] as List;
      final vmess = proxies[1] as Map;
      expect(vmess['network'], 'ws');
      final wsOpts = vmess['ws-opts'] as Map;
      expect(wsOpts['path'], '/test-path');
      expect((wsOpts['headers'] as Map)['Host'], 'host.example.invalid');
    });

    test('每个节点一个 mixed listener，端口从 23100 递增', () {
      final listeners = doc['listeners'] as List;
      expect(listeners.length, 4);
      for (var i = 0; i < 4; i++) {
        expect((listeners[i] as Map)['type'], 'mixed');
        expect((listeners[i] as Map)['port'], 23100 + i);
        expect((listeners[i] as Map)['proxy'], isNotNull);
      }
    });

    test('含空格/括号的代理名被正确加引号', () {
      expect(yamlText.contains('"测试-VLESS-Reality (node-vle)"'), isTrue);
    });
  });

  test('HY2 节点在 Mihomo 生成器里被跳过', () {
    final nodes = [hy2Node().copyWith(coreOverride: _mihomo)];
    final ports = PortAllocator.allocate(nodes);
    final result = ClashConfigBuilder.buildResident(nodes, nodePorts: ports);
    expect(result.skipped.length, 1);
    final doc = loadYaml(result.text) as Map;
    expect((doc['proxies'] as List).length, 0);
  });

  test('策略组节点生成 proxy-group 定义（不进 proxies）', () {
    final group = ClashConfigBuilder.buildPolicyGroup(policyGroupNode());
    expect(group['name'], '测试-策略组 (node-gro)');
    expect(group['type'], 'select');
    expect(group['proxies'], ['测试-VLESS-Reality', 'DIRECT']);
  });

  test('策略组进 proxy-groups：成员补进 proxies 且按后缀名解析，组占一个 listener', () {
    final nodes = [
      vlessRealityNode(),
      policyGroupNode(),
    ];
    final ports = PortAllocator.allocate(nodes);
    final result = ClashConfigBuilder.buildResident(nodes, nodePorts: ports);
    expect(result.skipped, isEmpty);
    final doc = loadYaml(result.text) as Map;
    final proxies = doc['proxies'] as List;
    expect(proxies.length, 1);
    expect((proxies[0] as Map)['name'], '测试-VLESS-Reality (node-vle)');
    final groups = doc['proxy-groups'] as List;
    expect(groups.length, 2);
    final group = groups[1] as Map;
    expect(group['name'], '测试-策略组 (node-gro)');
    expect(group['proxies'], ['测试-VLESS-Reality (node-vle)', 'DIRECT']);
    final listeners = doc['listeners'] as List;
    expect(listeners.length, 1);
    expect((listeners[0] as Map)['port'], 23100);
    expect((listeners[0] as Map)['proxy'], '测试-策略组 (node-gro)');
  });

  test('策略组里 HY2 成员被去掉并记 skipped，组里只剩能跑的成员', () {
    final nodes = [
      vlessRealityNode(),
      hy2Node(),
      policyGroupNode().copyWith(
        policyGroupProxies: ['测试-VLESS-Reality', '测试-HY2', 'DIRECT'],
      ),
    ];
    final ports = PortAllocator.allocate(nodes);
    final result = ClashConfigBuilder.buildResident(nodes, nodePorts: ports);
    expect(result.skipped.length, 1);
    expect(result.skipped.first.reason, contains('HY2'));
    final doc = loadYaml(result.text) as Map;
    final groups = doc['proxy-groups'] as List;
    expect((groups[1] as Map)['proxies'],
        ['测试-VLESS-Reality (node-vle)', 'DIRECT']);
  });

  group('YamlWriter', () {
    test('特殊字符串加引号，普通字符串不加', () {
      final out = YamlWriter.write({
        'plain': 'example.invalid',
        'with-space': 'hello world',
        'looks-bool': 'true',
        'num': 443,
        'flag': true,
        'empty': '',
      });
      expect(out, contains('plain: example.invalid\n'));
      expect(out, contains('with-space: "hello world"\n'));
      expect(out, contains('looks-bool: "true"\n'));
      expect(out, contains('num: 443\n'));
      expect(out, contains('flag: true\n'));
      expect(out, contains('empty: ""\n'));
    });
  });
}
