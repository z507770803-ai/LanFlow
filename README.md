# LanFlow

> 占位名。仓库名与客户端名等用户拍板（备选：`machflow-proxy`、`lanling-proxy`），定名后全局替换。不要用 FlClash / v2rayN / v2rayNG / Hiddify 这些原项目的名字。

一个自己的代理客户端：**FlClash 风格的代理页面 + 三个内核同时跑，不用手动切换**。

## 界面

照 FlClash 的代理页面：节点卡片网格、按出口分组（全部节点 / 住宅一 / 香港直出 / 首尔 / 美国）、每张卡片显示协议和延迟、GLOBAL / 规则模式切换，深色主题。

## 功能

- 节点管理（添加、编辑、删除、分组）
- 订阅导入
- 测延迟
- 流量统计
- 规则管理
- 日志查看
- TUN / VPN 模式

## 三个内核同时跑

Mihomo、sing-box、Xray 三个核启动时一起起来，各占一个本地端口；节点列表统一，按协议自动分核，不用手动切换核、不用重启核：

| 协议 | 内核 |
|---|---|
| VLESS / VMess / Trojan | Xray |
| Hysteria2 / TUIC / WireGuard | sing-box |
| Clash 策略组 | Mihomo |

点哪个节点就自动走对应的核。Reality 默认走 Xray 核（Reality 就是 Xray 发明的，与服务端互通最稳）。

安卓上同时只能有一个 VpnService 生效：三核可以在进程里同时跑着（各占本地端口），但流量入口只有一个 VPN 服务，由分发器按所选节点的核转发；换节点不重启核、不重启 VPN 服务，只改分发目标。

## 平台

- Windows（底子：v2rayN，.NET WPF）
- Android（底子：v2rayNG，Kotlin；另接 libbox 与 libmihomo-android 两个核）

## 仓库结构

```text
LanFlow/
├── windows/                 # Windows 端：v2rayN 底子（.NET WPF）
├── android/                 # Android 端：v2rayNG 底子（Kotlin）
├── docs/
│   ├── BUILD.md             # 本地构建、CI 出包、版本号、发版步骤
│   ├── REPO-SETUP.md        # 建仓库与首次推送的操作清单
│   └── CI-PROGRESS.md       # CI 与脚手架的进度记录
├── scripts/
│   └── check-no-secrets.sh  # 防泄漏检查：节点配置 / 订阅 / 密钥不进仓库
├── .github/workflows/
│   ├── windows.yml          # Windows 端 CI 构建
│   └── android.yml          # Android 端 CI 构建
├── LICENSE                  # GPL-3.0 全文
└── NOTICE                   # 原项目版权声明与来源
```

## 构建

- Windows：见 [docs/BUILD.md](docs/BUILD.md)，或用 GitHub Actions（`.github/workflows/windows.yml`）出包。
- Android：见 [docs/BUILD.md](docs/BUILD.md)，或用 GitHub Actions（`.github/workflows/android.yml`）出包。
- 本机 Linux 虚拟机编不了 Windows 端，Windows 构建走 GitHub Actions（或用户那台 Windows 电脑）。

## 许可证与来源

本项目以 **GPL-3.0** 发布（见 [LICENSE](LICENSE)）。它是以下开源项目的衍生品，全部 GPL-3.0：

- [v2rayN](https://github.com/2dust/v2rayN)（Windows 端底子）
- [v2rayNG](https://github.com/2dust/v2rayNG)（Android 端底子）
- [Xray-core](https://github.com/XTLS/Xray-core)、[sing-box](https://github.com/SagerNet/sing-box)、[mihomo](https://github.com/MetaCubeX/mihomo)（三个内核）
- [libmihomo-android](https://github.com/oviron/libmihomo-android)（安卓 Mihomo 核的 .aar）
- [libbox](https://github.com/SagerNet/sing-box)（安卓 sing-box 核的 .aar，即 sing-box 的 `experimental/libbox`）

原项目的版权声明保留在 [NOTICE.md](NOTICE.md) 与 About 页。本项目与原项目无关，不使用原项目的名字，也不受原作者背书。

**注意：** 仓库必须公开。GPL-3.0 衍生品随分发提供源码是合规要求的一部分（见 [docs/REPO-SETUP.md](docs/REPO-SETUP.md)）。你自己的节点配置、订阅链接、密钥绝不能提交进仓库，见 `.gitignore` 与 `scripts/check-no-secrets.sh`。
