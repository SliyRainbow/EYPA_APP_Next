# HarmonyOS 宿主

## 共享与宿主边界

鸿蒙入口在 apps/eypa_flutter/ohos。EntryAbility 加载 Flutter 引擎及插件；CredentialStorePlugin 用 Asset Store 保存不透明凭据，FileStorePlugin 用系统 DocumentViewPicker 和 fileIo 接收有界数据块。页面、分页、会话、权限和业务接口全部在共享 Dart 工程。

`entry/src/main/resources/rawfile/split_config.json` 随 HAP 打包，当前内容为空对象 `{}`，保留 Flutter OH 默认分屏行为。锁定引擎会尝试读取这个可选 rawfile；缺失时会把资源未找到记为 Error。

`video_player_ohos` 固定到 `tools/toolchains.json` 中的提交。`pubspec.lock`、`pubspec.ohos.lock` 与 `ohos/oh-package-lock.json5` 纳入 Git。entry 生成锁文件、HAR 路径、插件注册文件及签名保留在本机。

## 工具链

| 项目 | 固定值 |
| --- | --- |
| Flutter OH | 3.44.9+ohos-1.0.0 |
| Dart | 3.12.2 |
| Framework | fda3a43c32421c5cba9bcd5488b82903575e448d |
| Engine | 5a2a6a42cce67f965cf540fcecf616faca624aa1 |
| DevEco | 26.0.0.851 |
| HarmonyOS SDK | 26.0.0.105 |
| Target / minimum | 26.0.0 / 5.0.5(17) |
| video_player_ohos | 1.0.0+2，97e9265ae2ab44c913d5d943ad68bec0c07a040e |

Windows 工程与 PUB_CACHE 同盘，避免 Hvigor/Kotlin 的跨磁盘路径问题。DevEco 配套运行时用于鸿蒙工具；Android 的 JDK 21 配置独立保留。

2026-12-26 将本项目与 CloudPivot 共用的 `%USERPROFILE%\flutter-ohos` 升级评估到 3.44.9+ohos-1.0.0。Android、iOS 和 Web 使用用户目录下独立的官方 Flutter SDK，不与 OHOS SDK 混用。video_player_ohos 的版本和 commit 保持不变。Android 使用 NDK 28.2.13676358，由现有 Android SDK Manager 管理。

## 编译与签名

~~~powershell
node tools/harmony_signing.cjs init
./tools/flutter.ps1 harmony
./tools/flutter.ps1 harmony-device
~~~

harmony 生成未签名 arm64 HAP，仅证明编译与打包；过程中临时移除签名，完成或失败后都恢复 IDE 原配置。harmony-device 生成签名 arm64 真机包，优先使用 DevEco 当前配置并保存本机副本，不在结束后清除签名。没有签名和对应设备 profile 的 HAP 不能直接安装。

版本管理中保留 `build-profile.template.json5` 无签名模板；DevEco 使用的 `build-profile.json5` 与 `signing.local.json5` 是忽略提交的本机文件。首次检出运行 init 创建配置；tools/flutter.ps1 的鸿蒙命令也会自动初始化。不要将真实 build-profile 强制加入 Git。

修改公共的 SDK、模块或产品配置时，应更新模板并同步本机配置中的对应非签名字段；init 保留已有本机文件，不会覆盖 IDE 修改。

在 DevEco 的 File → Project Structure → Project/Product → default → Signing Configs 配置自动调试签名。已有配置可执行 `node tools/harmony_signing.cjs configure`：保留当前 IDE 生成的最新证书，给产品补上签名关联，并更新本机备份；只有一套签名时才自动选择，多套则要求明确关联。`node tools/harmony_signing.cjs status` 仅显示方案名和产品关联，不输出密码。

2026-10-13 排查确认原配置虽有 signingConfigs 和有效证书，但 default 产品缺少 signingConfig，导致真机调试提示未配置签名；本次补齐关联。调试 Profile 的应用标识和设备授权也必须匹配。[华为构建产品配置说明](https://developer.huawei.com/consumer/cn/doc/doccenter-deveco-studio/ide-hmos-customized-multi-targets-and-products-guides)

当前开发 bundleName 为 com.eypa.app.flutterpreview。Flutter CLI 在鸿蒙打包时可能将显示版本 0.6.1012A 规范化为数字版本 0.6.1012；阶段信息仍在版本元数据与开发包名称中。

## 视频和音乐同时无法播放时

两者都通过 `VideoPlayerAdapter` 调用 `video_player_ohos`。如果 Pub 的 Git 缓存检出不完整，`pub get` 可能成功，但生成的鸿蒙插件列表里只剩下 `integration_test`。

DevEco 在注入原生模块前会核对 Flutter SDK、插件源码、插件清单和 ArkTS 注册代码。遇到不匹配时会用 `pubspec.ohos.lock` 重新解析一次。若仍缺少播放器，构建会中止。若 Dart 注册文件缺少 `OhosVideoPlayer.registerWith()`，Flutter assemble 会重新生成它。命令行和 DevEco 解析完鸿蒙依赖后都会恢复官方锁文件及 Android 的 `local.properties`。两端构建仍需串行运行。

若提示 `Missing video_player_ohos`，先核对 `ohos/local.properties` 的 `flutter.sdk`，再检查 `.dart_tool/package_config.json` 中的插件目录。项目默认缓存位于仓库的 `.cache/pub-ohos/git`。如缺少 `pubspec.yaml`、`lib/video_player_ohos.dart` 或 `ohos/Index.ets`，保留损坏检出的备份，按锁定提交恢复该检出后重新构建。无需更换 SDK、清除应用数据或手改生成的注册文件。

在仓库根目录运行 `node --test tools/harmony_plugins.test.cjs` 可离线验证上述检查。2026-12-26 在 x64 模拟器验证了本地 MP4 和 WAV 播放、拖动、暂停，以及 M4A 后台续播和切歌。访客公开视频播放后拖到 30 秒并暂停。音乐预览授权和 HEAD 请求返回成功，媒体类型为 `audio/x-wav`。本轮未播放线上音乐，也未在 ARM64 真机测量性能。

## 2026-10-17 工具链统一验证

新 SDK 已通过 formatter、flutter analyze、143 项 Flutter 测试、Android DevDebug 构建与 Lint、未签名 arm64 HAP 构建以及 Web 预览构建。本次未重新进行设备安装、播放或安全存储验收；下述设备记录来自升级前，不能替代新 SDK 的设备验证。

## 既有设备验证与后续验收

新凭据适配和文件保存插件已随当前工程编译。HarmonyOS x64 模拟器已验证用户报告视频的播放、暂停和拖动进度。2026-10-13 已在连接的 arm64 / API 26 真机完成调试签名包覆盖安装、启动与首页加载验证。实际文件选择器、账号写操作及真机播放性能仍未验收。

设备验收应单独完成：安全存储写入/恢复/清除；真实账号登录与重启；受限图片和视频权限；MP4 播放、暂停、seek、续期与切换账号；保存位置取消、下载中断、磁盘不足、部分文件清理与大文件流式写入。下载会消耗服务端配额，必须由使用者明确选择进行，不作为自动公开 smoke。

## 模拟器安装注意

先核对当前模拟器已有应用的签名，不能为 install sign info inconsistent（9568332）直接卸载或清数据。历史模拟器曾使用未签名包，需使用 harmony -HarmonyTarget ohos-x64 生成匹配的未签名包并以 hdc install -r 覆盖；这不是所有模拟器的默认状态。

2026-11-05 的 127.0.0.1:5557 使用既有本机签名，签名 x64 集成 HAP 覆盖安装成功，离线界面、Asset Store roundtrip/清除及公开媒体播放/seek/授权续期通过。完整本轮记录见 TESTING.md。

遇到 cannot find record ... flutter_ohos/index / modules.abc 时，本轮使用固定 DevEco 的 hvigorw clean 后完整重建恢复。原生构建与 IDE 部署串行，避免生成目录混用；不通过更换 SDK 或删除根锁文件处理。

2026-10-13 真机首次启动也复现上述模块缓存错误，执行 Hvigor clean 后重新构建签名包已恢复正常启动；证据位于 artifacts/project-setup。命令行清理可在 ohos 目录、固定 DevEco 环境下执行 hvigorw clean；IDE 中可使用 Clean Project 后重新构建。

## Flutter OH 稳定版本评估（2026-12-26）

EYPA 和 CloudPivot 的鸿蒙构建共用用户目录下的 `%USERPROFILE%\flutter-ohos`。上游稳定标签中最高的非 beta、非 canary、非 pre 版本是 `3.44.9+ohos-1.0.0`，framework revision 为 `fda3a43c32421c5cba9bcd5488b82903575e448d`，Dart 3.12.2。临时 SDK 副本仅供评估，正式共享目录切换需要按同一 pin 串行完成。

- 两个应用分别构建了未签名 ARM64 Release HAP，包内 `libs/arm64-v8a/libflutter.so` 的 SHA-256 一致。CloudPivot 构建保留原 WebRTC 和 path_provider 插件版本，包含 `libohos_webrtc.so`。未在 ARM64 设备验证远控、编解码、键鼠输入、断线重连和后台切换。
- Flutter 显示的通用 Engine revision 相同，OH 引擎与 HAR 的版本文件在 1.0.2 和 1.0.4 间都有变化。升级时应检查实际 HAP 和运行结果。
- EYPA 的官方 Flutter 使用 `pubspec.lock`，Flutter OH 使用 `pubspec.ohos.lock`。
- 单独临时应用标识的 x64 Debug 离线演示包已在鸿蒙模拟器启动。该结果只覆盖启动，不能替代 ARM64 真机验证。
- 共同升级时需对齐本仓库 `tools/toolchains.json` 和 CloudPivot `scripts/harmony-dependencies.json`。只改共享 SDK 会触发版本检查，CloudPivot 的准备脚本还可能将它切回旧提交。两个项目统一验证后再调整这三个位置，回退时也同步恢复。

### 官方 Flutter 的独立验证

Android 与 iOS 约定使用同版官方 Flutter。Windows 本机安装在 `%USERPROFILE%\flutter`，版本为 3.47.7，iOS 需要在 macOS 安装对应版本并用 Xcode 验证。EYPA 的 `tools/flutter.ps1` 与 Android CI 按 `tools/toolchains.json` 中的 `flutterOfficial` 校验共享检查和 Android 构建，鸿蒙命令单独使用 `flutterOhos`。

两套 SDK 分别固定了不同的 `intl`、`matcher`、`meta`、`test_api` 和 `vector_math` 版本。当前 Android 工程使用 Gradle 8.14、AGP 8.11.1 和 Kotlin 2.2.20。

官方 Flutter 的隔离副本已通过格式、静态分析、299 项测试、Android DevRelease APK、Android Lint 与 Web 离线 Release 构建。Android 和 OHOS 构建分别使用各自的依赖锁，不在同一次命令中混用 SDK。
