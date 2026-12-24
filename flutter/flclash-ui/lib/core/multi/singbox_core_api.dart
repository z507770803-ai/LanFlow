import 'package:lanflow_core/lanflow_core.dart';

import '../api/core_api.dart';
import 'base_core_api.dart';
import 'clash_api.dart';

/// sing-box 核的 [CoreApi] 实现：Hysteria2 / TUIC / WireGuard；安卓上跑在独立 `:singbox` 进程。
final class SingboxCoreApi extends BaseMultiCoreApi {
  SingboxCoreApi({required super.transport, required super.manager});

  @override
  CoreId get core => CoreId.singbox;

  @override
  Future<int> testDelayFallback(
    ProxyNode node,
    int localPort,
    String url,
    int timeoutMs,
  ) => clashApiDelay(
    baseUrl: CoreStatsApi.singboxClashApi,
    proxyName: 'proxy-$localPort',
    url: url,
    timeoutMs: timeoutMs,
  );

  @override
  Stream<ConnectionUpdate> watchConnections({
    int? maxBatchMs,
    bool counters = true,
  }) => watchClashConnections(CoreStatsApi.singboxClashApi);

  @override
  Future<void> closeConnections({List<int>? ids}) =>
      closeClashConnections(CoreStatsApi.singboxClashApi, ids);
}
