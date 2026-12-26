# EYPA Flutter

这是唯一的应用业务工程。lib/domain 定义模型和业务接口，lib/data/next 适配 NEXT 站点，lib/features 存放共享 Material 页面与 ViewModel，lib/platform 定义宿主能力。

安卓和鸿蒙共享 `pubspec.yaml`。官方 Flutter 使用 `pubspec.lock`，Flutter OH 使用 `pubspec.ohos.lock`。鸿蒙构建会检查视频与音乐共用的播放器插件，完成后恢复官方锁文件和 Android 本机配置。iOS 目前是预开发宿主，Web 用于带标识的离线界面评审。

## 在 IDE 中打开

图中的插件模块、原生宿主与共享 `lib` 如何对应，见 [源码、IDE 与构建目录](../../docs/WORKSPACE.md)。

| 用途 | 打开的目录（相对于仓库根目录） | IDE 项目显示名 |
| --- | --- | --- |
| 编写共享 Flutter 页面和业务 | `apps/eypa_flutter`（包含 pubspec.yaml） | Flutter 工程 |
| Android Studio 调试 Android 宿主 | `apps/eypa_flutter/android` | `EYPA_APP_Android` |
| DevEco Studio 调试 HarmonyOS 宿主 | `apps/eypa_flutter/ohos` | `EYPA_APP_HarmonyOS` |

平台目录继续使用 Flutter 约定的 android、ohos。两端的 `.idea/.name` 仅设置 IDE 显示名称；Android 的 Gradle 根项目名也与之保持一致。修改名称后，关闭对应项目再重新打开；Android 执行 Gradle Sync。只有 `.idea/.name` 纳入版本管理，工作区、缓存与本机路径等 IDE 配置仍保持本地。

项目名称配置方式参考 [JetBrains 项目名称说明](https://intellij-support.jetbrains.com/hc/en-us/community/posts/207070675-Project-name-and-directory-name) 与 [Gradle settings 文档](https://docs.gradle.org/current/userguide/settings_file_basics.html)。

同时打开两个 IDE 时，原生构建与安装串行执行，避免它们同时改写同一个 Flutter 工程的生成文件。Flutter SDK、Pub 缓存与宿主运行时继续使用仓库固定工具链。

新检出的工程在首次打开 DevEco 前，从仓库根目录运行 `node tools/harmony_signing.cjs init`，从共享模板创建本地 `ohos/build-profile.json5`。真机调试的签名与该本机配置不进入 Git，详见 [鸿蒙签名说明](../../docs/HARMONYOS.md)。

从仓库根目录运行 tools/flutter.ps1 check、android、harmony 或 preview。工具链和环境配置见 [仓库说明](../../README.md)，代码边界见 [架构](../../docs/ARCHITECTURE.md)，接口语义见 [API 契约](../../docs/API_CONTRACT.md)。

生产默认 API origin 为 https://next.eqmemory.cn。EYPA_DEMO=true 仅用于离线样例；不会模拟账号写操作成功。切换 API 环境不会沿用原环境的登录凭据。
