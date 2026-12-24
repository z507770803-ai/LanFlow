# BUILD.md — 构建方法

> 版本号的唯一来源：Windows 看 `windows/v2rayN/Directory.Build.props`
> 的 `<Version>` 与 `.github/workflows/windows.yml`；Android 看
> `android/V2rayNG/app/build.gradle.kts` 与
> `.github/workflows/android.yml` 的 `env` 块。本文件不重复抄版本号，
> 改版本只改那几处（Android 端的 AGENTS.md 也要求版本以 workflow
> 与 `gradle/libs.versions.toml` 为准）。

## 一、本地构建

### Windows 端（必须在 Windows 电脑上做）

本机 Linux 虚拟机编不了 Windows 端。去用户那台 Windows 电脑，
或走 GitHub Actions（见第二节）。

```powershell
# 1. 装 .NET SDK：版本见 .github/workflows/windows.yml（当前 .NET 10）
#    上游 global.json 里没有 sdk 版本，不要从它读。
# 2. 拉子模块（GlobalHotKeys）
git submodule update --init --recursive

# 3. 发布 WPF 版（win-x64，自包含）
cd windows
dotnet publish ./v2rayN/v2rayN.Windows/v2rayN.Windows.csproj `
  -c Release -r win-x64 `
  -p:SelfContained=true -p:EnableWindowsTargeting=true `
  -o ../out/win-x64

# 4. 发布 AmazTool（升级助手，一起打进包）
dotnet publish ./v2rayN/AmazTool/AmazTool.csproj `
  -c Release -r win-x64 `
  -p:SelfContained=true -p:PublishTrimmed=true `
  -o ../out/win-x64
```

三个内核 exe（`xray.exe`、`sing-box.exe`、`mihomo.exe`）不随源码编译：
客户端首次启动时从各核上游 Release 下载进 `bin/`，或从已装好的
v2rayN 的 `bin/` 目录复制。更新内核不用重新编译客户端，替换 `bin/`
里的 exe 即可。

### Android 端（Linux / macOS / Windows 都可以）

```bash
# 1. 装 JDK、Android SDK、NDK：版本见 .github/workflows/android.yml 的 env 块
#    （JDK 17，SDK cmdline-tools + platforms android-37.1 + build-tools 37.0.0，
#    NDK 30.0.16248370）；Gradle 用仓库自带的 wrapper，不要另外装。
# 2. 拉子模块
git submodule update --init --recursive

# 3. 编 hev-socks5-tunnel（TUN 模式要用的原生库，现编现用）
bash android/compile-hevtun.sh
cp -r android/libs android/V2rayNG/app/

# 4. 取 libv2ray.aar（Xray 核）
#    版本必须与 android/AndroidLibXrayLite 子模块所指的 tag 完全一致；
#    从 2dust/AndroidLibXrayLite 的 Release 下载对应 tag 的 libv2ray.aar，
#    放到 android/V2rayNG/app/libs/。子模块不在 tag 上时不要硬编，
#    先给子模块打 tag 发版。
#    （以后接 libbox.aar 与 libmihomo-android.aar 时，同样放到
#    android/V2rayNG/app/libs/，不要提交进仓库——.gitignore 已排除。）

# 5. 构建 Play Store 风味的 debug APK（不要签名密钥）
cd android/V2rayNG
echo "sdk.dir=$ANDROID_HOME" > local.properties
./gradlew assemblePlaystoreDebug -PNDK_VERSION="$NDK_VERSION"
# 产物：android/V2rayNG/app/build/outputs/apk/playstore/debug/*.apk
```

## 二、CI 出包（GitHub Actions）

两个 workflow 都在 `.github/workflows/`，推到 `main` 分支且改了对应
目录时自动跑，也可以手动 `workflow_dispatch` 触发：

| workflow | runner | 产物 |
|---|---|---|
| `windows.yml` | `windows-latest` | `LanFlow-windows-x64.zip`（自包含 win-x64 发布目录） |
| `android.yml` | `ubuntu-latest` | Play Store 风味 debug APK（分 ABI） |

两个 workflow 在构建前都会跑 `scripts/check-no-secrets.sh`，检查不通过
直接失败。产物在 Actions 页的 Artifacts 里下载，保留 30 天。

当前两个 workflow 产的都是**未签名的开发包**：Windows 是自包含 zip，
Android 是 debug APK。正式发版的签名流程见第四节。

## 三、版本号规则

- 发布号用 SemVer：`v<主>.<次>.<修>`，例如 `v0.1.0`；预发布加后缀，
  例如 `v0.2.0-rc.1`。
- Windows：版本号写在 `windows/v2rayN/Directory.Build.props` 的
  `<Version>` 里，三个工程共用，改一处即可。
- Android：`versionName` 与 `versionCode` 写在
  `android/V2rayNG/app/build.gradle.kts` 里；`versionCode` 每次发版
  必须递增（否则手机认不出是新版）。
- Windows 与 Android 的发布号保持一致（同一 `vX.Y.Z` 下两端一起发）。
- 每次发版打一个 tag：`git tag vX.Y.Z && git push origin vX.Y.Z`。

## 四、发布 Release 的步骤

1. 按第三节改好两端版本号，提交，确认两个 workflow 在 `main` 上跑绿。
2. 打 tag 并推送：`git tag vX.Y.Z && git push origin vX.Y.Z`。
3. 在 Actions 页下载两个 workflow 的产物（zip 与 APK），本地装上
   冒烟验证：能启动、能导入一个测试节点、能测延迟、能切换 GLOBAL/规则。
4. 建 Release（二选一）：
   - 网页端：Releases → Draft a new release → 选 tag `vX.Y.Z` →
     上传 zip 与 APK；
   - 命令行：`gh release create vX.Y.Z <zip> <apk...> --title "vX.Y.Z" --notes "改动说明"`。
5. 每个文件附 SHA-256 校验值（`sha256sum <文件>`，写进 Release 说明）。
6. GPL 合规：Release 必须能对应到公开仓库里同一 tag 的完整源码；
   不要只发二进制不推源码。仓库本身就是公开的，tag 推送即满足。
7. 正式签名（可选，第一次发版前配好）：
   - Android：把签名 keystore 以 base64 存进仓库 Secrets
    （`APP_KEYSTORE_BASE64`、`APP_KEYSTORE_PASSWORD`、
     `APP_KEYSTORE_ALIAS`、`APP_KEY_PASSWORD`），workflow 改跑
     `assemblePlaystoreRelease`（签名参数见上游 v2rayNG 的 build.yml）。
     密钥文件本身绝不能提交进仓库。
   - Windows：安装包暂不做代码签名（没有买证书），先发 zip；
     以后买了证书再加 `signtool` 步骤。
8. 发完后在 Release 说明里写清：基于 v2rayN / v2rayNG 的版本、
   内置的三个内核版本、已知问题。
