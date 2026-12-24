import 'package:lanflow_core/lanflow_core.dart';
import 'package:lan_flow/models/clash_config.dart';
import 'package:yaml/yaml.dart';

/// Clash proxy map 与统一节点模型 [ProxyNode] 之间的桥接
///（统一模型是唯一数据源，Clash YAML 只是 Mihomo 的中间格式）。

String _str(Object? value, [String fallback = '']) {
  if (value == null) return fallback;
  return value.toString();
}

int _int(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  if (value is String) {
    final match = RegExp(r'-?\d+').firstMatch(value);
    if (match != null) return int.tryParse(match.group(0)!) ?? fallback;
  }
  return fallback;
}

bool _bool(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is String) return value.toLowerCase() == 'true';
  return fallback;
}

List<String> _strList(Object? value) {
  if (value is List) return [for (final item in value) item.toString()];
  if (value is String && value.isNotEmpty) return [value];
  return const [];
}

Map<String, Object?> _map(Object? value) {
  if (value is Map) {
    return {for (final e in value.entries) e.key.toString(): e.value};
  }
  return const {};
}

TransportNetwork _network(Object? value) {
  return switch (_str(value).toLowerCase()) {
    'ws' => TransportNetwork.ws,
    'grpc' => TransportNetwork.grpc,
    'h2' => TransportNetwork.h2,
    'http' => TransportNetwork.http,
    'kcp' => TransportNetwork.kcp,
    'quic' => TransportNetwork.quic,
    'xhttp' => TransportNetwork.xhttp,
    _ => TransportNetwork.tcp,
  };
}

/// Clash 的 type 名，供代理页展示用（[Proxy] 的 type 沿用它）。
String clashTypeName(ProxyProtocol protocol) => switch (protocol) {
  ProxyProtocol.vless => 'vless',
  ProxyProtocol.vmess => 'vmess',
  ProxyProtocol.trojan => 'trojan',
  ProxyProtocol.shadowsocks => 'ss',
  ProxyProtocol.socks => 'socks5',
  ProxyProtocol.http => 'http',
  ProxyProtocol.hysteria => 'hysteria',
  ProxyProtocol.hysteria2 => 'hysteria2',
  ProxyProtocol.tuic => 'tuic',
  ProxyProtocol.wireguard => 'wireguard',
  ProxyProtocol.policyGroup => 'select',
  ProxyProtocol.custom => 'custom',
};

/// Clash proxy map → [ProxyNode]；不支持的 type 返回 null。
/// [id] 由调用方给（`clash:<name>` / `custom:<id>`），导入间须稳定，绝不用下标。
ProxyNode? proxyNodeFromClashMap(
  Map<String, Object?> definition, {
  required String id,
  String group = '',
}) {
  final type = _str(definition['type']).toLowerCase();
  if (type == 'select' ||
      type == 'url-test' ||
      type == 'fallback' ||
      type == 'load-balance' ||
      type == 'relay') {
    return ProxyNode(
      id: id,
      name: _str(definition['name']),
      protocol: ProxyProtocol.policyGroup,
      address: '',
      port: 0,
      group: group,
      policyGroupType: type,
      policyGroupProxies: _strList(definition['proxies']),
    );
  }
  final protocol = switch (type) {
    'vless' => ProxyProtocol.vless,
    'vmess' => ProxyProtocol.vmess,
    'trojan' => ProxyProtocol.trojan,
    'ss' || 'shadowsocks' => ProxyProtocol.shadowsocks,
    'socks5' || 'socks' => ProxyProtocol.socks,
    'http' => ProxyProtocol.http,
    'hysteria' => ProxyProtocol.hysteria,
    'hysteria2' => ProxyProtocol.hysteria2,
    'tuic' => ProxyProtocol.tuic,
    'wireguard' => ProxyProtocol.wireguard,
    _ => null,
  };
  if (protocol == null) return null;

  var server = _str(definition['server']);
  var port = _int(definition['port']);
  if (port == 0 && server.contains(':')) {
    final parts = server.split(':');
    port = _int(parts.removeLast());
    server = parts.join(':');
  }
  final realityOpts = _map(definition['reality-opts']);
  final wsOpts = _map(definition['ws-opts']);
  final grpcOpts = _map(definition['grpc-opts']);
  final wsHeaders = _map(wsOpts['headers']);
  final security = realityOpts.isNotEmpty
      ? StreamSecurity.reality
      : _bool(definition['tls'])
      ? StreamSecurity.tls
      : StreamSecurity.none;
  final alpn = definition['alpn'] is List
      ? (definition['alpn'] as List).join(',')
      : _str(definition['alpn']);

  String password = _str(definition['password']);
  if (password.isEmpty) password = _str(definition['auth-str']);
  if (password.isEmpty) {
    final auth = definition['auth'];
    if (auth is Map) password = _str(auth['password']);
  }
  final peers = definition['peers'] is List
      ? (definition['peers'] as List).map(_map).toList()
      : const <Map<String, Object?>>[];
  final peer = peers.isEmpty ? const <String, Object?>{} : peers.first;
  if (peers.isNotEmpty) {
    final endpoint = _str(peer['endpoint']);
    if (endpoint.contains(':') && server.isEmpty) {
      final parts = endpoint.split(':');
      port = _int(parts.removeLast());
      server = parts.join(':');
    }
  }
  final reserved = definition['reserved'];
  final reservedInts = reserved is List
      ? [for (final v in reserved) _int(v)]
      : reserved is String
      ? [for (final part in reserved.split(',')) _int(part.trim())]
      : const <int>[];

  return ProxyNode(
    id: id,
    name: _str(definition['name']),
    protocol: protocol,
    address: server,
    port: port,
    group: group,
    uuid: _str(definition['uuid']),
    password: password,
    username: _str(definition['username']),
    alterId: _int(definition['alterId']),
    cipher: _str(definition['cipher']),
    method: protocol == ProxyProtocol.shadowsocks
        ? _str(definition['cipher'])
        : '',
    network: _network(definition['network']),
    security: security,
    sni: _str(definition['servername']).ifEmpty(_str(definition['sni'])),
    fingerprint: _str(definition['fingerprint']),
    alpn: alpn,
    path: _str(wsOpts['path']),
    host: _str(wsHeaders['Host']),
    grpcServiceName: _str(grpcOpts['grpc-service-name']),
    realityPublicKey: _str(realityOpts['public-key']),
    realityShortId: _str(realityOpts['short-id']),
    flow: _str(definition['flow']),
    insecure: _bool(definition['skip-cert-verify']),
    obfsPassword: _str(definition['obfs-password']),
    upMbps: definition.containsKey('up') ? _int(definition['up']) : null,
    downMbps: definition.containsKey('down') ? _int(definition['down']) : null,
    congestionControl: _str(definition['congestion-controller']),
    privateKey: _str(definition['private-key']),
    peerPublicKey: _str(
      peer['public-key'],
    ).ifEmpty(_str(definition['public-key'])),
    preSharedKey: _str(
      peer['pre-shared-key'],
    ).ifEmpty(_str(definition['pre-shared-key'])),
    localAddress: _strList(
      definition['ip'],
    ).ifEmpty(_strList(peer['allowed-ips'])),
    mtu: definition.containsKey('mtu') ? _int(definition['mtu']) : null,
    reserved: reservedInts,
    policyGroupType: '',
    policyGroupProxies: const [],
  );
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

extension on List<String> {
  List<String> ifEmpty(List<String> other) => isEmpty ? other : this;
}

/// 自建节点（[CustomProxy]）→ 节点。
ProxyNode? proxyNodeFromCustomProxy(CustomProxy proxy, {String group = ''}) {
  return proxyNodeFromClashMap(
    Map<String, Object?>.from(proxy.definition),
    id: 'custom:${proxy.id}',
    group: group,
  );
}

/// 一份 Clash YAML 文本里的 `proxies:` 原始 map 列表（原样返回，不经节点模型）。
List<Map<String, Object?>> clashProxyMapsFromYamlText(String yamlText) {
  try {
    final doc = loadYaml(yamlText);
    if (doc is! YamlMap) return const [];
    final proxies = doc['proxies'];
    if (proxies is! YamlList) return const [];
    return [
      for (final item in proxies)
        if (item is YamlMap)
          {for (final e in item.entries) e.key.toString(): e.value},
    ];
  } catch (_) {
    return const [];
  }
}

/// 一份 Clash YAML 文本 → 节点列表（取 `proxies:` 与 `proxy-groups:` 两节；
/// 同名节点加 `#2` 后缀区分）。解析失败返回空列表，不抛异常。
List<ProxyNode> proxyNodesFromYamlText(String yamlText, {String group = ''}) {
  final nodes = <ProxyNode>[];
  final seenNames = <String, int>{};
  String uniqueId(String name) {
    final count = (seenNames[name] ?? 0) + 1;
    seenNames[name] = count;
    return count == 1 ? 'clash:$name' : 'clash:$name#$count';
  }

  try {
    final doc = loadYaml(yamlText);
    if (doc is! YamlMap) return nodes;
    final proxies = doc['proxies'];
    if (proxies is YamlList) {
      for (final item in proxies) {
        if (item is! YamlMap) continue;
        final def = {for (final e in item.entries) e.key.toString(): e.value};
        final node = proxyNodeFromClashMap(
          def,
          id: uniqueId(_str(def['name'])),
          group: group,
        );
        if (node != null) nodes.add(node);
      }
    }
    final groups = doc['proxy-groups'];
    if (groups is YamlList) {
      for (final item in groups) {
        if (item is! YamlMap) continue;
        final def = {for (final e in item.entries) e.key.toString(): e.value};
        final node = proxyNodeFromClashMap(
          def,
          id: uniqueId(_str(def['name'])),
          group: group,
        );
        if (node != null) nodes.add(node);
      }
    }
  } catch (_) {
    return nodes;
  }
  return nodes;
}

/// Reality 节点是否被分到了 Mihomo（只有手动 coreOverride 才为真）。
bool realityRoutedToMihomo(ProxyNode node) =>
    node.usesReality && CoreRouter.route(node) == CoreId.mihomo;

/// 按代理页的选择（策略组名 → 节点名）找节点。
ProxyNode? findNodeBySelection(
  List<ProxyNode> nodes,
  String group,
  String proxy,
) {
  final policy = nodes
      .where((n) => n.isPolicyGroup && n.name == group)
      .firstOrNull;
  if (policy != null) {
    final member = policy.policyGroupProxies
        .where((name) => name == proxy)
        .firstOrNull;
    if (member == null) return null;
    return nodes.where((n) => n.name == member).firstOrNull;
  }
  return nodes.where((n) => n.name == proxy).firstOrNull;
}
