# EYPA Material 3 设计规范

当前 Flutter 界面采用 Material 3 Twilight Lavender 配色。`lib/design_system/app_theme.dart` 是颜色、组件主题和字号的实现来源，浅色与深色主题均从 Material 3 色彩方案派生并覆盖品牌语义色。保留现有 EYPA Logo，使用系统无衬线字体和“视频”标签。

## 组件与布局

主导航：首页、社区、商城、消息、我的（消息图标根据实时未读私信与通知总数展示角标）。收藏位于“我的 → 我的收藏”（支持作品、帖子、商品三栏切换与默认收藏夹公开/私密开关），内容通行证、个性装扮、我的订单、隐私与拉黑位于“我的 → 常用服务”。窄窗口使用 NavigationBar，宽窗口使用可滚动 NavigationRail；判断实际可用宽度，不按操作系统或设备名称分类。手机资源列表通常为双列，窄窗口或大字体自动减少列数，宽屏最多四列；内容区域限制为 1240 logical pixels。

使用 Material 3 的 AppBar、SearchBar、TabBar、ChoiceChip、SegmentedButton、Card、ListTile、BottomSheet、Dialog、FilledButton、IconButton、SnackBar。保留默认交互反馈、焦点和键盘行为，图标按钮提供用途明确的 tooltip，不绘制另一套导航和输入控件。首页分类和社区筛选使用下划线 TabBar；分集等局部选择保留 ChoiceChip。

登录、注册和找回密码的品牌区使用现有高清图案 `eypa-mark.webp`（与原生图标原图字节一致），以 80 logical pixels、20 圆角居中展示，标题与说明居中。图片本身不叠加描边、阴影或外边距；表单保留最大宽度与滚动/键盘避让。

作品分享入口与点赞、收藏、评论放在同一操作栏：文章/图集在底部栏末尾，视频/音乐在简介操作栏末尾，视频评论页在底部栏提供分享。顶部作者栏和播放器不放分享按钮。Material 底部操作面板展示标题与公开链接，提供“系统分享”和“复制链接”。实际应用/联系人列表交给 [Android Sharesheet](https://developer.android.com/training/sharing/send) 与 [HarmonyOS Share Kit](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/share-system-share)；不绘制虚假的微信/QQ目标，也不把系统面板关闭误报为发送成功。复制明确提示结果；分享失败时原面板继续提供复制入口。

参考 [Flutter 自适应设计建议](https://docs.flutter.dev/ui/adaptive-responsive/best-practices)：按可用空间布局、限制过宽正文、保留列表状态并考虑不同输入方式。组件 API 以仓库锁定的 Flutter SDK 为准。

布局参考 [Material 3 顶部应用栏](https://m3.material.io/components/app-bars/overview)、[Flutter SearchBar](https://api.flutter.dev/flutter/material/SearchBar-class.html) 以及 [哔哩哔哩官方 App Store 截图](https://apps.apple.com/cn/app/id736536022) 的内容层次：紧凑顶部操作、横向分类、封面优先的双列列表和固定主导航。搜索展开方式遵循本项目用户要求，在当前顶部栏横向展开；不创建全屏搜索页面。使用当前 Material 3 Twilight Lavender 配色和 EYPA 素材。

## 品牌与可访问性

| 用途 | 浅色 | 深色 |
| --- | --- | --- |
| 页面背景 | #F3EFF8 | #0F0D13 |
| 低层表面（导航等） | #FFFFFF | #17151E |
| 卡片表面 | #FFFFFF | #211E29 |
| 高层表面 | #EAE3F1 | #2C2836 |
| 主文字 | #1D1B20 | #ECE6F2 |
| 次要文字 | #49454F | #C7C0D0 |
| 主强调 | #4F378B | #D0BCFF |
| 主强调容器 | #E9DDFF | #4F378B |
| 次强调 | #625B71 | #CCC2DC |
| 次强调容器 | #E8DEF8 | #3A334A |
| 第三强调 | #7D5260 | #EFB8C8 |
| 错误 | #BA1A1A | #FFB4AB |

成功、警告和评分颜色由 `EypaSemanticColors` 提供。卡片主要依靠表面层级和间距区分，避免大量阴影、装饰口号和非系统字体。主要点击目标至少 48 logical pixels；内容和表单覆盖 2 倍字号布局测试。

资源封面保持 16:9，解码宽度按实际卡片宽度及像素密度计算并设上限。封面下显示两行标题、圆形作者头像和作者名，头像使用同一受控图片缓存；封面内的眼睛图标表示浏览量。列表卡片使用留白区分，不加外围描边。图集使用 PageView / InteractiveViewer。聊天、长评论及正文可滚动，表单在键盘出现时可滚动到提交动作。列表失败提供局部重试，已有内容不因普通刷新失败消失。

## 页面约定

- 手机首页顶部仅显示页面标题与右上角搜索图标，不显示 Logo 或常驻搜索框。点击搜索图标后，在原顶部栏用 300 ms 从右向左展开 SearchBar，结束后自动聚焦；取消时用 220 ms 收拢，分类行随动收起/恢复。系统减少动画设置下直接完成切换，输入 400 ms 防抖搜索；提交收起键盘，清除按钮保留输入焦点，取消或系统返回关闭搜索并恢复之前的分类。切换主导航后隐藏页面不能截获返回或键盘焦点。Logo 仍用于宽屏导航、品牌和账号页面。
- 详情布局以用户提供的哔哩哔哩视频页、小红书图文页截图为参考。视频页固定播放器（位于标题、选集与介绍之前），控制条叠放在画面下方，支持分集弹幕滚动叠加、弹幕开关、弹幕发送与在看人数展示；播放器下使用简介/评论 TabBar，切换保留同一个播放器。简介按作者关注、可展开标题与说明、浏览日期、点赞/收藏/评论、选集和相关推荐排序；只在评论页显示底部输入入口，避免重复互动栏。图文页使用作者顶栏、图片 PageView 与页码、标题正文和底部“说点什么”及互动计数，点击图片进入放大查看。没有媒体的文章直接呈现标题正文。正文 16 px / 1.65 行高，HTML 标题统一为 19/17 px，支持目录表情短码行内渲染与受限隐藏内容提示块。
- 评论发布、回复与编辑共用贴合键盘的底部编辑区，使用 [Material BottomSheet](https://api.flutter.dev/flutter/material/showModalBottomSheet.html) 和 [viewInsets](https://api.flutter.dev/flutter/widgets/MediaQueryData/viewInsets.html) 处理键盘区域。多行输入不加外描边，右下角为发送/保存，右上角提供展开和收起；回复显示对象及一行原评论摘要。正文较长时输入区独立滚动，窄横屏允许整体滚动以触达发送按钮；展开保留光标与文字。暂时收起后保留当前评论页内存草稿，发送失败保留内容，成功清空对应草稿，换账号或退出该评论页清空。系统键盘可输入普通表情；本轮不增加无接口支持的图片、语音或用户提及控件。
- 社区按最新、热门、精华筛选。讨论详情、评分和评论使用真实接口；未开放的发帖能力不提供假入口。
- 消息页使用左对齐的「私信 / 通知」下划线 TabBar；两个列表各自保留滚动位置，通知首次打开时才加载。会话采用无外框的 ListTile：48 logical pixels 头像、未读圆点、姓名与时间、单行摘要；大字体时将时间移到姓名下方并允许摘要换行。通知分类对应实际服务器契约，「全部标为已读」只在通知页显示。发送中禁止重复提交，失败保留草稿。
- 个人页背景图高度调整为上一版的一半：可用宽度的 40%，限制在 100–180 logical pixels。头像中心仍落在背景与资料区交界处。大字体优先保证内容完整，资料区允许自然增高。统计区的“作品”是唯一作品入口；设置仅位于右上角，下面保留“我的收藏”和退出登录。关注、私信、举报、退出均走共享业务。
- 登录、注册和重置密码使用同一表单流程，提交与验证码发送具有独立状态。安全存储失败不能显示登录成功。
- 下载说明明确权限、配额及中断后再次计次的可能性，文件交由系统选择位置。

外观支持跟随系统、浅色、深色；原生宿主在本地保存手动选择的主题与阅读偏好。离线预览始终显示标识，不伪造账号操作或播放结果。

## 桌面图标与系统栏

桌面显示名称统一为 EYPA，Android 与 HarmonyOS 的开发应用标识和签名隔离不变。HarmonyOS 的 AppScope 和 EntryAbility 改用现有 Android 自适应图标的无预裁剪画布素材，由桌面处理圆角，避免把带透明外边距的圆角 Logo 再次缩放。Flutter 页面继续使用原品牌 Logo。

HarmonyOS 启动页使用系统增强启动页 `startWindow`，由系统选择展示区域并保持宽高比。专用 SVG 包装现有 `eypa_launcher.webp`，图案字节保持原样；256 单位画布内为 176 单位的圆角图标，保留适量留白和轻微阴影，使手机端的可见比例接近用户提供的参考图。旧系统通过 `startWindowIcon` 使用同图案的 432 px 简易启动页资源，保留原有最低系统版本。白色启动背景保持不透明，不增加启动等待或 Flutter 覆盖层。素材由 `node tools/generate_start_window.cjs` 确定性生成；相关系统规则参考 [OpenHarmony 启动页配置](https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/windowmanager/launch-page-config.md)。

应用统一启用 edge-to-edge，系统状态栏与导航栏透明，由 Flutter 将页面或底部 NavigationBar 的背景延伸至手势区域，避免系统额外铺白色背景。全局 AppSystemUi 随主题更新指示图标：浅色背景用深色，深色背景用浅色；视频页顶部保留浅色图标以适配黑色播放器。保留 SafeArea，使按钮和内容避开系统手势与屏幕开孔；键盘出现时由系统输入法绘制其底部区域。
