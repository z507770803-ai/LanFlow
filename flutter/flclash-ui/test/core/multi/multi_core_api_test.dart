import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lanflow_core/lanflow_core.dart';
import 'package:lan_flow/common/recipe.dart';
import 'package:lan_flow/core/api/core_api.dart';
import 'package:lan_flow/core/api/dto.dart';
import 'package:lan_flow/core/multi/core_channel.dart';
import 'package:lan_flow/core/multi/multi_core_api.dart';
import 'package:lan_flow/core/multi/node_bridge.dart';

// 测试只用假值（example.invalid、假 UUID、假密钥），绝不含真实节点。
const _profileYaml = '''
proxies:
  - name: test-vless
    type: vless
    server: example.invalid
    port: 443
    uuid: 11111111-2222-3333-4444-555555555555
    network: tcp
    servername: www.example.invalid
    fingerprint: chrome
    reality-opts:
      public-key: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
      short-id: a1b2c3
  - name: test-hy2
    type: hysteria2
    server: example.invalid
    port: 443
    password: secret
  - name: bad-trojan
    type: trojan
    server: example.invalid
    port: 443
proxy-groups:
  - name: select-group
    type: select
    proxies: [test-vless, test-hy2]
''';

class FakeTransport implements CoreChannelTransport {
  final List<(String, Map<String, Object?>?)> calls = [];

  @override
  Future<Map<String, Object?>> invoke(
    String method, [
    Map<String, Object?>? args,
  ]) async {
    calls.add((method, args));
    return switch (method) {
      'startAllCores' => {
        'started': ['xray', 'singbox', 'mihomo'],
        'failed': {},
      },
      'getCoreStatus' => {
        'xray': 'running',
        'singbox': 'running',
        'mihomo': 'running',
      },
      'getTraffic' => {
        'up': 10,
        'down': 20,
        'perCore': {
          'xray': {'up': 1, 'down': 2},
          'singbox': {'up': 3, 'down': 4},
          'mihomo': {'up': 5, 'down': 6},
        },
      },
      'testDelay' => {'delayMs': 123},
      'getLogs' => {'lines': []},
      _ => {'ok': true},
    };
  }

  @override
  Stream<Map<String, Object?>> get events => const Stream.empty();

  @override
  Future<void> close() async {}

  int count(String method) => calls.where((call) => call.$1 == method).length;

  List<Map<String, Object?>?> argsOf(String method) => [
    for (final call in calls)
      if (call.$1 == method) call.$2,
  ];
}

const _options = CoreOptionsArg(testUrl: 'https://www.google.com/generate_204');
const _host = HostSettings(
  externalController: '',
  secret: '',
  externalControllerCors: ControllerCorsArg(
    allowOrigins: [],
    allowPrivateNetwork: false,
  ),
  hostCredential: '',
);

void main() {
  late Directory tempDir;
  late String profilePath;
  late FakeTransport transport;
  late MultiCoreApi api;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('lanflow-multi-test');
    profilePath = '${tempDir.path}/profile.yaml';
    await File(profilePath).writeAsString(_profileYaml);
    transport = FakeTransport();
    api = MultiCoreApi(transport: transport);
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  Future<ConfigApplyResult> apply({Map<String, String> selection = const {}}) {
    return api.applyConfig(
      profile: ComposeProfile(Recipe(source: profilePath)),
      selection: selection,
      options: _options,
      host: _host,
      tailscaleInbound: const {},
    );
  }

  test('applyConfig：三份配置一次下发，端口段按核分开', () async {
    final result = await apply(selection: {'LanFlow': 'test-vless'});
    final configs = {
      for (final args in transport.argsOf('startCore'))
        (args!['core'] as String): args['config'] as String,
    };
    expect(configs.keys.toSet(), {'xray', 'singbox', 'mihomo'});
    expect(configs['xray'], contains('21100'));
    expect(configs['singbox'], contains('22100'));
    expect(configs['mihomo'], contains('23100'));
    expect(configs['mihomo'], contains('23098'));
    expect(configs['xray'], isNot(contains('22100')));
    expect(result.warnings.map((w) => w.path), contains('clash:bad-trojan'));
    expect(result.digest, isNotNull);
    final setActive = transport.argsOf('setActiveNode').single;
    expect(setActive!['core'], 'xray');
    expect(setActive['localPort'], 21100);
  });

  test('selectProxy：按协议自动分核，切换只改分发目标', () async {
    await apply();
    expect(transport.count('startCore'), 3);
    var result = await api.selectProxy('LanFlow', 'test-hy2');
    expect(result.changed, isTrue);
    var setActive = transport.argsOf('setActiveNode').last;
    expect(setActive!['core'], 'singbox');
    expect(setActive['localPort'], 22100);
    result = await api.selectProxy('select-group', 'test-vless');
    expect(result.changed, isTrue);
    setActive = transport.argsOf('setActiveNode').last;
    expect(setActive!['core'], 'xray');
    expect(setActive['localPort'], 21100);
    expect(transport.count('reloadCore'), 0);
    expect(transport.count('startCore'), 3);
  });

  test('selectProxy：不存在或被跳过的节点不改分发目标', () async {
    await apply();
    final before = transport.count('setActiveNode');
    var result = await api.selectProxy('LanFlow', 'no-such-node');
    expect(result.changed, isFalse);
    result = await api.selectProxy('LanFlow', 'bad-trojan');
    expect(result.changed, isFalse);
    expect(transport.count('setActiveNode'), before);
  });

  test('Reality 节点默认走 Xray，绝不分给 Mihomo', () async {
    await apply();
    final result = await api.selectProxy('LanFlow', 'test-vless');
    expect(result.changed, isTrue);
    final setActive = transport.argsOf('setActiveNode').last;
    expect(setActive!['core'], 'xray');
    expect(setActive['localPort'], 21100);
  });

  test('Reality 节点手动 coreOverride = mihomo 时才走 Mihomo', () async {
    final reality = proxyNodeFromClashMap({
      'name': 'reality-node',
      'type': 'vless',
      'server': 'example.invalid',
      'port': 443,
      'uuid': '11111111-2222-3333-4444-555555555555',
      'reality-opts': {
        'public-key': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
      },
    }, id: 'clash:reality-node')!.copyWith(coreOverride: CoreId.mihomo);
    final overrideApi = MultiCoreApi(transport: transport, nodes: [reality]);
    final result = await overrideApi.selectProxy('LanFlow', 'reality-node');
    expect(result.changed, isTrue);
    final setActive = transport.argsOf('setActiveNode').last;
    expect(setActive!['core'], 'mihomo');
    expect(setActive['localPort'], 23100);
  });

  test('testDelay：按节点所属核分发，未知节点返回 -2', () async {
    await apply();
    var result = await api.testDelay('test-vless');
    expect(result.value, 123);
    var delayCall = transport.argsOf('testDelay').single;
    expect(delayCall!['core'], 'xray');
    expect(delayCall['localPort'], 21100);
    result = await api.testDelay('test-hy2');
    expect(result.value, 123);
    delayCall = transport.argsOf('testDelay').last;
    expect(delayCall!['core'], 'singbox');
    result = await api.testDelay('no-such-node');
    expect(result.value, -2);
  });

  test('watchProxies：首个事件含全部节点与策略组', () async {
    await apply();
    final reset = await api.watchProxies().first as ProxiesReset;
    final names = reset.groups.nodes.map((n) => n.name).toList();
    expect(names, containsAll(['test-vless', 'test-hy2']));
    expect(reset.groups.groups.map((g) => g.name), contains('select-group'));
    final group = reset.groups.groups.firstWhere(
      (g) => g.name == 'select-group',
    );
    expect(group.all, ['test-vless', 'test-hy2']);
  });

  test('patchConfig global：三核各重载一次，重复下发不再重载', () async {
    await apply();
    await api.patchConfig(const ConfigPatch(mode: 'global'));
    expect(transport.count('reloadCore'), 3);
    await api.patchConfig(const ConfigPatch(mode: 'global'));
    expect(transport.count('reloadCore'), 3);
    await api.patchConfig(const ConfigPatch(mode: 'rule'));
    expect(transport.count('reloadCore'), 6);
  });

  test('patchConfig tun：只重载 sing-box', () async {
    await apply();
    await api.patchConfig(const ConfigPatch(tun: TunPatchArg(enable: true)));
    final reloads = transport.argsOf('reloadCore');
    expect(reloads.length, 1);
    expect(reloads.single!['core'], 'singbox');
    expect(reloads.single!['config'] as String, contains('tun-in'));
  });

  test('capabilities：三核协议表合并，含 HY2 与 WireGuard', () async {
    final capabilities = await api.capabilities();
    expect(capabilities.proxyTypes, containsAll(['vless', 'hysteria2']));
    expect(capabilities.proxyTypes, contains('wireguard'));
    expect(capabilities.features.mitm, isFalse);
  });

  test('engineStatus：三核都 running 时汇总为 running', () async {
    final status = await api.engineStatus();
    expect(status.state, EngineState.running);
  });

  test('watchTraffic：取 Xray 核的分量做首个样本', () async {
    final sample = await api.watchTraffic(intervalMs: 60000).first;
    expect(sample.up, 1);
    expect(sample.down, 2);
    expect(sample.totalUp, 1);
  });
}
