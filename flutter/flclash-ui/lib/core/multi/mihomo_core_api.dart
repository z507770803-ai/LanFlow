import 'package:lanflow_core/lanflow_core.dart';

import '../api/core_api.dart';
import 'base_core_api.dart';
import 'clash_api.dart';

/// Mihomo 核的 [CoreApi] 实现：只跑 Clash 策略组；Reality 默认不分给它（手动 coreOverride 除外）。
final class MihomoCoreApi extends BaseMultiCoreApi {
  MihomoCoreApi({required super.transport, required super.manager});

  @override
  CoreId get core => CoreId.mihomo;

  @override
  Future<int> testDelayFallback(
    ProxyNode node,
    int localPort,
    String url,
    int timeoutMs,
  ) => clashApiDelay(
    baseUrl: CoreStatsApi.mihomoExternalController,
    proxyName: node.name,
    url: url,
    timeoutMs: timeoutMs,
  );

  @override
  Stream<ConnectionUpdate> watchConnections({
    int? maxBatchMs,
    bool counters = true,
  }) => watchClashConnections(CoreStatsApi.mihomoExternalController);

  @override
  Future<void> closeConnections({List<int>? ids}) =>
      closeClashConnections(CoreStatsApi.mihomoExternalController, ids);
}
