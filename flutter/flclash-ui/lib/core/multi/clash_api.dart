import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../api/dto.dart';

/// sing-box / Mihomo 的 Clash API 调用（只用 `dart:io`）。
/// Xray 没有 Clash API，走 gRPC 统计，原生侧实现，这里不碰。

Future<Map<String, Object?>?> _getJson(Uri uri, Duration timeout) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri);
    final response = await request.close().timeout(timeout);
    if (response.statusCode != HttpStatus.ok) return null;
    final body = await response.transform(utf8.decoder).join();
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      return {for (final e in decoded.entries) e.key.toString(): e.value};
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

Future<bool> _delete(Uri uri, Duration timeout) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.deleteUrl(uri);
    final response = await request.close().timeout(timeout);
    return response.statusCode == HttpStatus.noContent ||
        response.statusCode == HttpStatus.ok;
  } catch (_) {
    return false;
  } finally {
    client.close();
  }
}

/// Clash API 测延迟。返回毫秒，失败返回 -1。
Future<int> clashApiDelay({
  required String baseUrl,
  required String proxyName,
  required String url,
  required int timeoutMs,
}) async {
  final uri = Uri.parse(
    '$baseUrl/proxies/$proxyName/delay',
  ).replace(queryParameters: {'timeout': '$timeoutMs', 'url': url});
  final json = await _getJson(uri, Duration(milliseconds: timeoutMs + 1000));
  final delay = json?['delay'];
  if (delay is num) return delay.toInt();
  return -1;
}

Future<List<Map<String, Object?>>> clashApiConnections({
  required String baseUrl,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final json = await _getJson(Uri.parse('$baseUrl/connections'), timeout);
  final list = json?['connections'];
  if (list is! List) return const [];
  return [
    for (final item in list)
      if (item is Map)
        {for (final e in item.entries) e.key.toString(): e.value},
  ];
}

Future<bool> clashApiCloseConnection({
  required String baseUrl,
  required int id,
  Duration timeout = const Duration(seconds: 5),
}) {
  return _delete(Uri.parse('$baseUrl/connections/$id'), timeout);
}

/// 关闭全部连接（`DELETE /connections`）。
Future<bool> clashApiCloseAllConnections({
  required String baseUrl,
  Duration timeout = const Duration(seconds: 5),
}) {
  return _delete(Uri.parse('$baseUrl/connections'), timeout);
}

/// Clash API 的一条连接 → [ConnectionInfo]。
ConnectionInfo clashConnectionToInfo(
  Map<String, Object?> entry, {
  required String inboundType,
}) {
  final metadata = entry['metadata'] is Map
      ? Map<String, Object?>.from(entry['metadata'] as Map)
      : const <String, Object?>{};
  int asInt(Object? value) => value is num ? value.toInt() : 0;
  final start = DateTime.tryParse(entry['start'].toString());
  return ConnectionInfo(
    id: asInt(entry['id']),
    start: start?.millisecondsSinceEpoch ?? 0,
    network: metadata['network']?.toString() ?? 'tcp',
    sourceIp: metadata['sourceIP']?.toString() ?? '',
    sourcePort: asInt(metadata['sourcePort']),
    destinationIp: metadata['destinationIP']?.toString(),
    destinationPort: asInt(metadata['destinationPort']),
    host: metadata['host']?.toString(),
    inboundType: inboundType,
    inboundIp: metadata['inboundIP']?.toString(),
    inboundPort: metadata['inboundPort'] is num
        ? (metadata['inboundPort'] as num).toInt()
        : null,
    inboundName: metadata['inboundName']?.toString(),
    process: metadata['process']?.toString(),
    chains: [
      for (final chain in entry['chains'] as List? ?? const [])
        chain.toString(),
    ],
    rule: entry['rule']?.toString() ?? '',
    rulePayload: entry['rulePayload']?.toString() ?? '',
    upload: asInt(entry['upload']),
    download: asInt(entry['download']),
  );
}

/// 经节点本地 mixed 入站做一次 HEAD 计时（sing-box 入站是纯 SOCKS，不走这里）。
/// 返回毫秒，失败返回 -1。
Future<int> headViaMixedPort(int localPort, String url, int timeoutMs) async {
  final client = HttpClient()
    ..connectionTimeout = Duration(milliseconds: timeoutMs);
  client.findProxy = (_) => 'PROXY 127.0.0.1:$localPort';
  try {
    final stopwatch = Stopwatch()..start();
    final request = await client.headUrl(Uri.parse(url));
    final response = await request.close().timeout(
      Duration(milliseconds: timeoutMs),
    );
    await response.drain<void>();
    stopwatch.stop();
    return stopwatch.elapsedMilliseconds;
  } catch (_) {
    return -1;
  } finally {
    client.close();
  }
}

/// `GET /traffic` 第一帧的上下行速率（字节/秒）。SSE 只读一帧就断开。
Future<({int up, int down})> clashApiTraffic({
  required String baseUrl,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(Uri.parse('$baseUrl/traffic'));
    final response = await request.close().timeout(timeout);
    if (response.statusCode != HttpStatus.ok) return (up: 0, down: 0);
    final lines = response
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in lines.timeout(timeout)) {
      if (!line.startsWith('data:')) continue;
      final decoded = jsonDecode(line.substring(5).trim());
      if (decoded is Map) {
        int asInt(Object? value) => value is num ? value.toInt() : 0;
        return (up: asInt(decoded['up']), down: asInt(decoded['down']));
      }
    }
    return (up: 0, down: 0);
  } catch (_) {
    return (up: 0, down: 0);
  } finally {
    client.close();
  }
}
