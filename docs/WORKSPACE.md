# 源码、IDE 与构建目录

项目只有一个 Flutter 业务工程：`apps/eypa_flutter`。Android 与 HarmonyOS 分别将同一份 Dart 页面和业务编译进各自的应用包，宿主代码负责平台接入。

```text
EYPA_APP/
├─ apps/eypa_flutter/            ← 日常 Flutter 开发打开这里
│  ├─ pubspec.yaml               ← Flutter 工程入口配置
│  ├─ lib/
│  │  ├─ main.dart               ← 应用启动入口
│  │  ├─ app/                    ← 依赖组装、导航
│  │  ├─ features/               ← 两端共用的页面和 ViewModel
│  │  ├─ design_system/          ← 主题、基础界面组件
│  │  ├─ domain/                 ← 数据模型和业务接口
│  │  ├─ data/next/         ← NEXT 接口适配
│  │  ├─ core/                   ← 会话、网络、媒体、分页
│  │  └─ platform/               ← Dart 调用平台能力的边界
│  ├─ assets/                    ← 共用图片、品牌等素材
│  ├─ test/、integration_test/   ← 自动化测试源码
│  ├─ android/                   ← Android 原生宿主
│  ├─ ohos/                      ← HarmonyOS 原生宿主
│  ├─ ios/、web/                 ← 其他平台宿主
│  └─ build/                     ← 自动生成的构建输出
├─ docs/                        ← 开发说明
├─ tools/                       ← 构建、签名与工具链配置
└─ artifacts/                   ← 本地安装包、截图、日志
```

例如聊天输入区位于 [chat_screen.dart](../apps/eypa_flutter/lib/features/messaging/chat_screen.dart)，此次发送按钮对齐只修改了这一个 Dart 文件，两端都使用它。首页、详情、登录和消息也都在 `lib/features`。

## IDE 应该打开哪里

| 工作内容 | 打开目录 | 主要编辑内容 |
| --- | --- | --- |
| Flutter 页面、业务、接口 | `apps/eypa_flutter` | `lib`、`assets`、测试；Android Studio 使用 Flutter / Dart 插件 |
| Android 宿主 | `apps/eypa_flutter/android` | `app/src/main/kotlin`、Manifest、原生资源与 Gradle 配置 |
| HarmonyOS 宿主及真机签名 | `apps/eypa_flutter/ohos` | `entry/src/main/ets`、原生资源、模块配置与 Hvigor 配置 |

只打开 `android` 或 `ohos` 时，上一层的共享 `lib` 不在项目根目录内。要修改产品界面，应打开 Flutter 工程根目录。

Android 宿主当前的业务外原生实现主要是 MainActivity、CredentialStore 和 FileStorePlugin；HarmonyOS 对应 EntryAbility、CredentialStorePlugin 和 FileStorePlugin。后端接口与 UI 不在这些文件中。

## 截图中的树为什么显得重复

- Android Studio 的 Android 视图按模块和文件类型分组，不等同于磁盘目录。`kotlin`、`kotlin+java`、`java (generated)` 等属于该视图的分类；切换左侧下拉菜单为 **Project** 可查看实际目录。[Android 官方说明](https://developer.android.com/studio/projects#ProjectFiles)
- `integration_test` 是 Flutter 测试插件；`video_player_android` / `video_player_ohos` 是播放器的平台插件；`gradle` 包含 Flutter 的构建插件。它们由 SDK 或 Pub 缓存导入，保留依赖链即可。
- 鸿蒙两个插件各自的宿主目录也叫 `ohos`，所以会显示 `ohos [ohos.integration_test]` 等名称。看方括号内的模块名可以区分。
- `entry [entry, ohos.entry]` 表示同一个 entry 目录被两条 IDE 模块记录引用。本次已从本地 `.idea/modules.xml` 移除重复的 `entry.iml` 记录；同步或重新打开工程后刷新。
- `EYPA_APP_Android` / `EYPA_APP_HarmonyOS` 是项目显示名。实体目录仍为当前工程下的 `android` / `ohos`。

## 源码、依赖与生成文件

| 类型 | 目录或文件 | 如何处理 |
| --- | --- | --- |
| 维护的源码与配置 | `lib`、`assets`、测试、宿主 `src`、AppScope、Manifest、构建脚本、锁文件 | 保留并纳入版本管理 |
| 构建工具配置 | `android/gradle`、`ohos/hvigor` | 构建所需，保留 |
| 下载的依赖 | `oh_modules`、`node_modules`、外部 Pub 缓存 | 工具管理，不直接编辑其源码 |
| 自动生成 | `build`、`.dart_tool`、`.gradle`、`.hvigor`、generated 节点 | 无业务源码；清理后由构建工具重建 |
| IDE 本地状态 | `.idea` | 仅 `.name` 是项目共享显示名，其余留在本地 |
| 鸿蒙本机配置 | `ohos/build-profile.json5`、`signing.local.json5` | 包含本机签名，忽略提交；公共配置来自 `build-profile.template.json5` |

Android 构建输出位于 `apps/eypa_flutter/build`，APK 为 `build/app/outputs/flutter-apk`。HarmonyOS 的中间输出位于 `ohos/entry/build`、`ohos/.hvigor`，Flutter 汇总 HAP 到 `build/ohos/hap`。

## 鸿蒙真机调试

首次检出执行 `node tools/harmony_signing.cjs init`，然后在 DevEco 打开 `apps/eypa_flutter/ohos`。在 **File → Project Structure → Project/Product → default → Signing Configs** 配置自动调试签名；已有签名时执行 `node tools/harmony_signing.cjs configure`，将它关联到 default 产品并保存本机副本。只有一套签名时自动关联，多套签名时需明确选择。

`tools/flutter.ps1 harmony-device` 构建签名 arm64 真机包，并保留 IDE 签名配置。`tools/flutter.ps1 harmony` 用于未签名编译验证；过程中临时移除签名，结束后恢复原配置。新设备需包含在调试 Profile 中。详细说明见 [HARMONYOS.md](HARMONYOS.md)。
