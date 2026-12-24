// LanFlow 三核管理器 —— 协议→核映射与端口分配。
//
// 本文件是纯 Dart，不依赖 Flutter。
//
// 映射表与 v2rayN 的默认分配一致（调研报告第三节、第四节），并与
// 安卓 v2rayNG 分支的 CoreRouter.kt 保持一致（同一个产品，同一张表）：
//   VLESS / VMess / Trojan / Shadowsocks / SOCKS / HTTP / Hysteria v1 → Xray
//   Hysteria2 / TUIC / WireGuard → sing-box
//   Clash 策略组 → Mihomo
// 例外：节点带 coreOverride（用户手动指定）时，手动指定优先。
//
// Reality 优先级（写死，见 docs/CORE-MANAGER.md 第 5 节）：
//   VLESS（含 Reality）/ VMess / Trojan 默认走 Xray（参考实现，
//   与 xray 26.11.9 服务端互通最稳）；Mihomo 的 Reality 与 xray 26.11.9
//   有已知互通问题，不当 Reality 主力——所以 Reality 节点绝不默认分给
//   Mihomo；只有用户手动 coreOverride = mihomo 时才允许，此时 UI 必须
//   提示互通风险（文案待定，见设计文档“待用户定的事”）。

import 'node_model.dart';

/// 本地端口分配（127.0.0.1）。
///
/// 每个核一个“常驻配置”，配置里每个节点各占一个本地入站端口，
/// 切换节点 = 分发器改目标端口，不重启核、不重载配置。
/// 端口段与 Windows v2rayN 分支的 MultiCoreConfigBuilder 一致
/// （Xray 21100+ / sing-box 22100+ / Mihomo 23100+），避免与
/// 安卓 v2rayNG 分支的单节点端口（11001/11002/11003）混淆。
class CorePorts {
  CorePorts._();

  /// 分发器入口：系统代理 / TUN 流量先进这里，再按选中节点转发。
  static const int dispatcher = 10808;

  /// 各核常驻配置里，节点入站端口的起始值（按节点顺序递增）。
  static const int xrayBase = 21100;
  static const int singboxBase = 22100;
  static const int mihomoBase = 23100;

  /// 各核的管控 / 统计接口端口。
  /// Xray: metrics（gRPC 统计 API 挂在这里）；sing-box: Clash API；
  /// Mihomo: external-controller（REST API）。
  static const int xrayStats = 21001;
  static const int singboxApi = 22001;
  static const int mihomoApi = 23001;

  /// Mihomo 常驻配置的 mixed-port（主入口，分发器不走这里时备用）。
  /// 注意：不能等于 mihomoBase（23100），否则撞上第一个节点的 listener。
  static const int mihomoMixed = 23098;

  static int baseFor(CoreId core) => switch (core) {
        CoreId.xray => xrayBase,
        CoreId.singbox => singboxBase,
        CoreId.mihomo => mihomoBase,
      };

  static int apiPortFor(CoreId core) => switch (core) {
        CoreId.xray => xrayStats,
        CoreId.singbox => singboxApi,
        CoreId.mihomo => mihomoApi,
      };
}

/// 协议 → 核映射。
class CoreRouter {
  CoreRouter._();

  /// 节点分到哪个核。
  /// 顺序：手动指定 > 策略组 > 协议默认。Reality 节点默认不进 Mihomo。
  static CoreId route(ProxyNode node) {
    if (node.coreOverride != null) return node.coreOverride!;
    if (node.isPolicyGroup) return CoreId.mihomo;
    return switch (node.protocol) {
      ProxyProtocol.hysteria2 ||
      ProxyProtocol.tuic ||
      ProxyProtocol.wireguard =>
        CoreId.singbox,
      ProxyProtocol.policyGroup => CoreId.mihomo,
      _ => CoreId.xray,
    };
  }

  /// 该核能不能跑这个协议（生成器是否支持）。
  /// Mihomo 跑不了 HY2 / TUIC / WireGuard；sing-box 跑不了策略组；
  /// Xray 跑不了策略组。其它组合生成器都能出配置（custom 除外，只走 Xray）。
  static bool canRun(CoreId core, ProxyNode node) {
    if (node.isPolicyGroup) return core == CoreId.mihomo;
    if (node.protocol == ProxyProtocol.custom) return core == CoreId.xray;
    return switch (core) {
      CoreId.xray => node.protocol != ProxyProtocol.hysteria2 &&
          node.protocol != ProxyProtocol.tuic &&
          node.protocol != ProxyProtocol.wireguard,
      CoreId.singbox => true, // sing-box 能出全部传输协议的 outbound
      CoreId.mihomo => node.protocol != ProxyProtocol.hysteria2 &&
          node.protocol != ProxyProtocol.tuic &&
          node.protocol != ProxyProtocol.wireguard &&
          node.protocol != ProxyProtocol.hysteria,
    };
  }
}

/// 本地入站端口分配器：按节点在各核内的顺序，从各核的 base 递增分配。
/// 同一个节点集合每次分配结果相同（可重现）；节点增删后重算。
class PortAllocator {
  /// 返回 nodeId → 本地入站端口。只包含能分到核的节点。
  static Map<String, int> allocate(List<ProxyNode> nodes) {
    final result = <String, int>{};
    final counters = <CoreId, int>{
      for (final c in CoreId.values) c: CorePorts.baseFor(c),
    };
    for (final node in nodes) {
      final core = CoreRouter.route(node);
      result[node.id] = counters[core]!;
      counters[core] = counters[core]! + 1;
    }
    return result;
  }

  /// 某个核的节点按分配顺序排好（生成配置时按这个顺序写 inbounds）。
  static List<ProxyNode> nodesFor(List<ProxyNode> nodes, CoreId core) =>
      nodes.where((n) => CoreRouter.route(n) == core).toList();
}
