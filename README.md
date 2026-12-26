# EYPA

EYPA 使用一套 Flutter 页面和业务逻辑部署安卓与鸿蒙。当前版本为 0.6.1012A / versionCode 10，默认连接 https://next.eqmemory.cn；浏览器仅用于显式启用的离线界面评审，iOS 宿主保留预开发代码。

## 从这里开始

- [源码、IDE 与构建目录：先看这一篇](docs/WORKSPACE.md)
- [架构与代码边界](docs/ARCHITECTURE.md)
- [NEXT 接口契约与安全边界](docs/API_CONTRACT.md)
- [Material 3 设计规范](docs/DESIGN.md)
- [能力范围与迁移记录](docs/MIGRATION_STATUS.md)
- [验证方法与结果](docs/TESTING.md)
- [鸿蒙构建、签名与设备验收](docs/HARMONYOS.md)

| 路径 | 职责 |
| --- | --- |
| apps/eypa_flutter/lib/app | 应用组装、导航、全局外观 |
| apps/eypa_flutter/lib/domain | 不可变模型、Repository 接口；不依赖 Flutter 或后台协议 |
| apps/eypa_flutter/lib/data/next | 当前站点的路由、字段映射、分页、权限响应 |
| apps/eypa_flutter/lib/data/demo | 明确标识的离线样例；账号写操作始终拒绝 |
| apps/eypa_flutter/lib/features | 各功能的 View / ViewModel |
| apps/eypa_flutter/lib/core | 会话、HTTP、分页、媒体授权、流式下载 |
| apps/eypa_flutter/lib/platform | 安全存储、文件保存、播放的 Dart 平台接口与适配 |
| apps/eypa_flutter/android、ohos、ios | 各宿主的配置和原生平台能力 |
| docs | 当前设计、契约、架构与验收说明 |
| tools | 固定工具链、构建和签名工具 |
| artifacts | 忽略提交的当前构建交付、预览与验证输出 |

旧 Java 客户端通过 Git 标签 archive/android-native-v0.6.1011B 保存，不再保留第二套工作树。需要查阅历史时使用 git show / git archive 或单独 checkout；当前 Flutter 工程没有 Java 业务依赖。

## 固定工具链与构建

遵循 [tools/toolchains.json](tools/toolchains.json)、Flutter 的 `pubspec.lock` / `pubspec.ohos.lock` 和鸿蒙工程根 `oh-package-lock.json5`。普通平台使用官方 SDK 与 `pubspec.lock`，HarmonyOS 脚本临时选择 `pubspec.ohos.lock`，命令结束后恢复普通锁文件。不要升级 Flutter 分支或插件来绕过构建问题。

Windows 示例：

~~~powershell
./tools/flutter.ps1 check
./tools/flutter.ps1 android
./tools/flutter.ps1 harmony
./tools/flutter.ps1 preview
~~~

check 顺序运行 formatter 检查、flutter analyze 和 flutter test。Android 使用 JDK 21；鸿蒙使用已锁定的 DevEco 配套环境。原生构建与设备测试串行运行，允许 Flutter CLI 重新生成对应模式的插件注册文件。

普通 Android、Web 和共享检查默认使用 `%USERPROFILE%\flutter` 中锁定的官方 Flutter 3.47.7。HarmonyOS 命令默认使用两个项目共用的 `%USERPROFILE%\flutter-ohos`，当前锁定 Flutter OH 3.44.9+ohos-1.0.0。可用 `EYPA_OFFICIAL_FLUTTER_SDK`、`EYPA_FLUTTER_SDK` 或 `-FlutterSdk` 覆盖。Hvigor 要求模块使用同盘真实路径，跨盘的 SDK 内置原生测试插件会自动暂存到项目 `.cache/harmony-sdk-plugins`，SDK 实体仍只有 C 盘的一份。

Pub 与 Gradle 依赖/构建缓存分别位于项目 `.cache/pub`、`.cache/gradle`，已被 Git 忽略，可重新生成。Windows 的 Pub 缓存因此与工程同盘。Gradle Wrapper 发行包通过目录联接共用 `%USERPROFILE%\.gradle\wrapper`，各项目继续使用自己的 Wrapper 版本。无需每次手工设置环境变量；`PUB_CACHE`、`GRADLE_USER_HOME` 仍可显式覆盖默认值。

需要指向另一套受信任的接口环境时，在 Flutter 构建命令中传入 --dart-define=EYPA_API_ORIGIN=https://example.com/。只接受 HTTPS；凭据按后端类型和接口 origin 隔离。切换到新的后端实现还必须更换 Repository 组装，不能仅靠改地址适配不同协议。

## 开发与发布边界

开发应用 ID 为 com.eypa.app.flutterpreview。Android 生产 ID 为 com.eypa.app，必须提供外部 EYPA_ANDROID_SIGNING_PROPERTIES 和既有 release keystore；不会使用开发签名替代生产签名。

版本规则为 0.Y.MMDD[A|B]，Y 是年份减 2020；versionCode 独立递增。Release 正文从 version_code: N、空行、更新内容开始，B 已表示 Beta。本次没有发布生产包。

密钥、账号凭据、下载/预览票据、本机签名和 SDK 路径不进入 Git。公共接口 smoke 是单独的 opt-in 操作；常规测试使用离线替身，不登录生产账号、不发送私信、不修改收藏、不消耗下载次数。
