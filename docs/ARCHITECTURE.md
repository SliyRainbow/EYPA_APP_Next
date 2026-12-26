# 共享 Flutter 架构

## 边界

Android、HarmonyOS 与 iOS 预开发宿主共用 lib 中的页面、状态和业务。Kotlin、ArkTS 和 Swift 分别实现平台能力。

~~~mermaid
flowchart TB
  APP["app / 依赖组装与导航"] --> VIEW["features / Material Views"]
  VIEW --> VM["features / ViewModels"]
  VM --> PORT["domain / Repository 接口与不可变模型"]
  NEXT["data/next / DTO、Cookie、游标与 STOMP"] -. implements .-> PORT
  NEXT --> HTTP["core/network / HTTPS"]
  VM --> SESSION["core/auth / Session"]
  SESSION --> ACCOUNT["AccountRepository"]
  SESSION --> STORE["platform/credentials / TokenStore"]
  PLAYER["platform/playback / PlaybackAdapter"] --> TRANSPORT["共享流式媒体传输与授权"]
  DOWNLOAD["core/downloads / 一次性下载"] --> FILE["platform/files / FileStore"]
  STORE --> HOST["Android / HarmonyOS / iOS"]
  FILE --> HOST
~~~

domain 仅含 Dart 模型与业务接口，不包含 JSON 工厂、Flutter、端点字符串、鉴权头或页面类。data/next 将已核对的 NEXT 响应、五类作品、Cookie 会话与不同分页协议转换成稳定模型。features 不导入具体后端实现；STOMP 帧留在适配层，WebSocket 平台能力留在 platform/messaging。

app_dependencies.dart 是依赖组装入口。app_router.dart 在入栈时组装页面依赖，商城页面在 initState 创建自己的 ViewModel。页面离开时释放模型，route builder 重建不会创建新的播放器。组件只接收所需模型、图像缓存和类型明确的导航回调。

遵循 [Flutter 架构建议](https://docs.flutter.dev/app-architecture/recommendations) 的职责分离、Repository、ViewModel、不可变模型与依赖注入。按当前规模保留构造函数注入和 ChangeNotifier，不引入额外状态框架、代码生成、多包工程或逐方法转发的 UseCase 层。

## 文件与命名

- XxxScreen / XxxSheet / XxxDialog：布局、输入、导航及组件生命周期。
- XxxViewModel：读取状态、命令互斥、失败提示、身份变化和旧响应隔离。
- XxxRepository：domain 中的后端无关业务接口。
- NextXxxRepository：已核对 NEXT Spring Boot/Nuxt 源码的具体适配器。
- xxx_mapper.dart：外部字段转换；不能被页面导入。
- platform：宿主能力边界，不在页面检查 Platform.isAndroid/isOhos。

实体的字段不可变，列表复制为不可修改列表；操作结果生成新实体。分页视图使用只读列表视图，避免每次 getter 都复制整个已加载列表。

## 商城与会话

商品详情、购物车、结算和订单详情复用 SessionViewModel。身份变化会使旧请求失效。购物车按当前身份重新读取，旧结算页和订单详情清空私人信息并停止接受操作。提交时冻结商品、地址及报价。结算路由接收整组回执后，单笔进入订单详情，多笔展示全部订单入口。未知订单状态只允许刷新，协议枚举由 data/next/next_enum_codec.dart 转换。

结算、装扮和通行证的购买请求共用 NextClient.purchase。当前会话内最多保留 32 笔结果未确认的请求摘要及其幂等键。请求体和账号凭据不会写入此记录。明确拒绝或收到完整回执后结束该次操作。其余情况保留原键，等待用户核对结果后手动重试。记录仅在内存中有效，切换身份或进程重启后须先核对已有订单和权益。该策略不适用于下载。

## 数据与查询

ResourceRepository.recommendations、page、favorites、authorPosts 返回 PageSlice；所有“还有下一页”的判断属于适配层。首页推荐独立于分类/搜索，用同一浏览会话的随机种子分页，刷新时换序；游标与编号分页留在适配器中，明确使用服务端 hasMore/last；搜索必须选择一种内容类型。首页搜索做 400 ms 防抖，分类查询合并并缓存，列表按需分页、增量维护 ID 集合去重、失败原页重试。改变筛选条件立即隔离旧结果并回到列表顶部；普通刷新失败保留已有内容。资源网格在布局完成后检查剩余距离，短页及视口放大也能续载；错误或连续两页没有新增项目会暂停自动请求，保留手动继续。

作品详情可以先于点赞与收藏状态展示。互动状态未知时禁止写入，获取失败时提供独立的重试入口。详情请求合并，缓存最多 30 个资源，按身份代际隔离；身份改变和相应写操作使缓存失效。个人资料不对每个资源卡片额外查询，优先使用列表携带的作者摘要。正文采用安全 HTML 渲染和统一图片管道，移除执行型节点。

没有客户端数据库、全站预加载或后台无限轮询。服务端 SQL 的索引和查询计划属于服务端工程，客户端不会通过扩大页大小或下载完整结果来绕过慢查询。已观察到的服务端边界见 API_CONTRACT.md。

## 会话与平台存储

Session 只依赖 AccountRepository 和 TokenStore。OAuth 2.0 授权码 + PKCE（S256）换取的 Bearer/Refresh 令牌对与到期时间编码在适配层，系统浏览器唤起与自定义协议回调通过平台 OAuthLauncher 插件桥接；共享会话不解析 JWT，续期旋转合并。登录必须先完成平台安全写入，再公开已登录状态；写入、清除按序执行。晚到的恢复结果或恢复失败不能覆盖新的登录。

ScopedTokenStore 将凭据与后端类型、API origin 一起保存在平台安全存储中。没有命名空间的旧凭据需要重新登录，不会被猜测所属环境并发往新地址。Android 使用 Keystore/AES-GCM、HarmonyOS 使用 Asset Store、iOS 使用 Keychain；不可用时 fail closed。

SessionViewModel 统一身份通知。私有列表、通知详情、聊天内容和草稿在身份变化时清除；每个异步命令校验代际后才提交 UI 状态。禁止把令牌放入展示模型、日志、URI 或缓存 key。

CommentsViewModel 按当前资源、账号与新评论/回复/编辑目标保留最多八份内存草稿，每份最多 4000 个字素；不写磁盘。文本控制器只属于 CommentEditor，编辑时更新草稿不通知整张评论列表。提交仍是单次写请求；列表刷新失败不会把已成功提交的评论作为待重发草稿。身份变化同时清空草稿和活动输入控件，过期回包不能影响下一账号的新草稿。每个评论模型同时只允许一个编辑区，发送中阻止重复点击与关闭。

## 滚动与播放

瀑布流缓存每项的最高已达底边和每 32 项的列高快照。滚动时二分定位首个可能可见的元素。跳入未测量的远端时用已测行高估算起点，再布局附近的内容。变高卡片的远距离跳转位置属于估算值。歌词区从当前行向前、向后惰性构建，播放进度单独驱动时间轴。

历史弹幕以两分钟为一个播放区段，前后留有重叠。每次请求最多读取 4 页共 2,000 条，配合最近 500 条实时弹幕，按分集和消息 ID 去重。拖动时合并中间请求。房间断线后有限次退避重连，关闭房间后回收晚到的连接。

音乐允许随应用切换到后台。离开详情页时，只有已初始化且正在播放的音乐才交由 BackgroundMusic 持有。主界面可暂停、继续、切歌或停止。新媒体打开、换号、退出登录和应用销毁都会释放旧后台播放器。视频沿用插件的后台暂停策略。系统控制中心的会话由各宿主实现，播放控制仍通过共享适配器执行。

## 媒体与文件

NextMediaGateway 隔离媒体会话、`/api/v1/media/{id}/grants` 授权与受控跳转；MediaAccessCoordinator 仅管理后端无关的短期授权租约。图片与音视频租约分开合并；匿名和登录态的受控图片、音视频都使用 PREVIEW 授权，保留服务器权限检查。图片压缩字节缓存 48 MiB，Flutter 解码缓存保持 48 MiB / 150 项，painting key 为不含凭据/URL 的 opaque 身份及解码宽度。图片最多 4 项并发、128 项排队、512 项元数据；当前图优先，共享消费者离开时仅取消无人使用的待执行任务，已完成图及有效解码帧可复用。身份改变、授权过期及失败隔离旧像素，后台页释放待执行兴趣并保持已绘制帧用于转场。应用组装层给播放器注入图片暂缓回调：准备期间取消未完成的图片响应，就绪、失败或销毁时恢复，避免图片争用首播传输资源；该行为只用于图片预览 GET。原生播放器通过不可猜测的 loopback 路径流式转发 Range，退出和销毁关闭旧来源，不生成整段视频临时文件。

主动保存使用独立 DownloadGateway，不复用预览字节。先选择系统保存位置，再请求 NEXT `POST /api/v1/media/{id}/grants`（`purpose: DOWNLOAD`），并只对返回授权发送一次 GET；授权请求携带同一媒体 Cookie（`euframe_media`）并接受安全更新。每次平台写入最多 64 KiB；取消、异常、身份变化中止传输并请求清理未完成文件。没有自动续传或重放；额度仍由服务端判定。Android 与 HarmonyOS 由宿主文件插件写入。iOS 预开发宿主用系统目录选择器取得授权，串行写入临时文件，成功才更名，失败则清理，不覆盖已有同名文件。

HTTPS 和域名边界在网络入口校验；REST 与媒体传输不自动跟随重定向；凭据仅按授权和目标域名附加，跨域不转发账号 Cookie。接口 JSON 最大 8 MiB；图片和握手分别有独立响应上限。已识别的凭据查询参数不展示、复制或用于公共图片缓存键。

## 作品分享

作品分享使用 Resource.publicUrl，NEXT 各作品类型的规范页面路径由适配器提供。features 通过注入的 ShareService 调用平台能力，不拼接网站路由、不读取平台类型。系统分享只接收公开页面链接和有长度上限的标题；Clipboard 复制由共享界面处理。Android、HarmonyOS、iOS 的系统面板实现分别留在各自宿主，不新增分享插件依赖；平台不可用时保留复制入口。系统面板打开/取消不等于内容已发送，不显示虚假的分享成功提示。

## 后端替换

当前已按真实 Spring Boot 契约组装 data/next，不保留旧站回退。后续业务契约变化需要同步领域接口、适配器与离线契约测试；作品评论与论坛回复不能混用 ID。没有普通用户端点的操作用能力控制隐藏，而不是调用管理接口。

现阶段不虚构未来端点或保留返回假成功的适配器。业务语义和媒体交付协议本身改变时，需要显式调整相关接口与契约测试；不能承诺任何后端变化都完全不改共享逻辑。test/architecture_test.dart 防止 NEXT 路由与会话字段渗入 domain/features。
