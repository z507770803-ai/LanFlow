import 'dart:convert';

import 'package:lanflow_core/lanflow_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  group('CoreManager', () {
    test('三份常驻配置一次生成，各核只含自己的节点', () {
      final manager = CoreManager(nodes: allProtocolNodes());
      final xray = jsonDecode(manager.configTextFor(CoreId.xray))
          as Map<String, dynamic>;
      expect((xray['outbounds'] as List).length, 6); // 4 节点 + direct + block
      final singbox = jsonDecode(manager.configTextFor(CoreId.singbox))
          as Map<String, dynamic>;
      expect((singbox['outbounds'] as List).length, 5); // 3 节点 + 2
      expect(manager.configTextFor(CoreId.mihomo), contains('proxies: []'));
    });

    test('切换节点只改分发目标，三份配置文本不变', () {
      final manager = CoreManager(nodes: allProtocolNodes());
      final before = {
        for (final c in CoreId.values) c: manager.configTextFor(c),
      };
      expect(manager.selectNode('node-vless-1'), isTrue);
      expect(manager.dispatchTarget.toString(),
          'Xray 127.0.0.1:21100');
      expect(manager.selectNode('node-hy2-1'), isTrue);
      expect(manager.dispatchTarget.toString(),
          'sing-box 127.0.0.1:22100');
      // 切换前后配置一字不差：没有重启核、没有重载配置。
      for (final c in CoreId.values) {
        expect(manager.configTextFor(c), before[c]);
      }
    });

    test('选不存在的节点返回 false，分发目标不变', () {
      final manager = CoreManager(nodes: allProtocolNodes());
      expect(manager.selectNode('node-vless-1'), isTrue);
      expect(manager.selectNode('no-such-node'), isFalse);
      expect(manager.activeNodeId, 'node-vless-1');
    });

    test('setNodes 只重载配置变了的核', () {
      final manager = CoreManager(nodes: [vlessRealityNode()]);
      // 只加一个 sing-box 节点：Xray 与 Mihomo 配置不变。
      final changed = manager.setNodes([vlessRealityNode(), hy2Node()]);
      expect(changed, {CoreId.singbox});
    });

    test('选中节点被删后 activeNodeId 清空', () {
      final manager = CoreManager(nodes: allProtocolNodes());
      expect(manager.selectNode('node-hy2-1'), isTrue);
      manager.setNodes([vlessRealityNode()]);
      expect(manager.activeNodeId, isNull);
      expect(manager.dispatchTarget, isNull);
    });

    test('非法节点汇总进 skipped，合法节点照常可用', () {
      final bad = trojanNode().copyWith(password: '');
      final manager = CoreManager(nodes: [vlessRealityNode(), bad]);
      expect(manager.skipped.length, 1);
      expect(manager.skipped.first.nodeId, 'node-trojan-1');
      expect(manager.selectNode('node-vless-1'), isTrue);
      expect(manager.selectNode('node-trojan-1'), isFalse);
    });

    test('setMode 变化时返回全核重载，不变时返回空', () {
      final manager = CoreManager(nodes: [vlessRealityNode()]);
      expect(manager.setMode(RunMode.rule), isEmpty); // 默认就是 rule
      expect(manager.setMode(RunMode.global), CoreId.values.toSet());
      expect(manager.mode, RunMode.global);
    });

    test('setTunEnabled 只重载 sing-box，配置里多出 tun 入站', () {
      final manager = CoreManager(nodes: [hy2Node()]);
      expect(manager.setTunEnabled(false), isEmpty); // 默认就是关
      expect(manager.setTunEnabled(true), {CoreId.singbox});
      final singbox = jsonDecode(manager.configTextFor(CoreId.singbox))
          as Map<String, dynamic>;
      final inbounds = singbox['inbounds'] as List;
      expect(
        inbounds.any((i) => (i as Map)['type'] == 'tun'),
        isTrue,
      );
      expect(manager.configTextFor(CoreId.xray), isNotEmpty);
    });
  });
}
