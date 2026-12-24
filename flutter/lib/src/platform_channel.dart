// LanFlow 三核管理器 —— 平台通道接口定义（Dart 侧）。
//
// 本文件只定义“叫什么、传什么、回什么”，不含任何原生实现。
// 原生实现留给下一轮：安卓（Kotlin，三个 .aar）与 Windows（C++，三个 exe 子进程）。
//
// 为什么这里不用 `package:flutter/services.dart` 的 MethodChannel：
// 本包是纯 Dart（core/ 下的代码要能在 `dart test` 里直接跑），
// Flutter 侧用时按下面的名字与参数去建 MethodChannel / EventChannel 即可。
// 名字一旦定下来就不要改：原生侧与 Dart 侧必须一字不差。

/// MethodChannel 名。
const String kCoreChannel = 'com.lanflow/core';

/// EventChannel 名：日志与流量实时推送。
const String kCoreEventChannel = 'com.lanflow/core/events';

/// 方法名。
class CoreMethod {
  CoreMethod._();

  /// 启动三个核（参数：configs，见 [CoreMethodArgs]）。
  /// 返回：{'started': ['xray','singbox','mihomo'], 'failed': {...}}。
  static const String startAllCores = 'startAllCores';

  /// 停止三个核。返回：{'stopped': [...]}。
  static const String stopAllCores = 'stopAllCores';

  /// 启动单个核。参数：{'core': 'xray'|'singbox'|'mihomo', 'config': String}。
  static const String startCore = 'startCore';

  /// 停止单个核。参数：{'core': ...}。
  static const String stopCore = 'stopCore';

  /// 热重载单个核的常驻配置（节点增删 / 订阅更新后调用，不重启核）。
  /// 参数：{'core': ..., 'config': String}。
  static const String reloadCore = 'reloadCore';

  /// 各核运行状态。返回：{'xray': 'running'|'stopped'|'error', ...}。
  static const String getCoreStatus = 'getCoreStatus';

  /// 切换选中节点。参数：{'nodeId': String, 'core': ..., 'localPort': int}。
  /// 只改分发目标，不重启核。返回：{'ok': true}。
  static const String setActiveNode = 'setActiveNode';

  /// 清除选中节点（直连模式）。无参数。返回：{'ok': true}。
  /// 与 [setActiveNode] 对应：分发器不再指向任何节点。
  static const String clearActiveNode = 'clearActiveNode';

  /// 切换运行模式。参数：{'mode': 'global'|'rule'}。
  static const String setMode = 'setMode';

  /// 取累计流量（上行/下行字节数，按核汇总）。
  /// 返回：{'up': int, 'down': int, 'perCore': {'xray': {'up':..,'down':..}}}。
  static const String getTraffic = 'getTraffic';

  /// 测单个节点延迟（毫秒）。参数：
  /// {'nodeId': String, 'core': ..., 'localPort': int,
  ///  'url': String, 'timeoutMs': int}。
  /// 返回：{'delayMs': int}，-1 = 超时/失败。
  static const String testDelay = 'testDelay';

  /// 取最近日志。参数：{'core': ...|'all', 'limit': int}。
  /// 返回：{'lines': [String, ...]}。
  static const String getLogs = 'getLogs';

  /// 安卓专用：启动 VpnService（流量入口）。无参数。
  /// Windows 上不存在此方法（系统代理代替）。
  static const String startVpnService = 'startVpnService';

  /// 安卓专用：停止 VpnService。
  static const String stopVpnService = 'stopVpnService';

  /// 安卓专用：查询 VpnService 是否在跑。
  static const String isVpnRunning = 'isVpnRunning';
}

/// EventChannel 推送的事件（JSON 字符串，字段见各条注释）。
class CoreEvent {
  CoreEvent._();

  /// 日志行：{'type': 'log', 'core': 'xray', 'line': String}。
  static const String log = 'log';

  /// 实时流量：{'type': 'traffic', 'up': int, 'down': int}（每秒一次）。
  static const String traffic = 'traffic';

  /// 核状态变化：{'type': 'coreStatus', 'core': ..., 'status': ...}。
  static const String coreStatus = 'coreStatus';
}

/// 各核的统计接口（Dart 侧只记录地址与协议，原生侧实现调用）：
///   - Xray：gRPC StatsService，metrics 监听 127.0.0.1:21001。
///     原生侧用 Xray 的 gRPC API（GetStats / QueryStats）取
///     outbound>>>proxy-<port>>>traffic>>>uplink/downlink。
///   - sing-box：Clash API，http://127.0.0.1:22001/traffic（SSE）
///     与 /connections。测延迟：GET /proxies/<name>/delay?timeout=&url=。
///   - Mihomo：REST API，http://127.0.0.1:23001/traffic、/connections、
///     /proxies/<name>/delay。测延迟同 sing-box。
/// Dart 侧不直接调这些 HTTP/gRPC 接口：安卓上 .aar 在原生进程里，
/// Windows 上 exe 是子进程，统一由原生侧汇总后经 MethodChannel 回传。
/// （Xray 没有 delay API：测延迟统一走“经节点本地入站做一次
/// HTTP HEAD 计时”，三核同一把尺子，结果可比。）
class CoreStatsApi {
  CoreStatsApi._();

  static const String xrayMetrics = '127.0.0.1:21001';
  static const String singboxClashApi = 'http://127.0.0.1:22001';
  static const String mihomoExternalController = 'http://127.0.0.1:23001';
}
