# LanFlow Flutter 重做 — 进度记录

> 底子：FlClash Flutter 界面。所有活收在 `~/workspace/goals/flclash/project/flutter/`。
> `project/windows/`（v2rayN 版）、`project/android/`（v2rayNG 版）未动。

## 1. 代码来源

- 克隆：`https://github.com/concord-net/FlClash`，`--depth 1`，位置 `project/flutter/flclash-ui/`（55 MB）。
- 克隆到的提交：`3bd22c4`（`perf(site): keep a phone's frames short…`），`pubspec.yaml` 版本 `0.9.7+2026110401`。
- 许可证：GPL-3.0，`LICENSE` 文件保留；原版权声明未删。
- 远程 `origin` 仍指上游 `https://github.com/concord-net/FlClash`，未改。
- **注意**：本机没有 Flutter/Dart SDK，改名后未编译验证；Windows 构建本来就必须在 Windows 主机或 CI 上做。

## 2. 改名 LanFlow（已完成，未改界面）

Dart 包名 `fl_clash` → `lan_flow`（`pubspec.yaml` 的 `name` 及全部 `package:fl_clash/` 引用，含 `lib/`、`test/`、`integration_test/`、生成的 l10n/freezed 文件）。

| 位置 | 改前 | 改后 |
|---|---|---|
| 应用名（`lib/common/constant.dart` 的 `appName`，About 页 hero、User-Agent、socket 目录都用它） | `FlClash` | `LanFlow` |
| Dart 包名 | `fl_clash` | `lan_flow` |
| 安卓包名（`android/app/build.gradle.kts` 的 `namespace` / `applicationId`，Kotlin/Java 包目录与声明，macOS bundle id） | `com.follow.clash` | `com.lanflow.app` |
| 安卓应用类 | `FlClashApplication` | `LanFlowApplication`（`android/app/src/main/kotlin/com/lanflow/app/LanFlowApplication.kt`） |
| 安卓 URL scheme（`AndroidManifest.xml`、macOS `Info.plist`） | `flclash` | `lanflow` |
| Windows/macOS/Linux 二进制名（`windows/CMakeLists.txt`、`linux/CMakeLists.txt` 的 `BINARY_NAME`，`windows/runner/main.cpp` 窗口标题、`Runner.rc`） | `FlClash` | `LanFlow` |
| 桌面核心可执行文件名（`lib/common/release_asset.dart` 的 `coreFileName`） | `FlClashCore` | `LanFlowCore` |
| 桌面 Helper 服务名（`lib/common/constant.dart` 的 `appHelperService`、`services/helper/names.txt`） | `FlClashHelperService` | `LanFlowHelperService` |
| 各语言文案（`arb/*.arb`，7 种语言）里的 FlClash | `FlClash` | `LanFlow` |
| JNI 绑定（`android/core/jni/src/glue.rs` 的 `#[jni_mangle(...)]` 与类路径） | `com.follow.clash.core.mobile.Mobile` | `com.lanflow.app.core.mobile.Mobile` |
| 锁文件、socket、Helper 路径等 | `FlClash.lock`、`/run/flclash/…`、`flclash-helper.service`、`x-flclash-helper-protocol` | `LanFlow.lock`、`/run/lanflow/…`、`lanflow-helper.service`、`x-lanflow-helper-protocol` |

验证：代码树内已无 `FlClash` / `fl_clash` / `flclash` / `com.follow.clash` 残留（`grep` 核对过），只剩下面 5 处**故意保留的上游引用**，等 LanFlow 自己的仓库/群建好再改（见 §6 待定事项）：

- `lib/common/constant.dart:149`：`repository = 'concord-net/FlClash'`（About 页“项目”链接与自动更新检查都用它，改了会断更新检查）
- `lib/views/about.dart:85-86`：Telegram 链接 `t.me/FlClash`
- `windows/packaging/exe/make_config.yaml:5`：`publisher_url: https://github.com/concord-net/FlClash`
- `windows/packaging/exe/inno_setup.iss:109`：旧安装检测列表里的 `'flclash'`（用于识别已装的旧版 FlClash，改了就认不出旧安装）
- About 页“核心”链接仍指 `github.com/concord-net/concord`、“界面”链接仍指 `github.com/chen08209/prism_ui`（这是上游署名，按 GPL 要求保留）

未改的东西：界面一处没动；`README.md` / `CHANGELOG.md` / `.agents/` / `site/` 仍是上游原文（历史文档）；应用图标、启动画面仍是 FlClash 的（`assets/`、`assets_source/` 未换）。

## 3. 结构摸底

### 3.1 总览

- 框架：Flutter + Riverpod（`flutter_riverpod`），Dart ≥ 3.10、Flutter ≥ 3.50。本地插件在 `plugins/`（`code_forge`、`native`、`dynamic_color`、`prism_ui`、`setup`），其中 `prism_ui` 是子模块。
- 导航（`lib/views/navigation.dart`，`Navigation.getItems`）：Dashboard（首页）→ Proxies（代理）→ Profiles（配置）→ Requests（请求/连接）→ Resources / Logs / Tools（含 About 页）。模式切换（规则/全局/直连）在 Dashboard 的 `lib/views/dashboard/widgets/outbound_mode.dart`。
- 状态层：`lib/providers/state/`（读）+ `lib/providers/actions/`（写），`lib/manager/`（`core_manager.dart`、`proxy_manager.dart`、`vpn_manager.dart`、`tray_manager.dart`、`window_manager.dart` 等）。
- 数据持久化：Drift（SQLite），`lib/database/`；用量单独一个库（`usage.sqlite`，见 `lib/common/path.dart` 的 `usageDatabasePath`）。

### 3.2 代理页面（用户要的 FlClash 样子就在这里）

`lib/views/proxies/`：

| 文件 | 作用 |
|---|---|
| `proxies.dart` | `ProxiesView`：代理页入口，顶部搜索 + 测延迟按钮，样式菜单（列表/网格、按延迟/名字排序、紧凑/标准/宽松、卡片大小） |
| `tab.dart` | `ProxiesTabView`：分组切换（策略组 tabs） |
| `group_tabs.dart` | 分组 tab 栏 |
| `list.dart` | 节点列表（滚动、分组展开） |
| `card.dart` | `ProxyCard`：节点卡片（名字、类型、延迟、选中态）；`selectGroupProxy()` 点卡片切节点 |
| `providers.dart` | 代理页专用的 Riverpod providers |
| `common.dart`、`unfold.dart` | 共享小组件、展开逻辑 |

### 3.3 节点模型

`lib/models/clash_config.dart`（freezed 生成代码在 `lib/models/generated/`）：

- `Proxy`（约 213 行）：核心返回的**轻量**节点模型，只有 `name`、`type`、`now`（当前选中）、`provider-name`。代理页展示用的就是它。
- `ProxyGroup`（约 61 行）：策略组（name、type、proxies、url、filter、expected-status 等）。
- `CustomProxy`（约 443 行）：用户自建节点的**完整**定义（协议、服务器、端口、密码、TLS/Reality 参数等都在这里）。
- `customProxyTypes`：支持的协议表（ss/ssr/socks5/http/vmess/vless/snell/trojan/hysteria/hysteria2/wireguard/tuic/shadowquic/anytls/naive 等）。
- 关键点：**节点全量数据不在 Dart 侧维护，来自核心**（`watchProxies` 推送）；Dart 侧只存用户自建节点（`CustomProxy`）和订阅配置，核心返回什么页上就显示什么。

### 3.4 核心层：Concord 是怎么接的

**不是子进程拉起一个通用核，也不是纯 FFI 调函数——是“帧通道 + JSON-RPC”：Dart 侧只定义了一个抽象接口，传输层按平台二选一。**

- 抽象接口：`lib/core/api/core_api.dart` 的 `CoreApi`（全部核心能力都在这里：见 §4 接点表）。
- RPC 封装：`lib/core/api/rpc_core_api.dart` 的 `RpcCoreApi` + `lib/core/api/core_client.dart` 的 `CoreClient`，方法名形如 `core.init`、`core.stats`，走帧通道发 JSON-RPC。
- 生命周期抽象：`lib/core/backend.dart` 的 `CoreBackend`：`start()` / `restart()` / `close()`。
- 总入口：`lib/core/controller.dart` 的 `CoreController`，按平台选后端：**安卓用 `CoreLib`，桌面用 `CoreService`**（`system.isAndroid ? coreLib! : coreService!`）。
- 配置下发入口：`CoreController.applyConfig`（`lib/core/controller.dart:180` 附近，调 `api.applyConfig(...)`）。

**安卓（进程内 FFI）：**

- `lib/core/lib.dart` 的 `CoreLib`：`Service.frames`（`lib/plugins/service.dart`）用 `FfiFrameChannel`。
- `lib/core/api/channels/ffi_channel.dart`：`NativeConcordLibrary.open()` 用 `DynamicLibrary.open('libconcord.so')`，绑 `concord_init_dart_api` / `concord_open` / `concord_send` / `concord_close`。
- Kotlin 侧先加载 JNI 垫片：`android/core/src/main/java/com/lanflow/app/core/mobile/Mobile.kt`（`System.loadLibrary("core_jni")`，`touch()` 触发加载；`JNI_OnLoad` 启动核心），`android/core/jni/src/glue.rs` 用 `#[jni_mangle("com.lanflow.app.core.mobile.Mobile")]` 绑定；`android/core/src/main/java/com/lanflow/app/core/Core.kt` 封装核心调用（含 TUN、流量、用量）。
- 预编译产物：`libconcord.so` 由 `concord` 子模块（Rust）编出，`android/core/jni/Cargo.toml`。

**桌面 Windows/macOS/Linux（独立子进程 + IPC）：**

- `lib/core/service.dart` 的 `CoreService` → `DesktopCoreLifecycle`（`lib/core/desktop/lifecycle.dart`）。
- 启动：`lib/core/desktop/launcher.dart` 的 `DirectCoreLauncher`，用 `Process.start(corePath, [address])` 拉起应用目录旁的 `LanFlowCore` 可执行文件（`lib/common/path.dart` 的 `appPath.corePath`），把 IPC 地址当参数传进去，再经 stdin 交 session token。
- 传输：`lib/core/api/channels/socket_channel.dart`，Unix socket（macOS/Linux）/ Windows 命名管道（`lib/common/constant.dart` 的 `windowsPipeName`，`\\.\pipe\LanFlowCore_<随机>`）。
- 特权 Helper：`services/helper/`（Rust，二进制 `LanFlowHelperService`），`lib/core/desktop/helper_client.dart` + `HelperLauncher`；桌面端开 TUN / 改系统代理要走它（`lib/core/desktop/privilege.dart`）。

### 3.5 配置从哪生成

**Dart 侧不手写 YAML，而是把“配置源 + 覆盖层”交给核心去组装。**

- 配置源就是一份 Clash YAML 文件（订阅拉取或本地文件），存在应用数据目录；订阅转换/校验靠核心：`api.convertSubscription(profilePath)`、`api.decryptConfig(path, key)`、`api.previewProfile(recipe)`。
- 组装指令：`lib/common/recipe.dart` 的 `Recipe`（`source` 文件路径 + `inbounds` / `system` / `script` / `providers` / `patch` 列表；`PatchEntry` 支持 replace/merge/delete/fill/prepend/append，`PatchCondition` 做条件判断）。
- 下发：`lib/providers/actions/setup_apply.dart:373` 的 `apply()` → `CoreController.applyConfig` → `api.applyConfig(profile, selection, options, host, tailscaleInbound)`。
- 覆盖层模型：`lib/models/clash_config.dart` 的 `ProfileOverrides`（约 1921 行）、`Tun`、`Dns`、`Sniffer` 等；运行时小改（模式、TUN、端口等）走 `api.patchConfig(ConfigPatch)`，不用重下发整个配置。
- 模式：`Mode` 枚举（`lib/enum/enum.dart:136`）只有三值 `rule` / `global` / `direct`；切换入口 `lib/providers/actions/core_general.dart:12`（`patchConfig` 带 `mode` 时触发），UI 在 Dashboard 的 `outbound_mode.dart`。

### 3.6 流量统计和测延迟从哪来

- 流量：`CoreApi.watchTraffic({intervalMs, onlyProxy, changesOnly})` → `Stream<TrafficSample>`（上下行速率）；汇聚消费在 `lib/providers/actions/common.dart:90`。用量（累计流量）走另一路：`takeUsage()` / `ackUsage(id)` / `stopUsage()`，安卓侧 `Core.kt` 的 `takeUsage()` / `ackUsage()` + `UsageCollector.kt` / `UsageSpool.kt`，存 `usage.sqlite`。
- 延迟：`CoreApi.testDelay(proxy, {url, timeout, abort})` → `DelayResult`；UI 入口 `lib/providers/actions/proxies.dart:382` 的 `delayTest()`、`delayTestGroups()`、`delayTestPageGroup()`，最终在 501 行调 `_core.api.testDelay(...)`；结果进 `DelayMap`，由 `lib/core/api/proxy_worker.dart` 的 `ProxyWorker` 排序/供给卡片展示。统一延迟开关是 `ConfigPatch.unifiedDelay`。
- 连接/请求列表：`watchConnections()`；日志：`watchLogs({level})`；DNS：`watchDns()`；路由：`watchRoute()`。

### 3.7 安卓 VPN 服务和 Windows 各是怎么跑的

**安卓**（`android/service/src/main/java/com/lanflow/app/service/`、`android/app/src/main/kotlin/com/lanflow/app/`）：

- `VpnService.kt`：继承系统 `android.net.VpnService`，实现 `ManagedService`；`ProxyService.kt` 为非 VPN 的纯代理模式。
- `ServiceRunner.kt`：`bind(mode, onLost)` / `stopServices()` / `startListener()` / `stopListener()`，`ServiceMode` 分 `VPN` / `PROXY`（`VpnOptions.enable` 决定）。
- `ServiceController.kt`、`ServiceStateMachine.kt`、`ServiceState.kt`：服务状态机；`TileService.kt`：通知栏快捷开关；`MainActivity.kt`：Flutter 入口。
- TUN 建立在核心侧：`Core.kt` 的 `startTun(protect, resolveUid, resolvePackage)` / `stopTun()` / `watchTunFault(...)`，`protect(fd)` 回调把核心的 socket 排除在 VPN 之外（防回环）。

**Windows**：

- `windows/runner/`（C++，`main.cpp` 创建 `LanFlow` 窗口，`Runner.rc` 应用信息）；`windows/CMakeLists.txt` 的 `BINARY_NAME` 为 `LanFlow`。
- 核心是**子进程** `LanFlowCore.exe`（见 §3.4），不是链接进来的库。
- 托盘：`lib/manager/tray_manager.dart`；热键：`lib/manager/hotkey_manager.dart`；窗口管理：`lib/manager/window_manager.dart`；打包：`windows/packaging/exe/`（Inno Setup，`inno_setup.iss`）。

## 4. 三核管理器要接的口子（给另一路）

原则：**同一时间只跑一个核**。切换 = 停当前核 → 起新核 → 喂对应格式的配置。节点数据只需一份（统一节点模型），三个核各配一个配置生成器。

| 能力 | 现有接点（文件名 + 函数/类） | 三核改造点 |
|---|---|---|
| 核心启动/停止 | `lib/core/backend.dart`：`CoreBackend.start()` / `restart()` / `close()`；安卓实现 `lib/core/lib.dart` 的 `CoreLib`，桌面实现 `lib/core/service.dart` 的 `CoreService`（经 `lib/core/desktop/lifecycle.dart` 的 `DesktopCoreLifecycle`） | 在 `CoreBackend` 之下或 `CoreController` 之上加管理器：按核选择后端实例；桌面端三个核是三个子进程（参考 `lib/core/desktop/launcher.dart` 的 `DirectCoreLauncher`，`corePath` 改成按核取 `xray` / `sing-box` / `mihomo` 可执行文件）；安卓端三个核是三个 `.aar`（参考 `android/core/` 的 `Mobile.kt` + `glue.rs` 模式各接一个） |
| 配置下发 | `lib/core/controller.dart`：`CoreController.applyConfig`（约 180 行）→ `lib/core/api/core_api.dart`：`CoreApi.applyConfig({profile, selection, options, host, tailscaleInbound})`；组装指令 `lib/common/recipe.dart` 的 `Recipe` | **核心改动点**：在 `applyConfig` 之前按目标核把统一节点模型转成对应格式——Xray JSON / sing-box JSON / Clash YAML（Mihomo）；`Recipe.source` 现在是 Clash YAML 文件路径，三核时要改成“生成好的临时配置文件路径”或直接传内容；`selection`（各策略组当前选中节点）三个核的语义不同，要各自映射 |
| 配置预览/校验 | `CoreApi.previewProfile(Recipe)`、`decryptConfig(path, key)`、`convertSubscription(profilePath)`（`lib/core/api/core_api.dart`） | 校验要按核分流；`convertSubscription` 现在是 Concord 的实现，三核时订阅解析应收到 Dart 侧统一做，再分发给各核的生成器 |
| 代理列表/分组 | `CoreApi.watchProxies()` → `Stream<ProxyUpdate>`（`ProxiesReset` / `ProxiesChanged`）；`lib/core/api/proxy_worker.dart` 的 `ProxyWorker`；模型 `lib/models/clash_config.dart` 的 `Proxy` / `ProxyGroup` | 三个核的列表接口不同（Xray gRPC、sing-box Clash API、Mihomo REST API）：在 `CoreApi` 之下各写一个适配器，都吐出同样的 `Proxy` / `ProxyGroup` 流，UI（`lib/views/proxies/`）不用改 |
| 选节点 | `CoreApi.selectProxy(group, proxy)`；UI 侧 `lib/views/proxies/card.dart` 的 `selectGroupProxy()` → `proxiesActionProvider.changeProxyDebounce` | 各核适配器实现 `selectProxy`（Xray：改出站路由/换配置重载；sing-box：Clash API `PUT /proxies/{group}`；Mihomo：同 Clash API） |
| 测延迟 | `CoreApi.testDelay(proxy, {url, timeout, abort})`；UI 入口 `lib/providers/actions/proxies.dart:382` 的 `delayTest()`（501 行调 `api.testDelay`） | 各核适配器实现 `testDelay`；注意现在 `delayTestTimeout`、`unifiedDelay` 是 Concord 语义，Xray/sing-box 要自己实现 url-test（可用各核自带 API 或 Dart 侧发探测请求） |
| 流量统计 | `CoreApi.watchTraffic({intervalMs, onlyProxy, changesOnly})`；汇聚 `lib/providers/actions/common.dart:90`；用量 `takeUsage()` / `ackUsage(id)` / `stopUsage()` | 各核适配器实现流量流；Xray 用 gRPC 统计 API，sing-box 用内置 Clash API，Mihomo 用 Clash REST API；`onlyProxy` 语义按核对齐 |
| 模式切换 | `CoreApi.patchConfig(ConfigPatch)`，`ConfigPatch.mode`；入口 `lib/providers/actions/core_general.dart:12`；`Mode` 枚举 `lib/enum/enum.dart:136`（`rule` / `global` / `direct`） | GLOBAL/规则/直连三档要映射到各核：Mihomo 原生支持；sing-box 用出站 `selector` + 默认直连规则模拟；Xray 用路由规则 + 默认出站模拟。`patchConfig` 的其余字段（`tun`、`allowLan`、`mixedPort`、`ipv6`、`logLevel` 等）也要按核拆 |
| TUN / VPN | `CoreApi` 的 `TunPatchArg`（经 `patchConfig`）；安卓 `android/core/.../Core.kt` 的 `startTun()` / `stopTun()`；桌面 `services/helper/` 的 `LanFlowHelperService` | TUN 实现按核走：安卓三个 `.aar` 各自带 TUN（sing-box 的 `libbox`、Xray 的 tun2socks 思路、mihomo 的 `libmihomo-android`）；`VpnService.kt` + `ServiceRunner.kt` 的 `bind(mode)` 是共用的，只换 `Core.kt` 里的核调用 |
| 订阅/节点编解码 | `CoreApi.encodeLinks(List<JsonMap>)`、`decodeLinks(List<String>)`、`validateProxies(List<JsonMap>)`、`validateFilters(List<String>)` | 收到 Dart 侧统一做（已有 `lib/common/link.dart`、`lib/common/protocol.dart`、`lib/common/converter.dart` 可复用），不要依赖某个核的编解码 |
| Geo / 规则集 | `CoreApi.updateGeo(kind)`、`dumpRuleSet()`、`inspectRuleSet(name)`、`ruleList()` | GeoIP/GeoSite 文件三个核都能用（`lib/core/controller.dart` 的 `initGeo()` 会从 `assets/data/` 拷 `MMDB`、`GEOSITE` 到数据目录）；规则集格式按核转换 |
| 日志/连接/DNS | `CoreApi.watchLogs({level})`、`watchConnections({maxBatchMs, counters})`、`closeConnections({ids})`、`watchDns()`、`watchRoute()`、`outboundIp(proxy, urls)`、`checkServices(proxy, names)` | 各核适配器分别实现；`outboundIp` / `checkServices`（解锁检测）现在是 Concord 的实现，三核时 Dart 侧或各核适配器重做 |
| 引擎启停 | `CoreApi.startEngine()` / `stopEngine()` / `engineStatus()` / `watchEngineStatus()` | 换核时先 `stopEngine()` 再起新核；`CoreLib` / `CoreService` 的 `start()` 负责拉起进程或 FFI 会话 |

补充说明：

- `CoreApi` 是纯 Dart 抽象（`lib/core/api/core_api.dart`），不依赖 Concord 的具体类型——**最干净的落点是给三个核各写一个 `CoreApi` 实现 + 一个按核选择的管理器**，`CoreController` / providers / UI 层基本不用动。
- 但注意：`Recipe` / `ClashConfig` 模型是 Clash 语义的（`lib/models/clash_config.dart` 全是 Clash 字段：`proxy-groups`、`rules`、`tun`、`dns`、`sniffer` 等）。三核时要么保留 Clash YAML 当“统一中间格式”（Mihomo 直用，Xray/sing-box 再转），要么另建统一节点模型再各写生成器——这个取舍由三核那路定，UI 层只认 `Proxy` / `ProxyGroup`。
- Reality 互通背景（见调研报告）：Xray 核与 xray 26.11.9 服务端互通最稳；sing-box 其次；Mihomo 最后。建议默认分配：VLESS/VMess/Trojan 走 Xray，Hysteria2/TUIC/WireGuard/TUN 走 sing-box，只有需要 Clash 策略组时用 Mihomo。

## 5. 嵌套 .git 与子模块现状

- `project/flutter/flclash-ui/.git`：**留着没删**（克隆自带）。改名产生约 930 个文件的改动，都记在这个嵌套仓库里，未提交。
- 子模块（`.gitmodules`）：`concord`（`git@github.com:concord-net/concord.git`）和 `plugins/prism_ui`（`git@github.com:chen08209/prism_ui.git`），**2026-12-24 已在本地初始化**（B 路）：
  - `git submodule update --init --recursive` 跑通，`git submodule status` 两行前面无 `-`，已检出。
  - `concord`：`75f4014f32e149732979cf167485820199263400`（`v0.1.0+3` 之后 93 提交；workspace 版本 `0.1.0`；约 58 MB；含 `crates/dylib` 等全部 Rust 源码，无嵌套子模块）。
  - `plugins/prism_ui`：`c661c8040033daac613f12e8bedae0f4d061e69f`（`v0.1.3` 之后 80 提交；`pubspec.yaml` 版本 `0.1.3`，与 `pubspec.lock` 一致；约 2.5 MB；含 `lib/`、`shaders/`，无嵌套子模块）。
  - **版本核对无错位**：两处检出的提交与 `flclash-ui` 的 HEAD 里钉的 gitlink 逐字节一致（`git ls-tree HEAD concord plugins/prism_ui` 核对过）；Dart 侧无最低核心版本检查，版本对齐只认 gitlink；`Makefile` 的 `core-build`（`concord/` 里 `cargo build -p concord-desktop`）、`android/core/jni` 链接 `libconcord.so`、`pubspec.yaml` 的 `prism_ui: path: plugins/prism_ui`——链路都对得上。
  - 注意：上游 `.gitmodules` 用的是 SSH 地址，本机 SSH 直连 GitHub 报 `Host key verification failed`；本次是靠 `git -c url."https://github.com/".insteadOf=git@github.com:` 临时转 HTTPS 拉下来的，未改任何文件。推仓库时 `.gitmodules` 用 HTTPS 还是 SSH，待定（见 §6 第 7 项）。
  - 两个子模块工作区都是干净的（`git status --short` 为空）。
- 推仓库时按 `docs/REPO-SETUP.md` 的方案 A（子模块）走，Flutter 的两个子模块见该文档 §3b-2（含原 gitlink 记录、重注册步骤、推前检查）。**`docs/REPO-SETUP.md` 已存在**（2026-12-24 由 B 路补写 Flutter 一节）。
- 改名后的代码尚未提交到任何远端；`origin` 仍是上游，**不要直接往上游推**。

## 6. 待办 / 需用户定的事（不要自己拍板）

1. **LanFlow 仓库地址**：About 页“项目”链接与自动更新检查现在仍指 `concord-net/FlClash`（故意保留，见 §2）；新仓库建好后把 `lib/common/constant.dart:149` 的 `repository`、About 页 Telegram 链接、`windows/packaging/exe/make_config.yaml` 的 `publisher_url` 一并改过去。
2. **包名是否最终定 `com.lanflow.app`**：已改完，未发布前还能改；一旦发布就不能改。
3. **图标 / 启动画面**：现在仍是 FlClash 的，要不要换 LanFlow 的新图标（包括 `assets/`、安卓 adaptive icon、Windows 托盘图标——`make icons` 可重生成）。
4. **默认核去留**：Concord 核是否保留当第四核 / 默认核，还是三核齐了就拿掉？Concord 的 Reality 与 xray 26.11.9 互通未经验证（调研报告 §一）。
5. **统一节点模型 vs Clash YAML 中间格式**：已定（2026-12-24，A 路按 CORE-MANAGER.md §2 执行）：统一节点模型 `ProxyNode` 是唯一数据源，Clash YAML 只是 Mihomo 消费的中间格式。见 §9。
6. **构建验证**：本机无 Flutter SDK，改名后未编译；第一次编译要在装好 Flutter 的机器上跑 `make setup && make gen` 再 `flutter build apk` / `flutter build windows`（Windows 构建必须在 Windows 主机或 CI 上）。
7. **子模块地址用 HTTPS 还是 SSH**：上游 `.gitmodules` 是 SSH 地址，本机 SSH 直连 GitHub 不通（`Host key verification failed`），本地初始化靠临时转 HTTPS 拉下来；`docs/REPO-SETUP.md` §3b-2 暂按 HTTPS 写重注册步骤（与另外三个子模块一致，公开克隆和 CI 不需要 SSH 密钥）。正式推送前由仓库/CI 负责人确认一次，不要自己改。

## 7. 本次未做的事

- 界面一处没动；没接任何新核；没放任何用户节点配置、订阅链接、密钥进仓库。
- `project/windows/`、`project/android/` 未动。
- 没花钱，没注册任何账号。

## 8. 2026-12-24 子模块初始化（B 路）

- 两个子模块已初始化并核对无误（见 §5），嵌套 `.git` 留着没删。
- `docs/REPO-SETUP.md` 的 Flutter 一节（§3a 补充、§3b-2、§3c、§4）已写好：推仓库走子模块方案 A，含原 gitlink 记录、重注册步骤、推前检查；扁平化 vendor 只留一句话备选（已否决）。
- 没往任何远程仓库推代码；没动 `project/windows/`、`project/android/`。

## 9. 2026-12-24 三核接入 flclash-ui（A 路）

注意：§4 写于摸底时，里面“同一时间只跑一个核”已被用户 2026-12-24 拍板的三核常驻取代（三核启动时一起起来，切换节点只改分发目标，不重启核）。

### 9.1 core 包整理成标准 Dart 包

- 原 `flutter/core/*.dart`（8 文件）移到 `flutter/lib/src/`，文件名不变；`flutter/core/` 只剩 `test/`。
- 新增 `flutter/lib/lanflow_core.dart`（barrel，导出 8 个 src 文件）；`flutter/pubspec.yaml` 的包名仍是 `lanflow_core`，包根仍是 `flutter/`，所以 `dart test core/test`、`dart analyze core` 的命令不变。
- `core/test/*.dart` 的导入改为 `package:lanflow_core/lanflow_core.dart`。
- `flclash-ui/pubspec.yaml` 加路径依赖 `lanflow_core: path:..`（`flutter pub get` 在线跑通，`pubspec.lock` 随之变了）。

### 9.2 lanflow_core 小改动（各带测试）

- `CoreManager.tunEnabled` + `setTunEnabled(bool)`（只重载 sing-box）；`CoreManager.clearSelection()`（直连模式清选中）；`CoreMethod.clearActiveNode`（与 `setActiveNode` 对应）。
- 修过的生成器 bug：Mihomo 配置曾悄悄丢掉策略组（`buildProxy(policyGroup)` 返回 null，注释说调用方追加组定义，但没有任何调用方这么做；组既不在 `proxy-groups` 里、也没有自己的 listener，`setNodes` 的 changed 集里都没有 Mihomo，Mihomo 核起不来）。已修：`buildResident` 把组写进 `proxy-groups`、给组一个 mixed listener；组成员即使分到别的核也补进 `proxies`（不占 listener）；成员名按配置里实际的 `名字 (短id)` 解析；Mihomo 跑不了的成员（HY2/TUIC/WireGuard）与不存在的成员从组里去掉并记进 skipped。`buildPolicyGroup` 加了可选参数 `resolvedProxies`。设计文档同步更新（CORE-MANAGER.md §9 末尾、§8.4 加 `clearActiveNode` 一行、路径 `core/` → `lib/src/`）。

### 9.3 flclash-ui 接线（`lib/core/multi/`，UI 基本未动）

- `node_bridge.dart`：Clash map ↔ `ProxyNode`。支持 vless/vmess/trojan/ss/socks5/http/hysteria/hysteria2/tuic/wireguard 与策略组；不支持的 type（ssr 等）返回 null；订阅 YAML 取 `proxies:` + `proxy-groups:` 两节，同名加 `#2`，解析失败返回空不抛；`coreOverride` 不从 Clash map 读（不发明非标准键）。`realityRoutedToMihomo(node)` 供 UI 查 Reality 是否走了 Mihomo。
- `core_channel.dart`：`CoreChannelTransport` 抽象 + `MethodChannelTransport`（`com.lanflow/core` / `com.lanflow/core/events`，名字与 CORE-MANAGER.md §8.4 一字不差）；`parseCoreStatus` / `parseTraffic`。
- `clash_api.dart`：纯 `dart:io` 的 Clash API 调用（测延迟备用口径、连接列表、SSE 流量首帧）+ 经本地 mixed 入站 HEAD 计时的统一测延迟口径（sing-box 纯 SOCKS 入站不走这里）。
- `desktop_transport.dart`：`DesktopCoreTransport`，桌面直接拉起 `xray` / `sing-box` / `mihomo` 三个子进程（`bin/` 下，Windows 加 `.exe`），配置写 `configDir/`；缺 exe 时不抛错、三个核记失败；`reloadCore` 在桌面 v1 是重启该核进程（无统一热重载 API）；`setActiveNode` 只记分发目标（分发器本身不在此实现）。
- `base_core_api.dart`（684 行）：三核 `CoreApi` 的公共基类（`applyConfig` / `patchConfig` / `selectProxy` / `testDelay` / `watchProxies` / 流量日志连接等）。`applyConfig` 的实现拆成 `loadNodes` + `applyNodes(nodes, changed)`：门面先解析一次、调一次 `setNodes` 算 changed 集，再分给三核——三核并发调 `setNodes` 时只有第一个能拿到 changed 集，另外两个核起不来（接入测试抓出来的真问题，已修）。
- `feed_poller.dart`：流量/日志/连接轮询（从基类抽出，只为压行数）。
- `concord_only.dart`：`ConcordOnlyApi` mixin，集中抛 `UnsupportedError`：MITM 全套、Tailscale 全套、规则集（dump/inspect/ruleList）、age 解密、服务检查（checkServices）、link 编解码（无 Dart 实现）。三核没有这些能力。
- `xray_core_api.dart` / `singbox_core_api.dart` / `mihomo_core_api.dart`：每核 30–40 行，只定 `core` 与测延迟/连接的兜底口径（Xray：mixed 入站 HEAD；sing-box：Clash API 22001；Mihomo：external-controller 23001，proxy 名取节点名）。
- `multi_core_api.dart`（622 行）：门面。`applyConfig` 委托三核后合并 warnings/digest；`patchConfig` 一次改 mode/tun 再对 changed 核重载（direct 清选中并调原生 `clearActiveNode`，MissingPlugin 只记 log）；`selectProxy` / `testDelay` / `outboundIp` 按 `CoreRouter.route(node)` 派核；`watchProxies` / `watchTraffic` / `watchLogs` / `watchConnections` 合并三核的流；`engineStatus` 聚合（三核任一 failed → failed，全 running → running）；`capabilities` 合并三核协议表去重。
- `multi_core_backend.dart`：`MultiCoreBackend extends CoreBackend`，工厂 `.channel()`（MethodChannel）/ `.desktop({configDir, executableDir, nodes})`。
- 接线点（只改必须改的）：`lib/core/core.dart` barrel 加 9 个导出；`lib/core/controller.dart` 加工厂 `CoreController.multiCore({transport, nodes})`。`lib/providers/core.dart` 未改，默认仍是 Concord 核。
- 端口与映射已落实：分发器 10808；Xray 21100+、sing-box 22100+、Mihomo listener 23100+、Mihomo mixed 23098；`coreOverride` > 策略组 > 协议默认；Reality 默认绝不分 Mihomo（Xray > sing-box > Mihomo），只有手动 `coreOverride` 才允许。

### 9.4 测试（假值 only）

- core 包：`dart analyze lib core/test` 无问题；`dart test core/test` **56 全过**（原 53 + `setTunEnabled` 1 个 + 策略组回归 2 个）。
- flclash-ui 新测试 `test/core/multi/`（31 个，全过）：`node_bridge_test.dart` 13 个（VLESS Reality 分核、VMess ws+tls、Trojan/SS/SOCKS/HTTP、HY1→Xray、HY2/TUIC/WG→sing-box、策略组→Mihomo、ssr→null、Reality+override 才进 Mihomo、YAML 解析、同名 `#2`、findNodeBySelection）、`multi_core_api_test.dart` 12 个（FakeTransport：三份配置一次下发且端口段分开、按协议分核切换只改分发目标、不存在/被跳过节点不改分发、Reality 走 Xray 与 override 走 Mihomo、testDelay 派核与未知 -2、watchProxies 首帧、patchConfig global 各重载一次且重复不再重载、patchConfig tun 只重载 sing-box、capabilities 合并、engineStatus 聚合、watchTraffic 取 Xray 分量）、`desktop_transport_test.dart` 6 个（初始全 stopped、缺 exe 不抛错且三核记失败、setActiveNode/clearActiveNode、testDelay -1、stopAllCores/getLogs、未知方法抛错）。
- `flutter analyze --no-fatal-infos lib/core/multi lib/core/controller.dart lib/core/core.dart test/core/multi` 无问题；`dart format` 检查通过；comment-density hook（`tool/hooks/comment_density.sh`）通过（新文件注释压到 5% 以下，7 个文件的大段文档注释已精简）。
- `flutter test` 本机跑不了：setup/native 两个 build hook 要 cargo，本机没有。按仓库规矩只在本地临时把 `pubspec.yaml` 的两个 `build_assets` 改 false 跑测试，跑完立刻还原（`diff` 核对过与改前完全一致，绝不能提交 false）。全量测试套件（`dart run tool/test.dart`）没跑，等有 cargo 的机器或 CI 再跑。

### 9.5 已知缺口 / 未做的事（不要自己拍板）

- **默认仍是 Concord 核**，没切到三核。切不切、何时切，等用户定。
- **原生侧未实现**：安卓 `com.lanflow/core` 的 MethodChannel handler、`:singbox` 独立进程（Manifest service + Messenger 绑 `SingBoxService`，照搬 `project/android/V2rayNG/.../singbox/SingBoxService.kt` 已落地的方案）、构建期删 `libv2ray.aar` 里 `go/` 类的重打包、Windows 的 `xray.exe` / `sing-box.exe` / `mihomo.exe` 三个 exe 与分发器。原生没就绪时调用抛 `MissingPluginException`，Dart 侧有兜底（统一口径测延迟等）。
- **安卓 `:singbox` 与三核同跑、HY2 切换、停止后 `:singbox` 退出**，都要真机验证；Mihomo `listeners.proxy:` 写法、Xray Hysteria v1 outbound、sing-box TUN 形态（`172.19.0.1/30` 占位）也要真机校验。
- direct 模式要原生 `clearActiveNode` 配合；Recipe 的 patch/规则合并没做（规则模式的用户规则由原生侧重载时合并，v2rayN 做法）；`coreOverride` 不持久化（订阅刷新后丢）；Xray 流量/连接要等原生 gRPC（StatsService 21001）；share-link 编解码无 Dart 实现（在 Concord/native）。
- `project/windows/`、`project/android/` 未动；界面视图、providers 默认后端未动；没放任何真实节点配置、密钥进仓库；没花钱。
- 待用户定的事汇总：CORE-MANAGER.md §10 的 8 项（分发器端口、TUN 形态、测延迟 URL 与口径、Reality→Mihomo 文案/是否禁用、coreOverride 是否开放 UI、节点数量上限、真机验证清单）+ PROGRESS.md §6 的 7 项 + 是否切默认后端到三核、何时实现原生通道/放 exe、Concord 去留。


## 10. 2026-12-24 第一个能装的 debug APK（C 路）

构建命令（本机复现用这一套 env，一个都不能少）：

```bash
export PATH="$HOME/flutter/bin:$HOME/.cargo/bin:$HOME/workspace/tools/go-1.27.3/bin:$HOME/jdk-17/bin:$PATH"
export JAVA_HOME="$HOME/jdk-17" ANDROID_HOME="$HOME/Android/sdk" GRADLE_USER_HOME="$HOME/.gradle"
export RUSTUP_HOME="$HOME/.rustup" CARGO_HOME="$HOME/.cargo"
export GRADLE_OPTS="-Djava.net.preferIPv4Stack=true" JAVA_TOOL_OPTIONS="-Djava.net.preferIPv4Stack=true"
cd flclash-ui && flutter build apk --debug
```

### 10.1 本机编包修好的 6 个环境问题（按遇到顺序）

1. **Gradle daemon 连不上**（3 次失败，`The first result from the daemon was empty`）。根因不是 daemon 本身：本机 Java 的回环 socket 传不了数据（实测：Java server 收到连接、写了数据，client 读到 EOF；Python 回环正常；加 `-Djava.net.preferIPv4Stack=true` 后 Java 回环恢复）。修法：`GRADLE_OPTS` + `JAVA_TOOL_OPTIONS` 都加 `-Djava.net.preferIPv4Stack=true`。注意两点坑：`org.gradle.daemon=false` 写进 gradle.properties 没用（daemon 照样起，`--no-daemon` 也一样——Gradle 9 的 no-daemon 仍起一个 single-use daemon 走回环 IPC）；`org.gradle.jvmargs` 里的 `-Djava.net.preferIPv4Stack=true` 不会进 daemon 的 JVM 参数（Gradle 滤掉了，daemon 日志可证），所以必须走 `JAVA_TOOL_OPTIONS` 才能进 daemon。`/home/hatch/.gradle/gradle.properties` 里已补 `org.gradle.daemon=false` 与 `kotlin.compiler.execution.strategy=in-process`（本地文件，不进仓库）。
2. **本机无 cargo / Go**。装了 rustup（RUSTUP_HOME=/home/hatch/.rustup，CARGO_HOME=/home/hatch/.cargo），工具链 1.100.0（按 concord/rust-toolchain.toml）+ 三个 Android target + clippy/rustfmt；Go 1.27.3 解到 `~/workspace/tools/go-1.27.3`（按 concord/crates/tsnet/go/go.mod 的 toolchain go1.27.3）。
3. **Gradle wrapper 要重新下载 9.8.0 分发包**（出口代理掐 Java 的 TLS，`Connection reset`）。`/home/hatch/.gradle/wrapper/dists/gradle-9.8.0-all/` 里原来只有一个 `.zip.part`；从 `/root/.gradle/wrapper/dists/`（前几次以 root 跑下来的完整包）整个拷过来补齐。
4. **Maven 依赖下载要走本地 MITM 代理**。`/home/hatch/.gradle/gradle.properties` 本来就配了 `systemProp.http(s).proxyHost=127.0.0.1:18081` + mitm-ca truststore，但代理进程没在跑；已拉起 `~/workspace/scratch/mitm-proxy.py`（pid 2045，日志 mitm.log，PROXY_AUTH_B64 从当前 `https_proxy` 现算、不落盘）。注意：出口代理的密码会轮换，MITM 代理是启动时那份密码——哪天 Maven 又下载失败先查这个。
5. **SDK 缺件**：缺 `platforms;android-37`、NDK 28.2.13676358、build-tools 37.0.0/36.0.0（libs.versions.toml：compileSdk/targetSdk 37，ndkVersion 28.2.13676358）。sdkmanager 装不上（见下），改手动补：android-37 平台用之前下好的 `~/workspace/tools/android-sdk/platform-37.zip` 解到 `~/Android/sdk/platforms/android-37`（注意 zip 里目录名是 android-37.1，source.properties 的 ApiLevel 是 37.1——AGP 这次认了，没报错）；NDK 直接 curl 下的 `android-ndk-r28c-linux.zip`（722MB，解到 `ndk/28.2.13676358`；别放 /tmp，tmpfs 只有 512M 装不下）；build-tools 36.0.0/37.0.0 用 `~/workspace/tools/android-sdk/build-tools/` 里现成的拷过去；最后 `yes | sdkmanager --licenses` 全接受。
6. **sdkmanager 下 manifest 失败**（`Failed to download any source lists` / `Failed to find package 'platforms;android-37'`）。查清两点：(a) 稳定仓库 repository2-1.xml 里最高只有 android-36，根本没有 platforms;android-37（37 是预览平台，不在稳定源里），所以 sdkmanager 永远装不到它；(b) sdkmanager 不走 `http.proxyHost` 系统属性、直连 dl.google.com，而 JAVA_TOOL_OPTIONS 里一旦带了 MITM truststore（只有本地 CA），直连的 Google 真证书就报 PKIX 失败——这就是它两次报错的原因。结论：sdkmanager 不用 MITM 代理；以后装 SDK 包要么手动下 zip，要么去掉 truststore 再试。

### 10.2 构建结果

- 成功：`flutter build apk --debug`，`✓ Built build/app/outputs/flutter-apk/app-debug.apk`。最后一次成功构建约 52 分钟（首次编 Concord 三 ABI release：armv7 25 分钟、arm64 约 28 分钟、x86_64 约 23 分钟 + JNI glue；增量构建会快很多）。中间还被一次运行时重启打断过（build 进程被杀，无 APK 产出，重跑后 cargo 增量续上）；另有一次 `log 0.4.35` 下载 `transfer too slow`（crates.io 出口偶发卡住，重跑即过）。
- 副本：`~/workspace/your_files/LanFlow-flutter-0.1.0-debug.apk`（与构建产物同 SHA256）。

### 10.3 验包结论（`aapt2 dump badging` + `unzip -l`，2026-12-24 17:43）

| 项 | 结果 |
|---|---|
| 大小 | 208,928,699 字节（199.3 MiB，通用包，三 ABI + debug 符号，所以大） |
| SHA256 | `57fce5a7a5dabcc79df23fb4bf2e1d08897cb855802c885a5b3e631de4f4f02f` |
| 包名 | `com.lanflow.app.dev`（debug 构建自带 `.dev` 后缀，`android/app/build.gradle.kts` 原有配置；release 才是 `com.lanflow.app`） |
| 版本 | versionName 0.9.7，versionCode 2026110401（pubspec.yaml 原值，文件名里的 0.1.0 只是本次交付用的叫法） |
| compileSdk / targetSdk | 37 / 37 |
| 应用名 | LanFlow Debug；启动 Activity `com.lanflow.app.MainActivity` |
| 每 ABI 的库（arm64-v8a / armeabi-v7a / x86_64） | `libflutter.so`、`libconcord.so`、`libconcord_tsnet.so`、`libcore_jni.so`、`libnative.so` 都有；另有 libdartjni/libsqlite3 等常规库 |
| Dart 代码 | `assets/flutter_assets/kernel_blob.bin`（148MB，debug JIT 快照）在，含三核管理器代码 |
| 三核独立二进制 | 包里没有 xray / sing-box / mihomo 的可执行文件或 .so——原生侧未实现（§9.5），符合预期；`libconcord.so` 里有 `concord_start` 等符号 |

### 10.4 哪些能用、哪些还没接好

- 能用（已编进包、静态验过）：FlClash 界面 + Dart 侧三核管理器（§9.3 的 `lib/core/multi/` 全套，含 node_bridge / core_channel / 三核 CoreApi / 门面 / desktop transport）；Concord 核（libconcord.so + libcore_jni.so + Tailscale 库 libconcord_tsnet.so）是真编出来的、随包走。
- 还没接好：默认后端仍是 Concord 核（`lib/providers/core.dart` 未改，切三核等用户定）；安卓原生侧 `com.lanflow/core` MethodChannel handler、`:singbox` 独立进程、构建期删 `libv2ray.aar` 里 `go/` 类的重打包都未实现——没就绪时 Dart 侧抛 `MissingPluginException`、有兜底（统一口径测延迟等）；`coreOverride` 不持久化；Xray 流量/连接要等原生 gRPC（StatsService 21001）；share-link 编解码无 Dart 实现。
- 构建期顺带现象：AGP 在构建中又往 `~/Android/sdk/platforms/` 里装了一个 `android-35-2`（与已有的 android-35 重复，warning 而已，不影响构建；android-35 目录本身也被标为“位置与包名不一致”——之前手动放的，留着不动）。
- 本机没真机/模拟器：没装包、没跑起来。以下全部待真机验证。

### 10.5 真机验证清单（按顺序，先易后难）

1. 装上能不能打开（包名 `com.lanflow.app.dev`，与已装的 FlClash 不冲突；应用名 LanFlow Debug）。
2. 代理页是不是 FlClash 的样子（节点卡片、分组、GLOBAL/规则模式）。
3. 导入节点（订阅链接 / 手动添加 / 导入文件），节点列表正常显示。
4. 切节点能上网（默认 Concord 核先跑通；流量统计、日志有数）。
5. 延迟测试有数（统一口径：mixed 入站 HEAD 计时 / Clash API）。
6. 三个核同跑：VLESS/VMess/Trojan 走 Xray、HY2/TUIC/WireGuard 走 sing-box、Clash 策略组走 Mihomo（需原生侧先实现，否则对应节点会报 MissingPluginException）。
7. HY2 切换（Xray ↔ sing-box 之间切节点不重启核，只改分发目标）。
8. 停止后 `:singbox` 独立进程退出（进程列表里不应残留）。
9. TUN 模式开关、直连模式（`clearActiveNode` 配合）。
10. Reality 节点默认不分 Mihomo（Xray > sing-box > Mihomo），只有手动 `coreOverride` 才允许。

### 10.6 待用户定的事（新增）

- debug 包名带 `.dev` 后缀是否保留（上游 FlClash 的做法，debug 与正式版共存）；release 包名 `com.lanflow.app` 已定。
- 通用包 199MB 是否接受，还是改 `--split-per-abi` 出分包（每 ABI 约小三分之二）。
- 版本号：包内是 0.9.7（FlClash 原值），文件名用了 0.1.0——发版前统一成哪个。
- 切默认后端到三核的时机（仍等用户定，见 §9.5）。
