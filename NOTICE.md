# NOTICE — 版权声明与来源

LanFlow（占位名）是以下开源项目的衍生作品，全部以 **GNU General Public License v3.0**
发布。随本项目分发的源码与二进制必须一并提供本文件与 `LICENSE`（GPL-3.0 全文）。

本项目与下列原项目没有任何隶属或背书关系，不使用原项目的名字
（FlClash / v2rayN / v2rayNG / Hiddify 等）。

## 客户端底子

| 部分 | 原项目 | 作者 / 版权 | 许可证 | 来源 |
|---|---|---|---|---|
| Windows 端底子 | v2rayN | 2dust | GPL-3.0 | https://github.com/2dust/v2rayN |
| Android 端底子 | v2rayNG | 2dust | GPL-3.0 | https://github.com/2dust/v2rayNG |

v2rayN 与 v2rayNG 各自仓库里的 `LICENSE` 文件（GPL-3.0 全文）与版权声明
在 `windows/`、`android/` 目录中原样保留。

## 内核

| 内核 | 原项目 | 版权 | 许可证 | 来源 |
|---|---|---|---|---|
| Xray | Xray-core | XTLS | GPL-3.0 | https://github.com/XTLS/Xray-core |
| sing-box | sing-box | SagerNet | GPL-3.0 | https://github.com/SagerNet/sing-box |
| Mihomo | mihomo（Clash Meta） | MetaCubeX | GPL-3.0 | https://github.com/MetaCubeX/mihomo |

- Windows 端：三个核以预编译 exe 形式放在 `bin/` 目录（`xray.exe`、
  `sing-box.exe`、`mihomo.exe`），随上游 Release 更新替换，不用重新编译客户端。
- Android 端：三个核以预编译 `.aar` 接入——Xray 用 `AndroidLibXrayLite`
  的 `libv2ray.aar`，sing-box 用 `libbox.aar`（sing-box 的
  `experimental/libbox`），Mihomo 用 `libmihomo-android.aar`
  （https://github.com/oviron/libmihomo-android，GPL-3.0）。

## 其他组件

| 组件 | 用途 | 许可证 | 来源 |
|---|---|---|---|
| hev-socks5-tunnel | Android 端 TUN 模式的 tun 实现（`libhevsockstun.so`） | GPL-3.0 | https://github.com/heiher/hev-socks5-tunnel |
| FlClash | 界面风格参考（节点卡片、分组、测延迟、GLOBAL / 规则模式）。只参考界面样式，不是 fork，不含其代码 | GPL-3.0 | https://github.com/chen08209/FlClash |

## 衍生作品的义务（摘要，不是法律意见）

1. 本项目整体以 GPL-3.0 发布；任何再分发（二进制或源码）都必须附带
   GPL-3.0 全文与本 NOTICE。
2. 对原项目代码的修改必须标明修改处与修改日期（GPL-3.0 第 5 条 a 款）。
3. 不得用原项目的名字、商标为本项目背书，也不得暗示本项目是原作者出品。
4. 源码随分发提供：公开发布的每个二进制版本，必须能在公开仓库里找到
   对应 tag 的完整源码（见 `docs/BUILD.md` 的发版步骤）。
