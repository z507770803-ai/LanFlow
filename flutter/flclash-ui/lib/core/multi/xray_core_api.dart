import 'package:lanflow_core/lanflow_core.dart';

import 'base_core_api.dart';
import 'clash_api.dart';

/// Xray 核的 [CoreApi] 实现：VLESS / VMess / Trojan / SS / SOCKS / HTTP / Hysteria v1，Reality 主力。
final class XrayCoreApi extends BaseMultiCoreApi {
  XrayCoreApi({required super.transport, required super.manager});

  @override
  CoreId get core => CoreId.xray;

  @override
  Future<int> testDelayFallback(
    ProxyNode node,
    int localPort,
    String url,
    int timeoutMs,
  ) => headViaMixedPort(localPort, url, timeoutMs);
}
