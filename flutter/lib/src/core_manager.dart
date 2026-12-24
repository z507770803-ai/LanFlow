// LanFlow 三核管理器 —— 常驻状态机（纯 Dart，不依赖 Flutter）。
//
// 职责边界：
//   - 本类只做“算”：节点分组、端口分配、三份常驻配置生成、
//     当前分发目标、运行模式。不直接碰进程、.aar、MethodChannel。
//   - “做”（起核、停核、热重载、VPN 服务、系统代理）由原生侧实现，
//     Flutter 侧经 platform_channel.dart 的 MethodChannel 调用。
//
// 运行模型（写死，见 docs/CORE-MANAGER.md）：
//   1. 启动时三个核一起起来，各跑一份常驻配置（本类生成），
//      每个节点各占一个本地入站端口；
//   2. 切换节点 = 改分发目标（核 + 本地端口），不重启核、不重载配置；
//   3. 节点增删 / 订阅更新后才重生成配置并热重载对应核；
//   4. 流量入口只有一个：安卓是 VpnService，Windows 是系统代理，
//      都指向分发器入口（127.0.0.1:10808），分发器按当前选中节点转发。

import 'clash_config.dart';
import 'config_result.dart';
import 'core_router.dart';
import 'node_model.dart';
import 'singbox_config.dart';
import 'xray_config.dart';

/// GLOBAL = 全部流量走选中节点；rule = 用户规则分流，其余走选中节点。
enum RunMode { global, rule }

/// 分发目标：流量当前要去的核 + 该核上选中节点的本地入站端口。
class DispatchTarget {
  const DispatchTarget({required this.core, required this.localPort});

  final CoreId core;
  final int localPort;

  @override
  String toString() => '${core.displayName} 127.0.0.1:$localPort';
}

/// 三核常驻管理器。
class CoreManager {
  CoreManager({
    List<ProxyNode> nodes = const [],
    this.mode = RunMode.rule,
    this.tunEnabled = false,
  }) : _nodes = List.of(nodes) {
    _rebuild();
  }

  List<ProxyNode> _nodes;
  Map<String, int> _nodePorts = {};
  Map<CoreId, BuildResult> _configs = {};
  /// 生成时被跳过的节点 id（没有可用的本地端口，不可选中）。
  Set<String> _skippedIds = {};
  String? _activeNodeId;
  RunMode mode;

  /// sing-box 常驻配置是否带 tun 入站（TUN 走 sing-box，见设计文档）。
  /// 只影响 sing-box 一份配置；改动后调用方只重载 sing-box。
  bool tunEnabled;

  /// 全量节点（按导入顺序）。
  List<ProxyNode> get nodes => List.unmodifiable(_nodes);

  /// nodeId → 本地入站端口。
  Map<String, int> get nodePorts => Map.unmodifiable(_nodePorts);

  /// 各核的常驻配置（核 → 生成结果）。没有分到节点的核对应空配置。
  Map<CoreId, BuildResult> get configs => Map.unmodifiable(_configs);

  /// 当前选中节点的 id（null = 未选）。
  String? get activeNodeId => _activeNodeId;

  /// 当前选中节点（null = 未选）。
  ProxyNode? get activeNode {
    final id = _activeNodeId;
    if (id == null) return null;
    return _nodes.where((n) => n.id == id).firstOrNull;
  }

  /// 当前分发目标（null = 未选节点）。切换节点只改这个值。
  DispatchTarget? get dispatchTarget {
    final node = activeNode;
    if (node == null) return null;
    final port = _nodePorts[node.id];
    if (port == null) return null;
    return DispatchTarget(core: CoreRouter.route(node), localPort: port);
  }

  /// 生成时跳过的节点汇总（三个核的 skipped 合并，去重按 nodeId）。
  List<SkippedNode> get skipped {
    final seen = <String>{};
    final out = <SkippedNode>[];
    for (final result in _configs.values) {
      for (final s in result.skipped) {
        if (seen.add(s.nodeId)) out.add(s);
      }
    }
    return out;
  }

  /// 替换全量节点（订阅更新 / 导入后调用）。返回：需要热重载的核。
  /// 调用方拿到返回值后，对每个核调一次平台通道 `reloadCore`；
  /// 如果选中节点被删了，activeNodeId 会被清空，调用方需提示用户重选。
  Set<CoreId> setNodes(List<ProxyNode> nodes) {
    final before = _configs.map(
        (core, r) => MapEntry(core, r.text));
    _nodes = List.of(nodes);
    if (_activeNodeId != null &&
        _nodes.every((n) => n.id != _activeNodeId)) {
      _activeNodeId = null;
    }
    _rebuild();
    final changed = <CoreId>{};
    for (final core in CoreId.values) {
      if (before[core] != _configs[core]?.text) changed.add(core);
    }
    return changed;
  }

  /// 选中节点。只改分发目标，不动任何核、不重生成配置。
  /// 返回 false = 节点不存在或生成时被跳过（没有可用的本地端口）。
  bool selectNode(String nodeId) {
    final node = _nodes.where((n) => n.id == nodeId).firstOrNull;
    if (node == null) return false;
    if (!_nodePorts.containsKey(nodeId)) return false;
    if (_skippedIds.contains(nodeId)) return false;
    _activeNodeId = nodeId;
    return true;
  }

  /// 清除选中节点（直连模式）。只改分发目标，不动任何核。
  void clearSelection() {
    _activeNodeId = null;
  }

  /// 切换运行模式。GLOBAL 与规则模式的区别只在各核配置里的路由段：
  /// 本生成器目前的常驻配置是“每节点一条入站规则兜底”，规则模式的
  /// 用户规则由原生侧在重载时合并（v2rayN 的做法：从单节点配置里
  /// 采集用户规则再按节点克隆，见设计文档第 6 节）；模式切换本身
  /// 不重启核，只触发一次热重载。返回需要重载的核（模式变化时全核）。
  Set<CoreId> setMode(RunMode newMode) {
    if (newMode == mode) return {};
    mode = newMode;
    _rebuild();
    return CoreId.values.toSet();
  }

  /// 开关 sing-box 的 tun 入站。变化时只重载 sing-box，不变时返回空。
  Set<CoreId> setTunEnabled(bool value) {
    if (value == tunEnabled) return {};
    tunEnabled = value;
    _rebuild();
    return {CoreId.singbox};
  }

  /// 某个核的常驻配置文本（没有分到节点的核返回只有 direct/block 的空配置）。
  String configTextFor(CoreId core) => _configs[core]?.text ?? '';

  /// 测延迟的默认目标（待用户定，见设计文档“待用户定的事”第 3 条）。
  static const String defaultDelayTestUrl =
      'https://www.google.com/generate_204';

  void _rebuild() {
    _nodePorts = PortAllocator.allocate(_nodes);
    _configs = {
      CoreId.xray: XrayConfigBuilder.buildResident(
        _nodes,
        nodePorts: _nodePorts,
      ),
      CoreId.singbox: SingboxConfigBuilder.buildResident(
        _nodes,
        nodePorts: _nodePorts,
        tunEnabled: tunEnabled,
      ),
      CoreId.mihomo: ClashConfigBuilder.buildResident(
        _nodes,
        nodePorts: _nodePorts,
        mode: mode == RunMode.global ? 'global' : 'rule',
      ),
    };
    _skippedIds = {
      for (final r in _configs.values)
        for (final s in r.skipped) s.nodeId,
    };
  }
}
