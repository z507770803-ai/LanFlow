# CI-PROGRESS.md — CI 打包与仓库脚手架进度

更新：2026-12-24（脚手架第一版完成）

## 已搭好的文件

| 文件 | 内容 |
|---|---|
| `README.md` | 项目介绍、占位名 LanFlow、功能列表、三核分核表、仓库结构、构建入口、许可证说明 |
| `LICENSE` | GPL-3.0 全文（与系统 `/usr/share/common-licenses/GPL-3` 逐字节一致，已 `cmp` 验证） |
| `NOTICE.md` | 原项目版权声明与来源：v2rayN、v2rayNG、Xray、sing-box、mihomo、libmihomo-android、libbox、hev-socks5-tunnel、FlClash（界面参考） |
| `.gitignore` | 构建产物、本地配置、签名密钥、用户节点配置/订阅/密钥全部排除；头部写了检查规则 |
| `scripts/check-no-secrets.sh` | 防泄漏检查：禁入文件名、私钥块、文档里的订阅链接；CI 里两个 workflow 都会跑 |
| `.github/workflows/windows.yml` | `windows-latest` + .NET SDK 10.0.x，发布 WPF win-x64 自包含包 + AmazTool，打 zip 上传 artifact |
| `.github/workflows/android.yml` | `ubuntu-latest` + Temurin JDK 17 + SDK（cmdline-tools 14742923，android-37.1 / build-tools 37.0.0）+ NDK 30.0.16248370，编 hev 库、下载 libv2ray.aar、构建 Play Store 风味 debug APK 上传 artifact |
| `docs/BUILD.md` | 本地构建方法、CI 出包方法、版本号规则、发布 Release 的步骤 |
| `docs/REPO-SETUP.md` | 建仓库与首次推送的操作清单（连接器 `create_repository` 参数、公开要求、默认分支、子模块方案、推送后验证） |
| `docs/CI-PROGRESS.md` | 本文件 |

没有动客户端功能代码，没有碰 `windows/` 与 `android/` 里的底子代码。
没有创建 GitHub 仓库，没有花钱，没有订阅任何付费服务。
没有把用户的节点配置、订阅链接、密钥写进任何文件。

## 已做的验证（2026-12-24）

- 两个 workflow 的 YAML 用 `python3 -c yaml.safe_load` 解析通过，
  name 与 jobs 结构正常（`on:` 按 YAML 1.1 解析成布尔键是正常现象，
  GitHub Actions 能正确识别）。
- `scripts/check-no-secrets.sh` 通过 `bash -n` 语法检查；实跑一遍
  输出 `check-no-secrets: OK`（当时 `project/` 还不是 git 仓库，
  走 `find` 分支扫了全部文件，包括 `windows/` 与 `android/`）。
- `LICENSE` 与系统 GPL-3.0 文本 `cmp` 逐字节一致。
- 上游版本已逐项核实（2026-12-24 从 GitHub 读的）：
  - v2rayN：`Directory.Build.props` 定 `net10.0`，WPF 工程
    `net10.0-windows10.0.19041.0`；上游 build.yml 用
    `setup-dotnet 10.0.x`，发布命令与本 workflow 一致；
    WPF 工程路径 `v2rayN.Windows/v2rayN.Windows.csproj`、
    `AmazTool/AmazTool.csproj` 已在本地目录核对存在。
  - v2rayNG：Gradle wrapper 9.9.4；上游 build.yml 用 NDK
    30.0.16248370、cmdline-tools 14742923、platforms android-37.1、
    build-tools 37.0.0；`app/build.gradle.kts` 为 compileSdk 37 /
    minSdk 24 / targetSdk 37 / Java 17；Play Store 风味存在
    （`assemblePlaystoreDebug`，与 `android/AGENTS.md` 的默认
    变体一致）。
  - GitHub 连接器确认有 `create_repository` 工具；其 `private`
    参数默认 `true`，清单里已要求显式传 `false`。

## 核实中发现的两处与任务描述不符（已按实情写进文件）

1. **`.NET SDK 版本不能从 global.json 取。** 任务说“看仓库
   global.json”，但上游 v2rayN 仓库根的 `global.json` 只有
   `test.runner` 配置，里面没有 `sdk` 版本。windows.yml 里改用
   `setup-dotnet 10.0.x`（与 `Directory.Build.props` 的 `net10.0`
   对应），并在注释与 BUILD.md 里写明了这个取法；如果上游以后
   在 global.json 里加了 `sdk` 段，再改成从它取。
2. **JDK 版本：任务指定 17，上游用 21。** 上游 v2rayNG 的 build.yml
   用 Temurin 21，android.yml 按任务要求写了 17（Gradle 9.9.4
   要求 JDK 17+，Java 源码目标也是 17，理论上够）。如果 CI 上
   构建报 JDK 版本不够，第一步就是把 android.yml 的 `java-version`
   改成 `21`。

## 还没做完 / 需要等仓库建好后在 CI 上实测

- [x] 用户定仓库名与客户端名（占位名 LanFlow；备选 machflow-proxy /
      lanling-proxy），然后全局替换占位名。2026-12-24：用户拍板仓库名
      暂定 LanFlow，脚手架先按此名推送；旧占位名已从全部备选名单里
      删掉，全树同名残留只剩 `android/PROGRESS.md`（安卓端工作文档，
      改名实施时由安卓端同步改，不在脚手架推送范围里）。
- [ ] 用户确认 Windows 端克隆继续处理（`hidden_files/DECISIONS.md`
      的待确认项）。**在拿到确认之前，我没有打开、构建 windows/
      里的代码，也没有对它跑任何 git / 包管理命令**；windows.yml
      里的工程路径只通过目录清单核对，没有实测编译。
- [ ] 按 `docs/REPO-SETUP.md` 建仓库、处理嵌套 `.git` 与子模块、
      首次推送。注意 `project/windows/` 与 `project/android/` 现在
      各带一个 `.git` 目录，推送前必须按清单第 3 步处理，否则推不上去。
- [ ] 仓库建好后看两个 workflow 首次运行：重点验证
      windows.yml 的 `dotnet publish`、android.yml 的 hev 编译、
      libv2ray.aar 下载（依赖 `AndroidLibXrayLite` 子模块正好落在
      一个 tag 上，不在 tag 上会直接报错）、`assemblePlaystoreDebug`。
- [ ] 本机 Linux 虚拟机没有 .NET SDK、Android SDK/NDK、JDK，
      两个构建在本地都验证不了，只能等 CI 实测。不要在这台虚拟机上
      装全套工具链去硬编 Windows 端——Windows 构建本来就走 CI。
- [ ] 正式发版的 Android 签名 Secrets（`APP_KEYSTORE_*`）还没配，
      现在 workflow 只出 debug APK；发版前按 `docs/BUILD.md`
      第四节配好并改跑 `assemblePlaystoreRelease`。

## 风险清单

| 风险 | 说明 | 缓解 |
|---|---|---|
| Windows 构建首次跑不通 | 没在 CI 上实测过；上游近期把 WPF 工程从 `v2rayN/v2rayN.csproj` 拆成 `v2rayN.Windows/v2rayN.Windows.csproj`，路径已按当前上游核对，但上游仍在变 | 首次跑绿前不要发版；失败先看 Actions 日志对路径 |
| JDK 17 不够 | 见上文第 2 条 | 改成 21（上游用的版本） |
| libv2ray.aar 下不到 | 子模块 `AndroidLibXrayLite` 不在 tag 上时下载步骤报错 | 推送前确认子模块在 tag 上；或按上游 `fdroid-source-build.yml` 改走源码编译 |
| 子模块方案未定 | 嵌套 `.git` 删掉后，三个子模块要么重注册、要么扁平化，二选一还没定 | 按 `docs/REPO-SETUP.md` 第 3b 步，推送前定 |
| 名字冲突 | 并行任务先写的根 README / `.gitignore` 用的是 `LanFlow`，不在 GOAL.md 的占位名与备选名单里；我已按 GOAL.md 统一成 `LanFlow` | 等用户定名后全局替换时再核对一次 |
| 密钥误提交 | `.gitignore` 与检查脚本只能防已知模式 | 每次提交前跑 `scripts/check-no-secrets.sh`；一旦进过历史就作废重换并清历史 |

## 版本依据快照（2026-12-24 核实）

- v2rayN：TargetFramework `net10.0`，WPF `net10.0-windows10.0.19041.0`，
  SDK `10.0.x`，上游版本 8.0.3 一线。
- v2rayNG：Gradle 9.9.4，compileSdk 37，minSdk 24，targetSdk 37，
  Java 17，NDK 30.0.16248370，cmdline-tools 14742923，
  platforms android-37.1，build-tools 37.0.0。
- 以上版本上游随时会变；改版本只改 workflow 与对应工程文件，
  不要只改本文档。

---

## 首次推送准备（2026-12-24，仓库/CI 负责人）

### 子模块决定：方案 A（重注册为 git 子模块）

- 三个子模块目录当前都是空的（`--depth 1` 克隆没初始化子模块），
  扁平化 vendor 也得先拉一遍内容，并不省事。
- `android.yml` 的 libv2ray.aar 下载步骤强依赖 `AndroidLibXrayLite`
  正好落在 tag 上（不在 tag 上直接报错），子模块能把 tag 钉死。
- 上游 v2rayNG 自带的 `android/AGENTS.md` 要求干净检出先
  `git submodule update --init --recursive`；两个 workflow 也都写了
  `submodules: recursive`。
- 推送前记录的原 gitlink（2026-12-24 核实）：
  - `GlobalHotKeys` → `windows/v2rayN/GlobalHotKeys`，
    `e507a76804b3500f84c14aae89447b3f9ea2a8ea`（无 tag）
  - `AndroidLibXrayLite` → `android/AndroidLibXrayLite`，
    `00e805b705cbdb1bd935450e62bdf56558241e3c`（= tag `v26.12.22`，
    也是上游 main 尖端；CI 的 `git describe --tags --exact-match`
    能通过）
  - `hev-socks5-tunnel` → `android/hev-socks5-tunnel`，
    `74a76b9eca60f34b72f333f8664d353a0c9adf20`（= tag `2.21.0`）
- **实施推迟到推源码时**，不在脚手架推送时做：脚手架走连接器
  `push-files`（不经过本地 git），而删嵌套 `.git` 会断掉两路代理
  当时正在里面做的改动。具体步骤已写进 `docs/REPO-SETUP.md` 第 3b 步
  （删嵌套 `.git` → 删空目录 → `git submodule add` 三条 →
  逐个 checkout 上表 SHA → 核对 tag → 提交）。方案 B（扁平化）已否决。

### 推送包清单（脚手架第一段，只推这些）

| 文件 | 核对 |
|---|---|
| `README.md` | 在，名字 LanFlow；旧占位名已从备选名单删掉 |
| `LICENSE` | 在，与系统 `/usr/share/common-licenses/GPL-3` 用 `cmp` 逐字节一致 |
| `NOTICE.md` | 在，版权声明与来源齐全 |
| `.gitignore` | 在，构建产物/签名密钥/用户节点配置与订阅全排除 |
| `scripts/check-no-secrets.sh` | 在，实跑通过（见下） |
| `.github/workflows/windows.yml` | 在，名字 LanFlow；路径 bug 已修（见 workflow 校验） |
| `.github/workflows/android.yml` | 在，名字 LanFlow |
| `docs/BUILD.md` | 在，Windows 发布路径同步修掉 |
| `docs/REPO-SETUP.md` | 在，子模块方案 A + 分段推送步骤已写入 |
| `docs/CI-PROGRESS.md` | 本文件 |

不推：`windows/` 与 `android/` 全部内容（两路源码还在本地改，
等它们各自报 ready-for-push 后再推第二段）。

### secrets 检查结果（2026-12-24 实跑）

- `bash scripts/check-no-secrets.sh` → `check-no-secrets: OK`。
- 全树补查：禁入文件名只命中上游自带的
  `windows/v2rayN/v2rayN.WebAPI/.env.example`（模板文件，
  `V2RAYN_WEB_API_KEY=<redacted>`，无真实密钥；且 `.gitignore` 的
  `.env.*` 已覆盖它）；无 `.jks` / `.keystore` / `.pem` / `.key` /
  `.p12` / `.pfx` / `.env` / `key.properties` / `local.properties` /
  `guiNConfig.json` / `servers.json` / `nodes.json`；
  无 `subscriptions/` / `profiles/` / `user-config/` / `secrets/` /
  `guiConfigs/` 目录；无 `ghp_` / `github_pat_` / `sk-` 类 token。
- 代理订阅链接：只在 `windows/v2rayN/ServiceLib.Tests/` 的上游单测
  里出现（`example.invalid` / `qv2ray.net` / `localhost` 测试固件，
  不是用户订阅）；检查脚本本来就只扫根目录文档、不扫源码目录。
  根目录文档、workflow、docs 里 0 条订阅链接。
- `android/V2rayNG/app/libs/` 里的两个 `.aar`（libbox 118MB、
  libmihomo-android 46MB，安卓端刚下载的）已被 `.gitignore` 排除，
  不会进仓库；`android/libs/` 尚不存在（hev 库要 CI 现编）。

### workflow 校验结果（2026-12-24）

- 两个 workflow `python3 -c yaml.safe_load` 解析通过。
- **修了一个真 bug：`windows.yml` 的工程路径是错的。** 它写
  `working-directory: windows` 却用 `./v2rayN.Windows/v2rayN.Windows.csproj`
  与 `./AmazTool/AmazTool.csproj`，而实际路径是
  `windows/v2rayN/v2rayN.Windows/v2rayN.Windows.csproj` 与
  `windows/v2rayN/AmazTool/AmazTool.csproj`（上游 build.yml 的
  `working-directory` 是 `./v2rayN`，所以上游写法是对的，抄到
  `windows/` 下就错了一层）。已改成
  `./v2rayN/v2rayN.Windows/v2rayN.Windows.csproj` 与
  `./v2rayN/AmazTool/AmazTool.csproj`；`docs/BUILD.md` 里同样的
  两处路径同步修掉。此前 CI-PROGRESS.md 里“路径已在本地目录核对
  存在”的说法是错的——核对的是仓库根相对路径，没按 workflow 的
  `working-directory` 换算，特此纠正。
- `android.yml` 路径核对无误：`android/compile-hevtun.sh` 存在，
  输出到 `android/libs/` 再 `cp -r` 进 `android/V2rayNG/app/`；
  `android/V2rayNG/gradlew` 存在；`assemblePlaystoreDebug` 与
  Play Store 风味一致；`AndroidLibXrayLite` 钉在 tag `v26.12.22`，
  libv2ray.aar 下载步骤能通过。
- 工具链：.NET SDK `10.0.x`，与 `windows/v2rayN/Directory.Build.props`
  的 `net10.0` 一致；`global.json` 里确实没有 `sdk` 段，仍以
  `10.0.x` 为准。JDK 保持 **17**（任务指定）：Gradle 9.9.4 要求
  JDK 17+ 才能运行，AGP 9.5.3 要求 JDK 17，Java 源码目标也是 17，
  17 够用；上游 v2rayNG 的 build.yml 用 21 只是上游选择，不是
  17 不够的证据。构建若报 JDK 版本不够，第一步仍是改成 21
  （workflow 注释与本文档风险清单里已有该 fallback）。
- 两个 workflow 的 push 路径都包含各自 workflow 文件本身，所以推
  脚手架就会触发首次运行；此时源码还没推，构建步骤必然失败，
  这是预期的，不要为此改 workflow。

### App 权限状态（2026-12-24，两次核实一致）

- 连接器 `github status`：`connected`，账号 `z507770803-ai`。
- 对 `z507770803-ai/LanFlow` 读 `README.md`（`get_file_contents`）：
  `409 Git Repository is empty`——仓库存在、App 已有权限、只是
  还没推过代码。父代理先核实过一次，本任务又独立读了一次，
  结果一致。结论：不用再等用户加权限，直接推。
- 注意：仓库当前是**私有**。REPO-SETUP.md 第 1 步写的是建公开仓库，
  但仓库实际建成了私有（用户/父代理建的）。GPL-3.0 衍生品对外发
  二进制必须公开源码：发版前必须把仓库改成 Public，否则违规分发。
  改公开的操作在 REPO-SETUP.md 第 5 步的验证清单里，推源码前提醒
  用户确认一次。

### 脚手架推送后第一步该做什么

1. 在仓库页确认 10 个脚手架文件都在 `main` 分支上；看 Actions 页，
   确认 `Windows build` 与 `Android build` 都触发了（首次运行构建
   步骤会失败，等源码，属预期）。
2. 把仓库改成 Public（发版合规要求，见上节），或至少在推源码前
   让用户确认公开。
3. 等 Windows、Android 两路各自在 `PROGRESS.md` 里报 ready-for-push，
   再按 `docs/REPO-SETUP.md` 第 3a / 3b 步（删嵌套 `.git`、注册
   子模块并钉回上表 SHA）推源码第二段。推源码时不要 `git init`
   无关历史，先 clone 已有脚手架提交再接上。
4. 源码推上去后看两个 workflow 首次跑绿，下载产物冒烟验证。

---

## 脚手架推送结果（2026-12-24 01:19–01:23 UTC，连接器 push）

### 已推上仓库：8 / 10 个文件（逐个核实过）

仓库 `z507770803-ai/LanFlow` 的 `main` 分支，根目录实测有
`.gitignore`、`LICENSE`、`NOTICE.md`、`README.md`、`docs/`、
`scripts/`；`docs/`、`scripts/` 下的文件都在。提交记录：

| 提交 | 内容 | 时间（UTC） |
|---|---|---|
| `0c99f934` | `Initial commit`（一个空 `README.md`，见下） | 01:18:46 |
| `847d72ae` | `README.md`（3917 字节） | 01:19:58 |
| `b56efb63` | `LICENSE`（35149 字节） | 01:22:07 |
| `c41f16a8` | `NOTICE.md`（2609 字节） | 01:22:12 |
| `59205655` | `.gitignore`（2135 字节） | 01:22:17 |
| `79258470` | `scripts/check-no-secrets.sh` | 01:22:22 |
| `bfdae65e` | `docs/BUILD.md` | 01:22:35 |
| `04de43c4` | `docs/REPO-SETUP.md` | 01:22:48 |
| `9f2cd34c` | `docs/CI-PROGRESS.md`（本文件，推送前版本） | 01:22:54 |

注意：`0c99f934` 那个空 `README.md` 的 `Initial commit` 不是我推的，
是我 01:16 读到 409 空仓库之后、01:19 推之前出现的，作者是
`z507770803-ai`（用户自己的账号），应是父代理或用户为初始化仓库建的。
我的 `README.md` 更新是带 SHA 覆盖它的（`847d72ae`），内容是脚手架版。

### 没推上去：两个 workflow 文件（`.github/workflows/`）

- `windows.yml`、`android.yml` 都没进仓库，仓库里现在没有
  `.github/` 目录。
- 试过两条路，都返回 `403 Resource not accessible by integration`：
  1. 连接器 `push-files`（10 个文件一起）：`POST /git/trees` 403；
     只推两个 workflow 文件再试一次，同样在 `POST /git/trees` 403。
     结论：这个 App 在这个仓库上调不通 Git Data API。
  2. 连接器 `create_or_update_file`（逐个文件）：8 个普通文件全通，
     唯独 `.github/workflows/*.yml` 两个在 `PUT /contents` 上 403。
     这是 GitHub 对 workflow 文件的保护：通过 API 改 workflow 文件
     要求 App 有 Actions（workflows）写权限，这个 App 目前没有。
- **后果：Actions 没有触发。** 仓库里没有 workflow 文件，两个
  workflow 不可能跑；“推完核实 Actions 已触发”这一步做不了，
  不是触发失败，是根本没东西可触发。

### 接下来要做的事（需要用户或父代理出手，我这边推不动）

1. **二选一，把两个 workflow 文件推上去：**
   - 办法 A：给 GitHub App 加 Actions（workflows）写权限（改安装
     授权），然后由我重推 `windows.yml`、`android.yml`；
   - 办法 B：用户或父代理用自己的凭证直接推（网页端上传，或
     本地 `git clone` 后放进 `.github/workflows/` 再 `git push`——
     用户自己的账号推 workflow 文件不受 App 的权限限制）。
   两个文件内容在本地 `project/.github/workflows/`，已校验过
   （YAML 通过、路径已修正，见上文 workflow 校验）。
2. workflow 文件到位后，再到仓库 Actions 页确认 `Windows build`
   与 `Android build` 都触发了；首次运行构建步骤会失败（源码还没推，
   属预期），等源码第二段推上去才会跑绿。
3. 仓库当前是**私有**，发版前必须改成 Public（GPL 合规），推源码前
   提醒用户确认一次。
4. 源码第二段仍按原计划：等 Windows、Android 两路各自在
   `PROGRESS.md` 里报 ready-for-push，再按 `docs/REPO-SETUP.md`
   第 3a / 3b 步推。源码推送优先走本地 `git push`（用户凭证），
   不要走连接器 `push-files`——它在这个 App 上调不通 Git Data API，
   且逐个文件推源码（几百上千个文件）不现实。
