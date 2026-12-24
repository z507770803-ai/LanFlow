// 三个配置生成器的公共返回类型。

/// 生成器输出：配置文本 + 生成时跳过的节点（及原因）。
///
/// 生成器从不抛异常：不支持的节点记进 [skipped]，其余节点照常生成。
/// 调用方（CoreManager）把 skipped 汇总后在 UI 上提示用户。
class BuildResult {
  const BuildResult({required this.text, this.skipped = const <SkippedNode>[]});

  /// 各核能直接跑的配置文本（Xray/sing-box 是 JSON，Mihomo 是 YAML）。
  final String text;

  /// 生成时跳过的节点。
  final List<SkippedNode> skipped;
}

class SkippedNode {
  const SkippedNode({required this.nodeId, required this.reason});

  final String nodeId;
  final String reason;
}
