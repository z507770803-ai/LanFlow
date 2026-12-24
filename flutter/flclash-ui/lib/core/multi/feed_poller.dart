import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lanflow_core/lanflow_core.dart';
import 'package:lan_flow/enum/enum.dart';

import '../api/core_api.dart';
import '../api/dto.dart';
import 'clash_api.dart';
import 'core_channel.dart';

/// 各核的轮询数据源：流量、日志、连接列表。
///
/// 从 [BaseMultiCoreApi] 里抽出来，只为把基类压回 800 行以内。
/// 轮询用 [Timer] + [StreamController]，取消订阅即停表，不留后台任务。
final class CoreFeedPoller {
  CoreFeedPoller({required this.transport, required this.core});

  final CoreChannelTransport transport;
  final CoreId core;

  int _totalUp = 0;
  int _totalDown = 0;

  void resetTotals() {
    _totalUp = 0;
    _totalDown = 0;
  }

  Future<TrafficSample?> _trafficSample() async {
    try {
      final traffic = parseTraffic(
        await transport.invoke(CoreMethod.getTraffic),
      );
      final sample =
          traffic.perCore[core] ?? (up: traffic.up, down: traffic.down);
      _totalUp += sample.up;
      _totalDown += sample.down;
      return TrafficSample(
        up: sample.up,
        down: sample.down,
        totalUp: _totalUp,
        totalDown: _totalDown,
      );
    } on MissingPluginException {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  Stream<TrafficSample> watchTraffic({int? intervalMs}) {
    late final StreamController<TrafficSample> controller;
    Timer? timer;
    var closed = false;
    Future<void> tick() async {
      if (closed) return;
      TrafficSample? sample;
      try {
        sample = await _trafficSample();
      } on MissingPluginException {
        closed = true;
        timer?.cancel();
        unawaited(controller.close());
        return;
      }
      if (closed) return;
      if (sample != null) controller.add(sample);
    }

    controller = StreamController<TrafficSample>(
      onListen: () {
        unawaited(tick());
        timer = Timer.periodic(
          Duration(milliseconds: intervalMs ?? 1000),
          (_) => unawaited(tick()),
        );
      },
      onCancel: () {
        closed = true;
        timer?.cancel();
        unawaited(controller.close());
      },
    );
    return controller.stream;
  }

  Stream<List<LogEntry>> watchLogs({LogLevel level = LogLevel.debug}) {
    late final StreamController<List<LogEntry>> controller;
    Timer? timer;
    var closed = false;
    final seen = <String>{};
    Future<void> tick() async {
      if (closed) return;
      try {
        final reply = await transport.invoke(CoreMethod.getLogs, {
          'core': core.name,
          'limit': 200,
        });
        if (closed) return;
        final lines = reply['lines'];
        if (lines is! List) return;
        final fresh = <LogEntry>[];
        final now = DateTime.now().millisecondsSinceEpoch;
        for (final line in lines) {
          final text = line.toString();
          if (seen.add(text)) {
            fresh.add(LogEntry(level: 'info', time: now, text: text));
          }
        }
        if (seen.length > 2000) seen.clear();
        if (fresh.isNotEmpty) controller.add(fresh);
      } on MissingPluginException {
        closed = true;
        timer?.cancel();
        unawaited(controller.close());
      } catch (_) {
        // Transient failure: keep polling on the next tick.
      }
    }

    controller = StreamController<List<LogEntry>>(
      onListen: () {
        unawaited(tick());
        timer = Timer.periodic(
          const Duration(seconds: 5),
          (_) => unawaited(tick()),
        );
      },
      onCancel: () {
        closed = true;
        timer?.cancel();
        unawaited(controller.close());
      },
    );
    return controller.stream;
  }

  /// Clash API 的连接列表（sing-box / Mihomo 用；Xray 没有，留空流）。
  Stream<ConnectionUpdate> watchClashConnections(String baseUrl) {
    late final StreamController<ConnectionUpdate> controller;
    Timer? timer;
    var closed = false;
    Future<void> tick() async {
      if (closed) return;
      final entries = await clashApiConnections(baseUrl: baseUrl);
      if (closed) return;
      controller.add(
        ConnectionsReset(
          ConnectionSnapshot([
            for (final entry in entries)
              clashConnectionToInfo(
                entry,
                inboundType: core == CoreId.singbox ? 'socks' : 'mixed',
              ),
          ]),
        ),
      );
    }

    controller = StreamController<ConnectionUpdate>(
      onListen: () {
        unawaited(tick());
        timer = Timer.periodic(
          const Duration(seconds: 2),
          (_) => unawaited(tick()),
        );
      },
      onCancel: () {
        closed = true;
        timer?.cancel();
        unawaited(controller.close());
      },
    );
    return controller.stream;
  }

  Future<void> closeClashConnections(String baseUrl, List<int>? ids) async {
    if (ids == null) {
      await clashApiCloseAllConnections(baseUrl: baseUrl);
      return;
    }
    for (final id in ids) {
      await clashApiCloseConnection(baseUrl: baseUrl, id: id);
    }
  }
}
