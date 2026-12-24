# LanFlow Flutter 重做 —— 三核管理器与配置生成器

FlClash 的 Flutter 界面当底子（下一轮接），三核管理器先行。
本目录目前只有**纯 Dart 核心层**（不依赖 Flutter，可 `dart test` 直接跑），
不含界面、不含原生实现。

## 目录

```
project/flutter/
  pubspec.yaml          # 包 lanflow_core；dev 依赖 test + yaml（仅测试用）
  docs/
    CORE-MANAGER.md     # 设计文档：模型、映射表、端口、切换流程、统计/测延迟、
                        # 平台差异、安卓 gomobile 坑、Reality 优先级、待用户定的事
  core/
    node_model.dart     # 统一节点模型 ProxyNode
    core_router.dart    # 协议→核映射 + 本地端口分配
    core_manager.dart   # 常驻状态机：三份配置生成 / 切换 / 订阅更新 / 模式
    xray_config.dart    # Xray JSON 生成器
    singbox_config.dart # sing-box JSON 生成器
    clash_config.dart   # Clash YAML 生成器（Mihomo，自带最小 YAML 发射器）
    config_result.dart  # 生成器公共返回类型
    platform_channel.dart # 平台通道接口定义（名字/方法名/参数，原生实现下一轮）
    test/               # 单元测试（固件只用假值）
```

## 跑测试

需要 Dart SDK（本机在 `~/workspace/tools/dart-sdk`，3.14.5）：

```sh
cd project/flutter
~/workspace/tools/dart-sdk/bin/dart pub get
~/workspace/tools/dart-sdk/bin/dart analyze core
~/workspace/tools/dart-sdk/bin/dart test core/test
```

2026-12-24 实测：`dart analyze` 0 问题；53 个测试全过。

## 约定

- `project/windows/`（v2rayN 版）与 `project/android/`（v2rayNG 版）只读参考，别改。
- 用户的真实节点配置与密钥绝不进仓库；测试只用假值。
- 安卓两个 gomobile 核（libbox 与 libv2ray）不能同进程：sing-box 必须放
  独立进程 `:singbox` 跑；mihomo 不是 gomobile binding，不受影响。
  详见 `docs/CORE-MANAGER.md` 第 8.3 节。
