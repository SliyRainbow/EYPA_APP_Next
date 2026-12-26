# NEXT 接入状态（2026-12-21）

当前开发版本仍为 `0.6.1012A` / `versionCode: 10`；本轮在不升级锁文件与 SDK 的前提下，将跨平台 Flutter 客户端完整对齐至 `D:\EYPA.Soft\EUFrame_ 网站框架` 最新接口（Flyway `V168` / 线上 `next.eqmemory.cn`）。网站的 Spring Boot / Nuxt 源码仅用于只读核对契约，未作任何修改或线上写入。

## 已对齐与新增的客户端能力

- **六项兼容修复全部落地**：
  - 媒体上传 `POST /api/v1/media/uploads` 等写接口统一发送标准 RFC 4122 UUID v4 `Idempotency-Key`。
  - 个人资料编辑将性别保密规范化为 `UNKNOWN`（匹配后端 `@Pattern`），并隔离公开 `MM-DD` `birthdayMonthDay` 与本人完整 `YYYY-MM-DD` `birthday`，杜绝残缺日期回写 400。
  - STOMP 实时连接新增 `notifications` 与 `errors` 订阅（共五路排他队列），服务端拒收私信时立即向界面抛出明确原因，不再卡死等待回显超时。
  - RFC 9457 错误映射补齐 `auth.*`、`media.*`、`content_pass.*`、`decoration.*`、`commerce.*`、`profile.*`、`user.*` 机器码，并对通用 `api.*` 安全提取中文业务提示（严格拦截 HTML、URL 与凭据原文）。
  - 作品评论补齐本人删除（`DELETE /api/v1/interaction/articles/{articleId}/comments/{commentId}`）、楼中楼子评论游标续拉去重，以及回复嵌套子评论自动归入根评论 `parentId`。
  - 作品与章节 HTML 正文支持行内表情短码渲染及 `[hide]` 隐藏内容锁定提示卡片（`div[data-hide-locked]`）。
  - 媒体网关适配对齐线上 `MediaRequestPolicy` 变更：匿名与已登录会话的图片/头像预览统一通过控制面 `POST /api/v1/media/{id}/grants`（`PREVIEW` + `X-EUFrame-CSRF: 1` / `euframe_media`）签发网关授权，消除原生无 `Sec-Fetch-Site` 头直连 `/content` 导致的 `403` 封面裂图问题。
- **新增社区、发现、播放与商业化模块**：
  - **主导航升级为五栏**：`首页`、`社区`、`商城`、`消息`（带实时未读总数角标）、`我的`。
  - **首页与发现**：接入两级内容分类树筛选（按小写 `term.key` 拉取列表）、搜索联想词与热门搜索概览。
  - **视频播放页**：保持播放器位于标题、选集与简介之前；新增分集历史弹幕加载、实时视频房间弹幕收发、弹幕开关与在线在看人数展示。
  - **论坛社区**：支持板块关注、主题乐观锁编辑（`expectedVersion`）与删除、单选/多选投票发起与参与、求助帖采纳最佳回复，以及覆盖用户/作品/帖子/回复/评论的统一举报弹窗。
  - **个人中心与设置**：新增 `内容通行证`（含档位缩短二次确认 `confirmShorten` 与兑换码）、`个性装扮`（商城选购与衣橱穿戴/卸下）、`我的订单`、`隐私与拉黑`（私信权限、关注列表可见性、默认收藏夹公开/私密切换、黑名单管理），收藏夹扩展为「作品 / 帖子 / 商品」三栏。
  - **周边商城**：支持分类与搜索筛选、多规格 SKU 选择、购物车管理、收货地址簿、订单试算（`quote`）、下单、余额支付、取消与确认收货闭环。

## 2026-12-25 客户端修复

- 交易请求按会话复用未决操作的幂等键。商品、购物车、结算和订单详情分别由 ViewModel 管理，按身份失效。多店结算展示所有回执。
- 共享播放器区分视频和音乐。音乐支持离开页面后由主界面控制，已接入 Android MediaSession、HarmonyOS AVSession 和 iOS 系统媒体控制。锁屏、音频中断和真机性能待设备验证。
- iOS 预开发宿主已增加系统文件和图片选择器，待 macOS 编译及设备验证。Android 使用 AndroidX ExifInterface 1.4.1 与 Core KTX 1.13.1。

## 仍保持的边界与后续验收项

- 系统级厂商离线推送（APNs / FCM / Push Kit）、离线阅读缓存、外部第三方收银台 SDK 仍不在本轮范围。
- 生产账号端到端私信收发、下载配额扣减与真实余额支付需由人工在受控测试账号下验收；自动化测试全部基于本地 Mock 契约运行，不向 `next.eqmemory.cn` 发起写操作。
- SDK 和播放器插件版本保持不变。测试直接引用锁定的 `video_player_platform_interface 6.7.0`，在 `pubspec.lock` 中改为直接开发依赖。Android 生产包名 `com.eypa.app` 与外部发布签名隔离规则不变。
