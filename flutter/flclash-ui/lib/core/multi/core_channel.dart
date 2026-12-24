import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lanflow_core/lanflow_core.dart';

/// 三核与原生侧之间的传输（安卓走 `com.lanflow/core`，桌面直接拉子进程）。
/// 方法名与参数与 [CoreMethod] 一字不差，原生实现按此表接。
abstract interface class CoreChannelTransport {
  Future<Map<String, Object?>> invoke(
    String method, [
    Map<String, Object?>? args,
  ]);

  Stream<Map<String, Object?>> get events;

  Future<void> close();
}

Map<String, Object?> _asMap(Object? value) {
  if (value is Map) {
    return {for (final e in value.entries) e.key.toString(): e.value};
  }
  return const {};
}

/// `com.lanflow/core` 的 MethodChannel 实现（sing-box 在独立 `:singbox` 进程，见 CORE-MANAGER.md §8.3）。
final class MethodChannelTransport implements CoreChannelTransport {
  MethodChannelTransport({MethodChannel? channel, EventChannel? eventChannel})
    : _channel = channel ?? const MethodChannel(kCoreChannel),
      _events = eventChannel ?? const EventChannel(kCoreEventChannel);

  final MethodChannel _channel;
  final EventChannel _events;
  Stream<Map<String, Object?>>? _eventStream;

  @override
  Future<Map<String, Object?>> invoke(
    String method, [
    Map<String, Object?>? args,
  ]) async {
    final result = await _channel.invokeMethod<Object?>(method, args);
    return _asMap(result);
  }

  @override
  Stream<Map<String, Object?>> get events {
    return _eventStream ??= _events
        .receiveBroadcastStream()
        .map(_asMap)
        .asBroadcastStream();
  }

  @override
  Future<void> close() async {}
}

Map<CoreId, String> parseCoreStatus(Map<String, Object?> reply) {
  return {
    for (final core in CoreId.values)
      core: reply[core.name] as String? ?? 'stopped',
  };
}

/// `getTraffic` 回包的解析结果。
({int up, int down, Map<CoreId, ({int up, int down})> perCore}) parseTraffic(
  Map<String, Object?> reply,
) {
  int asInt(Object? value) => value is num ? value.toInt() : 0;
  final perCore = <CoreId, ({int up, int down})>{};
  final raw = reply['perCore'];
  if (raw is Map) {
    for (final core in CoreId.values) {
      final entry = raw[core.name];
      if (entry is Map) {
        perCore[core] = (up: asInt(entry['up']), down: asInt(entry['down']));
      }
    }
  }
  return (up: asInt(reply['up']), down: asInt(reply['down']), perCore: perCore);
}
