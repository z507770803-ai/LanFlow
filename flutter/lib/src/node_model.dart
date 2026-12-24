// LanFlow 三核管理器 —— 统一节点模型。
//
// 一份节点数据，三份配置：Xray JSON / sing-box JSON / Clash YAML 都从这里生成。
// 本文件是纯 Dart，不依赖 Flutter，可在任何 Dart 环境下做单元测试。
//
// 字段来源（只读参考，不复制代码）：
//   - v2rayN ServiceLib ProfileItem（windows/v2rayN）
//   - v2rayNG ProfileItem（android/V2rayNG）
//   - v2rayN MultiCoreConfigBuilder.BuildMihomoProxy（Clash proxy 字段集）
//
// 约定：
//   - 所有密钥类字段（uuid / password / 私钥等）只存在于内存与本地存储，
//     绝不写进仓库、日志和测试固件（测试只用假值）。
//   - [ProxyNode.id] 是节点的唯一稳定标识（导入时生成 UUID），
//     持久化、测延迟、流量统计都以它为准，绝不用列表下标。

/// 节点协议。`policyGroup` 不是传输协议，是 Clash 策略组节点（只走 Mihomo）。
enum ProxyProtocol {
  vless,
  vmess,
  trojan,
  shadowsocks,
  socks,
  http,
  hysteria, // Hysteria v1（沿用 v2rayNG 路由：走 Xray；见 core_router.dart）
  hysteria2,
  tuic,
  wireguard,
  policyGroup,
  custom, // 用户手写配置原文，走 Xray（与 v2rayN Custom 一致）
}

/// 传输层网络。
enum TransportNetwork { tcp, ws, grpc, h2, http, kcp, quic, xhttp }

/// 流安全：明文 / TLS / Reality。
enum StreamSecurity { none, tls, reality }

/// 三个内核。
enum CoreId {
  xray('Xray'),
  singbox('sing-box'),
  mihomo('Mihomo');

  const CoreId(this.displayName);
  final String displayName;
}

/// 统一节点模型：最小字段集，覆盖三核配置生成所需的全部输入。
class ProxyNode {
  const ProxyNode({
    required this.id,
    required this.name,
    required this.protocol,
    required this.address,
    required this.port,
    this.group = '',
    // 认证
    this.uuid = '',
    this.password = '',
    this.username = '',
    // VMess / Shadowsocks
    this.alterId = 0,
    this.cipher = '',
    this.method = '',
    // 传输
    this.network = TransportNetwork.tcp,
    this.security = StreamSecurity.none,
    this.sni = '',
    this.fingerprint = '',
    this.alpn = '',
    this.path = '',
    this.host = '',
    this.grpcServiceName = '',
    // Reality（只对 security == reality 有意义）
    this.realityPublicKey = '',
    this.realityShortId = '',
    // VLESS
    this.flow = '',
    // TLS 通用
    this.insecure = false,
    // Hysteria2
    this.obfsPassword = '',
    this.upMbps,
    this.downMbps,
    // TUIC
    this.congestionControl = '',
    // WireGuard
    this.privateKey = '',
    this.peerPublicKey = '',
    this.preSharedKey = '',
    this.localAddress = const <String>[],
    this.mtu,
    this.reserved = const <int>[],
    // Clash 策略组（protocol == policyGroup 时用）
    this.policyGroupType = '',
    this.policyGroupProxies = const <String>[],
    // 手动指定核（null = 按协议自动分核；用户在 UI 上强制指定时才填）
    this.coreOverride,
    // 用户手写配置原文（protocol == custom 时用）
    this.customConfig = '',
  });

  /// 节点唯一 ID（导入时生成的 UUID 字符串）。
  final String id;

  /// 显示名（备注）。
  final String name;

  final ProxyProtocol protocol;

  /// 远端服务器地址（域名或 IP）。
  final String address;

  /// 远端服务器端口。
  final int port;

  /// 分组名（全部节点 / 住宅一 / 香港直出 / 首尔 / 美国 …）。
  final String group;

  // -- 认证 ---------------------------------------------------------------
  /// VLESS / VMess 的 UUID；TUIC 的 UUID 也放这里。
  final String uuid;

  /// Trojan / Shadowsocks / Hysteria2 / SOCKS / HTTP 的密码。
  final String password;

  /// SOCKS / HTTP 的用户名。
  final String username;

  // -- VMess / Shadowsocks -------------------------------------------------
  final int alterId;

  /// VMess 的 security（auto / aes-128-gcm / chacha20-poly1305 / none）。
  /// Shadowsocks 不用这个字段，用 [method]。
  final String cipher;

  /// Shadowsocks 加密方法（如 aes-256-gcm、2022-blake3-aes-128-gcm）。
  final String method;

  // -- 传输 -----------------------------------------------------------------
  final TransportNetwork network;
  final StreamSecurity security;

  /// TLS / Reality 的 SNI（serverName）。
  final String sni;

  /// TLS / Reality 的指纹（chrome / firefox / safari …）。
  final String fingerprint;

  /// TLS ALPN，逗号分隔（如 "h2,http/1.1"；HY2 默认 "h3"）。
  final String alpn;

  /// WebSocket 路径。
  final String path;

  /// WebSocket / HTTP 的 Host 头。
  final String host;

  /// gRPC 服务名。
  final String grpcServiceName;

  // -- Reality ---------------------------------------------------------------
  /// Reality 服务端公钥。
  final String realityPublicKey;

  /// Reality short-id（可空）。
  final String realityShortId;

  // -- VLESS ------------------------------------------------------------------
  /// VLESS flow（如 xtls-rprx-vision）。
  final String flow;

  // -- TLS 通用 ---------------------------------------------------------------
  /// 跳过证书校验。
  final bool insecure;

  // -- Hysteria2 ---------------------------------------------------------------
  /// Salamander 混淆密码（可空）。
  final String obfsPassword;

  final int? upMbps;
  final int? downMbps;

  // -- TUIC ----------------------------------------------------------------------
  /// 拥塞控制算法（如 cubic / bbr）。
  final String congestionControl;

  // -- WireGuard ------------------------------------------------------------------
  final String privateKey;
  final String peerPublicKey;
  final String preSharedKey;

  /// 本地地址列表（如 ["10.0.0.2/32"]）；空 = 生成器填默认值。
  final List<String> localAddress;

  final int? mtu;

  /// WireGuard reserved 字段，3 个整数。
  final List<int> reserved;

  // -- Clash 策略组 ------------------------------------------------------------------
  /// 策略组类型（select / url-test / fallback / load-balance …）。
  final String policyGroupType;

  /// 策略组引用的代理名列表。
  final List<String> policyGroupProxies;

  // -- 手动指定核 / 手写配置 ---------------------------------------------------------
  final CoreId? coreOverride;
  final String customConfig;

  /// 是否 Clash 策略组节点（只走 Mihomo，与协议无关）。
  bool get isPolicyGroup =>
      protocol == ProxyProtocol.policyGroup || policyGroupType.isNotEmpty;

  /// 该节点是否需要 Reality 参数（生成器据此决定写不写 reality 段）。
  bool get usesReality => security == StreamSecurity.reality;

  /// 最小合法性检查。返回问题列表，空 = 合法。
  /// 注意：这里只查“生成配置会不会直接失败”的项，不做连通性判断。
  List<String> validate() {
    final problems = <String>[];
    if (id.isEmpty) problems.add('id 为空');
    if (name.isEmpty) problems.add('name 为空');
    // 策略组节点没有远端地址/端口，不查这两项。
    if (protocol != ProxyProtocol.policyGroup) {
      if (address.isEmpty) problems.add('address 为空');
      if (port < 1 || port > 65535) problems.add('port 超出 1-65535');
    }
    switch (protocol) {
      case ProxyProtocol.vless:
      case ProxyProtocol.vmess:
        if (uuid.isEmpty) problems.add('${protocol.name} 缺少 uuid');
      case ProxyProtocol.trojan:
      case ProxyProtocol.shadowsocks:
      case ProxyProtocol.hysteria2:
        if (password.isEmpty) problems.add('${protocol.name} 缺少 password');
      case ProxyProtocol.tuic:
        if (uuid.isEmpty) problems.add('tuic 缺少 uuid');
        if (password.isEmpty) problems.add('tuic 缺少 password');
      case ProxyProtocol.wireguard:
        if (privateKey.isEmpty) problems.add('wireguard 缺少 private_key');
        if (peerPublicKey.isEmpty) {
          problems.add('wireguard 缺少 peer_public_key');
        }
      case ProxyProtocol.policyGroup:
        if (policyGroupType.isEmpty) problems.add('策略组缺少类型');
      case ProxyProtocol.custom:
        if (customConfig.isEmpty) problems.add('custom 节点缺少配置原文');
      case ProxyProtocol.socks:
      case ProxyProtocol.http:
      case ProxyProtocol.hysteria:
        break;
    }
    if (usesReality && realityPublicKey.isEmpty) {
      problems.add('reality 缺少 public-key');
    }
    if (reserved.isNotEmpty && reserved.length != 3) {
      problems.add('wireguard reserved 必须是 3 个整数');
    }
    return problems;
  }

  ProxyNode copyWith({
    String? id,
    String? name,
    ProxyProtocol? protocol,
    String? address,
    int? port,
    String? group,
    String? uuid,
    String? password,
    String? username,
    int? alterId,
    String? cipher,
    String? method,
    TransportNetwork? network,
    StreamSecurity? security,
    String? sni,
    String? fingerprint,
    String? alpn,
    String? path,
    String? host,
    String? grpcServiceName,
    String? realityPublicKey,
    String? realityShortId,
    String? flow,
    bool? insecure,
    String? obfsPassword,
    int? upMbps,
    int? downMbps,
    String? congestionControl,
    String? privateKey,
    String? peerPublicKey,
    String? preSharedKey,
    List<String>? localAddress,
    int? mtu,
    List<int>? reserved,
    String? policyGroupType,
    List<String>? policyGroupProxies,
    CoreId? coreOverride,
    String? customConfig,
  }) {
    return ProxyNode(
      id: id ?? this.id,
      name: name ?? this.name,
      protocol: protocol ?? this.protocol,
      address: address ?? this.address,
      port: port ?? this.port,
      group: group ?? this.group,
      uuid: uuid ?? this.uuid,
      password: password ?? this.password,
      username: username ?? this.username,
      alterId: alterId ?? this.alterId,
      cipher: cipher ?? this.cipher,
      method: method ?? this.method,
      network: network ?? this.network,
      security: security ?? this.security,
      sni: sni ?? this.sni,
      fingerprint: fingerprint ?? this.fingerprint,
      alpn: alpn ?? this.alpn,
      path: path ?? this.path,
      host: host ?? this.host,
      grpcServiceName: grpcServiceName ?? this.grpcServiceName,
      realityPublicKey: realityPublicKey ?? this.realityPublicKey,
      realityShortId: realityShortId ?? this.realityShortId,
      flow: flow ?? this.flow,
      insecure: insecure ?? this.insecure,
      obfsPassword: obfsPassword ?? this.obfsPassword,
      upMbps: upMbps ?? this.upMbps,
      downMbps: downMbps ?? this.downMbps,
      congestionControl: congestionControl ?? this.congestionControl,
      privateKey: privateKey ?? this.privateKey,
      peerPublicKey: peerPublicKey ?? this.peerPublicKey,
      preSharedKey: preSharedKey ?? this.preSharedKey,
      localAddress: localAddress ?? this.localAddress,
      mtu: mtu ?? this.mtu,
      reserved: reserved ?? this.reserved,
      policyGroupType: policyGroupType ?? this.policyGroupType,
      policyGroupProxies: policyGroupProxies ?? this.policyGroupProxies,
      coreOverride: coreOverride ?? this.coreOverride,
      customConfig: customConfig ?? this.customConfig,
    );
  }

  /// 持久化用（只存本地，绝不进仓库）。toJson/fromJson 必须成对改。
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'protocol': protocol.name,
        'address': address,
        'port': port,
        'group': group,
        'uuid': uuid,
        'password': password,
        'username': username,
        'alterId': alterId,
        'cipher': cipher,
        'method': method,
        'network': network.name,
        'security': security.name,
        'sni': sni,
        'fingerprint': fingerprint,
        'alpn': alpn,
        'path': path,
        'host': host,
        'grpcServiceName': grpcServiceName,
        'realityPublicKey': realityPublicKey,
        'realityShortId': realityShortId,
        'flow': flow,
        'insecure': insecure,
        'obfsPassword': obfsPassword,
        'upMbps': upMbps,
        'downMbps': downMbps,
        'congestionControl': congestionControl,
        'privateKey': privateKey,
        'peerPublicKey': peerPublicKey,
        'preSharedKey': preSharedKey,
        'localAddress': localAddress,
        'mtu': mtu,
        'reserved': reserved,
        'policyGroupType': policyGroupType,
        'policyGroupProxies': policyGroupProxies,
        'coreOverride': coreOverride?.name,
        'customConfig': customConfig,
      };

  factory ProxyNode.fromJson(Map<String, dynamic> json) {
    ProxyProtocol protocolFrom(String? v) => ProxyProtocol.values.firstWhere(
          (e) => e.name == v,
          orElse: () => ProxyProtocol.vless,
        );
    TransportNetwork networkFrom(String? v) => TransportNetwork.values
        .firstWhere((e) => e.name == v, orElse: () => TransportNetwork.tcp);
    StreamSecurity securityFrom(String? v) => StreamSecurity.values
        .firstWhere((e) => e.name == v, orElse: () => StreamSecurity.none);
    CoreId? coreFrom(String? v) {
      if (v == null) return null;
      return CoreId.values
          .where((e) => e.name == v)
          .firstOrNull;
    }

    return ProxyNode(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      protocol: protocolFrom(json['protocol'] as String?),
      address: json['address'] as String? ?? '',
      port: (json['port'] as num?)?.toInt() ?? 0,
      group: json['group'] as String? ?? '',
      uuid: json['uuid'] as String? ?? '',
      password: json['password'] as String? ?? '',
      username: json['username'] as String? ?? '',
      alterId: (json['alterId'] as num?)?.toInt() ?? 0,
      cipher: json['cipher'] as String? ?? '',
      method: json['method'] as String? ?? '',
      network: networkFrom(json['network'] as String?),
      security: securityFrom(json['security'] as String?),
      sni: json['sni'] as String? ?? '',
      fingerprint: json['fingerprint'] as String? ?? '',
      alpn: json['alpn'] as String? ?? '',
      path: json['path'] as String? ?? '',
      host: json['host'] as String? ?? '',
      grpcServiceName: json['grpcServiceName'] as String? ?? '',
      realityPublicKey: json['realityPublicKey'] as String? ?? '',
      realityShortId: json['realityShortId'] as String? ?? '',
      flow: json['flow'] as String? ?? '',
      insecure: json['insecure'] as bool? ?? false,
      obfsPassword: json['obfsPassword'] as String? ?? '',
      upMbps: (json['upMbps'] as num?)?.toInt(),
      downMbps: (json['downMbps'] as num?)?.toInt(),
      congestionControl: json['congestionControl'] as String? ?? '',
      privateKey: json['privateKey'] as String? ?? '',
      peerPublicKey: json['peerPublicKey'] as String? ?? '',
      preSharedKey: json['preSharedKey'] as String? ?? '',
      localAddress: (json['localAddress'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
      mtu: (json['mtu'] as num?)?.toInt(),
      reserved: (json['reserved'] as List?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          const <int>[],
      policyGroupType: json['policyGroupType'] as String? ?? '',
      policyGroupProxies: (json['policyGroupProxies'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
      coreOverride: coreFrom(json['coreOverride'] as String?),
      customConfig: json['customConfig'] as String? ?? '',
    );
  }
}
