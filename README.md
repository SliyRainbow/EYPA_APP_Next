<p align="center">
  <img src="apps/eypa_flutter/assets/brand/eypa-logo.webp" width="108" alt="EYPA Logo" />
</p>

<h1 align="center">EYPA · 马国记忆</h1>

<p align="center">
  马国记忆（<a href="https://eqmemory.cn">eqmemory.cn</a>）跨平台官方客户端<br />
  基于 Flutter 与 Material 3 构建，支持 Android 与 HarmonyOS
</p>

<p align="center">
  <a href="https://github.com/SliyRainbow/EYPA_APP_Next/actions/workflows/flutter.yml">
    <img src="https://github.com/SliyRainbow/EYPA_APP_Next/actions/workflows/flutter.yml/badge.svg" alt="CI Status" />
  </a>
</p>

<p align="center">
  <a href="https://eqmemory.cn">官方网站</a> ·
  <a href="#下载与安装">下载体验</a> ·
  <a href="https://github.com/SliyRainbow/EYPA_APP_Next/issues">反馈问题</a> ·
  <a href="#本地构建与开发">本地构建</a>
</p>

---

## 应用简介

**EYPA** 是马国记忆社区的移动端应用，方便你在手机或平板上浏览社区作品、观看视频与弹幕、收听音乐、阅读图文与文学内容、参与社区讨论，并与好友实时交流。

应用基于 Material 3 设计，支持浅色、深色与跟随系统主题切换，并针对不同屏幕尺寸和系统字体缩放进行了适配。

## 主要功能

- **首页与内容发现**：涵盖视频、图集、音乐、文学、游戏与文章分区，支持多级分类筛选、搜索联想与热门搜索。
- **视频与弹幕播放**：支持分集切换、实时弹幕收发、弹幕开关与在线观看人数显示。
- **音乐与后台播放**：离开页面后可继续播放，并接入系统媒体控制（Android MediaSession / HarmonyOS AVSession）。
- **图文、文学与下载**：支持图集高清缩放浏览、文章与文学排版阅读、社区表情显示，以及在允许下载的作品中保存资源到本地。
- **社区互动**：支持按最新、热门、精华浏览帖子，提供板块关注、发帖与编辑、投票、求助帖最佳回复、楼中楼评论与系统分享。
- **实时消息与通知**：支持实时私信聊天（含社区表情）、系统通知分类查看、未读红点提醒与一键已读。
- **商城与个人中心**：支持商品选购、购物车、地址簿与订单管理；个人中心提供作品/帖子/商品收藏、浏览历史、内容通行证、个性装扮及隐私与黑名单设置。

## 支持平台

| 平台 | 系统要求 | 当前状态 |
| --- | --- | --- |
| **Android** | Android 8.1（API 27）及以上 | 预览测试中 |
| **HarmonyOS** | HarmonyOS 5.0.5（API 17）及以上 | 预览测试中 |
| **iOS** | — | 预开发中（暂未提供安装包） |

## 下载与安装

> 当前版本为 **0.6.1012A 预览版**，正式版尚未发布。

- **正式版**：发布后可直接在本仓库的 [Releases](https://github.com/SliyRainbow/EYPA_APP_Next/releases) 页面下载安装包。
- **Android 预览版**：
  1. 打开仓库的 [GitHub Actions](https://github.com/SliyRainbow/EYPA_APP_Next/actions/workflows/flutter.yml) 页面；
  2. 进入最近一次通过（绿色勾号）的构建记录；
  3. 在页面底部的 **Artifacts** 中下载 `EYPA-Flutter-Android-preview`，解压后会得到 `app-dev-release.apk` 与 `SHA256SUMS.txt`；
  4. 安装前可校验文件完整性与构建来源（SLSA 溯源证明）：
     ```bash
     # 校验 SHA-256 摘要（Linux / macOS）
     sha256sum -c SHA256SUMS.txt

     # 使用 GitHub CLI 校验构建溯源（需安装 gh）
     gh attestation verify app-dev-release.apk --repo SliyRainbow/EYPA_APP_Next
     ```
     在 Windows PowerShell 中可使用 `(Get-FileHash .\app-dev-release.apk -Algorithm SHA256).Hash.ToLower()` 与 `SHA256SUMS.txt` 中的摘要比对。
  > 预览版使用测试签名，若后续切换到正式版安装包，安装前可能需要先卸载预览版。
- **HarmonyOS**：暂未提供直接安装包，可通过源码在 DevEco Studio 中签名编译到真机，步骤见 [鸿蒙构建与真机调试](docs/HARMONYOS.md)。

## 反馈与交流

遇到使用问题或有改进建议，欢迎前往 [GitHub Issues](https://github.com/SliyRainbow/EYPA_APP_Next/issues) 告诉我们；也可以直接访问官网 [eqmemory.cn](https://eqmemory.cn)。

反馈 Bug 时如果能附上以下信息，会更容易复现和修复：

- 设备型号与系统版本（Android / HarmonyOS）
- 应用版本号（可在「我的 → 设置」中查看）
- 复现步骤与截图（请注意遮挡账号等个人隐私信息）

---

## 本地构建与开发

Android 与 HarmonyOS 共用 `apps/eypa_flutter` 下的同一套 Flutter 工程，依赖与 SDK 版本由 [tools/toolchains.json](tools/toolchains.json) 及锁文件统一固定。

### 常用命令（Windows PowerShell）

```powershell
./tools/flutter.ps1 check    # 代码格式检查、静态分析与单元测试
./tools/flutter.ps1 android  # 构建 Android 预览版 APK
./tools/flutter.ps1 harmony  # 构建 HarmonyOS 未签名 HAP（用于编译验证）
./tools/flutter.ps1 preview  # 启动 Web 离线界面预览
```

### 更多开发文档

- [目录结构与 IDE 打开方式](docs/WORKSPACE.md)
- [应用架构说明](docs/ARCHITECTURE.md)
- [接口文档](docs/API_CONTRACT.md)
- [界面设计规范](docs/DESIGN.md)
- [功能进度记录](docs/MIGRATION_STATUS.md)
- [测试说明](docs/TESTING.md)
- [鸿蒙构建与真机调试](docs/HARMONYOS.md)
