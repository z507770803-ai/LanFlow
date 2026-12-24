# LanFlow 三核管理器设计（Flutter 重做）

> 状态：设计 + 纯 Dart 实现已完成（代码在 `project/flutter/lib/src/`，包名
> `lanflow_core`；测试在 `project/flutter/core/test/`，56 个单元测试全过）。
> 2026-12-24：策略组生成 bug 已修（见 §9 末尾）；三核已接进 flclash-ui
> （`flclash-ui/lib/core/multi/`，见 PROGRESS.md §9），默认仍是 Concord 核。
> 原生实现（安卓 Kotlin / Windows C++）留给下一轮，本文件第 8 节只定接口。
> 只读参考：`project/windows/v2rayN/ServiceLib/Handler/MultiCoreConfigBuilder.cs`
> （v2rayN 三核常驻配置思路）、`project/android/V2rayNG/.../core/`
> （CoreRouter、SingBoxConfigGenerator、MihomoConfigGenerator）。
> 逻辑可以借鉴，Dart 代码是新写的，没有复制 .NET/Kotlin 代码。

---

## 1. 目标与架构总览

用户要 FlClash 的代理页面：三个内核（Mihomo、sing-box、Xray）都要有，
安卓和 Windows 双端，**不用手动切核**。

架构（用户 2026-12-24 拍板）：

```
                ┌──────────────┐
                │  Flutter UI  │  节点卡片 / 分组 / 测延迟 / GLOBAL-规则模式
                └──────┬───────┘
                       │ MethodChannel com.lanflow/core
                ┌──────┴───────┐
                │  CoreManager │  纯 Dart：节点模型 / 分核 / 端口分配 /
                │  （lib/src/）│  三份常驻配置生成 / 分发目标
                └──────┬───────┘
                       │ 分发器入口 127.0.0.1:10808
        ┌──────────────┼──────────────┐
        ▼              ▼              ▼
   Xray 常驻配置   sing-box 常驻配置  Mihomo 常驻配置
   127.0.0.1:21100+  127.0.0.1:22100+  127.0.0.1:23100+
```

关键点：

- **三核启动时一起起来**，各跑一份常驻配置；每个节点在所属核的配置里
  各占一个本地入站端口。
- **节点列表统一**，一份 `ProxyNode` 数据，三份配置都从它生成。
- **切换节点 = 分发器改目标端口**（核 + 本地端口），不重启核、不重载配置。
- 只有节点增删 / 订阅更新后，才重生成配置并热重载对应的核。
- 流量入口只有一个：安卓是 VpnService，Windows 是系统代理，
  都指向分发器入口（127.0.0.1:10808），分发器按当前选中节点转发。

> 注意：调研报告第三节原建议是“同一时间只跑一个核，切换 = 停旧起新”，
> 本设计按用户拍板的三核常驻方案，与之不同。安卓 v2rayNG 分支已按
> 三核常驻实现（CoreRouter / MultiCoreManager），与本设计一致。

---

## 2. 统一节点模型（`lib/src/node_model.dart`）

`ProxyNode`：最小字段集，覆盖三核配置生成所需的全部输入。

| 分组 | 字段 |
|---|---|
| 身份 | `id`（导入时生成的 UUID，唯一稳定标识，绝不用列表下标）、`name`、`group` |
| 协议 | `protocol`（vless / vmess / trojan / shadowsocks / socks / http / hysteria / hysteria2 / tuic / wireguard / policyGroup / custom）、`address`、`port` |
| 认证 | `uuid`、`password`、`username` |
| VMess / SS | `alterId`、`cipher`、`method` |
| 传输 | `network`（tcp / ws / grpc / h2 / http / kcp / quic / xhttp）、`security`（none / tls / reality）、`sni`、`fingerprint`、`alpn`、`path`、`host`、`grpcServiceName` |
| Reality | `realityPublicKey`、`realityShortId`（只在 `security == reality` 时用） |
| VLESS | `flow`（如 xtls-rprx-vision） |
| TLS 通用 | `insecure`（跳过证书校验） |
| Hysteria2 | `obfsPassword`（salamander）、`upMbps`、`downMbps` |
| TUIC | `congestionControl` |
| WireGuard | `privateKey`、`peerPublicKey`、`preSharedKey`、`localAddress`、`mtu`、`reserved`（3 个整数） |
| 策略组 | `policyGroupType`（select / url-test / fallback / load-balance…）、`policyGroupProxies` |
| 手动指定 | `coreOverride`（null = 按协议自动分核；用户在 UI 上强制指定时才填） |
| 手写配置 | `customConfig`（protocol == custom 时的配置原文，只走 Xray） |

配套能力：`validate()`（最小合法性检查，生成配置会直接失败的项）、
`copyWith()`、`toJson()` / `fromJson()`（只存本地，绝不进仓库）。

---

## 3. 协议 → 核映射表（`lib/src/core_router.dart`）

与 v2rayN 的默认分配一致，并与安卓 v2rayNG 分支的 `CoreRouter.kt`
保持同一张表：

| 协议 | 核 | 备注 |
|---|---|---|
| VLESS、VMess、Trojan、Shadowsocks、SOCKS、HTTP、Hysteria v1、Custom | **Xray** | 含 Reality（见第 5 节） |
| Hysteria2、TUIC、WireGuard | **sing-box** | Xray / Mihomo 不跑这三个 |
| Clash 策略组（`policyGroup`） | **Mihomo** | 节点带策略组定义时优先于协议 |

优先级：`coreOverride`（用户手动指定）> 策略组 > 协议默认。

`CoreRouter.canRun(core, node)`：校验“该核能不能跑这个协议”，
生成器不支持的组合进 `skipped`，不让坏节点拖垮整份配置。

---

## 4. 本地端口分配（`lib/src/core_router.dart` 的 `CorePorts` / `PortAllocator`）

| 用途 | 端口 |
|---|---|
| 分发器入口（系统代理 / TUN 流量先进这里） | **10808** |
| Xray 节点入站段 | **21100+**（按 Xray 节点顺序递增） |
| sing-box 节点入站段 | **22100+** |
| Mihomo 节点 listener 段 | **23100+** |
| Mihomo mixed-port（主入口，备用） | **23098**（不能等于 23100，否则撞第一个 listener） |
| Xray metrics（gRPC 统计） | **21001** |
| sing-box Clash API | **22001** |
| Mihomo external-controller | **23001** |

端口段与 Windows v2rayN 分支的 `MultiCoreConfigBuilder`
（Xray 21100+ / sing-box 22100+ / Mihomo 23100+）一致；
与安卓 v2rayNG 分支的单节点端口（11001/11002/11003）不同，
那是旧的“单核单端口 + 热重载”模型，本设计不再用。

分配是可重现的：同一节点集合每次算出的端口相同；节点增删后重算，
`CoreManager.setNodes()` 返回配置变了的核，只重载那些核。

---

## 5. Reality 优先级（写死）

针对用户那台 **xray 26.11.9** 服务器：

1. **Xray 优先（主力）**：Reality 就是 Xray 发明的，Xray 核是参考实现，
   与 xray 26.11.9 服务端互通最稳；v2rayNG（Xray 核）已验证能握手成功。
2. **sing-box 其次**：Reality 是重新实现，实测接 xray 26.11.9 正常
   （中转链路一直在用 sing-box 1.14.4，没出过握手问题）。
3. **Mihomo 最后**：它的 Reality 与 xray 26.11.9 有已知互通问题
   （FlClash 0.9.6/0.9.7 全失败；oviron 专门出了兼容层来补）。
   Mihomo 适合跑 Clash 规则 / 策略组，**不适合当 Reality 主力**。

落实到代码：

- VLESS（含 Reality）、VMess、Trojan 默认走 Xray；HY2、TUIC、WireGuard
  和 TUN 走 sing-box；只有需要 Clash YAML 策略组时才用 Mihomo。
- Reality 节点默认**绝不分给 Mihomo**（映射表保证）。
- 用户手动 `coreOverride = mihomo` 时才允许 Reality 走 Mihomo，
  此时 UI 必须提示互通风险（文案待定，见第 10 节）。

---

## 6. 节点切换流程（只改分发目标，不重启核）

```
用户点节点 N
  → CoreManager.selectNode(N.id)          # 纯 Dart，无 IO
  → dispatchTarget = (Core(N), 127.0.0.1:<N 的本地端口>)
  → MethodChannel.setActiveNode({nodeId, core, localPort})
  → 原生侧：分发器改目标端口。完。
```

- 不重启任何核，不重载任何配置，不动 VPN 服务 / 系统代理。
- 选中节点在生成时被跳过（非法字段 / 核不支持）时，`selectNode` 返回
  false，UI 提示原因，分发目标保持不变。
- 订阅更新 / 增删节点：`CoreManager.setNodes()` → 重生成三份配置 →
  对配置文本变了的核调 `reloadCore`（热重载，不重启进程）；
  选中节点被删了则清空选中状态，提示用户重选。
- GLOBAL / 规则模式：`setMode()` 只改模式标记并触发全核热重载。
  常驻配置本身是“每节点一条入站规则兜底”，规则模式的用户规则
  由原生侧在重载时合并（v2rayN 的做法：从单节点配置里采集用户规则，
  再按节点克隆、把 outbound 指到该节点的 tag、限制到该节点的入站；
  指向其它节点出站或 balancer 的规则跳过并记日志）。

---

## 7. 流量统计与测延迟：从各核取数

三个核的接口不一样，Dart 侧不直接调，由原生侧汇总后经 MethodChannel
回传（`getTraffic` / EventChannel `traffic` 每秒推送）：

| 核 | 统计接口 | 怎么取 |
|---|---|---|
| Xray | **gRPC StatsService**（metrics 监听 127.0.0.1:21001） | 原生侧调 `GetStats` / `QueryStats`，取 `outbound>>>proxy-<port>>>traffic>>>uplink/downlink`；生成器已在配置里开 `stats` + `policy.system.stats*` |
| sing-box | **Clash API**（http://127.0.0.1:22001） | `GET /traffic`（SSE 实时上下行）、`GET /connections`（连接列表） |
| Mihomo | **REST API**（http://127.0.0.1:23001） | `GET /traffic`、`GET /connections`、`GET /proxies` |

测延迟：

- **统一口径**：经选中节点的本地入站做一次 HTTP HEAD 计时
  （`MethodChannel.testDelay`，参数 nodeId / core / localPort / url / timeoutMs，
  返回毫秒数，-1 = 超时/失败）。三核同一把尺子，结果可比。
  Xray 没有 delay API，所以不走各核自带的测速接口做主口径。
- sing-box / Mihomo 另有 Clash API `GET /proxies/<name>/delay?timeout=&url=`，
  可作备用口径（与主口径结果可能不一致，UI 上只展示一种，见第 10 节）。
- 默认测速 URL：`https://www.google.com/generate_204`（待用户定，见第 10 节）。

---

## 8. 平台差异与平台通道接口

### 8.1 安卓端

- 三个核是 **.aar 库**：
  - sing-box → **libbox**（`experimental/libbox`，gomobile 编出）
  - Xray → **AndroidLibXrayLite**（v2rayNG 的子模块，gomobile 编出）
  - Mihomo → **libmihomo-android**（oviron，`-buildmode=c-shared` 编出，
    不是 gomobile binding）
- 流量入口是 **VpnService**（安卓同时只能有一个 VPN 服务生效）；
  分发器按选中节点的核转发，不重启 VPN 服务。
- 启动 / 停止 / 热重载由原生侧（Kotlin）在应用进程内调用各 .aar 的 API。

### 8.2 Windows 端

- 三个核是 **子进程 exe**：`xray.exe`、`sing-box.exe`、`mihomo.exe`，
  放应用目录的 `bin/` 下；界面负责生成配置 → 拉起子进程 → 监控状态 →
  读日志 → 换核时杀旧进程起新进程（常驻模型下换节点不杀进程）。
- 更新内核不用重新编译客户端：去各核官方 Release 下载新版 exe 替换即可。

### 8.3 关键坑：安卓两个 gomobile 核不能同进程（写死）

**libbox（sing-box）和 libv2ray（Xray）不能在同一个安卓进程里跑。**
上一轮安卓实测结论（`project/android/PROGRESS.md` 第 8.2 节）：

- 证据：构建时 `checkPlaystoreDebugDuplicateClasses` 报 `go.Seq` /
  `go.Universe` / `go.error` 等 12 个类在两个 .aar 里重复；`readelf`
  证实两个 `.so`（`libbox.so`、`libgojni.so`）导出完全相同的
  `Java_go_Seq_*` / `Java_go_Universe_*` JNI 符号；9/12 个 go 类
  字节码并不相同。
- 根因（golang/go#56567、#15956）：gomobile 不支持同一 App 内两个独立
  binding，后加载的库会覆盖前一个的 `go.Seq` native 注册，两个 Go
  runtime 的引用表互相污染。只剥掉一份 go 类不能解决问题。
- **处理（已在安卓 v2rayNG 分支落地，Flutter 安卓端照搬）**：
  - **sing-box 必须放独立进程 `:singbox` 跑**：`SingBoxService`
    （`android:process=":singbox"`，exported=false），在该进程内跑
    真正的 libbox；Dart/主进程侧只留 Messenger 客户端
    （bindService + MSG_START/RELOAD/STOP，15 秒回包超时）。
  - 构建期去重：把 `libv2ray.aar` 的 classes.jar 里的 `go/` 删掉重打包，
    保留 libbox 的 go 类（libbox 的 Java API 重度使用 go.Seq；
    Xray 的 Java API 经检查完全不碰 go.Seq）。源 AAR 不动。
  - **mihomo 不受影响**：libmihomo-android 不是 gomobile binding
    （无 go 类，直接 JNI），留在主进程。
- 遗留风险（需真机验证，见第 10 节）：Xray 进程里 go.Seq 的 native
  绑定指向 `libgojni.so`（该进程只加载这一个 gomobile .so），理论上
  无冲突，但未经真机验证；首次真机联调必须先验证三核同时跑 +
  HY2 节点切换 + 停止后 `:singbox` 进程退出。

### 8.4 Dart 侧平台通道接口（`lib/src/platform_channel.dart`）

Dart 侧只定义名字、方法名、参数；原生实现留给下一轮。
`lib/src/` 是纯 Dart 包（要能在 `dart test` 里跑），所以这里不用
`package:flutter/services.dart` 的 MethodChannel 类，只定字符串常量；
Flutter 侧用时按下面的名字去建 MethodChannel / EventChannel，
**名字一旦定下来就不要改**。

- MethodChannel：`com.lanflow/core`
- EventChannel：`com.lanflow/core/events`（日志行、每秒流量、核状态变化）

| 方法 | 参数 | 返回 |
|---|---|---|
| `startAllCores` | `configs: {core: config文本}` | `{started: [...], failed: {...}}` |
| `stopAllCores` | — | `{stopped: [...]}` |
| `startCore` | `{core, config}` | `{ok: true}` |
| `stopCore` | `{core}` | `{ok: true}` |
| `reloadCore` | `{core, config}` | `{ok: true}` |
| `getCoreStatus` | — | `{xray: running\|stopped\|error, ...}` |
| `setActiveNode` | `{nodeId, core, localPort}` | `{ok: true}` |
| `clearActiveNode` | — | `{ok: true}`（直连模式清选中，只改分发目标） |
| `setMode` | `{mode: global\|rule}` | `{ok: true}` |
| `getTraffic` | — | `{up, down, perCore: {...}}` |
| `testDelay` | `{nodeId, core, localPort, url, timeoutMs}` | `{delayMs: int}`（-1 = 失败） |
| `getLogs` | `{core: all\|xray\|singbox\|mihomo, limit}` | `{lines: [...]}` |
| `startVpnService`（仅安卓） | — | `{ok: true}` |
| `stopVpnService`（仅安卓） | — | `{ok: true}` |
| `isVpnRunning`（仅安卓） | — | `{running: bool}` |

---

## 9. 配置生成器（`lib/src/`，纯 Dart）

| 文件 | 输出 | 结构 |
|---|---|---|
| `xray_config.dart` | Xray JSON | 每节点一个 mixed 入站 + 一个 outbound + 一条 inboundTag→outboundTag 路由；`stats` + `policy.system.stats*` + `metrics`（21001）；另有 `buildSingle`（测延迟 / 速度测试用单节点配置） |
| `singbox_config.dart` | sing-box JSON | 每节点一个 socks 入站 + 一个 outbound + 一条 route 规则；`experimental.clash_api`（22001）；`tunEnabled=true` 时加 tun 入站；另有 `buildSingle` |
| `clash_config.dart` | Clash YAML | `proxies` + `select` 组 `LanFlow` + 每节点一个 mixed `listener`（绑定到该节点 proxy）+ `MATCH,LanFlow`；`external-controller`（23001）；自带最小 YAML 发射器（`YamlWriter`，不引 yaml 包） |
| `node_model.dart` | — | 统一节点模型（第 2 节） |
| `core_router.dart` | — | 映射表 + 端口分配（第 3、4 节） |
| `core_manager.dart` | — | 常驻状态机：三份配置生成、切换、订阅更新、模式切换（第 6 节） |
| `platform_channel.dart` | — | 通道名 / 方法名 / 参数（第 8.4 节） |
| `config_result.dart` | — | 生成器公共返回：配置文本 + 跳过的节点及原因 |

通用约定：

- 生成器从不抛异常：不支持的协议 / 非法字段的节点记进 `skipped`
  （带 nodeId 与原因），其余节点照常生成；UI 汇总提示。
- 测试固件只用假值（`example.invalid`、假 UUID、假密钥），
  真实节点配置与密钥绝不进仓库。
- 逻辑借鉴来源（只读参考，代码新写）：v2rayN
  `MultiCoreConfigBuilder` / `CoreConfigHandler`、
  v2rayNG `SingBoxConfigGenerator.kt` / `MihomoConfigGenerator.kt` /
  `CoreConfigManager.kt`。

已知的生成器待验证项：

- Mihomo `listeners` 里 `proxy:` 字段的写法，需在 Windows 真机上跑
  `mihomo -f <file>` 校验一次（v2rayN 分支遗留的 TODO，原样接过来）。
- Xray 的 Hysteria v1 outbound：沿用 v2rayNG 的路由（走 Xray），
  Xray 侧支持情况以真机实测为准。
- sing-box 的 TUN 入站：`tunEnabled` 的地址段（`172.19.0.1/30`）与
  `interface_name` 是占位默认值，安卓上 TUN fd 由 VpnService 经
  libbox PlatformInterface 提供，形态以真机联调为准。

2026-12-24 修过的生成器 bug（flclash-ui 接入测试时发现）：

- 策略组曾被悄悄丢掉：`buildProxy(policyGroup)` 返回 null，注释说“调用方
  在 buildResident 之后把组定义追加到 proxy-groups”，但没有任何调用方
  这么做，组既不在 `proxy-groups` 里、也没有自己的 listener，连
  `CoreManager.setNodes` 的 changed 集里都没有 Mihomo，Mihomo 核起不来。
  已修：`buildResident` 现在把策略组写进 `proxy-groups`、给组一个 mixed
  listener；组成员即使分到别的核，也以 Clash proxy 形式补进 `proxies`
  （不占 listener，成员自己的 listener 在它所属核的配置里），成员名按
  配置里实际的 `名字 (短id)` 解析；Mihomo 跑不了的成员（HY2 / TUIC /
  WireGuard）从组里去掉并记进 skipped；不存在的成员同样去掉并记 skipped。
  `buildPolicyGroup` 加了可选参数 `resolvedProxies`（解析好的成员名列表）。

---

## 10. 待用户定的事（不要自己拍板）

1. **分发器入口端口**：沿用 10808（与安卓 v2rayNG 分支、FlClash 习惯一致），
   还是改一个别的？（与用户电脑上已有的代理端口会不会撞）
2. **TUN 默认走哪个核**：本设计按任务要求走 sing-box；但安卓 v2rayNG
   分支用的是 hev-socks5-tunnel + VpnService 分发——TUN 的实现形态
   （sing-box tun 入站 vs hev 隧道）下一轮定。
3. **测延迟默认 URL**：目前写死 `https://www.google.com/generate_204`；
   用户手机上 Google 不一定通，要不要改成用户服务器或国内可达地址？
4. **测延迟口径**：统一用“经本地入站 HTTP 计时”（三核可比），还是
   sing-box / Mihomo 各用自带的 delay API？UI 上只展示一种。
5. **Reality 走 Mihomo 的风险提示文案**：用户手动指定 Reality 节点到
   Mihomo 时，UI 上提示什么？（互通问题要不要直接禁掉，还是只提示）
6. **用户手动指定核（coreOverride）开不开放**：是只内部用，还是在
   节点详情页给用户一个“强制用某核”的开关？
7. **节点数量上限**：常驻配置每节点占一个本地端口，节点很多时
   （如上百个）端口段够不够用、内存吃不吃得消，要不要设上限或分页加载？
8. **真机验证清单**（下一轮，不用用户现在定，但要他知情）：
   三核同时跑 + HY2 节点切换 + 停止后 `:singbox` 进程退出 +
   Mihomo 配置 `mihomo -f` 校验 + Reality 节点在 Xray 核上握手。

---

## 11. 许可证

涉及的全部上游项目（v2rayN、v2rayNG、mihomo、sing-box、Xray、
libmihomo-android、FlClash/Flint）都是 GPL-3.0；本项目同样以 GPL-3.0
发布，保留原版权声明，随分发提供源码。新客户端叫 LanFlow，
不用原项目的名字。
