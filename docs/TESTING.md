# 验证与复现

## Flutter OHOS 共享工具链升级复核（2026-12-26）

EYPA 与 CloudPivot 现在共用用户目录 `%USERPROFILE%\flutter-ohos` 下的 Flutter OHOS `3.44.9+ohos-1.0.0`。共享 SDK 的 framework revision 是 `fda3a43c32421c5cba9bcd5488b82903575e448d`，Dart 版本是 `3.12.2`。远端 tag 核对显示这是当前最高的正式稳定版本。`3.47.7` 只有 canary 和 pre，`3.47.9` 是 beta，`3.50.0` 是 pre，均未切入共享环境。

- EYPA 使用官方 Flutter `3.47.7` 完成 formatter、`flutter analyze` 与 299 项测试。`tools/flutter.ps1 harmony -HarmonyTarget ohos-x64` 使用 OHOS 锁文件构建未签名 HAP 成功，脚本结束后恢复官方锁文件和本机签名配置。
- CloudPivot 的 Harmony wrapper 输出同一 OHOS 版本和 commit。`npm run check:flutter` 通过，`npm run package:harmony -- --ui-only` 使用共享 SDK 构建 27.7 MB 的 x86_64 UI-only HAP 成功。
- UI-only HAP 刻意排除了 ARM64 WebRTC 原生库，只用于模拟器界面启动验证。CloudPivot 的 ARM64 WebRTC、视频编解码、键鼠输入、断线重连和后台切换仍需在 ARM64 真机验证。两款应用都还没有完成 Release 真机性能测量，因此本记录不作帧率、内存或长时间播放结论。

后文 2026-12-25 的 3.41.9 记录保留为历史基线，不代表当前共享 SDK 版本。

## 四阶段修复回归与设备验收清单（2026-12-25）

共享检查使用仓库根目录的 `./tools/flutter.ps1 check`。在应用目录执行 `flutter test --no-pub test/regression` 可以单独复现本轮 32 个离线场景。测试采用模拟请求、媒体通道和身份，不依赖生产服务。

- `commerce_actions_test.dart` 检查取消、积分支付、余额支付、确认收货的按钮对应关系，覆盖未知状态只读、异步退出、并发提交、回执完整性和同一购买重试。
- `review_test.dart` 保留 R01 至 R15 的场景编号，另测变高瀑布流、音乐与视频的后台差异、音乐所有权移交、断线重连、跳播时弹幕窗口及迟到回调。读取次数和构建次数反映算法工作量，不能代替设备帧耗时。
- iOS 的 `RunnerTests.swift` 覆盖文件名校验和头像、横幅 JPEG 尺寸。需要在 macOS 用 Xcode 执行 Runner 的 XCTest，Windows 上的 Swift 语法检查不验证系统框架、类型和签名。

### 复测结果与构建顺序

共享检查通过了 253 个 Dart 文件的格式检查、静态分析和 299 项测试。对比审查时的离线 Widget 夹具，300 行歌词同一行内前进 100 ms 的列表读取由 308 次降至 8 次。2,000 张等高卡片的双列瀑布流首屏构建仍为 18 项，从顶部跳到偏移 50,000 时，单次新建由 1,000 项降至 30 项。计数随测试尺寸和数据而变。

本地串行构建时，Android Lint 应紧跟 Android DevRelease 构建，使用同一 JDK 21 环境。若中间构建了鸿蒙 Debug，Flutter 可能重新生成包含 integration_test 的 Android 插件注册文件。先执行 `./tools/flutter.ps1 android` 再从 `apps/eypa_flutter/android` 运行 `./gradlew.bat :app:lintDevRelease --console=plain`。保留生成文件的自动管理方式，不在 Release 中引入调试插件。

### 第五阶段鸿蒙模拟器验收结果（2026-12-25）

- HarmonyOS 模拟器为 7.0.0.107，API 26，x86_64。打包启动配置修复后，使用仓库锁定的 Flutter OH 3.41.9+ohos-1.0.2 构建签名 Debug HAP 并覆盖安装，保留应用数据。完整集成复测 12 项本机离线设备用例通过，4 项显式在线媒体用例保持跳过。
- 离线设备覆盖首页、消息/授权错误、图集、章节阅读、HarmonyOS Asset Store 测试键、Preferences 独立偏好键、Range 本地 MP4 播放/seek/暂停及本地音频播放、切歌和暂停。集成夹具和音视频都在模拟器回环内。
- PhotoViewPicker 与 DocumentViewPicker 在收到 Back 后都返回取消，未选中或写入用户文件。首次自动复测没有向系统选择器发送 Back，两项等待到测试超时；重新显式发送 Back 后两项通过。模拟器冷启动时照片选择器返回约 23 至 30 秒，文档选择器有一轮返回约 19 秒；完整复测中已预热的文档选择器约 1 秒返回。系统界面的首轮耗时建议在实体设备再核对。
- 离线演示入口冷启动并进入前台。最初的缺失 `split_config.json` Error 已通过随应用打包默认空 rawfile 配置消除，更新后的冷启动日志中不再出现 `SplitViewConfigSystemChannel` 错误。最后一次干净冷启动采集到两个 top-window 获取错误、一个早期空 UIContext、两个已分离输入客户端的 cursor 更新错误、8 个可选图片方向属性查询返回 401、两个系统字体路径查找失败和一个可选 SkSL 缓存文件缺失。窗口与输入日志来自引擎 ETS，图片方向、字体及 SkSL 来自引擎 C++；首页完整呈现且无未处理 Flutter 异常。证据见 `artifacts/harmony-emulator-20261225/startup-after-split-config.log` 和 `startup-after-split-config.jpeg`。
- 上游源码检查了 Flutter OH 3.41.9+ohos-1.0.4 与 3.44.9+ohos-1.0.0。上述窗口、输入、图片方向、字体与 SkSL 日志调用在这两个稳定版本中仍存在，因此本轮保留已锁定的 3.41.9+ohos-1.0.2。当时只核对了上游源码。后续 1.0.4 隔离评估见 [鸿蒙工具链记录](HARMONYOS.md)。
- `hidumper` 在播放状态期间看到名为 `EYPA` 的系统 AVSession 和专用夹具的标题、作者及时长；关闭 owner 后会话注销。没有验证锁屏与通知栏控件操作、耳机拔出或系统音频中断。
- 最后以 `lib/main.dart`、`EYPA_DEMO=true` 重启开发应用并抓取离线首页截图。此运行使用本机演示素材，不启动生产会话或服务请求。截图和本次证据位于忽略提交的 `artifacts/harmony-emulator-20261225`。
- 尚未在本次检查 Android 或 iOS 设备，也没有 Release 真机帧耗时、内存或长时间播放测量。模拟器功能通过不能替代这些验收。更新后截图中的紫色 Twilight Lavender Material 3 主题符合当前设计。

### 后续设备和真机验收清单

1. Android 模拟器后续运行现有离线集成用例，在 Android 13 及以上分别核对允许与拒绝通知时的媒体控制。公开媒体和生产账号相关操作保持关闭。
2. 在实体设备核对音乐锁屏控制、离开详情页、切歌、停止、拔耳机、音频中断、换号释放，以及视频后台暂停、快速切集和初始化中的退出。
3. 用本地文件与模拟下载流验证图片读取、超大图、成功保存、重名文件和下载中断，检查临时文件清理与文件授权释放。
4. 继续用隔离夹具覆盖设备上的跨店结算、响应丢失、返回栈和会话切换。不要用真实购买、收藏、私信或下载消耗代替夹具。
5. 另用 Release 真机测量冷启动、UI 与光栅 P95/P99 帧耗时、超预算帧比例、首帧与拖动恢复时间、驻留内存峰值、长时间播放及快速切集后的资源回落。

## 图片加载、切图复用与指示器（2026-11-05）

- 对用户指定的公开作品【个人图集】森林子的画（279）执行匿名元数据与 19 张图片的 HEAD 核对。作品包含 19 张图；接口 byteSize 为 0，实际 Content-Length 合计 41,142,480 字节（约 39.2 MiB），最大单图 5,338,929 字节，确实超出此前 24 MiB 压缩缓存。没有申请下载授权，也没有输出 Cookie、签名 URL 或完整图片数据。
- 根因区分：压缩 LRU 淘汰会导致重取；组件重建先走 FutureBuilder/字节读取也会造成已解码图的加载占位。现使用授权身份隔离的稳定 ImageProvider key，缓存命中直接复用像素；原始缓存有界调整至 48 MiB，原应用解码缓存 48 MiB / 150 项不变。有效权限内切图/失焦/大图复用不增加 GET；过期或身份变化不得用旧像素回退。
- 请求调度改为 4 个并发、当前图优先，排队和元数据均有上限；无人使用的未开始任务会清理，同图的其他消费者不受影响。R2 图片直接校验内容端点 HEAD，省去多余 access-url；Origin/Referer、媒体 Cookie 范围、TLS 和服务器权限保持，音视频及一次性下载流程不变。
- 原指示器只画 8 点并把第 8 张后的索引钳到最后一点。现常见 19 张集合显示对应页的真实高亮，更多图片使用有界窗口；计数、页位置和语义同步。图集离屏重建恢复原页，源列表变化同步控制器，大图空列表及越界初值有保护。
- formatter（189 个 Dart 文件）、flutter analyze、212 项共享测试通过。新增覆盖共享/取消/优先级、授权过期及身份隔离、字节淘汰后的解码复用、失焦不闪回占位、页码恢复、第 14/15 张点位、受控 HEAD 403/跨域 Cookie/身份竞态和传输错误脱敏。
- Android emulator-5554 与 HarmonyOS 127.0.0.1:5557 / x64 各自编译/覆盖安装并通过两项设备用例。本机夹具及显式 EYPA_LIVE_IMAGES=true 的实际公开图集均验证：第 14/15 张、切回已加载图、焦点恢复、离屏重建和打开大图；暖切换 GET 次数保持，实际 R2 预览 access-url/下载授权调用为 0。
- 日志位于忽略提交的 `artifacts/image-loading`。本轮没有生产账号写操作、网站/Cloudflare 修改或 SDK/插件升级；请求计数与模拟器功能验证不等于真机 Release 速度/峰值内存测量，不给出提速比例。
- 最终 HarmonyOS x64 签名 Debug HAP 和 Android DevRelease APK 均重新构建、覆盖安装并冷启动正常 `lib/main.dart`，两个模拟器已恢复正常 App。

## 文学章节读取（2026-11-05）

- 根因：NEXT 作品详情中的 `bodyHtml` 仅为简介，文学正文位于独立章节接口；此前 App 未读取章节，因此简介为空的作品会显示不出内容。现已映射章节目录并接入正文：单章直接展示，多章提供目录、开始阅读、上一章/下一章；空章节及失败均有明确状态，正文可单独重试。
- formatter（183 个 Dart 文件）、flutter analyze 与 195 项共享测试通过。新增覆盖章节排序/归属、同身份在途合并、失败重试、无正文缓存、并发上限、40331/404、快速切章的过期回包、账号切换清正文、单章无简介、多章导航、2×字号与横屏。
- 显式启用 `EYPA_LIVE_LITERATURE=true` 的独立公开 smoke 通过：匿名读取作品 936 的章节 25，目录为单章，独立正文返回 1106 个 HTML 字符。测试只记录公开 ID 和长度，不记录 HTML、Cookie 或媒体授权地址，不访问 `/edit`、登录或下载接口。
- Android emulator-5554：DevDebug 集成包编译/覆盖安装，两项设备用例通过；本机 HTTP 夹具验证单章、多章目录与前后翻章，实际 NEXT 匿名用例验证公开正文及可见 RichText。HarmonyOS 127.0.0.1:5557 / x64：签名 Debug HAP 编译/安装，同两项设备用例通过。
- 鸿蒙首轮在线用例退出时暴露图片 Future 在下一帧前被销毁、取消异常无人接收的问题。新增回归在旧实现失败、修复后通过；图片 Future 立即建立错误观察，界面的失败占位行为保留。最终两端复测均通过，首轮失败日志单独保留。
- 正文仅保留当前章节，不预取整本或进入作品缓存；使用现有 HTML 清理/媒体授权及 Sliver 呈现。现有单响应 8 MiB、4 个章节在途请求边界保留。没有修改站点/Cloudflare 配置、升级 SDK/插件、使用生产账号写操作或执行真机 Release 性能测量。
- 本轮日志位于忽略提交的 `artifacts/literature-reading`；共享检查、两个宿主编译、设备用例及正常入口构建分别记录。
- 最终 Android DevRelease APK 与 HarmonyOS x64 签名 Debug HAP 均已重建、覆盖安装并启动正常 `lib/main.dart`，两个模拟器已退出集成测试入口。

## 聊天间距与输入区（2026-11-05）

- 只调整聊天页局部样式：返回按钮区域 48 dp，标题额外间距归零，头像与昵称间距 10 dp；单行输入框最小高度 48 dp、局部行高 1.35、底部工具区上下留白 6 dp。表情图标由默认 24 放大为 30 dp，发送按钮视觉尺寸 40 dp，保留至少 48 dp 的点击区域。多行输入和系统字号仍随内容增长。
- formatter（168 个 Dart 文件）、flutter analyze 与既有 178 项共享测试通过，包括大字号、短横屏/键盘、表情输入及身份切换用例。
- 两端视觉核对使用忽略提交的 `artifacts/chat-spacing/review.dart`：账号、头像和聊天数据均来自内存/本地素材，画面带「离线样例」标识，不读取或截图真实私信。构建日志和原生截图保存在同目录。
- Android DevRelease APK 与 HarmonyOS x64 签名 Debug HAP 均已重建、覆盖安装并恢复正常 `lib/main.dart` 入口；两端最终离线截图已分别核对间距与控件对齐。SDK/插件未升级，本轮没有原生源码修改或性能测量。

## 聊天头像、表情与错误提示（2026-11-05）

- formatter（168 个 Dart 文件）、flutter analyze 与 178 项共享测试通过。头像沿用会话/资料来源及共享图片缓存；私信接入网站两类 298 个 GIF/PNG，按当前短代码白名单解析，支持输入光标/选择区插入、连续选择、Unicode 文本、2000 字上限、往返行内渲染与列表预览。
- UI 回归覆盖 2×字号、短横屏与键盘过渡，账号变化后清空草稿、关闭面板并恢复返回操作；已读更新保留消息内的表情内容。表情原图逐字节复制自网站，原始体积 2,892,138 字节，未新增插件或改变锁定版本。
- HTTP 错误及 HTTP 200 失败信封统一识别；保留 HTTP status 与业务 code，映射已核对的 messageKey/固定业务提示，未知正文不直接展示。回归覆盖错误密码不写凭据、账号停用、注册/验证码提示、40101/40102、40331/40332、429、503、HTML 网关错误和敏感响应不回显。
- Android emulator-5554 与 HarmonyOS 127.0.0.1:5557（x64）各自完成编译/安装并通过两项设备用例：本机 WebSocket 表情发送/重复回显去重、接收与回执、头像显示、重连补拉及前后台恢复；本地 HTTP 400 登录失败显示「账号或密码错误」。账号、REST、头像均为本地夹具，没有使用伪造生产账号或向生产用户发送测试消息。
- 日志位于忽略提交的 `artifacts/chat-polish`。网站与 Cloudflare 配置未修改，本轮未执行生产登录/私信写操作、下载授权、iOS 编译或设备性能测量。
- 最终 Android DevRelease APK 与 HarmonyOS x64 签名 Debug HAP 已按正常 `lib/main.dart` 入口重新构建、覆盖安装并启动；两个模拟器均已恢复正常 App。

## 私信实时与时间显示（2026-11-05）

- formatter（159 个 Dart 文件）、flutter analyze 与 167 项共享测试通过。新增覆盖三类订阅全部确认、持续接收、回显去重、单条/批量/水位回执、回执先于历史/回显、断线补拉和已读不回退、首次历史失败后恢复、账号切换、后台/路由遮挡不误标已读、2×字号与分钟级时间格式。
- 用 `integration_test/messaging_device_test.dart` 在设备自身 loopback 上运行模拟 STOMP 服务，账号与 REST 均为内存夹具，客户端使用实际平台 WebSocket。Android emulator-5554 与 HarmonyOS 127.0.0.1:5557（x64）均编译、覆盖安装并通过：实时新消息、发送/双回显去重、已发送→已读、批量/水位回执、断线重连及历史补拉、后台暂停与前台恢复。
- 时间统一为 UTC+08:00，今天显示 `HH:mm`，聊天昨天显示 `昨天 HH:mm`，更早时间保留月日及必要年份；不显示秒、小数或原始 ISO 字符串。支持服务器 LocalDateTime、UTC 与显式 offset。
- 生产账号之间的 App/Web 收发尚未验收；本机服务测试不能代替该结论。未向生产发送私信、ACK 或会话已读请求，未使用生产凭据，也未改变网站/Cloudflare 配置。
- 共享检查、Android/HarmonyOS 设备用例及正常包构建日志位于忽略提交的 `artifacts/messaging-realtime`。SDK、插件与版本号不变；本轮没有原生源码修改、iOS 构建或真机/性能测量。
- 正常入口交付：Android DevRelease APK 与 HarmonyOS x64 签名 Debug HAP 均重新构建、覆盖安装并启动 `lib/main.dart`；两个模拟器已退出测试入口。

## NEXT 迁移（2026-11-05）

- 固定 Flutter OHOS/Dart 工具链下，formatter（150 个 Dart 文件）、flutter analyze、149 项共享测试及两项公开 API/媒体 smoke 通过。Web 离线预览 Release 构建沿用此前记录。
- 离线覆盖真实 DTO/端点、五类搜索、游标短页与失败重试、Cookie 安全属性、续期/安全存储竞态、作品/论坛评论隔离、STOMP 回显与不重发、媒体域/账号 Cookie 隔离、单次下载和有界缓冲。
- 公开 API 与媒体 smoke（推荐、五类 feed、搜索、用户、论坛、R2 图片）通过。独立诊断确认 R2 对象 HEAD 为 200，签名 URL 与媒体会话 Cookie 有效；网关对非浏览器客户端要求站点 Origin/Referer，适配器已按源码兼容路径发送，不伪造 Sec-Fetch-*，也未修改网站源码或线上配置。
- Android emulator-5554（Pixel_8 / API 37 / x86_64）：DevDebug 集成包编译、覆盖安装、离线消息/深色/键盘/搜索导航、安全存储 roundtrip/清除、公开 MP4 播放/暂停/seek/授权续期测试通过。初始 DNS 失败在保留数据重启模拟器后恢复；没有修改主机 DNS、代理或应用 TLS，也没有在应用中硬编码站点 IP。
- HarmonyOS 127.0.0.1:5557（API 26 / x64）：签名 Debug 集成 HAP 编译、覆盖安装、离线交互、安全存储及真实公开媒体播放/seek/授权续期测试通过。Android 导航栏颜色断言仅适用于 Android，鸿蒙仍保留深色 Theme 与实际交互断言。
- 禁止用关闭 TLS、伪造 Fetch Metadata、换用旧站 Origin 或跳过权限修复这些失败。没有生产登录、私信发送、评论、收藏/关注/举报或下载授权请求；没有真机或性能验收。历史设备结论不代表本轮 NEXT 验收。

常规共享检查（不访问生产）：

~~~powershell
./tools/flutter.ps1 check
~~~

显式公开核对（不登录、不提交私人写操作、不申请下载）：

~~~powershell
./tools/flutter.ps1 smoke
# 从 apps/eypa_flutter，先按固定工具链设置 PUB_CACHE：
flutter test integration_test/ui_device_test.dart -d emulator-5554 --flavor dev --dart-define=EYPA_LIVE_PLAYBACK=true
flutter test integration_test/platform_capabilities_test.dart -d emulator-5554 --flavor dev --dart-define=EYPA_LIVE_PLAYBACK=true
~~~

媒体成功与失败均以真实响应报告，不能跳过断言冒充通过。安全存储设备测试使用独立开发应用，并恢复测试前的存储值。HarmonyOS 构建与安装按 HARMONYOS.md，检查签名一致性，不卸载或清数据。

设备媒体测试在初始化播放器前先挂载宿主界面，有界等待实际播放状态和进度，不以固定三秒延迟判断是否成功。授权续期通过过期后的真实 loopback HEAD 请求验证，不依赖播放器是否已缓存 seek 目标；仍保留播放、进度、无错误及新增服务端授权的断言，不申请下载授权。Android 与鸿蒙两端的 UI 用例、安全存储及媒体续期用例均重新通过。

私信复核：公开运行时配置的 wsBase 为 next.eqmemory.cn；仅做未登录的 WebSocket Upgrade，连接成功，未发送 STOMP CONNECT 或私信。对照站点前端与 Spring 6.2.19 relay 源码，修正 App 的 CONNECT host 头；新增回归在旧实现上失败、修复后通过。短期 ticket、订阅确认、回显、不重发和清理异常等五项离线发送测试通过，真实账号发信仍待受控验收。

正常入口交付：Android DevRelease APK 与 HarmonyOS x64 签名 Debug HAP 均重新编译并覆盖安装，恢复 lib/main.dart，而非停留在集成测试入口。两端首页的 NEXT 推荐、公开封面和作者头像正常加载；此前 Android DNS 阻碍已经通过保留数据重启模拟器恢复，没有使用卸载/清数据、关闭 TLS 或改主机网络的方式修复。最新截图、布局树与构建摘要保存在忽略提交的 artifacts/next-migration/verified；父目录保留之前的失败记录。当前没有执行 iOS/macOS 构建，也没有升级锁定 SDK 或插件。

## 以下为历史记录（不是 NEXT 接入的验收证据）

2026-10-15 评论编辑区：用键盘上方的 Material 底部编辑区替换居中对话框，支持展开/收起、回复摘要、当前评论页草稿以及发送状态。formatter、flutter analyze 与 143 项共享测试通过。新增用例覆盖浅/深色、360×800 与 2×字号、键盘显隐、短横屏滚动到发送按钮、展开保留光标、失败重试、提交中关闭防护、回复/编辑目标隔离、字素长度、账号切换和过期提交回包。原视频页测试补充验证打开编辑区后播放器不重建、画面仍可见。

设备评审使用 artifacts/preview/comments_review.dart 独立离线入口，账号、评论和图片全部来自内存/本地素材，画面显示“离线样例”；不会向网站提交测试评论或使用生产凭据。记录位于 artifacts/builds/0.6.1012A/comment-composer，交付包恢复 lib/main.dart 正常入口。

两端原生键盘已核对：Android emulator-5556 的浅色视频评论、深色回复，以及 HarmonyOS 127.0.0.1:5555 的浅色视频评论、深色文章编辑区；均验证展开与收起后草稿恢复。最终 Android 开发 ID 的 Release APK、HarmonyOS x64 签名 Debug HAP 编译通过并覆盖安装，正常入口首页验证通过；保留应用数据、本地签名与锁定依赖。本次没有真机或性能验收，也没有向生产网站提交评论。

2026-10-15 分享入口位置调整：文章/图集移至底部操作栏，视频/音乐移至简介操作栏，视频评论页也保留底部分享。原顶部和播放器悬浮分享按钮移除。formatter、flutter analyze 与 130 项共享测试通过；已有分享用例同时核对操作栏归属和 360×800、2×字号下的复制操作。记录位于 artifacts/builds/0.6.1012A/share-toolbar。

该次 Android Release APK 与 HarmonyOS x64 签名 HAP 均编译通过并覆盖安装。两个模拟器均核对文章底部仅有一个分享按钮、点击后出现原分享选项。鸿蒙首轮包启动退回桌面，清理 Hvigor 构建缓存后重编译、覆盖安装，冷启动及操作栏验证通过；应用数据与本地签名保留。

2026-10-14 登录品牌区与作品分享：formatter、flutter analyze 和 130 项共享测试通过。新增用例覆盖当前环境的公开链接、规范链接与短链接映射、凭据/预览链接回退、反应更新保留链接、平台失败信息隔离、标题长度上限、未登录分享、大字号布局、复制以及重复点击。品牌图片与已使用的高清原图哈希一致，pubspec 只调整资源登记，SDK、插件版本和锁文件未改变。截图和日志位于 artifacts/builds/0.6.1012A/auth-sharing。

分享操作不自动选择应用或联系人，不申请媒体票据。当前设备核对使用公开作品 71350；HarmonyOS x64 签名 HAP 已编译并覆盖安装，模拟器验证系统链接分享、关闭后再次打开、复制提示和新登录页。iOS 已接上 UIActivityViewController 桥接，但 Windows 环境未编译或实测 iOS；其他未提供宿主实现的平台保留复制入口。

Android 开发 ID 的 Release APK 编译通过，Lint 报告没有问题。最终包已覆盖安装至 emulator-5556；系统 Intent Resolver 显示作品标题与 `https://eqmemory.cn/71350.html`，关闭后正常回到文章并可再次打开操作面板。预览的正文仅含公开链接，避免标题重复展示。两个模拟器均保留应用数据，没有实际发送给第三方联系人；本次没有真机或性能测量。

2026-10-14 首页推荐与分页修复：formatter、flutter analyze 和 121 项共享测试通过。新增回归覆盖短页续载、稳定随机种子与刷新换序、分类/搜索隔离、过期响应、失败重试、增量去重、连续重复页保护，以及视口不足、窗口尺寸变化和切换查询后的滚动复位。针对公开 posts 的只读核对显示：视频分区前两页分别返回 16 / 18 条；固定种子随机页返回 19 / 20 条，同种子重试顺序一致、两页无重叠，更换种子后顺序改变。记录位于 artifacts/builds/0.6.1012A/discovery-feed；没有执行账号写操作或完整媒体 smoke。

该次宿主验证：Android 开发 ID 的 Release APK、HarmonyOS x64 的未签名与签名 HAP 均编译通过。Android emulator-5556 与 HarmonyOS 127.0.0.1:5555 均已覆盖安装，保留应用数据。原生 UI 操作与布局记录确认：推荐单次连续浏览分别累计显示 32 / 26 个不同作品标题，超过单页上限；视频分区滚动后均匹配到接口第二页的真实作品；下拉刷新会换序，切换分区回到列表顶部。鸿蒙模拟器原安装使用签名，最终沿用已保存的本地签名更新；没有更换 SDK、插件或锁定依赖。本次没有连接真机，不将模拟器检查作为性能结论。

2026-10-13 鸿蒙启动页调整：x64 模拟器与已授权 arm64 真机均完成原生冷启动截图，确认专用 Logo 的比例、圆角边缘与首页启动正常。沿用原始品牌图片字节，以 SVG 提供布局与裁剪；生成脚本重跑结果一致。增强启动页与旧系统的简易启动页分别配置，旧系统回退未在 API 17 设备实测。formatter、flutter analyze 和 107 项共享测试通过；签名 arm64 与未签名 x64 HAP 编译通过。记录位于 artifacts/builds/0.6.1012A/harmony-start-window。

2026-10-13 工程配置检查：六项 Node 签名工具测试通过，命令为 `node --test tools/harmony_signing.test.cjs`。已验证当前鸿蒙真机调试签名包含连接设备，arm64 签名包覆盖安装后正常启动并加载首页；这只补充真机安装/启动验证，不代表媒体、账号写操作或性能全面验收。输出位置检查确认 Android 的根项目、app 与插件构建产物均位于当前 `apps/eypa_flutter/build`。记录位于 artifacts/project-setup。

## 共享检查

~~~powershell
./tools/flutter.ps1 check
~~~

该入口先用锁文件解析依赖，再依次检查 Dart 格式、flutter analyze 和 flutter test。测试以替身 HTTP、存储及业务仓库运行，不需要站点账号，不调用真实写接口。

当时测试覆盖架构边界、WordPress 响应与分页、HTTP 重定向/响应上限、V3 权限和 Cookie、续期/并发/身份变化、缓存预算、列表刷新、登录竞争、安全存储环境隔离、一次性下载、评论/私信竞态、导航与播放器生命周期。Widget 覆盖 360×800、900×600、1280×900，1×/2×字号和深色主题，以及顶部搜索逐帧展开/收拢、动画完成后的焦点、跨分类搜索、取消恢复、隐藏页返回事件、个人页背景比例与头像半遮挡、收藏路由和统计区作品入口。

## 宿主检查

~~~powershell
./tools/flutter.ps1 android
# 从 apps/eypa_flutter/android，使用 JDK 21：
./gradlew.bat :app:lintDevRelease --console=plain
./tools/flutter.ps1 harmony
~~~

Android 使用独立开发 ID 和开发签名。HarmonyOS 当前验证 arm64 未签名 HAP。生产签名和发布不包含在本轮任务中，不能把未签名 HAP 当作可直接安装的包。

原生构建和设备集成测试串行执行，构建前允许正常 Pub 阶段更新插件注册。共享 Dart 检查可以使用 --no-pub；不要在设备测试切回 Release 构建时沿用旧的 debug 注册文件。

## 初期重构记录

- formatter 与 flutter analyze 通过。
- 107 项共享单元、契约与 Widget 测试通过。
- Android 开发版 Release APK 构建成功；Lint 为 No issues found。
- HarmonyOS arm64 未签名 HAP 编译成功。
- Web release 离线预览构建成功，已检查首页、搜索、社区、详情、设置、深色及宽屏截图；两种浏览器检查均没有发出真实 APP API 请求。
- Web 交互验收未通过：普通鼠标输入和强制开启无障碍语义的自动化路径，各复现一次锁定 Flutter Web 引擎的输入异常。堆栈分别落在输入 DOM 已为空时的编辑状态更新和 applyConfiguration；普通路径还观察到连续输入尾部字符丢失。搜索结果及后续页面仍可呈现。原始记录保留于 artifacts/preview/browser-check.json 与 browser-semantics-check.json，不能将截图成功当作输入兼容性通过。[Flutter #178619](https://github.com/flutter/flutter/issues/178619) 记录了相关输入 DOM 竞态，但是否完全同源仍需最小复现确认。本轮保持依赖链不变；Web 继续限于离线评审。
- 已修复本地 WordPress auth.php；PHP 8.4 语法检查、8 个隔离的控制器用例通过，无数据库或邮件副作用。
- HarmonyOS x64 模拟器对用户报告的视频 71752 已验证初始化、播放、暂停和 seek（约 15:55）。本轮 Android API 37 / x86_64 模拟器也通过该视频初始化、播放、seek 至 30 秒和暂停测试。未执行真机或 Release 性能验收；没有发送私信、修改收藏或消费下载。
- iOS 仅源码调整，未在 Windows 上宣称完成编译。

个人页视觉复核使用 artifacts/preview/profile_review.dart 独立离线入口和内存账号夹具，数据全部来自本地样例；此入口不包含在安卓/鸿蒙安装包中。最新截图、搜索动画录屏及浏览器诊断位于 artifacts/preview/ui-refinement。动画录屏无运行异常、无 App API 请求；强制语义输入路径仍复现上述 Web 输入问题。

## 设备与生产接口

公开接口 smoke 必须显式执行 tools/flutter.ps1 smoke。不要把它加入常规离线检查；不得进行伪造账号登录、收藏修改、发送私信或下载配额消费。本轮没有执行此完整 smoke；仅针对用户报告的 71752 视频做公开搜索、预览授权和 1024 字节 Range 读取，修复后返回 206 / video/mp4。此操作不使用下载接口或账号凭据。

integration_test/platform_capabilities_test.dart 包含实际宿主存储与公开媒体测试，仅在独立开发应用和明确选择的设备上执行。真实账号、文件选择器和下载要另行验收；下载中断可能仍计次，不以自动重试掩盖失败。

integration_test/ui_device_test.dart 的默认用例使用内存账号与离线仓库，在实际宿主上验证消息标签切换、深色系统栏、聊天草稿、返回导航和搜索展开/输入/取消。公开视频用例默认跳过，仅加 `--dart-define=EYPA_LIVE_PLAYBACK=true` 才执行；它公开搜索资源 71752 并挂载实际详情页使用的 PlayerPanel，验证初始化、播放、seek 和暂停，不登录账号或调用下载接口。测试按播放器状态推进帧，不能对持续刷新的实时视频使用 pumpAndSettle。

最终 Android 两个设备用例通过，日志为 artifacts/builds/0.6.1012A/messages-system-ui/android-panel-device-final.log。消息/搜索用例是离线业务数据，播放用例是真实公开媒体，两者均运行在 Android API 37 / x86_64 模拟器。较早的单独适配器验证日志保留为 android-device-final.log；排查记录位于 diagnostics，不作为最终通过依据。

Android Release 排查发现，慢传输下 MP4 元数据读取与原生预缓冲可能超过旧的 30 秒初始化上限。诊断只记录状态、字节数量和耗时，确认数据持续返回时播放器被提前释放。准备阶段改为最多两分钟，媒体传输仍保留 20 秒请求响应和 30 秒无数据超时；没有更换依赖、修改权限或改写 Range 语义。Release 诊断版已完成初始化并呈现实际视频画面；当前模拟器的大文件首播等待较长，这些结果不代表真实设备的播放性能。

最终 lib/main.dart 正常入口的 Android 开发 Release 包也已在完整详情页完成初始化、显示真实画面并推进到约 15 秒。截图为 android-release-detail.png，返回后的正常首页为 android-release-home.png。该包已覆盖安装，未清除应用数据。不要将设备用例通过理解为大文件首播性能已达标。

最终 HarmonyOS x64 正常入口包已覆盖安装并正常启动，在同一资源详情页再次验证初始化和播放，截图进度为 5 秒（harmony-normal-detail.jpeg），随后返回首页。arm64 包单独编译通过，未做真机安装。

完整页面排查还发现图片下载没有并发上限，首页和推荐图片会与视频争用传输资源。MediaImageCache 现在最多同时执行两个图片任务，保留按身份合并请求与压缩字节 LRU；身份改变或销毁时，排队任务在请求授权前取消。播放器准备阶段暂缓新图片请求，并取消尚未完成的图片响应；完成、失败、身份变化或退出页面均释放暂停，图片随后重新获取完整字节。此行为仅限图片预览 GET，数据大小限制和无数据超时保留。新增用例验证并发峰值、请求合并、旧任务取消、媒体授权不受图片暂停影响、响应取消后不混入旧字节，以及失败和退出时的恢复。

~~~powershell
# 使用 tools/flutter.ps1 所需的固定 SDK、PUB_CACHE、DevEco 环境；从 apps/eypa_flutter 执行。
# 默认仅离线界面用例；设备号按 adb devices 的实际结果选择。
flutter test integration_test/ui_device_test.dart --flavor dev -d emulator-5556
# 显式选择公开播放验证：
flutter test integration_test/ui_device_test.dart --flavor dev -d emulator-5556 --dart-define=EYPA_LIVE_PLAYBACK=true
~~~

消息视觉复核使用 artifacts/preview/messages_review.dart 独立离线入口与内存账号，截图带「离线样例」标识，不涉及真实私信。Android 原生截图已检查深色消息/通知的连续手势区，以及系统键盘展开后输入框的位置；HarmonyOS x64 模拟器已检查浅/深色消息、深色通知与设置页的连续手势区。截图位于 artifacts/builds/0.6.1012A/messages-system-ui。最终交付包使用 lib/main.dart 正常入口。

Release 设备性能需另测冷启动、列表帧耗时、内存峰值、长时间播放、seek/续期和文件传输。模拟器、浏览器截图、Debug HAP 和单元测试都不提供这些性能结论。

## 中文媒体路径修复（2026-10-12）

WordPress 返回的 featured_video 可以包含未转义中文。旧 MediaConfig.keyFor 直接调用 Uri.decodeComponent，尚未进入授权请求就抛出 ArgumentError。现在先编码原始非 ASCII 字符，再只解码一次；已有百分号转义保持不变。回归覆盖中文、空格、加号、圈号、emoji、混合转义的一致键，以及编码斜杠、上级目录、NUL 和错误百分号的拒绝。

设备日志仅保存播放器状态与位置；不保存媒体地址、Cookie 或票据。证据位于 artifacts/playback-review，最终包与截图位于 artifacts/builds/0.6.1012A/playback-detail。

## 详情布局回归（2026-10-12）

新增内嵌评论惰性加载及 Tab 切换不重建播放器、展开简介/切换分集、大字体图文排序、图片翻页及放大、关注防重复和旧身份响应丢弃、作者其他作品有界过滤测试。当前 x64 鸿蒙模拟器已覆盖安装新版，并对 71752 视频实测播放、切换评论、返回简介、暂停；原生播放器只创建一次，进度继续推进。没有执行关注、收藏、评论提交或下载写操作。离线图文与评论样例仅用于截图复核，见 artifacts/preview/content-detail。

## 安全区、相关推荐与桌面展示回归

浅/深色 Widget 检查验证底部背景、实际系统导航栏样式和手势安全区保留。推荐契约用例验证最多两次分类请求、并发合并、标签优先、跨作者数据、排除当前项、去重和六条上限。鸿蒙模拟器已覆盖安装，桌面名称为 EYPA，图标与系统图标使用一致的外部占位，视频页底部黑色安全区已消除。证据和安装包位于 artifacts/builds/0.6.1012A/launcher-related。iOS 仅更新显示名称，未在 Windows 验证编译。
