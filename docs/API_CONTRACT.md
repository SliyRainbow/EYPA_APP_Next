# NEXT 站点接口契约

默认 origin：`https://next.eqmemory.cn/`。依据本地 `D:\EYPA.Soft\EUFrame_ 网站框架` 的 Spring Boot 后端（`/api/v1` + `/api/oauth`，已核对至 Flyway `V168`）及 Nuxt 前端核对；NEXT 是站点名称，不代表 Next.js。

应用仅保留 `lib/data/next` 适配器，不保留旧站或无 `v1` 前缀的旧接口回退。下列路径均从站点根开始。

## 会话、OAuth 2.0（PKCE）与公共响应

- 业务成功响应：顶层 JSON 资源信封 `{"data": ...}`；无返回正文的接口（如 `204 No Content`）响应体为空，`nextData` 返回 `null`。
- 业务错误响应：遵循 RFC 9457 `application/problem+json`（`{type, title, status, detail, code, requestId}`）。识别 `auth.*`、`media.*`、`content.*`、`interaction.*`、`content_pass.*`、`decoration.*`、`commerce.*`、`profile.*`、`user.*`、`api.rate_limited` 等稳定机器码；对于通用 `api.*` 校验/权限码，仅在通过安全过滤（不含 HTML、URL、令牌或 ASCII 敏感原文）时展示服务端中文业务说明，未知异常与 HTML 网关错误统一按 HTTP status 安全降级显示。
- 幂等键规范：所有携带 `Idempotency-Key` 的写接口（媒体上传、通行证下单、商城创建订单等）统一生成标准 RFC 4122 UUID v4。商城结算、通行证与装扮购买在同一会话内重试结果未明的相同请求时，沿用首次请求的键。收到完整回执后再次购买会使用新键。
- 客户端登录统一采用 **OAuth 2.0 授权码 + PKCE（RFC 7636 `S256`）公开客户端（Public Client）**：
  - 默认内置线上官方公开客户端 `01980000-e9ba-7000-8000-e9ba0ff1c1a1`（可通过 `--dart-define=EYPA_OAUTH_CLIENT_ID=...` 覆盖），不持有 `client_secret`。
  - 宿主通过系统浏览器打开 `GET /oauth/authorize`，正式包回调为 `eypa://oauth/callback`，开发预览包（`.flutterpreview`）隔离为 `eypa-dev://oauth/callback`。
  - 通过 `POST /api/oauth/token`（`grant_type=authorization_code` / `refresh_token`）换取与轮换令牌，`GET /api/v1/me/profile`（仅携带 `Authorization: Bearer <access_token>`）恢复资料，退出登录调用 `POST /api/oauth/revoke`。

## 作品、分类树、搜索与弹幕

| 业务 | 实际接口 | 语义 |
| --- | --- | --- |
| 推荐 | GET /api/v1/recommendations | size、首个 seed，后续 cursor；刷新换种子 |
| 五类内容与二级分类 | GET /api/v1/content/feed | type=VIDEO/MUSIC/GALLERY/GAME/LITERATURE，可选小写分类 `category=<term.key>`、sort、cursor、size |
| 分类树 | GET /api/v1/content/taxonomy | activeOnly=true，两级内容分类树 |
| 搜索结果 | GET /api/v1/search/result | keyword、必填 type、page=1、size |
| 搜索联想与概览 | GET /api/v1/search/suggest、/api/v1/search/overview | 联想词列表与跨类型结果计数 |
| 详情 | GET /api/v1/content/articles/{id} | 会记录浏览；识别 `:eypa_xxx:`/`:acn_xxx:` 行内表情与 `div[data-hide-locked]` 隐藏块 |
| 分集弹幕与在线人数 | GET /api/v1/content/videos/episodes/{episodeId}/danmaku、/watching | 历史按 fromMs、toMs 查询左闭右开区间，跨度不超过 300000 毫秒。窗口内用 cursor 续页，按 messageId 与 STOMP 视频房间消息去重。在看人数独立加载。 |
| 相关推荐 | GET /api/v1/recommendations/related/{id} | size=6 |
| 作者作品 | GET /api/v1/content/authors/{id}/articles | page=1、size |
| 我的收藏与可见性 | GET /api/v1/collections/users/{id}/articles、GET/PUT /api/v1/collections/default/settings | 分页读取收藏；查询/切换默认收藏夹 `PUBLIC`/`PRIVATE` |
| 点赞与收藏状态 | GET /api/v1/interaction/articles/{id}/status、/api/v1/collections/articles/{id}/status | 单独读取 liked、collected，失败不阻断正文或播放器 |
| 点赞与收藏操作 | PUT/DELETE /api/v1/interaction/articles/{id}/reactions/like、/api/v1/collections/default/articles/{id} | 显式目标状态，写后确认 |

## 文学目录与正文

- `GET /api/v1/content/articles/{articleId}` 中的 `bodyHtml` 是作品简介；`content.kind=LITERATURE` 提供 `wordCount/readingMinutes/chapters`。
- 正文使用 `GET /api/v1/content/articles/{articleId}/chapters/{chapterId}`，保持可见性/分级门禁一致。

## 评论、论坛、用户隐私与多目标举报

- 作品评论：`GET/POST /api/v1/interaction/articles/{id}/comments`，楼中楼续页 `GET /api/v1/interaction/articles/{id}/comments/{rootId}/replies`（从内联末条子评论 ID 起游标续拉，回复嵌套子评论自动归入根评论 `parentId` 并携带 `replyToUserId`），本人删除 `DELETE /api/v1/interaction/articles/{id}/comments/{commentId}`，点赞 `PUT/DELETE .../reactions/like`。
- 论坛板块与关注：`GET /api/v1/forum/boards`、`PUT/DELETE /api/v1/forum/boards/{slug}/follow`。
- 论坛主题：`GET/POST /api/v1/forum/topics`，详情 `GET /api/v1/forum/topics/{id}`，乐观锁编辑 `PUT /api/v1/forum/topics/{id}`（携带 `version`），删除 `DELETE /api/v1/forum/topics/{id}`，投票 `POST /api/v1/forum/topics/{id}/poll/votes`，问答采纳最佳回复 `POST /api/v1/forum/topics/{id}/accept/{replyId}`，评分 `POST /api/v1/forum/topics/{id}/score`。
- 论坛回复：`GET/POST /api/v1/forum/topics/{id}/replies`，子回复续页 `GET /api/v1/forum/topics/{id}/replies/{replyId}/children`，点赞 `PUT/DELETE .../reactions/like`，本人删除 `DELETE .../replies/{replyId}`。
- 个人资料、隐私与拉黑：`GET/PATCH /api/v1/me/profile`（`gender` 对齐 `MALE|FEMALE|OTHER|UNKNOWN`，完整 `YYYY-MM-DD` `birthday` 与公开 `MM-DD` `birthdayMonthDay` 分离），隐私开关 `GET/PATCH /api/v1/me/privacy`，黑名单 `GET /api/v1/me/blocks` 与 `PUT/DELETE /api/v1/me/blocks/{userId}`。
- 统一举报：`POST /api/v1/moderation/reports`，支持 `targetType` 为 `USER`、`ARTICLE`、`TOPIC`、`REPLY`、`COMMENT`。

## 私信、实时通知与未读统计

- 会话与历史：`GET /api/v1/messages/conversations`、`GET /api/v1/messages/history`、`POST /api/v1/messages/conversations/{otherUserId}/read?throughId=...`。
- 实时连接：`POST /api/v1/auth/socket/ticket` 换取短期握手票据后连接 `wss://<origin>/api/ws/websocket`，同时排他订阅 `messages`、`read`、`read-bulk`、`notifications`、`errors` 五个队列；服务端拒收错误通过 `errors` 队列即时拒绝当前发送，避免等待超时。
- 通知与未读数：`GET /api/v1/messages/notifications`、`POST /api/v1/messages/notifications/{id}/read`、`POST /api/v1/messages/notifications/read`；未读汇总 `GET /api/v1/messages/unread` 与 `GET /api/v1/messages/notifications/unread` 驱动主导航角标，通知详情支持跳转关联作品、帖子或订单。

## 内容通行证、个性装扮与周边商城

- 内容通行证：`GET /api/v1/me/pass`（当前通行证与可购套餐）、`POST /api/v1/me/pass/purchases`（携带 `Idempotency-Key`，支持 `shortensCurrent` 升级期限缩短确认 `acceptShorterPass` 与年龄确认 `ageAttested`）。
- 个性装扮：`GET /api/v1/decorations/shop`、`POST /api/v1/me/decorations/purchases`、`GET /api/v1/me/decorations`、`PUT /api/v1/me/decorations/equipped`、`DELETE /api/v1/me/decorations/equipped/{kind}`（头像框与专属头衔）。
- 周边商城：商品分类与列表 `GET /api/v1/commerce/storefront/categories`、`/products`、`/suggest`、`/products/{id}`；商品收藏 `GET /api/v1/commerce/favorites`、`GET /api/v1/commerce/favorites/contains`、`PUT/DELETE /api/v1/commerce/favorites/{id}`；购物车 `GET /api/v1/commerce/cart`、`POST/PUT/DELETE /api/v1/commerce/cart/items`；收货地址 `GET/POST/PUT/DELETE /api/v1/commerce/addresses`；结算试算与下单 `POST /api/v1/commerce/orders/quote`、`POST /api/v1/checkouts`；订单管理 `GET /api/v1/commerce/orders`、`/orders/{id}`、钱包支付 `/pay`、取消 `/cancel`、确认收货 `/receipt`。

## 媒体与下载

1. `GET /api/v1/media/session` 建立并合并 `Secure + HttpOnly` 的 `euframe_media` 媒体会话 Cookie（仅用于 `file.eqmemory.cn` 媒体网关绑定，绝非账号身份 Cookie）。
2. 游客（携带 `X-EUFrame-CSRF: 1` + `euframe_media`）与已登录 `Bearer` 会话的图片、音频及视频预览/下载统一调用控制面接口 `POST /api/v1/media/{id}/grants`（`PREVIEW` / `DOWNLOAD`），避免依赖浏览器专用的 `Sec-Fetch-Site` `/content` 直连策略。
3. 传输层严格按授权响应的 `credentials` 与 `headers` 隔离凭据：第一方媒体网关（`file.eqmemory.cn`）始终附带站点 `Origin/Referer` 以通过 Cloudflare 边缘防盗链规则，但仅在 `credentials=include` 时附带 `euframe_media` Cookie（已登录原生 `OPEN` 授权 `credentials=omit` 不带任何 Cookie 或账号令牌）；外部第三方直链不附带任何头信息。签名 URL 仅驻留短期传输授权，不进入展示模型、分享链接、日志或缓存键。
