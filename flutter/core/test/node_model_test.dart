import 'package:lanflow_core/lanflow_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  group('ProxyNode.validate', () {
    test('合法节点无问题', () {
      for (final node in allProtocolNodes()) {
        expect(node.validate(), isEmpty, reason: node.protocol.name);
      }
    });

    test('VLESS 缺 uuid 报错', () {
      final node = vlessRealityNode().copyWith(uuid: '');
      expect(node.validate(), contains('vless 缺少 uuid'));
    });

    test('Reality 缺 public-key 报错', () {
      final node = vlessRealityNode().copyWith(realityPublicKey: '');
      expect(node.validate(), contains('reality 缺少 public-key'));
    });

    test('WireGuard 缺私钥报错', () {
      final node = wgNode().copyWith(privateKey: '');
      expect(node.validate(), contains('wireguard 缺少 private_key'));
    });

    test('WireGuard reserved 不是 3 个数报错', () {
      final node = wgNode().copyWith(reserved: [1, 2]);
      expect(node.validate(), contains('wireguard reserved 必须是 3 个整数'));
    });

    test('策略组不查 address/port', () {
      expect(policyGroupNode().validate(), isEmpty);
    });

    test('端口越界报错', () {
      final node = trojanNode().copyWith(port: 70000);
      expect(node.validate(), contains('port 超出 1-65535'));
    });
  });

  group('ProxyNode 派生属性', () {
    test('Reality 节点 usesReality 为真', () {
      expect(vlessRealityNode().usesReality, isTrue);
      expect(vmessWsTlsNode().usesReality, isFalse);
    });

    test('策略组节点 isPolicyGroup 为真', () {
      expect(policyGroupNode().isPolicyGroup, isTrue);
      expect(vlessRealityNode().isPolicyGroup, isFalse);
    });
  });

  group('ProxyNode JSON 往返', () {
    test('全部字段往返一致', () {
      for (final node in [...allProtocolNodes(), policyGroupNode()]) {
        final restored = ProxyNode.fromJson(node.toJson());
        expect(restored.toJson(), node.toJson(),
            reason: node.protocol.name);
      }
    });

    test('未知协议名默认回落到 vless', () {
      final restored = ProxyNode.fromJson({
        ...vlessRealityNode().toJson(),
        'protocol': 'not-a-protocol',
      });
      expect(restored.protocol, ProxyProtocol.vless);
    });
  });
}
