import 'package:lanflow_core/lanflow_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  group('CoreRouter.route 协议→核映射', () {
    test('VLESS / VMess / Trojan / SS 走 Xray', () {
      expect(CoreRouter.route(vlessRealityNode()), CoreId.xray);
      expect(CoreRouter.route(vmessWsTlsNode()), CoreId.xray);
      expect(CoreRouter.route(trojanNode()), CoreId.xray);
      expect(CoreRouter.route(ssNode()), CoreId.xray);
    });

    test('HY2 / TUIC / WireGuard 走 sing-box', () {
      expect(CoreRouter.route(hy2Node()), CoreId.singbox);
      expect(CoreRouter.route(tuicNode()), CoreId.singbox);
      expect(CoreRouter.route(wgNode()), CoreId.singbox);
    });

    test('策略组走 Mihomo', () {
      expect(CoreRouter.route(policyGroupNode()), CoreId.mihomo);
    });

    test('Reality 的 VLESS 也走 Xray，绝不默认进 Mihomo', () {
      final node = vlessRealityNode();
      expect(node.usesReality, isTrue);
      expect(CoreRouter.route(node), CoreId.xray);
    });

    test('coreOverride 优先于协议默认', () {
      final node = hy2Node().copyWith(coreOverride: CoreId.xray);
      expect(CoreRouter.route(node), CoreId.xray);
    });
  });

  group('CoreRouter.canRun', () {
    test('Mihomo 跑不了 HY2 / TUIC / WG', () {
      expect(CoreRouter.canRun(CoreId.mihomo, hy2Node()), isFalse);
      expect(CoreRouter.canRun(CoreId.mihomo, tuicNode()), isFalse);
      expect(CoreRouter.canRun(CoreId.mihomo, wgNode()), isFalse);
    });

    test('策略组只有 Mihomo 能跑', () {
      expect(CoreRouter.canRun(CoreId.mihomo, policyGroupNode()), isTrue);
      expect(CoreRouter.canRun(CoreId.xray, policyGroupNode()), isFalse);
      expect(CoreRouter.canRun(CoreId.singbox, policyGroupNode()), isFalse);
    });
  });

  group('PortAllocator 端口分配', () {
    test('三核端口段不重叠、各自从 base 递增', () {
      final ports = PortAllocator.allocate(allProtocolNodes());
      expect(ports[vlessRealityNode().id], CorePorts.xrayBase);
      expect(ports[vmessWsTlsNode().id], CorePorts.xrayBase + 1);
      expect(ports[trojanNode().id], CorePorts.xrayBase + 2);
      expect(ports[ssNode().id], CorePorts.xrayBase + 3);
      expect(ports[hy2Node().id], CorePorts.singboxBase);
      expect(ports[tuicNode().id], CorePorts.singboxBase + 1);
      expect(ports[wgNode().id], CorePorts.singboxBase + 2);
    });

    test('同一节点集合两次分配结果相同', () {
      final nodes = allProtocolNodes();
      expect(PortAllocator.allocate(nodes), PortAllocator.allocate(nodes));
    });

    test('API 端口与节点端口段不冲突', () {
      final apiPorts = {
        CorePorts.xrayStats,
        CorePorts.singboxApi,
        CorePorts.mihomoApi,
      };
      final bases = {
        CorePorts.xrayBase,
        CorePorts.singboxBase,
        CorePorts.mihomoBase,
      };
      expect(apiPorts.intersection(bases), isEmpty);
      expect(
        {CorePorts.dispatcher}.intersection(apiPorts).isEmpty &&
            {CorePorts.dispatcher}.intersection(bases).isEmpty,
        isTrue,
      );
      // Mihomo mixed-port 不能撞 listener 段（23100+）与 API 端口。
      expect(CorePorts.mihomoMixed, isNot(CorePorts.mihomoBase));
      expect(CorePorts.mihomoMixed, isNot(CorePorts.mihomoApi));
    });
  });
}
