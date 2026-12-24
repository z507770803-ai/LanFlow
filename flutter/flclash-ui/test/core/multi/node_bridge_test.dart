import 'package:flutter_test/flutter_test.dart';
import 'package:lanflow_core/lanflow_core.dart';
import 'package:lan_flow/core/multi/node_bridge.dart';
import 'package:lan_flow/models/clash_config.dart';

// 测试只用假值（example.invalid、假 UUID、假密钥），绝不含真实节点。
void main() {
  group('proxyNodeFromClashMap', () {
    test('VLESS Reality：字段齐全，分到 Xray，不进 Mihomo', () {
      final node = proxyNodeFromClashMap({
        'name': 'test-vless',
        'type': 'vless',
        'server': 'example.invalid',
        'port': 443,
        'uuid': '11111111-2222-3333-4444-555555555555',
        'flow': 'xtls-rprx-vision',
        'network': 'tcp',
        'servername': 'www.example.invalid',
        'fingerprint': 'chrome',
        'reality-opts': {
          'public-key': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
          'short-id': 'a1b2c3',
        },
      }, id: 'clash:test-vless');
      expect(node, isNotNull);
      expect(node!.protocol, ProxyProtocol.vless);
      expect(node.security, StreamSecurity.reality);
      expect(node.sni, 'www.example.invalid');
      expect(node.fingerprint, 'chrome');
      expect(node.realityPublicKey, isNotEmpty);
      expect(node.realityShortId, 'a1b2c3');
      expect(node.flow, 'xtls-rprx-vision');
      expect(CoreRouter.route(node), CoreId.xray);
      expect(realityRoutedToMihomo(node), isFalse);
    });

    test('Reality + 手动 coreOverride = mihomo 时才允许进 Mihomo', () {
      final node = proxyNodeFromClashMap({
        'name': 'test-vless',
        'type': 'vless',
        'server': 'example.invalid',
        'port': 443,
        'uuid': '11111111-2222-3333-4444-555555555555',
        'reality-opts': {
          'public-key': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
        },
      }, id: 'clash:test-vless')!.copyWith(coreOverride: CoreId.mihomo);
      expect(CoreRouter.route(node), CoreId.mihomo);
      expect(realityRoutedToMihomo(node), isTrue);
    });

    test('VMess ws + tls：network/path/host/sni 都读到', () {
      final node = proxyNodeFromClashMap({
        'name': 'test-vmess',
        'type': 'vmess',
        'server': 'example.invalid',
        'port': 443,
        'uuid': '11111111-2222-3333-4444-555555555555',
        'alterId': 0,
        'cipher': 'auto',
        'network': 'ws',
        'tls': true,
        'servername': 'www.example.invalid',
        'ws-opts': {
          'path': '/ws',
          'headers': {'Host': 'www.example.invalid'},
        },
      }, id: 'clash:test-vmess');
      expect(node, isNotNull);
      expect(node!.protocol, ProxyProtocol.vmess);
      expect(node.network, TransportNetwork.ws);
      expect(node.security, StreamSecurity.tls);
      expect(node.path, '/ws');
      expect(node.host, 'www.example.invalid');
      expect(node.cipher, 'auto');
      expect(CoreRouter.route(node), CoreId.xray);
    });

    test('Trojan / SS / SOCKS / HTTP 都走 Xray', () {
      final trojan = proxyNodeFromClashMap({
        'name': 't',
        'type': 'trojan',
        'server': 'example.invalid',
        'port': 443,
        'password': 'secret',
        'sni': 'www.example.invalid',
      }, id: 'clash:t');
      expect(trojan!.protocol, ProxyProtocol.trojan);
      expect(CoreRouter.route(trojan), CoreId.xray);

      final ss = proxyNodeFromClashMap({
        'name': 's',
        'type': 'ss',
        'server': 'example.invalid',
        'port': 8388,
        'password': 'secret',
        'cipher': 'aes-256-gcm',
      }, id: 'clash:s');
      expect(ss!.protocol, ProxyProtocol.shadowsocks);
      expect(ss.method, 'aes-256-gcm');
      expect(CoreRouter.route(ss), CoreId.xray);

      final socks = proxyNodeFromClashMap({
        'name': 'k',
        'type': 'socks5',
        'server': 'example.invalid',
        'port': 1080,
        'username': 'user',
        'password': 'secret',
      }, id: 'clash:k');
      expect(socks!.protocol, ProxyProtocol.socks);
      expect(socks.username, 'user');
      expect(CoreRouter.route(socks), CoreId.xray);

      final http = proxyNodeFromClashMap({
        'name': 'h',
        'type': 'http',
        'server': 'example.invalid',
        'port': 8080,
      }, id: 'clash:h');
      expect(http!.protocol, ProxyProtocol.http);
      expect(CoreRouter.route(http), CoreId.xray);
    });

    test('Hysteria v1 走 Xray，Hysteria2 / TUIC / WireGuard 走 sing-box', () {
      final hy1 = proxyNodeFromClashMap({
        'name': 'hy1',
        'type': 'hysteria',
        'server': 'example.invalid',
        'port': 443,
        'auth-str': 'secret',
        'up': '10 Mbps',
        'down': '20 Mbps',
      }, id: 'clash:hy1');
      expect(hy1!.protocol, ProxyProtocol.hysteria);
      expect(hy1.upMbps, 10);
      expect(hy1.downMbps, 20);
      expect(CoreRouter.route(hy1), CoreId.xray);

      final hy2 = proxyNodeFromClashMap({
        'name': 'hy2',
        'type': 'hysteria2',
        'server': 'example.invalid:443',
        'password': 'secret',
        'obfs-password': 'salamander',
      }, id: 'clash:hy2');
      expect(hy2!.protocol, ProxyProtocol.hysteria2);
      expect(hy2.address, 'example.invalid');
      expect(hy2.port, 443);
      expect(hy2.obfsPassword, 'salamander');
      expect(CoreRouter.route(hy2), CoreId.singbox);

      final tuic = proxyNodeFromClashMap({
        'name': 'tuic',
        'type': 'tuic',
        'server': 'example.invalid',
        'port': 443,
        'uuid': '11111111-2222-3333-4444-555555555555',
        'password': 'secret',
        'congestion-controller': 'bbr',
      }, id: 'clash:tuic');
      expect(tuic!.protocol, ProxyProtocol.tuic);
      expect(tuic.congestionControl, 'bbr');
      expect(CoreRouter.route(tuic), CoreId.singbox);

      final wg = proxyNodeFromClashMap({
        'name': 'wg',
        'type': 'wireguard',
        'server': 'example.invalid',
        'port': 51820,
        'private-key': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
        'ip': ['10.0.0.2/32'],
        'mtu': 1420,
        'reserved': [1, 2, 3],
        'peers': [
          {
            'public-key': 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=',
            'pre-shared-key': 'CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC=',
            'allowed-ips': ['0.0.0.0/0'],
          },
        ],
      }, id: 'clash:wg');
      expect(wg!.protocol, ProxyProtocol.wireguard);
      expect(wg.peerPublicKey, startsWith('BBB'));
      expect(wg.preSharedKey, startsWith('CCC'));
      expect(wg.localAddress, ['10.0.0.2/32']);
      expect(wg.mtu, 1420);
      expect(wg.reserved, [1, 2, 3]);
      expect(CoreRouter.route(wg), CoreId.singbox);
    });

    test('策略组节点只走 Mihomo', () {
      final node = proxyNodeFromClashMap({
        'name': 'select-group',
        'type': 'select',
        'proxies': ['test-vless', 'test-vmess', 'DIRECT'],
      }, id: 'clash:select-group');
      expect(node, isNotNull);
      expect(node!.isPolicyGroup, isTrue);
      expect(node.policyGroupType, 'select');
      expect(node.policyGroupProxies, ['test-vless', 'test-vmess', 'DIRECT']);
      expect(CoreRouter.route(node), CoreId.mihomo);
    });

    test('不支持的协议返回 null', () {
      expect(
        proxyNodeFromClashMap({
          'name': 'x',
          'type': 'ssr',
          'server': 'example.invalid',
          'port': 8388,
        }, id: 'clash:x'),
        isNull,
      );
      expect(
        proxyNodeFromClashMap({
          'name': 'y',
          'type': 'snell',
          'server': 'example.invalid',
          'port': 8388,
        }, id: 'clash:y'),
        isNull,
      );
    });

    test('缺关键字段的节点能建出来，validate 报错', () {
      final node = proxyNodeFromClashMap({
        'name': 'bad',
        'type': 'vless',
        'server': 'example.invalid',
        'port': 443,
      }, id: 'clash:bad');
      expect(node, isNotNull);
      expect(node!.validate(), isNotEmpty);
    });
  });

  group('proxyNodeFromCustomProxy', () {
    test('definition 就是 Clash map，id 取 snowflake', () {
      final proxy = CustomProxy.fromDefinition({
        'name': 'local-vless',
        'type': 'vless',
        'server': 'example.invalid',
        'port': 443,
        'uuid': '11111111-2222-3333-4444-555555555555',
      }, id: 12345);
      final node = proxyNodeFromCustomProxy(proxy);
      expect(node, isNotNull);
      expect(node!.id, 'custom:12345');
      expect(node.name, 'local-vless');
      expect(node.protocol, ProxyProtocol.vless);
    });
  });

  group('proxyNodesFromYamlText', () {
    test('proxies 与 proxy-groups 两节都读到', () {
      const yaml = '''
proxies:
  - name: test-vless
    type: vless
    server: example.invalid
    port: 443
    uuid: 11111111-2222-3333-4444-555555555555
  - name: test-hy2
    type: hysteria2
    server: example.invalid
    port: 443
    password: secret
proxy-groups:
  - name: select-group
    type: select
    proxies: [test-vless, test-hy2]
''';
      final nodes = proxyNodesFromYamlText(yaml);
      expect(nodes.map((n) => n.name).toList(), [
        'test-vless',
        'test-hy2',
        'select-group',
      ]);
      expect(nodes.map((n) => n.id).toList(), [
        'clash:test-vless',
        'clash:test-hy2',
        'clash:select-group',
      ]);
      expect(nodes.last.isPolicyGroup, isTrue);
    });

    test('解析失败返回空列表，不抛异常', () {
      expect(proxyNodesFromYamlText('::: not yaml ::: ['), isEmpty);
      expect(proxyNodesFromYamlText(''), isEmpty);
    });

    test('同名节点加后缀区分，id 保持稳定', () {
      const yaml = '''
proxies:
  - {name: dup, type: ss, server: example.invalid, port: 8388, password: s, cipher: aes-256-gcm}
  - {name: dup, type: ss, server: example.invalid, port: 8389, password: s, cipher: aes-256-gcm}
''';
      final nodes = proxyNodesFromYamlText(yaml);
      expect(nodes.map((n) => n.id).toList(), ['clash:dup', 'clash:dup#2']);
    });
  });

  group('findNodeBySelection', () {
    test('策略组名找成员，直连按节点名找', () {
      final nodes = proxyNodesFromYamlText('''
proxies:
  - {name: a, type: vless, server: example.invalid, port: 443, uuid: 11111111-2222-3333-4444-555555555555}
  - {name: b, type: hysteria2, server: example.invalid, port: 443, password: secret}
proxy-groups:
  - {name: g, type: select, proxies: [a, b]}
''');
      expect(findNodeBySelection(nodes, 'g', 'b')?.name, 'b');
      expect(findNodeBySelection(nodes, 'LanFlow', 'a')?.name, 'a');
      expect(findNodeBySelection(nodes, 'g', 'no-such'), isNull);
      expect(findNodeBySelection(nodes, 'LanFlow', 'no-such'), isNull);
    });
  });
}
