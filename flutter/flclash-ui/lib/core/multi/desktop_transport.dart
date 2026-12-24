import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:lanflow_core/lanflow_core.dart';
import 'package:path/path.dart' as p;

import 'clash_api.dart';
import 'core_channel.dart';

/// 桌面端（Windows/macOS/Linux）的 [CoreChannelTransport] 实现。
///
/// 不经过平台通道：Dart 侧直接 `Process.start` 拉起应用目录 `bin/` 下的
/// `xray` / `sing-box` / `mihomo` 三个子进程，配置写进 [configDir]。
/// 换核不杀进程；`reloadCore` 目前是重启该核的进程（桌面三核没有统一的
/// 热重载 API，重启只影响节点增删那一刻，选节点不走这条路）。
///
/// 分发器（127.0.0.1:10808）本身不在这里实现：桌面由系统代理指向当前
/// 选中节点的本地入站端口，[setActiveNode] 只记录目标，调用方
/// （setup 流程）负责把系统代理指过去；安卓的入口是 VpnService，
/// 分发在原生侧。`testDelay` 在 Dart 侧做统一口径计时，不依赖原生。
final class DesktopCoreTransport implements CoreChannelTransport {
  DesktopCoreTransport({
    required this.configDir,
    required this.executableDir,
    Map<CoreId, String>? executableNames,
  }) : _executableNames = executableNames ?? _defaultExecutableNames();

  static Map<CoreId, String> _defaultExecutableNames() {
    final suffix = Platform.isWindows ? '.exe' : '';
    return {
      CoreId.xray: 'xray$suffix',
      CoreId.singbox: 'sing-box$suffix',
      CoreId.mihomo: 'mihomo$suffix',
    };
  }

  final Directory configDir;
  final String executableDir;
  final Map<CoreId, String> _executableNames;

  final Map<CoreId, Process> _processes = {};
  final Map<CoreId, String> _status = {
    for (final core in CoreId.values) core: 'stopped',
  };
  final Map<CoreId, List<String>> _logs = {
    for (final core in CoreId.values) core: <String>[],
  };
  final StreamController<Map<String, Object?>> _events =
      StreamController<Map<String, Object?>>.broadcast();

  /// 最近一次 [CoreMethod.setActiveNode] 记下的分发目标。
  DispatchTarget? currentTarget;

  String _configFileName(CoreId core) => switch (core) {
    CoreId.xray => 'xray.json',
    CoreId.singbox => 'sing-box.json',
    CoreId.mihomo => 'mihomo.yaml',
  };

  String _exePath(CoreId core) =>
      p.join(executableDir, _executableNames[core]!);

  void _log(CoreId core, String line) {
    final lines = _logs[core]!;
    lines.add(line);
    if (lines.length > 500) lines.removeRange(0, lines.length - 500);
    _events.add({'type': CoreEvent.log, 'core': core.name, 'line': line});
  }

  void _setStatus(CoreId core, String status) {
    _status[core] = status;
    _events.add({
      'type': CoreEvent.coreStatus,
      'core': core.name,
      'status': status,
    });
  }

  Future<String?> _startOne(CoreId core, String config) async {
    if (_processes.containsKey(core)) return null;
    final file = File(p.join(configDir.path, _configFileName(core)));
    await file.parent.create(recursive: true);
    await file.writeAsString(config);
    final exe = _exePath(core);
    if (!await File(exe).exists()) return 'executable not found: $exe';
    try {
      final process = await Process.start(exe, ['-c', file.path]);
      _processes[core] = process;
      _setStatus(core, 'running');
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) => _log(core, line));
      process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) => _log(core, line));
      unawaited(
        process.exitCode.then((code) {
          _processes.remove(core);
          _setStatus(core, code == 0 ? 'stopped' : 'error');
        }),
      );
      return null;
    } on ProcessException catch (e) {
      _setStatus(core, 'error');
      return e.message;
    }
  }

  Future<bool> _stopOne(CoreId core) async {
    final process = _processes.remove(core);
    if (process == null) {
      _setStatus(core, 'stopped');
      return true;
    }
    process.kill();
    await process.exitCode;
    _setStatus(core, 'stopped');
    return true;
  }

  Map<String, Object?> _statusReply() => {
    for (final core in CoreId.values) core.name: _status[core],
  };

  Future<Map<String, Object?>> _testDelay(Map<String, Object?> args) async {
    final coreName = args['core'] as String? ?? '';
    final core = CoreId.values.where((c) => c.name == coreName).firstOrNull;
    final localPort = args['localPort'] as int? ?? 0;
    final url = args['url'] as String? ?? CoreManager.defaultDelayTestUrl;
    final timeoutMs = args['timeoutMs'] as int? ?? 5000;
    if (core == null || localPort == 0) return {'delayMs': -1};
    if (core == CoreId.singbox) {
      final delay = await clashApiDelay(
        baseUrl: CoreStatsApi.singboxClashApi,
        proxyName: 'proxy-$localPort',
        url: url,
        timeoutMs: timeoutMs,
      );
      return {'delayMs': delay};
    }
    return {'delayMs': await headViaMixedPort(localPort, url, timeoutMs)};
  }

  Future<Map<String, Object?>> _traffic() async {
    final perCore = <String, Object?>{};
    var up = 0;
    var down = 0;
    for (final (core, baseUrl) in [
      (CoreId.singbox, CoreStatsApi.singboxClashApi),
      (CoreId.mihomo, CoreStatsApi.mihomoExternalController),
    ]) {
      if (_status[core] != 'running') continue;
      final sample = await clashApiTraffic(baseUrl: baseUrl);
      perCore[core.name] = {'up': sample.up, 'down': sample.down};
      up += sample.up;
      down += sample.down;
    }
    return {'up': up, 'down': down, 'perCore': perCore};
  }

  @override
  Future<Map<String, Object?>> invoke(
    String method, [
    Map<String, Object?>? args,
  ]) async {
    switch (method) {
      case CoreMethod.startAllCores:
        final configs = args?['configs'];
        final started = <String>[];
        final failed = <String, Object?>{};
        if (configs is Map) {
          for (final core in CoreId.values) {
            final config = configs[core.name];
            if (config is! String) continue;
            final error = await _startOne(core, config);
            if (error == null) {
              started.add(core.name);
            } else {
              failed[core.name] = error;
            }
          }
        }
        return {'started': started, 'failed': failed};
      case CoreMethod.startCore:
        final core = _coreOf(args);
        final config = args?['config'] as String?;
        if (core == null || config == null) return {'ok': false};
        final error = await _startOne(core, config);
        return {'ok': error == null, 'error': ?error};
      case CoreMethod.stopCore:
        final core = _coreOf(args);
        if (core == null) return {'ok': false};
        return {'ok': await _stopOne(core)};
      case CoreMethod.stopAllCores:
        final stopped = <String>[];
        for (final core in CoreId.values) {
          if (await _stopOne(core)) stopped.add(core.name);
        }
        return {'stopped': stopped};
      case CoreMethod.reloadCore:
        final core = _coreOf(args);
        final config = args?['config'] as String?;
        if (core == null || config == null) return {'ok': false};
        await _stopOne(core);
        final error = await _startOne(core, config);
        return {'ok': error == null, 'error': ?error};
      case CoreMethod.getCoreStatus:
        return _statusReply();
      case CoreMethod.setActiveNode:
        final core = _coreOf(args);
        final localPort = args?['localPort'] as int? ?? 0;
        if (core != null && localPort != 0) {
          currentTarget = DispatchTarget(core: core, localPort: localPort);
        }
        return {'ok': true};
      case CoreMethod.clearActiveNode:
        currentTarget = null;
        return {'ok': true};
      case CoreMethod.setMode:
        return {'ok': true};
      case CoreMethod.getTraffic:
        return _traffic();
      case CoreMethod.testDelay:
        return _testDelay(args ?? const {});
      case CoreMethod.getLogs:
        final which = args?['core'] as String? ?? 'all';
        final limit = args?['limit'] as int? ?? 200;
        final lines = <String>[];
        for (final core in CoreId.values) {
          if (which != 'all' && core.name != which) continue;
          lines.addAll(_logs[core]!);
        }
        return {
          'lines': lines.length <= limit
              ? lines
              : lines.sublist(lines.length - limit),
        };
      case CoreMethod.startVpnService:
      case CoreMethod.stopVpnService:
      case CoreMethod.isVpnRunning:
        throw UnsupportedError('$method is Android-only');
      default:
        throw UnsupportedError('Unknown core method: $method');
    }
  }

  CoreId? _coreOf(Map<String, Object?>? args) {
    final name = args?['core'] as String?;
    if (name == null) return null;
    return CoreId.values.where((c) => c.name == name).firstOrNull;
  }

  @override
  Stream<Map<String, Object?>> get events => _events.stream;

  @override
  Future<void> close() async {
    for (final core in CoreId.values) {
      await _stopOne(core);
    }
    await _events.close();
  }
}
