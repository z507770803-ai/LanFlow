// LanFlow 三核管理器 —— Clash YAML 配置生成器（Mihomo）。
//
// 纯 Dart，不依赖 Flutter，不依赖 yaml 包（手写最小 YAML 发射器，
// 避免给核心层多引一个依赖；发射器只覆盖本生成器用到的结构）。
// 输入统一节点模型，输出 Mihomo 能直接跑的 YAML。
//
// 结构（常驻配置，参考 v2rayN MultiCoreConfigBuilder 的做法，逻辑重写）：
//   - proxies：全部 Mihomo 节点（VLESS / VMess / Trojan / Shadowsocks /
//     SOCKS / HTTP + 策略组定义本身）
//   - proxy-groups：一个 select 组 `LanFlow`，含全部代理 + DIRECT
//   - listeners：每个 Mihomo 节点一个 mixed 监听（127.0.0.1:23100+，
//     绑定到该节点的 proxy）——切换节点 = 分发器改目标端口，不动配置
//   - rules：MATCH,LanFlow（规则模式下调用方替换为用户规则集，
//     GLOBAL 模式保持 MATCH 走选中组）
//   - external-controller：127.0.0.1:23001，流量统计与测延迟走 REST API
//     （GET /traffic、/connections、/proxies/<name>/delay）
//
// 已知待验证（Windows 真机，v2rayN 分支遗留的 TODO，原样接过来）：
//   listeners 里 `proxy:` 字段的写法需跑 `mihomo -f <file>` 校验一次。
//
// 逻辑借鉴来源（只读参考，代码新写）：
//   - v2rayN MultiCoreConfigBuilder.BuildMihomoProxy
//   - v2rayNG MihomoConfigGenerator.kt（proxy 字段集）

import 'config_result.dart';
import 'core_router.dart';
import 'node_model.dart';

class ClashConfigBuilder {
  ClashConfigBuilder._();

  /// select 组名（与 v2rayN 分支一致）。
  static const String selectorGroup = 'LanFlow';

  /// 生成 Mihomo 常驻配置。[nodes] 是全量节点，只取分到 Mihomo 的那些。
  static BuildResult buildResident(
    List<ProxyNode> nodes, {
    required Map<String, int> nodePorts,
    int apiPort = CorePorts.mihomoApi,
    int mixedPort = CorePorts.mihomoMixed,
    String mode = 'rule',
    String logLevel = 'warning',
  }) {
    final mihomoNodes = PortAllocator.nodesFor(nodes, CoreId.mihomo);
    final skipped = <SkippedNode>[];
    final proxies = <Map<String, dynamic>>[];
    final proxyNames = <String>{};
    final listeners = <Map<String, dynamic>>[];
    final groupNodes = <ProxyNode>[];

    for (final node in mihomoNodes) {
      final problems = node.validate();
      if (problems.isNotEmpty) {
        skipped.add(SkippedNode(
            nodeId: node.id, reason: 'Mihomo 跳过：${problems.join('；')}'));
        continue;
      }
      final port = nodePorts[node.id];
      if (port == null) {
        skipped.add(SkippedNode(nodeId: node.id, reason: 'Mihomo 跳过：未分配到本地端口'));
        continue;
      }
      // 策略组不进 proxies：组定义和它自己的 listener 在下面单独处理。
      if (node.protocol == ProxyProtocol.policyGroup) {
        groupNodes.add(node);
        continue;
      }
      final proxy = buildProxy(node);
      if (proxy == null) {
        skipped.add(SkippedNode(
            nodeId: node.id, reason: 'Mihomo 不支持该协议：${node.protocol.name}'));
        continue;
      }
      proxies.add(proxy);
      proxyNames.add(proxy['name'] as String);
      listeners.add({
        'name': 'lanflow-$port',
        'type': 'mixed',
        'port': port,
        // 需 Windows 真机校验：listeners 绑定 proxy 的写法。
        'proxy': proxy['name'] as String,
      });
    }

    // 策略组：组定义进 proxy-groups，组自己占一个 mixed listener
    // （选组内成员时流量走组 listener）。组成员即使分到别的核，也要
    // 以 Clash proxy 的形式补进 proxies（不占 listener——成员自己的
    // listener 在它所属核的配置里），否则组里引用的名字解析不上；
    // Mihomo 跑不了的成员（HY2/TUIC/WireGuard）从组里去掉并记 skipped。
    final groupDefs = <Map<String, dynamic>>[];
    for (final group in groupNodes) {
      final port = nodePorts[group.id]!;
      final resolvedMembers = <String>[];
      for (final member in group.policyGroupProxies) {
        if (member == 'DIRECT' || member == 'REJECT') {
          resolvedMembers.add(member);
          continue;
        }
        final memberNode = nodes.where((n) => n.name == member).firstOrNull;
        if (memberNode == null) {
          skipped.add(SkippedNode(
              nodeId: group.id,
              reason: '策略组 ${group.name} 的成员 $member 不存在，已去掉'));
          continue;
        }
        final memberProxy = buildProxy(memberNode);
        if (memberProxy == null) {
          skipped.add(SkippedNode(
              nodeId: group.id,
              reason: '策略组 ${group.name} 的成员 $member '
                  '是 ${memberNode.protocol.name}，Mihomo 跑不了，已去掉'));
          continue;
        }
        final memberName = memberProxy['name'] as String;
        if (proxyNames.add(memberName)) proxies.add(memberProxy);
        resolvedMembers.add(memberName);
      }
      final groupName = '${group.name} (${_shortId(group.id)})';
      groupDefs.add(buildPolicyGroup(
        group,
        resolvedProxies: resolvedMembers,
      ));
      listeners.add({
        'name': 'lanflow-$port',
        'type': 'mixed',
        'port': port,
        'proxy': groupName,
      });
    }

    final doc = <String, dynamic>{
      'mixed-port': mixedPort,
      'allow-lan': false,
      'mode': mode.toLowerCase(),
      'log-level': logLevel,
      'ipv6': false,
      'external-controller': '127.0.0.1:$apiPort',
      'proxies': proxies,
      'proxy-groups': [
        {
          'name': selectorGroup,
          'type': 'select',
          'proxies': [...proxyNames, 'DIRECT'],
        },
        ...groupDefs,
      ],
      'listeners': listeners,
      'rules': ['MATCH,$selectorGroup'],
    };
    return BuildResult(text: YamlWriter.write(doc), skipped: skipped);
  }

  /// 单个节点的 Clash proxy 映射。返回 null = 该协议 Mihomo 生成器不支持。
  /// name 带 8 位 id 前缀，避免同名节点互相覆盖。
  static Map<String, dynamic>? buildProxy(ProxyNode node) {
    final name = '${node.name} (${_shortId(node.id)})';
    final base = <String, dynamic>{
      'name': name,
      'server': node.address,
      'port': node.port,
      'udp': true,
    };
    switch (node.protocol) {
      case ProxyProtocol.vless:
        base['type'] = 'vless';
        base['uuid'] = node.uuid;
        if (node.flow.isNotEmpty) base['flow'] = node.flow;
        _addTls(base, node);
        _addNetwork(base, node);
        return base;
      case ProxyProtocol.vmess:
        base['type'] = 'vmess';
        base['uuid'] = node.uuid;
        base['alterId'] = node.alterId;
        base['cipher'] = node.cipher.isNotEmpty ? node.cipher : 'auto';
        _addTls(base, node);
        _addNetwork(base, node);
        return base;
      case ProxyProtocol.trojan:
        base['type'] = 'trojan';
        base['password'] = node.password;
        if (node.sni.isNotEmpty) base['sni'] = node.sni;
        _addTls(base, node);
        _addNetwork(base, node);
        return base;
      case ProxyProtocol.shadowsocks:
        base['type'] = 'ss';
        base['cipher'] = node.method.isNotEmpty ? node.method : 'none';
        base['password'] = node.password;
        return base;
      case ProxyProtocol.socks:
        base['type'] = 'socks5';
        if (node.username.isNotEmpty) base['username'] = node.username;
        if (node.password.isNotEmpty) base['password'] = node.password;
        return base;
      case ProxyProtocol.http:
        base['type'] = 'http';
        if (node.username.isNotEmpty) base['username'] = node.username;
        if (node.password.isNotEmpty) base['password'] = node.password;
        return base;
      case ProxyProtocol.policyGroup:
        // 策略组节点本身就是一个 proxy-group，不进 proxies 列表；
        // buildResident 里用 buildPolicyGroup 单独处理组定义和 listener。
        // 这里返回 null 表示“不在 proxies 里”。
        return null;
      case ProxyProtocol.hysteria:
      case ProxyProtocol.hysteria2:
      case ProxyProtocol.tuic:
      case ProxyProtocol.wireguard:
      case ProxyProtocol.custom:
        return null;
    }
  }

  /// 策略组节点的 proxy-group 定义（追加到 proxy-groups 列表）。
  /// [resolvedProxies] 是解析好的成员名列表（`名字 (短id)`，DIRECT /
  /// REJECT 原样保留，被去掉的成员不在里面）；不传时原样输出成员名。
  static Map<String, dynamic> buildPolicyGroup(
    ProxyNode node, {
    List<String>? resolvedProxies,
  }) {
    return {
      'name': '${node.name} (${_shortId(node.id)})',
      'type': node.policyGroupType.isNotEmpty ? node.policyGroupType : 'select',
      'proxies': resolvedProxies ?? node.policyGroupProxies,
    };
  }

  static String _shortId(String id) => id.length <= 8 ? id : id.substring(0, 8);

  static void _addTls(Map<String, dynamic> proxy, ProxyNode node) {
    if (node.security == StreamSecurity.tls ||
        node.security == StreamSecurity.reality) {
      proxy['tls'] = true;
      if (node.sni.isNotEmpty) proxy['servername'] = node.sni;
      if (node.fingerprint.isNotEmpty) {
        proxy['fingerprint'] = node.fingerprint;
      }
      if (node.insecure) proxy['skip-cert-verify'] = true;
    }
    if (node.security == StreamSecurity.reality) {
      proxy['reality-opts'] = {
        if (node.realityPublicKey.isNotEmpty)
          'public-key': node.realityPublicKey,
        if (node.realityShortId.isNotEmpty) 'short-id': node.realityShortId,
      };
    }
  }

  static void _addNetwork(Map<String, dynamic> proxy, ProxyNode node) {
    switch (node.network) {
      case TransportNetwork.ws:
        proxy['network'] = 'ws';
        proxy['ws-opts'] = {
          if (node.path.isNotEmpty) 'path': node.path,
          if (node.host.isNotEmpty) 'headers': {'Host': node.host},
        };
      case TransportNetwork.grpc:
        proxy['network'] = 'grpc';
        if (node.grpcServiceName.isNotEmpty) {
          proxy['grpc-opts'] = {
            'grpc-service-name': node.grpcServiceName,
          };
        }
      case TransportNetwork.tcp:
      case TransportNetwork.http:
      case TransportNetwork.h2:
        proxy['network'] = node.network.name;
      case TransportNetwork.kcp:
      case TransportNetwork.quic:
      case TransportNetwork.xhttp:
        // Clash 没有直接对应的 network，留空走默认 tcp。
        break;
    }
  }
}

/// 最小 YAML 发射器：只覆盖 Map / List / String / num / bool / null。
/// 规则：
//   - 字符串含 YAML 特殊字符、首尾空白、看起来像数字/布尔/null、
//     或为空时用双引号包裹并转义反斜杠与双引号；其余原样输出。
//   - 空 Map/List 输出 `{}` / `[]`；嵌套按 2 空格缩进。
//   - 顶层键顺序 = 插入顺序（Dart Map 保持插入序）。
class YamlWriter {
  YamlWriter._();

  static String write(Map<String, dynamic> doc) {
    final out = StringBuffer();
    _writeMap(out, doc, 0);
    return out.toString();
  }

  static void _writeMap(
      StringBuffer out, Map<String, dynamic> map, int indent) {
    final pad = '  ' * indent;
    for (final entry in map.entries) {
      final key = _scalar(entry.key);
      final value = entry.value;
      if (value is Map<String, dynamic>) {
        if (value.isEmpty) {
          out.writeln('$pad$key: {}');
        } else {
          out.writeln('$pad$key:');
          _writeMap(out, value, indent + 1);
        }
      } else if (value is List) {
        if (value.isEmpty) {
          out.writeln('$pad$key: []');
        } else {
          out.writeln('$pad$key:');
          _writeList(out, value, indent + 1);
        }
      } else {
        out.writeln('$pad$key: ${_scalar(value)}');
      }
    }
  }

  static void _writeList(StringBuffer out, List<dynamic> list, int indent) {
    final pad = '  ' * indent;
    for (final item in list) {
      if (item is Map<String, dynamic>) {
        if (item.isEmpty) {
          out.writeln('$pad- {}');
        } else {
          // 首个键与 `- ` 同行，其余键对齐到 `- ` 之后。
          var first = true;
          for (final entry in item.entries) {
            final key = _scalar(entry.key);
            final value = entry.value;
            final prefix = first ? '$pad- ' : '$pad  ';
            first = false;
            if (value is Map<String, dynamic>) {
              if (value.isEmpty) {
                out.writeln('$prefix$key: {}');
              } else {
                out.writeln('$prefix$key:');
                _writeMap(out, value, indent + 2);
              }
            } else if (value is List) {
              if (value.isEmpty) {
                out.writeln('$prefix$key: []');
              } else {
                out.writeln('$prefix$key:');
                _writeList(out, value, indent + 2);
              }
            } else {
              out.writeln('$prefix$key: ${_scalar(value)}');
            }
          }
        }
      } else if (item is List) {
        out.writeln('$pad-');
        _writeList(out, item, indent + 1);
      } else {
        out.writeln('$pad- ${_scalar(item)}');
      }
    }
  }

  static String _scalar(Object? value) {
    if (value == null) return 'null';
    if (value is bool) return value ? 'true' : 'false';
    if (value is num) return value.toString();
    final s = value.toString();
    if (_needsQuotes(s)) {
      final escaped = s.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
      return '"$escaped"';
    }
    return s;
  }

  static final _plainSafe = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_\-./:@+]*$');

  static bool _needsQuotes(String s) {
    if (s.isEmpty) return true;
    if (s != s.trim()) return true;
    if (s == 'true' ||
        s == 'false' ||
        s == 'null' ||
        s == '~' ||
        num.tryParse(s) != null) {
      return true;
    }
    if (!_plainSafe.hasMatch(s)) return true;
    if (s.contains(': ') || s.contains(' #')) return true;
    return false;
  }
}
