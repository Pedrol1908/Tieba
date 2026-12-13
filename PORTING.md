# 贴吧 Lite iOS 移植核对

本次核对的上游版本为 [Android 1.9.1 · 7fd9119](https://github.com/Aur5411/TiebaApp/tree/7fd91199a3ff049e0954bb04f5fc9a1b2fd0992d)，最近一次已验证的构建为 [SwiftUI 预览版 20 · 854cabf](https://github.com/Pedrol1908/Tieba/tree/854cabfa55714a6cbc1f1d74af43000286971512)。Android 的 app 目录与上游相同。iOS 使用 SwiftUI、Foundation、AVKit、PhotosUI、Charts 和 App Intents。

## 下载与验证

[下载未签名 IPA](https://github.com/Pedrol1908/Tieba/releases/download/ios-v1.9.1-20/Tieba-unsigned.ipa) · [SHA256SUMS](https://github.com/Pedrol1908/Tieba/releases/download/ios-v1.9.1-20/SHA256SUMS) · [构建、联网及模拟器记录](https://github.com/Pedrol1908/Tieba/actions/runs/49062827516)

- iPhone / iPad，iOS 27.0 起，Xcode 27.1、iOS SDK 27.1、arm64。IPA 不带个人证书、描述文件或登录状态。安装前需要自己的有效签名。
- 文件大小 2,060,435 字节。SHA-256 为 `e47c409784cffd6b44c1bc4ee8950ad339be7d70b37486a5ea248d0afd44663f`。
- Tools/verify_ipa.py 检查压缩包、可执行权限、Mach-O 架构与平台、最低版本、SDK、标识、协议和表情资源、许可证、深链配置以及 iPhone 和 iPad 的主图标与备用图标声明。
- 326 个 proto 源文件生成 360 个消息定义和 25 个接口。Swift 测试包含消息往返、损坏数据、64 位游标、权限检查、旧版数据兼容和请求参数。协议表收录也包括上游遗留接口，不能由此推断每个接口都在使用。
- 本次 20 项 Swift 游客检查均收到预期数据。首页推荐 11 条、热榜 30 项、搜索建议 10 项。吧首页 12 帖及 58 个后续 ID，分批追加 29 帖。原帖 14 个楼层、30 条楼中楼，按 ID 再次找到了目标回复。
- 图片接口报告整帖 14 个位置，本次按图片 ID 去重后解析出 12 张并匹配了当前图片。复核同一公开帖时，第 4 和第 9 项使用了之前出现过的图片 ID。因此编号可能跳号，相同图片在不同楼层重复出现时只能定位到保留的那次。9 张有默认名称且需要联网加载的表情均返回 PNG。
- 同批检查还包含用户资料、吧资料、吧规、吧务、等级、成员、热帖、全站搜帖、话题详情、吧内搜索、搜吧和搜人。返回数量仅代表这次请求。网络探测日志会分别标记未返回数据和网络不可用。
- 在运行 iOS 27.2 的 iPhone 17 模拟器上通过 12 个页面的启动、进程存活和非空白截图检查，逐页复核了首页、吧页、帖子、楼中楼、查人、设置、颜色与背景、图标选择、主题色阶、回复表情、吧内搜索和图集。此检查使用 Debug 版，设备 IPA 为单独编译的 Release 版。
- 公开下载的 IPA 和 SHA256SUMS 已分别与构建产物比对。未签名安装包不含调试预览标记、嵌入证书或登录资料。
- 未使用真实账号发帖、上传头像、签到、投票或执行管理操作。未用实体 iPhone 安装、验证后台唤醒或长时间运行。下表记录实现与差异，页面清单核对无法替代交互测试。

## 第 20 版核对要点

- 修复了从楼层打开图集后无法向前翻页的问题。之前沿用楼层内的图片序号，现在按图片 ID 查询整帖序号。回归测试覆盖两种序号不一致、锚点不匹配、去重、屏蔽和加载到末尾。
- 主题和回复的举报入口只打开百度官方网页。离线测试校验跳转域名，未向平台提交举报。
- 多账号分开记录自动签到日期，切换账号时停用原账号的自动签到与通知。需要真机验证跨天、切号和后台调度。
- 已为上游 54 个页面、18 个清单入口和 25 个 Protobuf 接口建立对照。它们是源码清单，不能当作交互验收通过率。

## 页面对应表

第一列为 app/src/main/java/com/huanchengfly/tieba/post/ui/page 下的相对路径，省略 Page.kt 后缀。两个同名查人页面分开核对。运行 `python3 Tools/audit.py` 可检查上游页面是否遗漏，及对应 Swift 文件、协议路径和消息是否存在。

| 上游页面 | iOS 文件 | 对应行为与边界 |
| --- | --- | --- |
| main/Main, main/explore/Explore | App.swift, Feeds.swift, Shortcuts.swift | SwiftUI 标签栏、首页分区、账号状态和深链。 |
| main/explore/personalized/Personalized, main/explore/concern/Concern, main/explore/hot/Hot | Feeds.swift, Repository.swift | 推荐、关注动态、热帖、分类和按帖子 ID 匹配反馈原因的「不感兴趣」入口。关注与反馈需登录。 |
| main/home/Home | Discovery.swift | 进吧、固定、最近访问、热度/新旧/等级/名称排序。 |
| hottopic/list/HotTopicList, hottopic/detail/TopicDetail | Feeds.swift, Repository.swift | 热榜、话题详情及翻页。详情依赖百度网页接口。 |
| forum/Forum, forum/threadlist/ForumThreadList, forum/generaltablist/GeneralTabList | Feeds.swift, Repository.swift | 吧页、精品分类、分批加载、排序、服务端下发的通用栏目。 |
| forum/detail/ForumDetail, forum/rule/ForumRuleDetail | ForumTools.swift | 简介、吧规、吧务团队、成员与等级。 |
| forum/searchpost/ForumSearchPost, search/Search, search/forum/SearchForum, search/thread/SearchThread | Discovery.swift, Repository.swift | 搜索历史、搜索建议、吧内检索、主题或全部、排序。精确和模糊匹配兼容字典、数组两种响应。全站与吧内使用各自的排序编号。 |
| search/user/SearchUser, searchuser/SearchUser | Discovery.swift, Profile.swift | 昵称检索和 5–12 位 UID、分享文案、游客查人。复制后使用系统粘贴按钮。 |
| thread/Thread, subposts/SubPosts | ThreadView.swift, Comments.swift, Gallery.swift | 楼层和楼中楼、只看楼主、倒序、按页或楼层跳转、回复锚点、投票、富文本及媒体。举报入口按楼层 ID 请求官方页面，由用户在网页确认。删除主题限本人。本人或楼主可在确认后请求删除回复，由服务端判断权限。 |
| dialogs/CopyDialog | Comments.swift, Feeds.swift | 系统文字选取、复制与分享。 |
| threadstore/ThreadStore | Feeds.swift, ThreadView.swift, Transport.swift | 远端收藏、移除收藏、收藏到楼层、阅读偏好。需账号验证。 |
| reply/Reply | AccountActions.swift, Transport.swift, Emoticons.swift | 发主题、楼层和楼中楼回复、文字草稿、尾巴、表情、收藏图片及分块上传。相册图转 JPEG，收藏表情用静态 PNG。验证挑战需回官方页面完成。 |
| login/Login, settings/account/AccountManage | AccountActions.swift, Profile.swift | 百度非持久网页登录、手动和前台校验、钥匙串、多账号切换和移除。没有复制登录凭据入口。 |
| main/notifications/Notifications, main/notifications/list/NotificationsList | Profile.swift, Refresh.swift | 回复、提及、按事件 ID 翻页的赞、楼中楼定位、未读提示和可选后台检查。受系统权限与服务端限制。 |
| main/user/User, toolbox/Toolbox, user/UserProfile | Profile.swift, ForumTools.swift | 我的贴吧、用户卡片、个人资料编辑、社交和内容入口。可编辑昵称、性别、简介、头像，分别设置关注、互动和私信权限。吧务页可浏览团队信息，没有额外的管理员控制台。 |
| user/fanslist/FansList, user/followlist/FollowList, user/likeforum/UserLikeForumList, user/likeforum/UserLikeForum | Discovery.swift | 关注、粉丝、关注的吧、列表内筛选和分页。 |
| user/post/UserPostList, user/post/UserPost | Repository.swift, Feeds.swift | 主题、回帖、回帖定位。可选 eztb 镜像以 cid 优先定位。默认不开启。 |
| analysis/PostAnalysis | Analysis.swift, AnalysisView.swift | 发言检索、活跃时间、贴吧分布、中文二元和三元词频，按上游 70% 规则去重。 |
| history/History, history/list/HistoryList | Settings.swift, App.swift | 帖子、访问贴吧、搜索记录、删除与无痕。历史在本机共享。 |
| settings/Settings, settings/about/About | Settings.swift, App.swift | 只读模式、发布风险提示、版本信息、许可和致谢。 |
| settings/block/BlockSettings, settings/block/blocklist/BlockKeyword, settings/block/blocklist/BlockList | Settings.swift, Models.swift | 文字和正则规则、用户 ID 和用户名、本地屏蔽贴吧、视频和置顶过滤。账号级限制在用户资料页单独管理。 |
| settings/habit/HabitSettings, settings/nav/MainNavSettings | Settings.swift, Discovery.swift | 排序、阅读偏好、双列、首页栏目和底栏顺序。 |
| settings/custom/CustomSettings, settings/theme/AppTheme, MonetTest | Settings.swift, Components.swift, Appearance.swift, ThemePalette.swift | 明暗、强调色、顶栏、字号、自选照片取色、透明度和模糊。主题色阶页按上游的五组、每组十三档展示和复制色值。iOS 无法读取系统壁纸，使用应用主题色和 CIE L\* 色阶，颜色会与 Android Monet 不同。 |
| settings/more/MoreSettings, webview/WebView | Settings.swift, AccountActions.swift, App.swift | 缓存清理、版本链接。登录用非持久 WKWebView，站内解析部分链接，帖子网页可选应用内 Safari 或系统浏览器。 |
| settings/oksign/OKSignSettings, settings/oksign/OKSignBlacklist | ForumTools.swift, Refresh.swift | 排除列表、延迟、批量签到、失败停止、每日签到和小组件来源参数。奖励由服务端决定。 |

## Protobuf 接口使用情况

25 个接口均有请求和响应定义，当前 Swift 代码调用其中 21 个。其他功能还使用 JSON 表单和网页接口。下表中的“游客”指构建脚本能在未登录时探测的流程。

| 接口 | 用途和验证边界 |
| --- | --- |
| Personalized, HotThreadList, TopicList, SearchSug | 推荐、热帖、热榜、搜索建议。游客检查可读。 |
| FrsPage, ThreadList, PbPage, PbFloor | 吧内分页、追加帖子、楼层和楼中楼。游客检查包括按回复 ID 二次查询。 |
| GetForumDetail, ForumRuleDetail, GetBawuInfo, GetMemberInfo, GetLevelInfo | 吧资料页签。游客检查响应是否有数据，未逐个点击成员。 |
| Profile | 用 friend_uid 查询公开资料，使用返回的用户 ID 获取后续数据。 |
| GeneralTabList, UserPost | 服务器下发栏目、用户发言。受对应吧和用户的可见性设置限制。 |
| UserLike, AgreeMe, GetUserInfo | 关注动态、收到的赞、账号资料补全。需要登录，赞通知用构造数据测试翻页。 |
| AddPost, AddPollPost | 回帖和投票。用本地数据检验请求封装与只读保护，未向真实账号提交。 |
| ForumGuide, ForumRecommend, GetHistoryForum, GetUserByTiebaUid | 保留定义，当前没有调用。关注的吧使用上游当前的 JSON 入口，访问记录保存在本机。查人按上游 SearchUserViewModel 使用 Profile。 |

## AndroidManifest.xml 入口

这些入口不都属于 Compose 页面。Tools/audit.py 另行核对清单中的 Activity、入口别名、服务、接收器和内容提供器。

| Android 清单名称 | iOS 处理 |
| --- | --- |
| .MainActivityV2, .activities.MainActivity | SwiftUI 主应用和 NavigationStack。兼容 tblite 与 tieba-lite 两种 URL scheme。 |
| .MainActivityIconThemed, .MainActivityIconInvert, .MainActivityIconOld | 设置中的应用图标页可选择默认、主题、反色或经典图标。使用系统的备用图标接口，主题图标使用上游的固定颜色。可用性受设备和系统设置限制。 |
| .activities.AppFontSizeActivity, .activities.TranslucentThemeActivity | 设置里调整字号，选照片作背景，设置透明度、模糊和主题色。 |
| .ui.page.photoview.PhotoViewActivity | 大图切换、缩放、保存、分享、收藏表情。对带贴吧、帖子及图片 ID 的内容，使用 picpage 查询前后图片、读取原图和定位所在楼层。接口失败或当前图片不匹配时保留本地列表。 |
| .ui.page.user.edit.EditProfileActivity, com.yalantis.ucrop.UCropActivity | 个人资料、系统选图和头像裁切。支持缩放、拖动和圆形预览，点保存修改后才上传。 |
| .activities.OKSignActivity, .services.OKSignTileService | 用 iOS 快捷指令打开签到页面。不会通过外部链接直接提交签到。 |
| .services.OKSignService, .receivers.BootCompleteSignReceiver, .receivers.AutoSignAlarm | 由 iOS 后台刷新和前台检查替代，系统决定后台唤醒时间。 |
| .services.NotifyJobService | 需主动开启后台消息检查并允许本地通知。 |
| androidx.core.content.FileProvider, androidx.startup.InitializationProvider | 使用 iOS 系统分享、照片框架和应用生命周期。 |

## 使用边界

- 默认安全模式拦截社区写入。第三方回帖镜像、后台签到和消息检查均默认关闭。签名改变钥匙串访问组时，旧账号可能需要重新登录。
- 默认表情目录有 104 个 ID，其中 51 个随包带图，59 个有上游默认名称。部分名称从收到的消息补充，缺失的图片从贴吧下载。联网图片使用两个百度静态资源域名，加载成功后隐藏文字占位。未获得名称的表情不插入空代码。收藏表情只保存在当前设备。
- 帖子正文和大图支持有限帧数和内存预算下的动图。超出 200 帧、解码超出预算或开启「减弱动态效果」时可能只显示首帧。相册选择的照片会重新编码，草稿只保存文字。
- iOS 通过百度网页登录和会话校验获取账号信息，没有使用 Android 的客户端配置同步和初始化昵称流程，也未集成百度设备风控 SDK。接口可能要求重新登录或验证码。提交结果不明时请先在官方客户端核对，避免重复发布。社区接口并无持续可用保证。
- 尚待真机验证的项目包括登录与切号、发帖和回复、图片上传、点赞与投票、收藏、关注、删除、互动权限、签到、通知唤醒、快捷指令、更换主屏幕图标、弱网重试和长时间滚动。没有据此认定所有功能都已等价或无缺陷。
