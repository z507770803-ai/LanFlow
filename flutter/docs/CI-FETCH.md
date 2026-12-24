# CI 现取：子模块与二进制文件

仓库里不放子模块内容和二进制文件（另一路 push-files 只推文本文件）。
Windows job 在 `flutter pub get` 之前从上游现取，办法见
`.github/workflows/flutter.yml` 里 Windows job 的三个步骤：
`Fetch submodules`、`Fetch Windows binary files`、`Setup Rust toolchain`。

## 钉死的版本

| 东西 | 提交 | 来源 |
|---|---|---|
| FlClash 上游 | `3bd22c49e67c1ae805a6278d102bd317435ad844`（`3bd22c4`，版本 0.9.7+2026110401） | https://github.com/concord-net/FlClash |
| concord 子模块 | `75f4014f32e149732979cf167485820199263400` | https://github.com/concord-net/concord.git |
| prism_ui 子模块 | `c661c8040033daac613f12e8bedae0f4d061e69f` | https://github.com/chen08209/prism_ui.git |

上游 `.gitmodules` 用的是 SSH 地址，CI 里不能用 SSH，所以 workflow 里
写死 HTTPS 地址，不读 `.gitmodules`。换上游版本时，三个 SHA 与这份
文档要一起改。

## Windows 构建到底需要什么

`flutter build windows` 需要的、仓库里没有的东西只有下面这些：

1. **prism_ui（子模块）**——`flclash-ui/pubspec.yaml` 用 path 引用：
   `prism_ui: path: plugins/prism_ui`。`flutter pub get` 时必须已经在位，
   所以现取步骤放在 pub get 之前。全量 checkout，包很小。
2. **concord（子模块）**——构建时只需要一个文件：
   `concord/assets/ca-certificates.crt`，是 pubspec.yaml 里声明的
   Flutter asset（`lib/providers/http.dart` 引用它做核心的根证书）。
   注意这个文件上游就是 0 字节占位文件，不是缺失。
   所以 workflow 只 checkout `assets/` 目录，不拉整个 concord 仓库。
3. **二进制文件（从上游 FlClash @ 3bd22c4 取）**：
   - `assets/data/GEOIP.metadb`、`assets/data/GEOSITE.dat`——Flutter assets，
     启动时从 asset 里拷出来给核心用（`lib/common/constant.dart` 的
     `MMDB`/`GEOSITE`，`lib/core/controller.dart`）。
   - `assets/fonts/JetBrainsMono-Regular.ttf`、`assets/fonts/Twemoji.Mozilla.ttf`
     ——pubspec.yaml 里声明的字体。
   - `assets/images/` 整个目录——Flutter assets；其中 Windows 平台实际用到的
     是 `icon.ico`、`icon.png`、`avatar/*.jpg`、`services/*.svg` 和
     `tray/windows/*.ico`（pubspec.yaml 里 `tray/windows/` 限定了
     `platforms: [ windows ]`）。
   - `windows/EnableLoopback.exe`——`windows/CMakeLists.txt:83` 在打包时
     `install` 进产物根目录，缺了它 CMake install 失败。
   - `windows/runner/resources/app_icon.ico`——Windows runner 的程序图标资源。
4. **Rust 工具链**——`plugins/native` 在构建时用 flutter_rust_bridge hook
   从源码编译 Rust（`plugins/native/hook/build.dart`），需要 cargo。
   `windows-latest` 默认没有 Rust，所以 workflow 里加了
   `dtolnay/rust-toolchain`，版本按 `plugins/native/rust/rust-toolchain.toml`
   钉死 1.99.0，target 为 `x86_64-pc-windows-msvc`。

## 构建时不需要的东西（不用取）

- **concord 核心二进制、wintun.dll**：桌面端核心是独立进程
  （`lib/core/desktop/launcher.dart` 的 `DirectCoreLauncher`），
  首次启动时客户端从上游 Release 下载，不参与编译。
  `concord/assets/wintun/` 只在 Rust 源码注释里提到，构建不引用。
- **安卓图标、macOS 图标、site 字体、snapshots**：Windows 构建用不上，
  workflow 只取上面列出的路径。
- **三个内核 exe（xray/sing-box/mihomo）**：本来就不随源码编译，首次启动
  时下载（见 workflow 文件头注释），与本次改动无关。

## 二进制一致性核实（2026-12-24）

结论：**本地 931 个改动路径里没有一个二进制文件被改过，
CI 从上游取回的与本地字节一致。**

核实方法（两条独立证据）：

1. `git -C flclash-ui diff HEAD --numstat`：931 个改动路径里，
   二进制文件（numstat 第一列为 `-`）的数量是 **0**。
   其中 869 改、1 删、61 重命名，结论相同：改动全是文本文件
   （改名 LanFlow、包名、文案等）。
2. 逐文件比对 git blob 哈希：本地 86 个二进制类文件
   （85 个按扩展名找出的 + `assets/data/GEOIP.metadb`），
   用 `git hash-object` 算本地哈希，与 GitHub API
   `repos/concord-net/FlClash/git/trees/3bd22c4?recursive=1`
   返回的上游 blob SHA 逐个比对，**86/86 一致，0 不一致，0 缺失**。
   抽查的大文件哈希（本地）：
   `GEOIP.metadb 7722ab3c…`、`GEOSITE.dat f402a9bb…`、
   `EnableLoopback.exe 0ccf6f4b…`、`Twemoji.Mozilla.ttf 61db6397…`。

两个容易误判的点：

- `.claude/skills/*` 在 git 的二进制检测里显示为 binary，
  实际是软链（mode 120000，指向 `../../.agents/skills/*`），
  不在改动列表里，不用取。
- `android/gradle/wrapper/gradle-wrapper.jar`：磁盘上有，但上游
  tree 里没有（上游 `android/.gitignore` 也忽略它），且只是安卓构建
  用的东西，Windows job 不需要。它是安卓 job 的待确认项，见下节。

## 已知缺口（Windows job 之外）

- **安卓 job 还没补同款现取步骤**：它的 checkout 已去掉
  `submodules: recursive`（SSH 在 CI 里拉不到，不去比留着强），
  但 prism_ui、二进制 assets、Rust 工具链、gradle-wrapper.jar
  都还没补。按现状，安卓 job 会在 `flutter pub get` 那步失败。
  补的时候照 Windows job 的三个步骤抄，gradle-wrapper.jar
  需另外确认来源（上游 tree 里没有，Flutter 工具链是否自带待核实）。
- **`git fetch --depth 1 origin <SHA>` 在 GitHub 上失败**
  （`couldn't find remote ref`）。workflow 里用的是
  `git clone --filter=blob:none --no-checkout --depth 1` +
  不带 `--depth` 的 `git fetch origin <SHA>`，这条路已实测通过，
  不要改成带 `--depth` 的 fetch。
