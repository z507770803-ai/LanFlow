// LanFlow 三核管理器 —— 纯 Dart 包入口。
//
// 本包不依赖 Flutter：统一节点模型、分核路由、端口分配、三份常驻配置
// 生成、平台通道名。Flutter 界面（flclash-ui）经 path 依赖引用本包，
// 三个核的 CoreApi 实现在 flclash-ui/lib/core/multi/。
library;

export 'src/clash_config.dart';
export 'src/config_result.dart';
export 'src/core_manager.dart';
export 'src/core_router.dart';
export 'src/node_model.dart';
export 'src/platform_channel.dart';
export 'src/singbox_config.dart';
export 'src/xray_config.dart';
