// LanFlow 三核管理器 —— Xray JSON 配置生成器。
//
// 纯 Dart，不依赖 Flutter。输入统一节点模型，输出 Xray 能直接跑的 JSON。
//
// 结构（常驻配置，参考 v2rayN MultiCoreConfigBuilder 的做法，逻辑重写）：
//   - 每个 Xray 节点一个 mixed 入站（127.0.0.1:21100+，tag `mixed-<port>`）
//   - 每个节点一个 outbound（tag `proxy-<port>`）
//   - routing：inboundTag -> outboundTag，一一对应；GLOBAL 模式下这就是
//     全部规则；规则模式下调用方在后面追加 direct/block 与用户规则
//     （见 core_manager.dart 的 mode 处理，本生成器只负责“每个节点
//     各自通”的底子）
//   - stats + policy.system.stats* + metrics.listen：流量统计走 Xray
//     gRPC StatsService，metrics 挂在 127.0.0.1:21001
//
// 逻辑借鉴来源（只读参考，代码新写）：
//   - v2rayN ServiceLib CoreConfigHandler.GenerateClientSpeedtestConfig
//     （一节点一入站 + 一出站 + 一路由规则的生成思路）
//   - v2rayNG CoreConfigManager / CoreConfigContextBuilder（出站字段集）

import 'dart:convert';

import 'config_result.dart';
import 'core_router.dart';
import 'node_model.dart';

class XrayConfigBuilder {
  XrayConfigBuilder._();

  /// 生成 Xray 常驻配置。[nodes] 是全量节点，只取分到 Xray 的那些。
  /// [nodePorts] 是 PortAllocator.allocate 的结果（nodeId → 本地入站端口）。
  static BuildResult buildResident(
    List<ProxyNode> nodes, {
    required Map<String, int> nodePorts,
    int statsPort = CorePorts.xrayStats,
    String logLevel = 'warning',
  }) {
    final xrayNodes = PortAllocator.nodesFor(nodes, CoreId.xray);
    final skipped = <SkippedNode>[];
    final inbounds = <Map<String, dynamic>>[];
    final outbounds = <Map<String, dynamic>>[];
    final rules = <Map<String, dynamic>>[];

    for (final node in xrayNodes) {
      final problems = node.validate();
      if (problems.isNotEmpty) {
        skipped.add(SkippedNode(
            nodeId: node.id, reason: 'Xray 跳过：${problems.join('；')}'));
        continue;
      }
      final port = nodePorts[node.id];
      if (port == null) {
        skipped.add(
            SkippedNode(nodeId: node.id, reason: 'Xray 跳过：未分配到本地端口'));
        continue;
      }
      final outbound = buildOutbound(node, port);
      if (outbound == null) {
        skipped.add(SkippedNode(
            nodeId: node.id, reason: 'Xray 不支持该协议：${node.protocol.name}'));
        continue;
      }
      inbounds.add({
        'tag': 'mixed-$port',
        'protocol': 'mixed',
        'listen': '127.0.0.1',
        'port': port,
        'sniffing': {
          'enabled': true,
          'destOverride': ['http', 'tls', 'quic'],
        },
      });
      outbounds.add(outbound);
      rules.add({
        'type': 'field',
        'inboundTag': ['mixed-$port'],
        'outboundTag': 'proxy-$port',
      });
    }

    // direct / block：规则模式的用户规则要用到，GLOBAL 模式下不用但留着无害。
    outbounds.add({'protocol': 'freedom', 'tag': 'direct'});
    outbounds.add({'protocol': 'blackhole', 'tag': 'block'});

    final doc = <String, dynamic>{
      'log': {'loglevel': logLevel},
      'stats': {},
      'policy': {
        'system': {
          'statsOutboundDownlink': true,
          'statsOutboundUplink': true,
        },
      },
      'metrics': {'listen': '127.0.0.1:$statsPort'},
      'inbounds': inbounds,
      'outbounds': outbounds,
      'routing': {
        'domainStrategy': 'AsIs',
        'rules': rules,
      },
    };
    return BuildResult(
        text: const JsonEncoder.withIndent('  ').convert(doc),
        skipped: skipped);
  }

  /// 单节点配置（测延迟 / 速度测试用：一个 mixed 入站 + 一个出站）。
  static BuildResult buildSingle(
    ProxyNode node, {
    required int localPort,
    int statsPort = CorePorts.xrayStats,
  }) {
    final outbound = buildOutbound(node, localPort);
    if (outbound == null) {
      return BuildResult(
          text: '',
          skipped: [
            SkippedNode(
                nodeId: node.id,
                reason: 'Xray 不支持该协议：${node.protocol.name}')
          ]);
    }
    final doc = <String, dynamic>{
      'log': {'loglevel': 'warning'},
      'inbounds': [
        {
          'tag': 'mixed-$localPort',
          'protocol': 'mixed',
          'listen': '127.0.0.1',
          'port': localPort,
        },
      ],
      'outbounds': [
        outbound,
        {'protocol': 'freedom', 'tag': 'direct'},
      ],
      'routing': {
        'rules': [
          {
            'type': 'field',
            'inboundTag': ['mixed-$localPort'],
            'outboundTag': 'proxy-$localPort',
          },
        ],
      },
    };
    return BuildResult(
        text: const JsonEncoder.withIndent('  ').convert(doc));
  }

  /// 单个节点的 outbound。返回 null = 该协议 Xray 生成器不支持。
  /// tag 固定为 `proxy-<localPort>`，与入站 / 路由规则对应。
  static Map<String, dynamic>? buildOutbound(ProxyNode node, int localPort) {
    final tag = 'proxy-$localPort';
    switch (node.protocol) {
      case ProxyProtocol.vless:
        return {
          'protocol': 'vless',
          'tag': tag,
          'settings': {
            'vnext': [
              {
                'address': node.address,
                'port': node.port,
                'users': [
                  {
                    'id': node.uuid,
                    'encryption': 'none',
                    if (node.flow.isNotEmpty) 'flow': node.flow,
                  },
                ],
              },
            ],
          },
          'streamSettings': _streamSettings(node),
        };
      case ProxyProtocol.vmess:
        return {
          'protocol': 'vmess',
          'tag': tag,
          'settings': {
            'vnext': [
              {
                'address': node.address,
                'port': node.port,
                'users': [
                  {
                    'id': node.uuid,
                    'alterId': node.alterId,
                    'security':
                        node.cipher.isNotEmpty ? node.cipher : 'auto',
                  },
                ],
              },
            ],
          },
          'streamSettings': _streamSettings(node),
        };
      case ProxyProtocol.trojan:
        return {
          'protocol': 'trojan',
          'tag': tag,
          'settings': {
            'servers': [
              {
                'address': node.address,
                'port': node.port,
                'password': node.password,
              },
            ],
          },
          'streamSettings': _streamSettings(node),
        };
      case ProxyProtocol.shadowsocks:
        return {
          'protocol': 'shadowsocks',
          'tag': tag,
          'settings': {
            'servers': [
              {
                'address': node.address,
                'port': node.port,
                'method': node.method.isNotEmpty ? node.method : 'none',
                'password': node.password,
                'uot': true,
              },
            ],
          },
        };
      case ProxyProtocol.socks:
        return {
          'protocol': 'socks',
          'tag': tag,
          'settings': {
            'servers': [
              {
                'address': node.address,
                'port': node.port,
                if (node.username.isNotEmpty || node.password.isNotEmpty)
                  'users': [
                    {'user': node.username, 'pass': node.password},
                  ],
              },
            ],
          },
        };
      case ProxyProtocol.http:
        return {
          'protocol': 'http',
          'tag': tag,
          'settings': {
            'servers': [
              {
                'address': node.address,
                'port': node.port,
                if (node.username.isNotEmpty || node.password.isNotEmpty)
                  'users': [
                    {'user': node.username, 'pass': node.password},
                  ],
              },
            ],
          },
        };
      case ProxyProtocol.hysteria:
        // Hysteria v1：沿用 v2rayNG 的路由（走 Xray）。
        // 注意：Xray 侧 hysteria1 支持以真机实测为准，不保证。
        return {
          'protocol': 'hysteria',
          'tag': tag,
          'settings': {
            'servers': [
              {
                'address': node.address,
                'port': node.port,
                'password': node.password,
              },
            ],
          },
        };
      case ProxyProtocol.custom:
        // 手写配置原文：调用方直接用原文起核，不经过本生成器。
        // 这里返回 null，让调用方走 custom 分支。
        return null;
      case ProxyProtocol.hysteria2:
      case ProxyProtocol.tuic:
      case ProxyProtocol.wireguard:
      case ProxyProtocol.policyGroup:
        return null;
    }
  }

  /// streamSettings：network + security（tls / reality / none）。
  static Map<String, dynamic> _streamSettings(ProxyNode node) {
    final settings = <String, dynamic>{
      'network': node.network.name,
    };
    switch (node.security) {
      case StreamSecurity.tls:
        settings['security'] = 'tls';
        settings['tlsSettings'] = {
          if (node.sni.isNotEmpty) 'serverName': node.sni,
          if (node.fingerprint.isNotEmpty) 'fingerprint': node.fingerprint,
          if (node.alpn.isNotEmpty)
            'alpn': node.alpn.split(',').map((e) => e.trim()).toList(),
          'allowInsecure': node.insecure,
        };
      case StreamSecurity.reality:
        settings['security'] = 'reality';
        settings['realitySettings'] = {
          if (node.sni.isNotEmpty) 'serverName': node.sni,
          if (node.fingerprint.isNotEmpty) 'fingerprint': node.fingerprint,
          'publicKey': node.realityPublicKey,
          if (node.realityShortId.isNotEmpty)
            'shortId': node.realityShortId,
          'spiderX': '/',
        };
      case StreamSecurity.none:
        break;
    }
    switch (node.network) {
      case TransportNetwork.ws:
        settings['wsSettings'] = {
          'path': node.path.isNotEmpty ? node.path : '/',
          if (node.host.isNotEmpty)
            'headers': {'Host': node.host},
        };
      case TransportNetwork.grpc:
        settings['grpcSettings'] = {
          'serviceName':
              node.grpcServiceName.isNotEmpty ? node.grpcServiceName : '',
        };
      case TransportNetwork.http:
        settings['httpSettings'] = {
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
    return settings;
  }
}
