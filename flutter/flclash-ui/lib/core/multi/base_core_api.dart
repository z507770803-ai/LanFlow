import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:lanflow_core/lanflow_core.dart';
import 'package:lan_flow/common/common.dart';
import 'package:lan_flow/enum/enum.dart';

import '../api/core_api.dart';
import '../api/dto.dart';
import '../api/errors.dart';
import 'concord_only.dart';
import 'core_channel.dart';
import 'feed_poller.dart';
import 'node_bridge.dart';

/// 一个核的 [CoreApi] 实现的共享底座。
///
/// 三个核（[XrayCoreApi]、[SingboxCoreApi]、[MihomoCoreApi]）只覆盖
/// 各自不同的部分：核标识、支持的协议表、测延迟兜底、连接列表。
/// 其余能力（配置下发、选节点、流量、日志、订阅解析）三个核共用，
/// 差别只在交给原生侧的配置文本与端口。
///
/// Concord 才有的能力（MITM、Tailscale、规则集、share-link 编解码、
/// age 解密、解锁检测）见 [ConcordOnlyApi]：那是 Concord 核的实现，
/// 不是三核协议的一部分，调用方按 [CoreController] 选的后端区分，
/// 不会在多核后端上调它们。
abstract class BaseMultiCoreApi with ConcordOnlyApi implements CoreApi {
  BaseMultiCoreApi({required this.transport, required this.manager});

  final CoreChannelTransport transport;

  /// 三核共享的纯 Dart 管理器（节点、端口、三份配置都由它算）。
  final CoreManager manager;

  CoreId get core;

  CoreFeedPoller? _feedsCache;

  /// 轮询器按本核建，第一次用时才取 [core]（构造期间子类还没就绪）。
  CoreFeedPoller get _feeds =>
      _feedsCache ??= CoreFeedPoller(transport: transport, core: core);

  int _seq = 0;
  int get seq => _seq;

  bool _started = false;
  final Map<String, String> _selections = {};
  final Map<String, Map<String, Object?>> _definitions = {};
  final StreamController<ProxyUpdate> _proxyUpdates =
      StreamController<ProxyUpdate>.broadcast();

  String get _configText => manager.configTextFor(core);

  List<String> get supportedProxyTypes {
    final types = <String>[];
    for (final protocol in ProxyProtocol.values) {
      if (protocol == ProxyProtocol.custom) {
        if (core == CoreId.xray) types.add('custom');
        continue;
      }
      final probe = ProxyNode(
        id: 'probe',
        name: 'probe',
        protocol: protocol,
        address: 'example.invalid',
        port: 443,
        uuid: '11111111-2222-3333-4444-555555555555',
        password: 'probe',
        privateKey: 'probe',
        peerPublicKey: 'probe',
        policyGroupType: protocol == ProxyProtocol.policyGroup ? 'select' : '',
        policyGroupProxies: const ['DIRECT'],
      );
      if (CoreRouter.canRun(core, probe)) {
        types.add(clashTypeName(protocol));
      }
    }
    return types;
  }

  /// 各核的测延迟兜底：原生通道没有 `testDelay` 实现时走这里。
  /// Xray/Mihomo 经本地 mixed 入站做 HEAD 计时；sing-box 走 Clash API。
  Future<int> testDelayFallback(
    ProxyNode node,
    int localPort,
    String url,
    int timeoutMs,
  );

  bool get isStarted => _started;

  /// 重载本核的常驻配置；还没起时改为启动。门面在模式/TUN 变化时
  /// 对每个配置变了的核调一次。
  Future<void> reloadConfig() async {
    if (!_started) {
      await startEngine();
      return;
    }
    await _reload();
  }

  @override
  Future<void> init({required String home, int? sdkInt}) async {}

  @override
  Future<void> releaseMemory() async {}

  @override
  Future<CoreStats> stats({StatsView? view}) async => const CoreStats(rss: 0);

  @override
  Future<CapabilitiesInfo> capabilities() async => CapabilitiesInfo(
    implementation: 'lanflow-multi',
    version: 'multi-core 0.1.0',
    proxyTypes: supportedProxyTypes,
    transports: const ['tcp', 'ws', 'grpc', 'h2', 'http', 'kcp', 'quic'],
    ruleTypes: const ['MATCH'],
    ssPlugins: const [],
    congestionControllers: const ['cubic', 'bbr'],
    features: const Features(mitm: false, ech: false),
  );

  @override
  Future<List<WarningInfo>> lastWarnings() async {
    final skipped = manager.configs[core]?.skipped ?? const [];
    return [
      for (final s in skipped)
        WarningInfo(level: 'warning', path: s.nodeId, message: s.reason),
    ];
  }

  @override
  Future<void> debugCrash() async {}

  EngineStatus _statusFrom(String status) => switch (status) {
    'running' => EngineStatus(state: EngineState.running, kind: core.name),
    'error' => EngineStatus(state: EngineState.failed, kind: core.name),
    _ => EngineStatus(
      state: _started ? EngineState.configured : EngineState.created,
      kind: core.name,
    ),
  };

  @override
  Future<EngineStatus> engineStatus() async {
    try {
      final status = parseCoreStatus(
        await transport.invoke(CoreMethod.getCoreStatus),
      );
      return _statusFrom(status[core] ?? 'stopped');
    } on MissingPluginException {
      return EngineStatus(
        state: _started ? EngineState.failed : EngineState.created,
        kind: core.name,
      );
    }
  }

  @override
  Stream<EngineStatus> watchEngineStatus() async* {
    yield await engineStatus();
    yield* transport.events
        .where(
          (event) =>
              event['type'] == CoreEvent.coreStatus &&
              event['core'] == core.name,
        )
        .asyncMap((_) => engineStatus());
  }

  Future<void> _reload() async {
    final reply = await transport.invoke(CoreMethod.reloadCore, {
      'core': core.name,
      'config': _configText,
    });
    if (reply['ok'] != true) {
      throw CoreMethodException(
        code: 'core_unavailable',
        message:
            reply['error']?.toString() ??
            'failed to reload ${core.displayName}',
      );
    }
  }

  @override
  Future<void> startEngine() async {
    final reply = await transport.invoke(CoreMethod.startCore, {
      'core': core.name,
      'config': _configText,
    });
    if (reply['ok'] != true) {
      throw CoreMethodException(
        code: 'core_unavailable',
        message:
            reply['error']?.toString() ?? 'failed to start ${core.displayName}',
      );
    }
    _started = true;
  }

  @override
  Future<void> stopEngine() async {
    await transport.invoke(CoreMethod.stopCore, {'core': core.name});
    _started = false;
  }

  Future<List<ProxyNode>> _nodesFromRecipe(Recipe recipe) async {
    final file = File(recipe.source);
    if (!await file.exists()) {
      throw CoreMethodException(
        code: 'rejected',
        message: 'profile not found: ${recipe.source}',
      );
    }
    final text = await file.readAsString();
    _definitions
      ..clear()
      ..addEntries([
        for (final def in clashProxyMapsFromYamlText(text))
          if (def['name'] != null) MapEntry(def['name'].toString(), def),
      ]);
    return proxyNodesFromYamlText(text);
  }

  String _digest(String text) =>
      sha256.convert(text.codeUnits).toString().substring(0, 16);

  Future<List<ProxyNode>> loadNodes(ApplyProfile profile) async {
    switch (profile) {
      case ComposeProfile(:final recipe):
        return _nodesFromRecipe(recipe);
      case FallbackProfile():
        return const [];
    }
  }

  /// 下发已解析好的节点。调用方（门面）先算好 [changed]（`setNodes`
  /// 只调一次），各核只看自己在不在 changed 里，避免三个核并发调
  /// `setNodes` 时只有第一个拿到 changed 集。
  Future<ConfigApplyResult> applyNodes(
    List<ProxyNode> nodes,
    Set<CoreId> changed, {
    required Map<String, String> selection,
    String fallbackReason = '',
  }) async {
    if (changed.contains(core)) {
      await reloadConfig();
    }
    for (final entry in selection.entries) {
      final node = manager.nodes
          .where((n) => n.name == entry.value)
          .firstOrNull;
      if (node != null && CoreRouter.route(node) == core) {
        await selectProxy(entry.key, entry.value);
        break;
      }
    }
    _proxyUpdates.add(_currentReset());
    final warnings = <WarningInfo>[];
    if (fallbackReason.isNotEmpty) {
      warnings.add(
        WarningInfo(level: 'warning', path: '', message: fallbackReason),
      );
    }
    warnings.addAll(await lastWarnings());
    return ConfigApplyResult(warnings: warnings, digest: _digest(_configText));
  }

  @override
  Future<ConfigApplyResult> applyConfig({
    required ApplyProfile profile,
    required Map<String, String> selection,
    required CoreOptionsArg options,
    required HostSettings host,
    required JsonMap tailscaleInbound,
    int? generation,
  }) async {
    final nodes = await loadNodes(profile);
    final changed = manager.setNodes(nodes);
    return applyNodes(
      nodes,
      changed,
      selection: selection,
      fallbackReason: switch (profile) {
        FallbackProfile(:final reason) => reason,
        _ => '',
      },
    );
  }

  @override
  Future<int> patchConfig(ConfigPatch patch, {int? generation}) async {
    if (patch.mode != null) {
      switch (patch.mode) {
        case 'global':
          final changed = manager.setMode(RunMode.global);
          if (changed.contains(core)) await reloadConfig();
        case 'rule':
          final changed = manager.setMode(RunMode.rule);
          if (changed.contains(core)) await reloadConfig();
        case 'direct':
          manager.clearSelection();
          try {
            await transport.invoke(CoreMethod.clearActiveNode);
          } on MissingPluginException {
            commonPrint.log(
              'patchConfig: clearActiveNode not implemented natively yet',
              logLevel: LogLevel.warning,
            );
          }
        default:
          commonPrint.log(
            'patchConfig: unknown mode ${patch.mode}',
            logLevel: LogLevel.warning,
          );
      }
    }
    if (patch.tun != null) {
      final changed = manager.setTunEnabled(patch.tun!.enable);
      if (changed.contains(core)) await reloadConfig();
    }
    if (patch.mixedPort != null) {
      commonPrint.log(
        'patchConfig: mixedPort ${patch.mixedPort} ignored, '
        'dispatcher stays on ${CorePorts.dispatcher}',
        logLevel: LogLevel.warning,
      );
    }
    return ++_seq;
  }

  @override
  Future<GeneralStateDto> general() async => GeneralStateDto(
    seq: _seq,
    general: GeneralSettings(
      mode: manager.mode.name,
      logLevel: 'warning',
      allowLan: false,
      ipv6: false,
      mixedPort: CorePorts.dispatcher,
      tcpConcurrent: true,
      findProcessMode: 'strict',
    ),
    selections: Map.of(_selections),
  );

  @override
  Future<ProfilePreview> previewProfile(
    Recipe recipe, {
    bool document = false,
  }) async {
    final nodes = await _nodesFromRecipe(recipe);
    final mine = nodes.where((n) => CoreRouter.route(n) == core).toList();
    return ProfilePreview(
      proxies: [
        for (final n in mine)
          OutboundRef(name: n.name, type: clashTypeName(n.protocol)),
      ],
      proxyGroups: [
        for (final n in nodes.where((n) => n.isPolicyGroup))
          OutboundRef(name: n.name, type: n.policyGroupType),
      ],
      report: ComposeReport(inbounds: mine.length),
      document: document ? CoreManager(nodes: nodes).configTextFor(core) : null,
    );
  }

  @override
  Future<void> clearEffect(int profileId) async {}

  /// 本核的代理列表（代理页展示用）。[onlyCore] 为空时只含本核的节点；
  /// 门面传其它核时拿对应核的列表再合并。
  ProxyGroupsDto proxyGroupsDto([CoreId? onlyCore]) {
    final target = onlyCore ?? core;
    final nodes = manager.nodes
        .where((n) => CoreRouter.route(n) == target)
        .toList();
    final groups = <GroupInfo>[];
    final nodeInfos = <NodeInfo>[];
    final byGroup = <String, List<ProxyNode>>{};
    for (final node in nodes) {
      if (node.isPolicyGroup) {
        groups.add(
          GroupInfo(
            name: node.name,
            type: node.policyGroupType,
            all: node.policyGroupProxies,
            testUrl: CoreManager.defaultDelayTestUrl,
            hidden: false,
            icon: '',
            emptyFallback: '',
          ),
        );
        continue;
      }
      byGroup.putIfAbsent(node.group, () => []).add(node);
    }
    for (final entry in byGroup.entries) {
      final name = entry.key.isEmpty ? 'LanFlow' : entry.key;
      final active = manager.activeNode;
      groups.add(
        GroupInfo(
          name: name,
          type: 'select',
          now: active != null && entry.value.contains(active)
              ? active.name
              : null,
          all: [for (final n in entry.value) n.name],
          testUrl: CoreManager.defaultDelayTestUrl,
          hidden: false,
          icon: '',
          emptyFallback: '',
        ),
      );
    }
    for (final node in nodes) {
      if (node.isPolicyGroup) continue;
      nodeInfos.add(
        NodeInfo(
          name: node.name,
          type: clashTypeName(node.protocol),
          provider: node.group.isEmpty ? null : node.group,
        ),
      );
    }
    return ProxyGroupsDto(
      order: [for (final g in groups) g.name],
      groups: groups,
      nodes: nodeInfos,
    );
  }

  ProxiesReset _currentReset() => MultiCoreProxiesReset(proxyGroupsDto());

  void _emitProxiesReset() {
    if (!_proxyUpdates.isClosed) _proxyUpdates.add(_currentReset());
  }

  @override
  Stream<ProxyUpdate> watchProxies() async* {
    yield _currentReset();
    yield* _proxyUpdates.stream;
  }

  ProxyNode? _findNode(String group, String proxy) =>
      findNodeBySelection(manager.nodes, group, proxy);

  @override
  Future<SelectResult> selectProxy(String group, String proxy) async {
    final node = _findNode(group, proxy);
    final port = node == null ? null : manager.nodePorts[node.id];
    if (node == null ||
        port == null ||
        CoreRouter.route(node) != core ||
        !manager.selectNode(node.id)) {
      return (changed: false, seq: _seq);
    }
    final reply = await transport.invoke(CoreMethod.setActiveNode, {
      'nodeId': node.id,
      'core': core.name,
      'localPort': port,
    });
    if (reply['ok'] != true) {
      return (changed: false, seq: _seq);
    }
    _selections[group] = proxy;
    _seq++;
    _emitProxiesReset();
    return (changed: true, seq: _seq);
  }

  @override
  Future<JsonMap?> proxyDefinition(String name) async => _definitions[name];

  @override
  Future<DelayResult> testDelay(
    String proxy, {
    String? url,
    int? timeout,
    Future<void>? abort,
  }) async {
    final testUrl = url ?? CoreManager.defaultDelayTestUrl;
    final timeoutMs = timeout ?? 5000;
    final node = manager.nodes.where((n) => n.name == proxy).firstOrNull;
    final port = node == null ? null : manager.nodePorts[node.id];
    if (node == null || port == null || CoreRouter.route(node) != core) {
      return DelayResult(name: proxy, url: testUrl, value: -2);
    }
    Future<int> work() async {
      try {
        final reply = await transport.invoke(CoreMethod.testDelay, {
          'nodeId': node.id,
          'core': core.name,
          'localPort': port,
          'url': testUrl,
          'timeoutMs': timeoutMs,
        });
        final delay = reply['delayMs'];
        if (delay is num) return delay.toInt();
        return -1;
      } on MissingPluginException {
        return testDelayFallback(node, port, testUrl, timeoutMs);
      } on UnsupportedError {
        return testDelayFallback(node, port, testUrl, timeoutMs);
      }
    }

    final value = abort == null
        ? await work()
        : await Future.any([work(), abort.then((_) => -1)]);
    return DelayResult(name: proxy, url: testUrl, value: value);
  }

  @override
  Future<Map<int, String>> validateProxies(List<JsonMap> proxies) async {
    final issues = <int, String>{};
    for (var i = 0; i < proxies.length; i++) {
      final node = proxyNodeFromClashMap(proxies[i], id: 'validate:$i');
      if (node == null) {
        issues[i] = 'unsupported proxy type: ${proxies[i]['type']}';
        continue;
      }
      final problems = node.validate();
      if (problems.isNotEmpty) issues[i] = problems.join('; ');
    }
    return issues;
  }

  @override
  Future<Map<int, String>> validateFilters(List<String> filters) async {
    final issues = <int, String>{};
    for (var i = 0; i < filters.length; i++) {
      if (filters[i].trim().isEmpty) issues[i] = 'empty filter';
    }
    return issues;
  }

  @override
  Future<List<JsonMap>> convertSubscription(String profilePath) async {
    final file = File(profilePath);
    if (!await file.exists()) {
      throw CoreMethodException(
        code: 'rejected',
        message: 'profile not found: $profilePath',
      );
    }
    return clashProxyMapsFromYamlText(await file.readAsString());
  }

  @override
  Future<List<ProviderInfo>> providers() async => const [];

  @override
  Future<ProviderInfo?> provider(String name) async => null;

  @override
  Future<void> updateProvider(String name) async {}

  @override
  Future<void> sideLoadProvider(String name, String data) async {}

  /// Geo 文件随应用打包（`initGeo` 从 assets 拷），这里没有可下载的更新。
  @override
  Future<void> updateGeo(String kind) async {}

  @override
  @override
  Stream<TrafficSample> watchTraffic({
    int? intervalMs,
    bool onlyProxy = false,
    bool changesOnly = false,
  }) => _feeds.watchTraffic(intervalMs: intervalMs);

  @override
  @override
  Future<void> resetTraffic() async {
    _feeds.resetTotals();
  }

  @override
  Future<UsageBatch> takeUsage() async => const UsageBatch();

  @override
  int? get readySession => null;

  @override
  Future<void> ackUsage(int id) async {}

  @override
  Future<void> stopUsage() async {}

  /// Clash API 的连接列表（sing-box / Mihomo 覆盖用；Xray 没有，留空流）。
  /// Clash API 的连接列表（sing-box / Mihomo 覆盖用；Xray 没有，留空流）。
  Stream<ConnectionUpdate> watchClashConnections(String baseUrl) =>
      _feeds.watchClashConnections(baseUrl);

  Future<void> closeClashConnections(String baseUrl, List<int>? ids) =>
      _feeds.closeClashConnections(baseUrl, ids);

  @override
  Stream<ConnectionUpdate> watchConnections({
    int? maxBatchMs,
    bool counters = true,
  }) => const Stream.empty();

  @override
  Future<void> closeConnections({List<int>? ids}) async {}

  @override
  Future<void> resetNetwork() async {}

  @override
  Future<void> updateNetwork({
    List<String>? dnsServers,
    bool interfaceChanged = false,
  }) async {}

  @override
  Future<void> clearDnsCache() async {}

  @override
  @override
  Stream<List<LogEntry>> watchLogs({LogLevel level = LogLevel.debug}) =>
      _feeds.watchLogs(level: level);

  @override
  Stream<({List<DnsEntry> entries, int dropped})> watchDns() =>
      const Stream.empty();

  @override
  Stream<RouteStampDto> watchRoute() =>
      Stream.value(RouteStampDto(epoch: 0, version: _seq, running: _started));

  @override
  Stream<List<CoreEventDto>> watchEvents({
    bool delays = false,
    bool state = false,
  }) => const Stream.empty();

  @override
  Future<OutboundIp> outboundIp(
    String proxy,
    List<String> urls, {
    String? reuse,
    required int timeout,
    Duration? guard,
  }) async {
    final node = manager.nodes.where((n) => n.name == proxy).firstOrNull;
    final port = node == null ? null : manager.nodePorts[node.id];
    if (node == null || port == null) {
      throw CoreMethodException(
        code: 'not_found',
        message: 'unknown proxy: $proxy',
      );
    }
    if (core == CoreId.singbox) {
      throw UnsupportedError(
        'outboundIp needs a mixed inbound; sing-box inbounds are SOCKS-only',
      );
    }
    final url = urls.firstOrNull ?? '';
    final stamp = RouteStampDto(epoch: 0, version: _seq, running: _started);
    final client = HttpClient()
      ..connectionTimeout = Duration(milliseconds: timeout);
    client.findProxy = (_) => 'PROXY 127.0.0.1:$port';
    try {
      final stopwatch = Stopwatch()..start();
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close().timeout(
        Duration(milliseconds: timeout),
      );
      final body = await response.transform(utf8.decoder).join();
      stopwatch.stop();
      return OutboundIp(
        url: url,
        body: body.length > 65536 ? body.substring(0, 65536) : body,
        delay: stopwatch.elapsedMilliseconds,
        chains: [node.name],
        stamp: stamp,
      );
    } on Exception catch (e) {
      return OutboundIp(
        url: url,
        body: '',
        delay: -1,
        chains: [node.name],
        error: e.toString(),
        stamp: stamp,
      );
    } finally {
      client.close();
    }
  }
}

/// 本核的代理列表快照（[ProxiesReset] 的多核实现）。
final class MultiCoreProxiesReset extends ProxiesReset {
  const MultiCoreProxiesReset(this.groups);

  @override
  final ProxyGroupsDto groups;
}
