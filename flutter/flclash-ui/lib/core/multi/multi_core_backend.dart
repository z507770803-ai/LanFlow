import 'dart:async';
import 'dart:io';

import 'package:lanflow_core/lanflow_core.dart';

import '../backend.dart';
import '../desktop/model.dart';
import 'core_channel.dart';
import 'desktop_transport.dart';
import 'multi_core_api.dart';

/// 三核后端的 [CoreBackend] 实现（传输层由调用方选：安卓走 MethodChannel，
/// 桌面直接拉子进程）。默认仍是 Concord 核，切到三核要用户先定。
final class MultiCoreBackend extends CoreBackend {
  MultiCoreBackend({
    required CoreChannelTransport transport,
    List<ProxyNode> nodes = const [],
  }) : api = MultiCoreApi(transport: transport, nodes: nodes),
       _transport = transport;

  factory MultiCoreBackend.channel({List<ProxyNode> nodes = const []}) =>
      MultiCoreBackend(transport: MethodChannelTransport(), nodes: nodes);

  factory MultiCoreBackend.desktop({
    required Directory configDir,
    required String executableDir,
    List<ProxyNode> nodes = const [],
  }) => MultiCoreBackend(
    transport: DesktopCoreTransport(
      configDir: configDir,
      executableDir: executableDir,
    ),
    nodes: nodes,
  );

  @override
  final MultiCoreApi api;

  final CoreChannelTransport _transport;
  int _lifecycleRevision = 0;
  Future<CoreLifecycleResult>? _closeOperation;

  @override
  int get lifecycleRevision => _lifecycleRevision;

  @override
  Stream<String> get crashes => _transport.events
      .where(
        (event) =>
            event['type'] == CoreEvent.coreStatus && event['status'] == 'error',
      )
      .map((event) => 'Core ${event['core']} failed');

  @override
  Future<CoreLifecycleResult> start() async {
    final revision = ++_lifecycleRevision;
    await api.startEngine();
    return CoreLifecycleResult(
      revision: revision,
      outcome: CoreLifecycleOutcome.applied,
    );
  }

  @override
  Future<CoreLifecycleResult> restart() async {
    final revision = ++_lifecycleRevision;
    await api.stopEngine();
    await api.startEngine();
    return CoreLifecycleResult(
      revision: revision,
      outcome: CoreLifecycleOutcome.applied,
    );
  }

  @override
  Future<CoreLifecycleResult> close() {
    return _closeOperation ??= _close();
  }

  Future<CoreLifecycleResult> _close() async {
    final revision = ++_lifecycleRevision;
    try {
      await api.stopEngine();
    } finally {
      await _transport.close();
    }
    return CoreLifecycleResult(
      revision: revision,
      outcome: CoreLifecycleOutcome.applied,
    );
  }
}
