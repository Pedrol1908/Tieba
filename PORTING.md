# 贴吧 Lite iOS 移植核对

对应 [Android 1.8.9 · 44c09b4](https://github.com/Aur5411/TiebaApp/tree/44c09b4d2aff530d4629367ec7613922f12603a9) 和 [SwiftUI 预览版 8 · b389e7c](https://github.com/Pedrol1908/Tieba/tree/b389e7c8843ca01ae8e555d64788004d8ed89c3a)。版本号取自 application.properties。上游 Android 目录原样保留，iOS 使用独立的 SwiftUI、Foundation、AVKit、PhotosUI 和 Charts 实现。

## 下载与验证

[下载未签名 IPA](https://github.com/Pedrol1908/Tieba/releases/download/ios-v1.8.9-8/Tieba-unsigned.ipa) · [SHA256SUMS](https://github.com/Pedrol1908/Tieba/releases/download/ios-v1.8.9-8/SHA256SUMS) · [构建记录](https://github.com/Pedrol1908/Tieba/actions/runs/48926916970)

- iPhone / iPad，iOS 27.0 起，Xcode 27.1、iOS SDK 27.1、arm64。没有内置个人证书、描述文件或登录状态。安装前需要自己的有效签名。
- 公开下载复核为 1,329,684 字节。SHA-256 为 `5855d18f049adfa2f9648b37d5cdd994e502ca751c7d3694e76efaede7650719`。
- Tools/verify_ipa.py 校验 ZIP 完整性、可执行权限、Mach-O CPU 与平台、最低版本、SDK、标识、协议表、资源和许可证。
- [Swift 游客联网记录](https://github.com/Pedrol1908/Tieba/actions/runs/48924465877)中推荐 12 条、热榜 30 项、搜索建议 10 项。吧首页返回 12 帖和 58 个后续 ID，分批追加 30 帖。打开原帖收到 14 个楼层和 30 条楼中楼。数量只对应本次响应。
- 另用上游协议独立核对了个人资料、用户主题、热帖、吧资料、吧务、吧规、等级和成员响应。游客访问关注的吧时服务端有登录限制。部分网络访问网页搜索接口可能超时。
- 未使用真实账号发布内容、上传头像、签到或执行管理操作。未用实体 iPhone 安装或验证后台唤醒。下面的对应关系记录代码范围，不代表每项均通过交互测试。

## 页面对应表

第一列为 app/src/main/java/com/huanchengfly/tieba/post/ui/page 下的相对路径，省略 Page.kt 后缀。两个同名查人页面分开核对。运行 `python3 Tools/audit.py` 可检查上游页面是否遗漏，及对应 Swift 文件、协议路径和消息是否存在。

| 上游页面 | iOS 文件 | 对应行为与边界 |
| --- | --- | --- |
| main/Main, main/explore/Explore | App.swift, Feeds.swift | SwiftUI 标签栏、首页分区、账号状态和深链。 |
| main/explore/personalized/Personalized, main/explore/concern/Concern, main/explore/hot/Hot | Feeds.swift, Repository.swift | 推荐、关注动态、热帖、分类。关注需登录。 |
| main/home/Home | Discovery.swift | 进吧、固定、最近访问、热度/新旧/等级/名称排序。 |
| hottopic/list/HotTopicList, hottopic/detail/TopicDetail | Feeds.swift, Repository.swift | 热榜、话题详情及翻页。详情依赖百度网页接口。 |
| forum/Forum, forum/threadlist/ForumThreadList, forum/generaltablist/GeneralTabList | Feeds.swift, Repository.swift | 吧页、精品分类、分批加载、排序、服务端下发的通用栏目。 |
| forum/detail/ForumDetail, forum/rule/ForumRuleDetail | ForumTools.swift | 简介、吧规、吧务团队、成员与等级。 |
| forum/searchpost/ForumSearchPost, search/Search, search/forum/SearchForum, search/thread/SearchThread | Discovery.swift, Repository.swift | 搜索历史、搜索建议、吧内检索、主题或全部、排序。搜吧以建议和直达为主。 |
| search/user/SearchUser, searchuser/SearchUser | Discovery.swift, Profile.swift | 昵称检索和 5–12 位 UID、分享文案、游客查人。复制后使用系统粘贴按钮。 |
| thread/Thread, subposts/SubPosts | ThreadView.swift, Comments.swift | 楼层和楼中楼、只看楼主、倒序、按页或楼层跳转、回复锚点、投票、富文本及媒体。删除入口限本人。 |
| dialogs/CopyDialog | Comments.swift, Feeds.swift | 系统文字选取、复制与分享。 |
| threadstore/ThreadStore | Feeds.swift, ThreadView.swift, Transport.swift | 远端收藏、移除收藏、收藏到楼层、阅读偏好。需账号验证。 |
| reply/Reply | AccountActions.swift, Transport.swift | 发主题、回复、楼中楼、草稿、尾巴、常用表情、图片分块上传。图片重新编码为 JPEG。未集成全部自定义表情和验证挑战。 |
| login/Login, settings/account/AccountManage | AccountActions.swift, Profile.swift | 百度网页登录、校验、钥匙串、多账号切换和移除。没有复制登录凭据入口。 |
| main/notifications/Notifications, main/notifications/list/NotificationsList | Profile.swift, Refresh.swift | 回复、提及、赞、未读提示和可选后台检查。受系统权限与服务端限制。 |
| main/user/User, toolbox/Toolbox, user/UserProfile | Profile.swift, ForumTools.swift | 我的贴吧、用户卡片、个人资料编辑、社交和内容入口。吧务入口可浏览团队信息，管理员专属处理未完整覆盖。 |
| user/fanslist/FansList, user/followlist/FollowList, user/likeforum/UserLikeForumList, user/likeforum/UserLikeForum | Discovery.swift | 关注、粉丝、关注的吧、列表内筛选和分页。 |
| user/post/UserPostList, user/post/UserPost | Repository.swift, Feeds.swift | 主题、回帖、回帖定位。可选 eztb 镜像以 cid 优先定位。默认不开启。 |
| analysis/PostAnalysis | Analysis.swift, AnalysisView.swift | 发言检索、活跃时间、贴吧分布、中文二元和三元词频，按上游 70% 规则去重。 |
| history/History, history/list/HistoryList | Settings.swift, App.swift | 帖子、访问贴吧、搜索记录、删除与无痕。历史在本机共享。 |
| settings/Settings, settings/about/About | Settings.swift, App.swift | 只读模式、发布风险提示、版本信息、许可和致谢。 |
| settings/block/BlockSettings, settings/block/blocklist/BlockKeyword, settings/block/blocklist/BlockList | Settings.swift, Models.swift | 关键词、用户、贴吧、本地屏蔽、视频与置顶过滤。远端黑名单管理不完整。 |
| settings/habit/HabitSettings, settings/nav/MainNavSettings | Settings.swift, Discovery.swift | 排序、阅读偏好、双列、首页栏目和底栏顺序。 |
| settings/custom/CustomSettings, settings/theme/AppTheme, MonetTest | Settings.swift, Components.swift | 明暗、强调色、顶栏和字号。Android 壁纸取色、主题图标和 Monet 测试页没有直接移植。 |
| settings/more/MoreSettings, webview/WebView | Settings.swift, AccountActions.swift, App.swift | 缓存清理、版本链接。登录用非持久 WKWebView，站内解析部分链接，其余交给系统浏览器。 |
| settings/oksign/OKSignSettings, settings/oksign/OKSignBlacklist | ForumTools.swift, Refresh.swift | 排除列表、延迟、批量签到、失败停止、每日签到和小组件来源参数。奖励由服务端决定。 |

## 其他差异

- 上游图片查看器的入口分散在帖子和回复组件中。iOS 用 Components.swift 和 Comments.swift 提供大图切换、缩放、存图及音视频。尚未覆盖全部动态图、表情包和播放场景。
- 安全模式默认启用。第三方回帖镜像、后台签到及消息检查默认关闭。iOS 按系统调度运行后台任务，不保证准点执行。Android 前台服务、快捷设置磁贴和电池优化白名单未照搬。
- 贴吧接口可能随时调整、要求重新登录或验证码。请先确认实际写入结果再重试。没有进行完整的真机、弱网、长时间运行和多账号回归，不能保证没有缺陷。
