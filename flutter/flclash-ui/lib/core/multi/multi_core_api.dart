import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:lanflow_core/lanflow_core.dart';
import 'package:lan_flow/common/common.dart';
import 'package:lan_flow/enum/enum.dart';

import '../api/core_api.dart';
import '../api/dto.dart';
import '../api/errors.dart';
import 'base_core_api.dart';
import 'core_channel.dart';
import 'mihomo_core_api.dart';
import 'node_bridge.dart';
import 'singbox_core_api.dart';
import 'xray_core_api.dart';

/// 三核的门面：UI 与 providers 只认这一个 [CoreApi]。
///
/// 它持有一份共享的 [CoreManager]（纯 Dart：节点、端口、三份配置）
/// 与三个核各自的 [BaseMultiCoreApi]。点节点、测延迟、下发配置时
/// 按 [CoreRouter] 把活派给对应的核；流量、日志、连接列表按核合并。
///
/// 默认仍是 Concord 核（见 [CoreController]）：切到这个门面之前，
/// 原生侧要先实现 `com.lanflow/core`（安卓）或放好三个 exe（桌面），
/// 否则调用抛 [MissingPluginException]。
final class MultiCoreApi implements CoreApi {
  factory MultiCoreApi({
    required CoreChannelTransport transport,
    List<ProxyNode> nodes = const [],
  }) {
    final manager = CoreManager(nodes: nodes);
    return MultiCoreApi._(
      transport: transport,
      manager: manager,
      xray: XrayCoreApi(transport: transport, manager: manager),
      singbox: SingboxCoreApi(transport: transport, manager: manager),
      mihomo: MihomoCoreApi(transport: transport, manager: manager),
    );
  }

  MultiCoreApi._({
    required CoreChannelTransport transport,
    required this.manager,
    required this.xray,
    required this.singbox,
    required this.mihomo,
  }) : _transport = transport;

  final CoreChannelTransport _transport;
  final CoreManager manager;
  final XrayCoreApi xray;
  final SingboxCoreApi singbox;
  final MihomoCoreApi mihomo;

  List<BaseMultiCoreApi> get _cores => [xray, singbox, mihomo];

  BaseMultiCoreApi _apiFor(CoreId core) => switch (core) {
    CoreId.xray => xray,
    CoreId.singbox => singbox,
    CoreId.mihomo => mihomo,
  };

  int _seq = 0;
  final Map<String, String> _selections = {};
  final StreamController<ProxyUpdate> _proxyUpdates =
      StreamController<ProxyUpdate>.broadcast();

  ProxyGroupsDto _allGroupsDto() {
    final groups = <GroupInfo>[];
    final nodes = <NodeInfo>[];
    final order = <String>[];
    for (final api in _cores) {
      final dto = api.proxyGroupsDto();
      groups.addAll(dto.groups);
      nodes.addAll(dto.nodes);
      order.addAll(dto.order);
    }
    return ProxyGroupsDto(order: order, groups: groups, nodes: nodes);
  }

  void _emitProxiesReset() {
    if (!_proxyUpdates.isClosed) {
      _proxyUpdates.add(MultiCoreProxiesReset(_allGroupsDto()));
    }
  }

  Stream<T> _mergeStreams<T>(List<Stream<T>> streams) {
    late final StreamController<T> controller;
    final subscriptions = <StreamSubscription<T>>[];
    void safeAdd(T event) {
      if (!controller.isClosed) controller.add(event);
    }

    controller = StreamController<T>(
      onListen: () {
        for (final stream in streams) {
          subscriptions.add(stream.listen(safeAdd));
        }
      },
      onCancel: () async {
        for (final sub in subscriptions) {
          await sub.cancel();
        }
        await controller.close();
      },
    );
    return controller.stream;
  }

  @override
  Future<void> init({required String home, int? sdkInt}) async {
    for (final api in _cores) {
      await api.init(home: home, sdkInt: sdkInt);
    }
  }

  @override
  Future<void> releaseMemory() => xray.releaseMemory();

  @override
  Future<CoreStats> stats({StatsView? view}) => xray.stats(view: view);

  @override
  Future<CapabilitiesInfo> capabilities() async {
    final infos = await Future.wait([
      for (final api in _cores) api.capabilities(),
    ]);
    final proxyTypes = <String>[];
    for (final info in infos) {
      for (final type in info.proxyTypes) {
        if (!proxyTypes.contains(type)) proxyTypes.add(type);
      }
    }
    return CapabilitiesInfo(
      implementation: 'lanflow-multi',
      version: 'multi-core 0.1.0',
      proxyTypes: proxyTypes,
      transports: infos.first.transports,
      ruleTypes: infos.first.ruleTypes,
      ssPlugins: const [],
      congestionControllers: const ['cubic', 'bbr'],
      features: const Features(mitm: false, ech: false),
    );
  }

  @override
  Future<List<WarningInfo>> lastWarnings() async {
    final warnings = <WarningInfo>[];
    for (final api in _cores) {
      warnings.addAll(await api.lastWarnings());
    }
    return warnings;
  }

  @override
  Future<void> debugCrash() => xray.debugCrash();

  @override
  Future<EngineStatus> engineStatus() async {
    final statuses = await Future.wait([
      for (final api in _cores) api.engineStatus(),
    ]);
    if (statuses.any((s) => s.state == EngineState.failed)) {
      return const EngineStatus(state: EngineState.failed, kind: 'multi');
    }
    if (statuses.every((s) => s.state == EngineState.running)) {
      return const EngineStatus(state: EngineState.running, kind: 'multi');
    }
    if (statuses.any(
      (s) =>
          s.state == EngineState.configured || s.state == EngineState.running,
    )) {
      return const EngineStatus(state: EngineState.configured, kind: 'multi');
    }
    return const EngineStatus(state: EngineState.created, kind: 'multi');
  }

  @override
  Stream<EngineStatus> watchEngineStatus() async* {
    yield await engineStatus();
    yield* _mergeStreams([
      for (final api in _cores) api.watchEngineStatus(),
    ]).asyncMap((_) => engineStatus());
  }

  @override
  Future<MeshStatus> tailnetStatus() => xray.tailnetStatus();

  @override
  Stream<MeshStatus> watchTailnet() => xray.watchTailnet();

  @override
  Future<void> logoutTailnet() => xray.logoutTailnet();

  @override
  Future<void> loginTailnet() => xray.loginTailnet();

  @override
  Future<MeshPingResult> pingPeer(String addr, {required Duration timeout}) =>
      xray.pingPeer(addr, timeout: timeout);

  @override
  Future<void> startEngine() async {
    final reply = await _transport.invoke(CoreMethod.startAllCores, {
      'configs': {
        for (final core in CoreId.values)
          core.name: manager.configTextFor(core),
      },
    });
    final failed = reply['failed'];
    if (failed is Map && failed.isNotEmpty) {
      final started = reply['started'];
      if (started is! List || started.isEmpty) {
        throw CoreMethodException(
          code: 'core_unavailable',
          message: 'failed to start cores: $failed',
        );
      }
      commonPrint.log(
        'startEngine: some cores failed: $failed',
        logLevel: LogLevel.warning,
      );
    }
  }

  @override
  Future<void> stopEngine() async {
    await _transport.invoke(CoreMethod.stopAllCores);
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
    final nodes = await xray.loadNodes(profile);
    final changed = manager.setNodes(nodes);
    final results = await Future.wait([
      for (final api in _cores)
        api.applyNodes(
          nodes,
          changed,
          selection: selection,
          fallbackReason: switch (profile) {
            FallbackProfile(:final reason) => reason,
            _ => '',
          },
        ),
    ]);
    for (final entry in selection.entries) {
      final node = findNodeBySelection(manager.nodes, entry.key, entry.value);
      if (node != null) _selections[entry.key] = entry.value;
    }
    _emitProxiesReset();
    return ConfigApplyResult(
      warnings: [for (final r in results) ...r.warnings],
      digest: results.map((r) => r.digest ?? '').join('+'),
    );
  }

  @override
  Future<int> patchConfig(ConfigPatch patch, {int? generation}) async {
    if (patch.mode != null) {
      switch (patch.mode) {
        case 'global':
          final changed = manager.setMode(RunMode.global);
          for (final core in changed) {
            await _apiFor(core).reloadConfig();
          }
        case 'rule':
          final changed = manager.setMode(RunMode.rule);
          for (final core in changed) {
            await _apiFor(core).reloadConfig();
          }
        case 'direct':
          manager.clearSelection();
          try {
            await _transport.invoke(CoreMethod.clearActiveNode);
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
      for (final core in changed) {
        await _apiFor(core).reloadConfig();
      }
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
  Future<TextOutput> decryptConfig(
    String profilePath,
    String key, {
    String? outputFile,
  }) => xray.decryptConfig(profilePath, key, outputFile: outputFile);

  @override
  Future<ProfilePreview> previewProfile(
    Recipe recipe, {
    bool document = false,
  }) async {
    final previews = await Future.wait([
      for (final api in _cores) api.previewProfile(recipe, document: false),
    ]);
    return ProfilePreview(
      proxies: [for (final p in previews) ...p.proxies],
      proxyGroups: [for (final p in previews) ...p.proxyGroups],
      report: ComposeReport(
        inbounds: previews.fold<int>(0, (sum, p) => sum + p.report.inbounds),
      ),
    );
  }

  @override
  Future<void> clearEffect(int profileId) => xray.clearEffect(profileId);

  @override
  Stream<ProxyUpdate> watchProxies() async* {
    yield MultiCoreProxiesReset(_allGroupsDto());
    yield* _proxyUpdates.stream;
  }

  @override
  Future<SelectResult> selectProxy(String group, String proxy) async {
    final node = findNodeBySelection(manager.nodes, group, proxy);
    if (node == null) return (changed: false, seq: _seq);
    final result = await _apiFor(
      CoreRouter.route(node),
    ).selectProxy(group, proxy);
    if (result.changed) {
      _selections[group] = proxy;
      _seq++;
      _emitProxiesReset();
      return (changed: true, seq: _seq);
    }
    return (changed: false, seq: _seq);
  }

  @override
  Future<JsonMap?> proxyDefinition(String name) => xray.proxyDefinition(name);

  @override
  Future<DelayResult> testDelay(
    String proxy, {
    String? url,
    int? timeout,
    Future<void>? abort,
  }) async {
    final node = manager.nodes.where((n) => n.name == proxy).firstOrNull;
    if (node == null) {
      return DelayResult(
        name: proxy,
        url: url ?? CoreManager.defaultDelayTestUrl,
        value: -2,
      );
    }
    return _apiFor(
      CoreRouter.route(node),
    ).testDelay(proxy, url: url, timeout: timeout, abort: abort);
  }

  @override
  Future<Map<int, String>> validateProxies(List<JsonMap> proxies) =>
      xray.validateProxies(proxies);

  @override
  Future<Map<int, String>> validateFilters(List<String> filters) =>
      xray.validateFilters(filters);

  @override
  Future<List<JsonMap>> convertSubscription(String profilePath) =>
      xray.convertSubscription(profilePath);

  @override
  Future<List<String>> encodeLinks(List<JsonMap> proxies) =>
      xray.encodeLinks(proxies);

  @override
  Future<List<List<JsonMap>>> decodeLinks(List<String> lines) =>
      xray.decodeLinks(lines);

  @override
  Future<List<ProviderInfo>> providers() => xray.providers();

  @override
  Future<ProviderInfo?> provider(String name) => xray.provider(name);

  @override
  Future<void> updateProvider(String name) => xray.updateProvider(name);

  @override
  Future<void> sideLoadProvider(String name, String data) =>
      xray.sideLoadProvider(name, data);

  @override
  Future<TextOutput> dumpRuleSet(String profilePath, {String? outputFile}) =>
      xray.dumpRuleSet(profilePath, outputFile: outputFile);

  @override
  Future<Object?> ruleList() => xray.ruleList();

  @override
  Future<RuleSetInfoDto> inspectRuleSet(String name, {String? url}) =>
      xray.inspectRuleSet(name, url: url);

  @override
  Future<void> updateGeo(String kind) => xray.updateGeo(kind);

  @override
  Stream<TrafficSample> watchTraffic({
    int? intervalMs,
    bool onlyProxy = false,
    bool changesOnly = false,
  }) => xray.watchTraffic(
    intervalMs: intervalMs,
    onlyProxy: onlyProxy,
    changesOnly: changesOnly,
  );

  @override
  Future<void> resetTraffic() => xray.resetTraffic();

  @override
  Future<UsageBatch> takeUsage() => xray.takeUsage();

  @override
  int? get readySession => xray.readySession;

  @override
  Future<void> ackUsage(int id) => xray.ackUsage(id);

  @override
  Future<void> stopUsage() => xray.stopUsage();

  @override
  Stream<ConnectionUpdate> watchConnections({
    int? maxBatchMs,
    bool counters = true,
  }) => _mergeStreams([
    singbox.watchConnections(maxBatchMs: maxBatchMs, counters: counters),
    mihomo.watchConnections(maxBatchMs: maxBatchMs, counters: counters),
  ]);

  @override
  Future<void> closeConnections({List<int>? ids}) async {
    await Future.wait([
      singbox.closeConnections(ids: ids),
      mihomo.closeConnections(ids: ids),
    ]);
  }

  @override
  Future<void> resetNetwork() => xray.resetNetwork();

  @override
  Future<void> updateNetwork({
    List<String>? dnsServers,
    bool interfaceChanged = false,
  }) => xray.updateNetwork(
    dnsServers: dnsServers,
    interfaceChanged: interfaceChanged,
  );

  @override
  Future<void> clearDnsCache() => xray.clearDnsCache();

  @override
  Stream<List<LogEntry>> watchLogs({LogLevel level = LogLevel.debug}) =>
      _mergeStreams([for (final api in _cores) api.watchLogs(level: level)]);

  @override
  Stream<({List<DnsEntry> entries, int dropped})> watchDns() => xray.watchDns();

  @override
  Stream<RouteStampDto> watchRoute() => xray.watchRoute();

  @override
  Stream<List<CoreEventDto>> watchEvents({
    bool delays = false,
    bool state = false,
  }) => xray.watchEvents(delays: delays, state: state);

  @override
  Future<OutboundIp> outboundIp(
    String proxy,
    List<String> urls, {
    String? reuse,
    required int timeout,
    Duration? guard,
  }) async {
    final node = manager.nodes.where((n) => n.name == proxy).firstOrNull;
    final api = node == null ? xray : _apiFor(CoreRouter.route(node));
    return api.outboundIp(
      proxy,
      urls,
      reuse: reuse,
      timeout: timeout,
      guard: guard,
    );
  }

  @override
  Future<List<ServiceItem>> checkServices(
    String proxy,
    List<String> names, {
    required int timeout,
    Duration? guard,
  }) => xray.checkServices(proxy, names, timeout: timeout, guard: guard);

  @override
  Future<JsonMap?> mitmCertificate() => xray.mitmCertificate();

  @override
  Future<JsonMap> generateMitmCertificate() => xray.generateMitmCertificate();

  @override
  Future<JsonMap> validateMitm(JsonMap config) => xray.validateMitm(config);

  @override
  Future<String> issueMitmCertificate(String host) =>
      xray.issueMitmCertificate(host);

  @override
  Future<Object?> runMitmScript(String name, {Duration? guard}) =>
      xray.runMitmScript(name, guard: guard);

  @override
  Future<Object?> mitmExchanges(int connectionId) =>
      xray.mitmExchanges(connectionId);

  @override
  Future<MitmQueryAnswer> mitmQuery({
    MitmFilter filter = const MitmFilter(),
    int? before,
    int? limit,
    int? since,
    bool facets = false,
    int? rateFrom,
  }) => xray.mitmQuery(
    filter: filter,
    before: before,
    limit: limit,
    since: since,
    facets: facets,
    rateFrom: rateFrom,
  );

  @override
  Future<Object?> mitmExchange(int id) => xray.mitmExchange(id);

  @override
  Future<Object?> mitmBody(int id, {required bool response}) =>
      xray.mitmBody(id, response: response);

  @override
  Future<T> readMitmModule<T>(
    String text, {
    Map<String, String> arguments = const {},
    Map<String, String> attachments = const {},
    String language = '',
    required T Function(JsonMap answer) read,
  }) => xray.readMitmModule(
    text,
    arguments: arguments,
    attachments: attachments,
    language: language,
    read: read,
  );

  @override
  Future<JsonMap> mitmModuleStatus() => xray.mitmModuleStatus();

  @override
  Future<void> fetchMitmModule({String? name}) =>
      xray.fetchMitmModule(name: name);
}
