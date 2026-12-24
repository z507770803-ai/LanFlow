// 测试固件：只用假值（假域名、假 UUID、假密钥），绝不含真实节点。
import 'package:lanflow_core/lanflow_core.dart';

ProxyNode vlessRealityNode({String id = 'node-vless-1'}) => ProxyNode(
      id: id,
      name: '测试-VLESS-Reality',
      protocol: ProxyProtocol.vless,
      address: 'example.invalid',
      port: 443,
      group: '测试组',
      uuid: '11111111-2222-3333-4444-555555555555',
      network: TransportNetwork.tcp,
      security: StreamSecurity.reality,
      sni: 'www.example.invalid',
      fingerprint: 'chrome',
      realityPublicKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
      realityShortId: 'a1b2c3',
      flow: 'xtls-rprx-vision',
    );

ProxyNode vmessWsTlsNode({String id = 'node-vmess-1'}) => ProxyNode(
      id: id,
      name: '测试-VMess-WS',
      protocol: ProxyProtocol.vmess,
      address: 'example.invalid',
      port: 443,
      uuid: '11111111-2222-3333-4444-555555555555',
      alterId: 0,
      cipher: 'auto',
      network: TransportNetwork.ws,
      security: StreamSecurity.tls,
      sni: 'www.example.invalid',
      path: '/test-path',
      host: 'host.example.invalid',
    );

ProxyNode trojanNode({String id = 'node-trojan-1'}) => ProxyNode(
      id: id,
      name: '测试-Trojan',
      protocol: ProxyProtocol.trojan,
      address: 'example.invalid',
      port: 443,
      password: 'fake-trojan-password',
      network: TransportNetwork.tcp,
      security: StreamSecurity.tls,
      sni: 'www.example.invalid',
    );

ProxyNode hy2Node({String id = 'node-hy2-1'}) => ProxyNode(
      id: id,
      name: '测试-HY2',
      protocol: ProxyProtocol.hysteria2,
      address: 'example.invalid',
      port: 443,
      password: 'fake-hy2-password',
      sni: 'www.example.invalid',
      obfsPassword: 'fake-obfs',
      upMbps: 100,
      downMbps: 200,
    );

ProxyNode tuicNode({String id = 'node-tuic-1'}) => ProxyNode(
      id: id,
      name: '测试-TUIC',
      protocol: ProxyProtocol.tuic,
      address: 'example.invalid',
      port: 443,
      uuid: '11111111-2222-3333-4444-555555555555',
      password: 'fake-tuic-password',
      congestionControl: 'bbr',
    );

ProxyNode wgNode({String id = 'node-wg-1'}) => ProxyNode(
      id: id,
      name: '测试-WG',
      protocol: ProxyProtocol.wireguard,
      address: 'example.invalid',
      port: 51820,
      privateKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
      peerPublicKey: 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=',
      localAddress: ['10.0.0.2/32'],
      mtu: 1280,
      reserved: [0, 0, 0],
    );

ProxyNode ssNode({String id = 'node-ss-1'}) => ProxyNode(
      id: id,
      name: '测试-SS',
      protocol: ProxyProtocol.shadowsocks,
      address: 'example.invalid',
      port: 8388,
      method: 'aes-256-gcm',
      password: 'fake-ss-password',
    );

ProxyNode policyGroupNode({String id = 'node-group-1'}) => ProxyNode(
      id: id,
      name: '测试-策略组',
      protocol: ProxyProtocol.policyGroup,
      address: '',
      port: 0,
      policyGroupType: 'select',
      policyGroupProxies: ['测试-VLESS-Reality', 'DIRECT'],
    );

/// 全部 7 个传输协议节点各一个（策略组除外，单独测）。
List<ProxyNode> allProtocolNodes() => [
      vlessRealityNode(),
      vmessWsTlsNode(),
      trojanNode(),
      hy2Node(),
      tuicNode(),
      wgNode(),
      ssNode(),
    ];
