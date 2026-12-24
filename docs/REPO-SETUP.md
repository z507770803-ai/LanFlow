# REPO-SETUP.md — 建仓库与首次推送的操作清单

> 仓库还没建。不要跳过第 1 步直接建：仓库名等用户拍板。
> 本清单只写步骤，不执行；执行时按顺序走，每步做完打勾。

## 第 0 步：先确认三件事（都没确认就不要建）

- [x] 仓库名已定（当前占位名 `LanFlow`；备选 `machflow-proxy` /
      `lanling-proxy`）。定名后全局替换占位名：
      `README.md`、`NOTICE.md`、两个 workflow 里的 artifact 名、
      `docs/` 里的文字。替换完跑 `scripts/check-no-secrets.sh` 确认没漏。
      （2026-12-24：用户拍板仓库名暂定 `LanFlow`，脚手架先按此名推送；
      正式定名前仍是占位名，最终定名后按本条全局替换。）
- [x] Windows 端克隆继续处理的确认已拿到（用户 2026-12-24 拍板两边
      都可以改源码；`hidden_files/DECISIONS.md` 的待确认项随之关闭）。
- [x] 定了子模块方案（第 4 步二选一，见下文第 3b 步：已定方案 A）。

## 第 1 步：创建仓库

账号：`z507770803-ai`（已接通，machine-workbench 就在这个账号下）。

### 首选：GitHub 连接器 `create_repository`

用连接器的 `call-tool --name create_repository`，参数：

| 参数 | 填什么 | 说明 |
|---|---|---|
| `name` | 定好的仓库名（例如 `LanFlow`） | 必填 |
| `private` | `false` | **必须显式传 false**。该工具的 `private` 默认是 `true`，不传就建成私有仓库，违反下面的公开要求 |
| `autoInit` | `false` | 不要让 GitHub 自动生成 README，否则首次推送会冲突（脚手架里已有 README） |
| `description` | 例如 `LanFlow — FlClash 风格代理客户端，三核（Mihomo / sing-box / Xray）同时跑，Windows + Android` | 可选 |

建完后记下仓库地址：`https://github.com/z507770803-ai/<仓库名>`。

### 备选：`gh` 命令行（连接器不可用时）

```bash
gh repo create <仓库名> --public --clone --description "LanFlow — FlClash 风格代理客户端，三核同时跑，Windows + Android"
```

### 为什么必须是公开仓库

本项目是 v2rayN / v2rayNG 的 GPL-3.0 衍生品。GPL-3.0 要求随分发
提供源码：公开发布二进制，就必须让任何人都能拿到对应版本的完整
源码。公开仓库是最直接的合规方式。私有仓库 + 对外发安装包 / APK，
就是违规分发。

### 默认分支

GitHub 新仓库默认分支就是 `main`（网页端与 `gh` 创建都是）。
两个 workflow 的触发分支写的就是 `main`，不要改成 `master`。
如果账号设置里默认分支被改过，建完后在仓库 Settings → Branches
里确认默认分支是 `main`。

## 第 2 步：给 Muse GitHub App 授权新仓库

连接器能读 machine-workbench，不代表能读新仓库：GitHub App 是按仓库
授权的。新仓库建好后：

1. 跑连接器的 `install-url` 拿到安装链接；
2. 账号所有者在链接里勾选新仓库，保存；
3. 用连接器读一次新仓库（例如 `get_file_contents` 读 README）验证
   授权生效，再往下走。

## 第 3 步：推送前清理（在本地 `project/` 里做）

### 3a. 删嵌套的 `.git` 目录（推源码时做，推脚手架时不动）

`project/windows/` 与 `project/android/` 现在是各自带 `.git` 的
完整克隆。直接推会变成嵌套仓库，推不上去。推源码前必须处理：

```bash
cd ~/workspace/goals/flclash/project
rm -rf windows/.git android/.git
```

删之前确认里面没有未提交的本地改动（用 `git -C windows status` 与
`git -C android status` 各看一眼）。

**注意：** 脚手架是先走连接器 `push-files` 推的（见第 4 步），不经过
本地 git，所以推脚手架时不要动这两个嵌套 `.git`——两路代理当时还
在里面改源码，删了会断掉它们的工作。删嵌套 `.git`、建根仓库、
注册子模块这三件事，全部推迟到推源码那一步（两路都报 ready-for-push
之后），按第 3b 步做。

### 3b. 子模块二选一——已定：方案 A（重注册为 git 子模块）

`windows/` 与 `android/` 里原来有三个 git 子模块：

| 子模块 | 位置 | 推送前记录的原 gitlink（2026-12-24 核实） |
|---|---|---|
| `GlobalHotKeys` | `windows/v2rayN/GlobalHotKeys` | `e507a76804b3500f84c14aae89447b3f9ea2a8ea`（无 tag） |
| `AndroidLibXrayLite` | `android/AndroidLibXrayLite` | `00e805b705cbdb1bd935450e62bdf56558241e3c`（= tag `v26.12.22`，也是上游 main 尖端） |
| `hev-socks5-tunnel` | `android/hev-socks5-tunnel` | `74a76b9eca60f34b72f333f8664d353a0c9adf20`（= tag `2.21.0`） |

**决定（2026-12-24，仓库/CI 负责人定）：选方案 A，在新仓库根重新
注册子模块。** 理由：

- 三个子模块目录当前都是空的（`--depth 1` 克隆没初始化子模块），
  扁平化 vendor 也得先拉一遍内容，并不省事；
- `android.yml` 的 libv2ray.aar 下载步骤强依赖
  `AndroidLibXrayLite` 正好落在 tag 上（不在 tag 上直接报错），
  子模块能把这个 tag 钉死，扁平化要自己记对应关系，容易脱节；
- 上游 v2rayNG 自带的 `android/AGENTS.md` 明确要求干净检出先
  `git submodule update --init --recursive`，两个 workflow 也都写了
  `submodules: recursive`；
- 跟上游更新时子模块只要改 gitlink 就行，扁平化要手动同步整目录。

**实施步骤（推源码时做，不要提前做）：**

```bash
cd ~/workspace/goals/flclash/project
# 1. 先确认两个嵌套仓库干净（无未提交改动），再删嵌套 .git
git -C windows status --short   # 应为空
git -C android status --short   # 除 android/PROGRESS.md 未跟踪外应为空
rm -rf windows/.git android/.git windows/.gitmodules android/.gitmodules
# 2. 建根仓库（仓库已在 GitHub 上建好且脚手架已推，先 clone 再放源码，
#    不要 git init 一个无关历史——见第 4 步）
# 3. 删掉三个空的子模块目录（内容是空的，删了重建）
rmdir windows/v2rayN/GlobalHotKeys android/AndroidLibXrayLite android/hev-socks5-tunnel
# 4. 重新注册子模块，并钉回推送前记录的原 gitlink（不要钉到最新提交）
git submodule add https://github.com/2dust/GlobalHotKeys windows/v2rayN/GlobalHotKeys
git submodule add https://github.com/2dust/AndroidLibXrayLite android/AndroidLibXrayLite
git submodule add https://github.com/heiher/hev-socks5-tunnel android/hev-socks5-tunnel
git -C windows/v2rayN/GlobalHotKeys checkout e507a76804b3500f84c14aae89447b3f9ea2a8ea
git -C android/AndroidLibXrayLite checkout 00e805b705cbdb1bd935450e62bdf56558241e3c
git -C android/hev-socks5-tunnel checkout 74a76b9eca60f34b72f333f8664d353a0c9adf20
# 5. 核对：git submodule status 三行 SHA 必须与上表一致；
#    AndroidLibXrayLite 必须在 tag v26.12.22 上
#    （git -C android/AndroidLibXrayLite describe --tags --exact-match），
#    否则 android.yml 的 libv2ray.aar 下载步骤会在 CI 里报错。
# 6. git add .gitmodules windows/v2rayN/GlobalHotKeys \
#      android/AndroidLibXrayLite android/hev-socks5-tunnel
#    提交并推送（见第 4 步）。
```

方案 B（扁平化 vendor）已否决，不再考虑；以后有人想改方案，
先改本文档并说明理由，不要直接动手。

### 3c. 最后检查

```bash
cd ~/workspace/goals/flclash/project
bash scripts/check-no-secrets.sh
# 必须输出 check-no-secrets: OK，否则先把报出的文件移走。
# 再人工扫一眼 git status，确认没有用户的节点配置、订阅、密钥文件。
```

## 第 4 步：首次推送（分两段：脚手架先行，源码后推）

**第一段——脚手架：** 只推脚手架文件，不推
`windows/` 与 `android/` 的源码（两路当时还在本地改）。走 GitHub
连接器的 `push-files`（账号 `z507770803-ai`），一次推完：

- `README.md`、`LICENSE`、`NOTICE.md`、`.gitignore`
- `scripts/check-no-secrets.sh`
- `.github/workflows/windows.yml`、`.github/workflows/android.yml`
- `docs/BUILD.md`、`docs/REPO-SETUP.md`、`docs/CI-PROGRESS.md`

分支 `main`，提交信息：`chore: initial scaffold (LanFlow)`。
推完核实：仓库里能看到这些文件；两个 workflow 因 workflow 文件
本身在 push 路径里而触发——此时源码还没推，构建步骤必然失败，
这是预期的，等源码推上去才会跑绿，不要为此改 workflow 绕过去。

**第二段——源码（等两路报 ready-for-push 后再推）：** 两路各自在
`PROGRESS.md` 里确认可推后，按第 3a / 3b 步处理嵌套 `.git` 与子
模块，再推源码。不要推没完成的东西。源码推送时本地已有 GitHub 上
的脚手架提交，不要 `git init` 一个无关历史：先 `git clone` 仓库，
再把源码复制进去（或在 `project/` 里 `git init` 后
`git remote add origin` + `git fetch` + `git reset --soft origin/main`
接上已有历史），然后 `add` / `commit` / `push`。

旧方法（仓库还没建时用的 `git init -b main` 整库一次性推送）已作废，
仓库已建好且脚手架先行，不要再走那条路。

## 第 5 步：推送后验证

1. 打开仓库 Actions 页，确认 `Windows build` 与 `Android build`
   两个 workflow 都触发了。
2. 等两个都跑绿，下载 Artifacts：`LanFlow-windows-x64.zip` 与
   Play Store 风味 debug APK。
3. Windows zip 在 Windows 电脑上解压能启动；APK 在手机上能安装启动。
   有一步失败就按 `docs/CI-PROGRESS.md` 里的风险清单排查，
   不要直接改 workflow 绕过去。
4. 确认仓库是 Public：仓库主页应显示 `Public`，未登录也能打开。

## 第 6 步（可选，第一次正式发版前）：配发布签名 Secrets

现在不配也能跑（两个 workflow 产的都是未签名开发包）。
正式发版才需要，在仓库 Settings → Secrets and variables → Actions 里加：

| Secret | 内容 |
|---|---|
| `APP_KEYSTORE_BASE64` | Android 签名 keystore 的 base64（`base64 -w0 keystore.jks`） |
| `APP_KEYSTORE_PASSWORD` | keystore 密码 |
| `APP_KEYSTORE_ALIAS` | key 别名 |
| `APP_KEY_PASSWORD` | key 密码 |

配好后按 `docs/BUILD.md` 第四节把 android.yml 改跑
`assemblePlaystoreRelease`。密钥文件本身绝不能提交进仓库。
