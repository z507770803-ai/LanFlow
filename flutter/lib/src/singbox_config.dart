// LanFlow 三核管理器 —— sing-box JSON 配置生成器。
//
// 纯 Dart，不依赖 Flutter。输入统一节点模型，输出 sing-box 能直接跑的 JSON。
//
// 结构（常驻配置，与 Xray 生成器对称）：
//   - 每个 sing-box 节点一个 socks 入站（127.0.0.1:22100+，tag `socks-<port>`）
//   - 每个节点一个 outbound（tag `proxy-<port>`）
//   - route：inbound -> outbound，一一对应；final 指向 direct（规则模式
//     下调用方追加用户规则；GLOBAL 模式下每条入站规则已覆盖全部流量）
//   - experimental.clash_api.external_controller：127.0.0.1:22001，
//     流量统计与测延迟走 Clash API（GET /traffic、/connections、
//     /proxies/<name>/delay）
//   - TUN：可选，tunEnabled=true 时加一个 tun 入站（见 buildResident 参数）。
//     安卓上 TUN fd 由 VpnService 经 libbox PlatformInterface 提供，
//     形态以真机联调为准，本生成器只负责把 tun 入站写进配置。
//
// 逻辑借鉴来源（只读参考，代码新写）：
//   - v2rayNG SingBoxConfigGenerator.kt（HY2 / WireGuard 出站字段集）
//   - v2rayN sing-box 生成器（clash_api、route 写法）

import 'dart:convert';

import 'config_result.dart';
import 'core_router.dart';
import 'node_model.dart';

class SingboxConfigBuilder {
  SingboxConfigBuilder._();

  /// 生成 sing-box 常驻配置。[nodes] 是全量节点，只取分到 sing-box 的那些。
  static BuildResult buildResident(
    List<ProxyNode> nodes, {
    required Map<String, int> nodePorts,
    int clashApiPort = CorePorts.singboxApi,
    String logLevel = 'warn',
    bool tunEnabled = false,
  }) {
    final sbNodes = PortAllocator.nodesFor(nodes, CoreId.singbox);
    final skipped = <SkippedNode>[];
    final inbounds = <Map<String, dynamic>>[];
    final outbounds = <Map<String, dynamic>>[];
    final rules = <Map<String, dynamic>>[];

    if (tunEnabled) {
      inbounds.add({
        'type': 'tun',
        'tag': 'tun-in',
        'interface_name': 'lanflow-tun',
        'address': ['172.19.0.1/30'],
        'auto_route': true,
        'strict_route': true,
      });
      rules.add({
        'inbound': 'tun-in',
        'outbound': 'proxy-direct-route',
      });
    }

    for (final node in sbNodes) {
      final problems = node.validate();
      if (problems.isNotEmpty) {
        skipped.add(SkippedNode(
            nodeId: node.id, reason: 'sing-box 跳过：${problems.join('；')}'));
        continue;
      }
      final port = nodePorts[node.id];
      if (port == null) {
        skipped.add(SkippedNode(
            nodeId: node.id, reason: 'sing-box 跳过：未分配到本地端口'));
        continue;
      }
      final outbound = buildOutbound(node, port);
      if (outbound == null) {
        skipped.add(SkippedNode(
            nodeId: node.id,
            reason: 'sing-box 不支持该协议：${node.protocol.name}'));
        continue;
      }
      inbounds.add({
        'type': 'socks',
        'tag': 'socks-$port',
        'listen': '127.0.0.1',
        'listen_port': port,
      });
      outbounds.add(outbound);
      rules.add({
        'inbound': 'socks-$port',
        'outbound': 'proxy-$port',
      });
    }

    outbounds.add({'type': 'direct', 'tag': 'direct'});
    outbounds.add({'type': 'block', 'tag': 'block'});
    if (tunEnabled) {
      // TUN 入站的默认出口：调用方在选节点后把这条规则的 outbound
      // 指到选中节点的 proxy-<port>（热重载配置，不重启核）。
      outbounds.add({'type': 'direct', 'tag': 'proxy-direct-route'});
    }

    final doc = <String, dynamic>{
      'log': {'level': logLevel},
      'inbounds': inbounds,
      'outbounds': outbounds,
      'route': {
        'rules': rules,
        'final': 'direct',
      },
      'experimental': {
        'clash_api': {
          'external_controller': '127.0.0.1:$clashApiPort',
        },
      },
    };
    return BuildResult(
        text: const JsonEncoder.withIndent('  ').convert(doc),
        skipped: skipped);
  }

  /// 单节点配置（测延迟 / 速度测试用）。
  static BuildResult buildSingle(
    ProxyNode node, {
    required int localPort,
    int clashApiPort = CorePorts.singboxApi,
  }) {
    final outbound = buildOutbound(node, localPort);
    if (outbound == null) {
      return BuildResult(
          text: '',
          skipped: [
            SkippedNode(
                nodeId: node.id,
                reason: 'sing-box 不支持该协议：${node.protocol.name}')
          ]);
    }
    final doc = <String, dynamic>{
      'log': {'level': 'warn'},
      'inbounds': [
        {
          'type': 'socks',
          'tag': 'socks-$localPort',
          'listen': '127.0.0.1',
          'listen_port': localPort,
        },
      ],
      'outbounds': [
        outbound,
        {'type': 'direct', 'tag': 'direct'},
      ],
      'route': {
        'rules': [
          {'inbound': 'socks-$localPort', 'outbound': 'proxy-$localPort'},
        ],
        'final': 'direct',
      },
      'experimental': {
        'clash_api': {
          'external_controller': '127.0.0.1:$clashApiPort',
        },
      },
    };
    return BuildResult(
        text: const JsonEncoder.withIndent('  ').convert(doc));
  }

  /// 单个节点的 outbound。tag 固定为 `proxy-<localPort>`。
  /// sing-box 能表达全部传输协议的 outbound，所以这里是“全协议”生成器：
  /// HY2 / TUIC / WireGuard 是它的主力，VLESS / VMess / Trojan / SS 是
  /// 给 coreOverride 强制指定到 sing-box 的节点准备的。
  static Map<String, dynamic>? buildOutbound(ProxyNode node, int localPort) {
    final tag = 'proxy-$localPort';
    switch (node.protocol) {
      case ProxyProtocol.hysteria2:
        return {
          'type': 'hysteria2',
          'tag': tag,
          'server': node.address,
          'server_port': node.port,
          'version': 2,
          if (node.password.isNotEmpty) 'password': node.password,
          'tls': {
            'enabled': true,
            'server_name':
                node.sni.isNotEmpty ? node.sni : node.address,
            'insecure': node.insecure,
            'alpn': node.alpn.isNotEmpty
                ? node.alpn.split(',').map((e) => e.trim()).toList()
                : ['h3'],
          },
          if (node.obfsPassword.isNotEmpty)
            'obfs': {
              'type': 'salamander',
              'password': node.obfsPassword,
            },
          if (node.upMbps != null) 'up_mbps': node.upMbps,
          if (node.downMbps != null) 'down_mbps': node.downMbps,
        };
      case ProxyProtocol.tuic:
        return {
          'type': 'tuic',
          'tag': tag,
          'server': node.address,
          'server_port': node.port,
          'uuid': node.uuid,
          'password': node.password,
          if (node.congestionControl.isNotEmpty)
            'congestion_control': node.congestionControl,
          'tls': {
            'enabled': true,
            'server_name':
                node.sni.isNotEmpty ? node.sni : node.address,
            'insecure': node.insecure,
            'alpn': node.alpn.isNotEmpty
                ? node.alpn.split(',').map((e) => e.trim()).toList()
                : ['h3'],
          },
        };
      case ProxyProtocol.wireguard:
        return {
          'type': 'wireguard',
          'tag': tag,
          'server': node.address,
          'server_port': node.port,
          'system_interface': false,
          'private_key': node.privateKey,
          'peer_public_key': node.peerPublicKey,
          if (node.preSharedKey.isNotEmpty)
            'pre_shared_key': node.preSharedKey,
          'local_address': node.localAddress.isNotEmpty
              ? node.localAddress
              : ['10.0.0.2/32'],
          if (node.mtu != null) 'mtu': node.mtu,
          if (node.reserved.length == 3) 'reserved': node.reserved,
        };
      case ProxyProtocol.vless:
        return {
          'type': 'vless',
          'tag': tag,
          'server': node.address,
          'server_port': node.port,
          'uuid': node.uuid,
          if (node.flow.isNotEmpty) 'flow': node.flow,
          ..._transport(node),
        };
      case ProxyProtocol.vmess:
        return {
          'type': 'vmess',
          'tag': tag,
          'server': node.address,
          'server_port': node.port,
          'uuid': node.uuid,
          'alter_id': node.alterId,
          'security': node.cipher.isNotEmpty ? node.cipher : 'auto',
          ..._transport(node),
        };
      case ProxyProtocol.trojan:
        return {
          'type': 'trojan',
          'tag': tag,
          'server': node.address,
          'server_port': node.port,
          'password': node.password,
          ..._transport(node),
        };
      case ProxyProtocol.shadowsocks:
        return {
          'type': 'shadowsocks',
          'tag': tag,
          'server': node.address,
          'server_port': node.port,
          'method': node.method.isNotEmpty ? node.method : 'none',
          'password': node.password,
        };
      case ProxyProtocol.socks:
        return {
          'type': 'socks',
          'tag': tag,
          'server': node.address,
          'server_port': node.port,
          if (node.username.isNotEmpty) 'username': node.username,
          if (node.password.isNotEmpty) 'password': node.password,
        };
      case ProxyProtocol.http:
        return {
          'type': 'http',
          'tag': tag,
          'server': node.address,
          'server_port': node.port,
          if (node.username.isNotEmpty) 'username': node.username,
          if (node.password.isNotEmpty) 'password': node.password,
          ..._transport(node),
        };
      case ProxyProtocol.hysteria:
      case ProxyProtocol.policyGroup:
      case ProxyProtocol.custom:
        return null;
    }
  }

  /// sing-box 的 transport / tls 段（VLESS / VMess / Trojan / HTTP 共用）。
  static Map<String, dynamic> _transport(ProxyNode node) {
    final result = <String, dynamic>{};
    switch (node.network) {
      case TransportNetwork.ws:
        result['transport'] = {
          'type': 'ws',
          'path': node.path.isNotEmpty ? node.path : '/',
          if (node.host.isNotEmpty)
            'headers': {'Host': node.host},
        };
      case TransportNetwork.grpc:
        result['transport'] = {
          'type': 'grpc',
          'service_name': node.grpcServiceName,
        };
      case TransportNetwork.http:
        result['transport'] = {
          'type': 'http',
          'path': node.path.isNotEmpty ? node.path : '/',
          if (node.host.isNotEmpty) 'host': [node.host],
        };
      case TransportNetwork.tcp:
      case TransportNetwork.h2:
      case TransportNetwork.kcp:
      case TransportNetwork.quic:
      case TransportNetwork.xhttp:
        break;
    }
    switch (node.security) {
      case StreamSecurity.tls:
        result['tls'] = {
          'enabled': true,
          'server_name': node.sni.isNotEmpty ? node.sni : node.address,
          if (node.fingerprint.isNotEmpty)
            'utls': {'enabled': true, 'fingerprint': node.fingerprint},
          if (node.alpn.isNotEmpty)
            'alpn': node.alpn.split(',').map((e) => e.trim()).toList(),
          'insecure': node.insecure,
        };
      case StreamSecurity.reality:
        result['tls'] = {
          'enabled': true,
          'server_name': node.sni.isNotEmpty ? node.sni : node.address,
          if (node.fingerprint.isNotEmpty)
            'utls': {'enabled': true, 'fingerprint': node.fingerprint},
          'reality': {
            'enabled': true,
            'public_key': node.realityPublicKey,
            if (node.realityShortId.isNotEmpty)
              'short_id': node.realityShortId,
          },
          'insecure': node.insecure,
        };
      case StreamSecurity.none:
        break;
    }
    return result;
  }
}
