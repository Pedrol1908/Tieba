# 贴吧 Lite iOS 移植核对

核对基线为 [Android 1.9.1 · ca931df](https://github.com/Aur5411/TiebaApp/tree/ca931dfe092e064e894bbf51152e86cb7a8dcf6b)，本版为 [SwiftUI 预览版 34 · 4ca41ac](https://github.com/Pedrol1908/Tieba/tree/4ca41acdc600f3368ea770aeaee9c85596a2fee6)。Android 的 app 目录、许可证和 README.android.md 与上游对应文件相同。iOS 使用 SwiftUI、Foundation、AVKit、PhotosUI、Charts 和 App Intents。

## 下载与验证

[下载未签名 IPA](https://github.com/Pedrol1908/Tieba/releases/download/ios-v1.9.1-34/Tieba-unsigned.ipa) · [SHA256SUMS](https://github.com/Pedrol1908/Tieba/releases/download/ios-v1.9.1-34/SHA256SUMS) · [设备构建及联网记录](https://github.com/Pedrol1908/Tieba/actions/runs/49210076268) · [模拟器记录](https://github.com/Pedrol1908/Tieba/actions/runs/49206689582)

- iPhone / iPad，iOS 27.0 起，Xcode 27.1、iOS SDK 27.1、arm64。IPA 不带个人证书、描述文件或登录状态。安装前需要自己的有效签名。
- 文件大小 2,661,667 字节。SHA-256 为 `5e3277df67220e2f712a8b3afce8654814af741babf8b31c616c8289f5e6bf9c`。
- 2026 年 12 月 14 日已从[公开发布页](https://github.com/Pedrol1908/Tieba/releases/tag/ios-v1.9.1-34)重新下载 IPA、SHA256SUMS、CHECKLIST.md 和 CHECKLIST.html，四个文件的 SHA-256 均与交付件一致。签名前可用 SHA256SUMS 校验原始 IPA。重签会改变文件摘要。
- Tools/verify_ipa.py 检查压缩包、可执行权限、Mach-O 架构与平台、最低版本、SDK、标识、协议和表情资源、许可证、深链配置以及 iPhone 和 iPad 的主图标与备用图标声明。
- 326 个 proto 源文件生成 360 个消息定义和 25 个接口。Swift 测试包含消息往返、损坏数据、64 位游标、权限检查、旧版数据兼容和请求参数。协议表收录也包括上游遗留接口，不能由此推断每个接口都在使用。
- 2026 年 12 月 14 日，第 34 版构建日志中 37 项联网检查均符合预期。首页推荐 12 条、热榜 30 项、搜索建议 10 项。按发布时间返回 12 帖，服务端通用栏目首批 30 帖。吧首页 12 帖及 58 个后续 ID，追加 30 帖。原帖首批 16 个楼层、楼中楼 30 条。按 ID 二次查询找到了同一条回复。
- 第 33 版构建机访问 GitHub 公开接口时收到 HTTP 403，应用回退到发布订阅。第 34 版收到 HTTP 200，另行核对公开发布订阅。两种路径均确认当时最新的第 29 版和 IPA 下载入口。
- 正序和倒序第二、三页各新增 16 条回复。向前加载与前页匹配 15 条。按楼号重新定位时，从估算的第 74 页找到了第 70 页的目标，楼号和回复编号都吻合。到达页尾后检查新增回复，空结果按无更新处理。
- 离线测试以独立的编译条件替换请求入口，共处理 115 个模拟响应。覆盖关注贴吧与取消关注、GitHub 限流、分块上传时撤销写入权限、回帖经验、签到范围、错误账号、关注列表分页、互关、粉丝总数、异常回执、超时和停止。还覆盖登录、只读拦截、收藏、投票和验证码。写请求超时不自动重发。测试不会向社区提交操作。
- 实测整帖 14 个图片位置，共有 12 个不同文件。所有位置均保留，选中的图片与楼层相符。重复图片跨页、跨楼层和同层多次出现的情况另有离线测试。9 张有默认名称且需要联网加载的表情均返回 PNG。
- 同批检查还包含用户资料、吧资料、吧规、吧务、等级、成员、热帖、全站搜帖、话题详情、吧内搜索、搜吧、搜人、匿名配置同步和 GitHub 版本检查。返回数量仅代表这次请求。网络探测日志分别标记空结果和网络不可用，需查看各项记录。
- [第 33 版模拟器测试](https://github.com/Pedrol1908/Tieba/actions/runs/49206689582)使用 iOS 27.2 进行启动、进程和截图检查。第 34 版仅更新了应用隐私声明、设置核对表和构建检查工具。已用 Git 核对两个版本的全部 Swift 文件、测试源码和 Xcode 项目完全相同，未重复运行模拟器。iPhone 17 复核 14 个画面，包括首页、吧页、帖子、楼中楼、查人、设置、颜色与背景、裁切背景图、图标、主题色阶、回复表情、吧内搜索、图集和分享预览。iPad Air 11 英寸（M4）复核首页、帖子、分享预览和裁切背景图。模拟器使用 Debug 版，设备 IPA 为独立编译的 Release 版，打包检查会排除调试预览标记和离线测试入口。
- iPhone 的 12 条 XCUITest 均通过，失败和跳过各 0 条。用例覆盖从进吧打开帖子再返回、查人栏目状态、切换夜间配色后重启、分享预览进吧并返回、设置子页面返回、编辑器操作、背景图裁切和收起后的图集入口。编辑器用随包表情图测试原图开关、重新编码提示、移除图片、插入默认表情和游客禁发。裁切使用模拟器生成的样图，覆盖缩放、拖动、还原、使用、取消、重启恢复和移除。图集用两条表情图片链接验证打开、计数和返回。另有四条用例，分别验证取消关注的保留与确认选项、列表点赞和失败后刷新、关注动态过滤后继续翻页，以及签到黑名单的添加、跨启动保留和移除。前三条使用模拟器测试数据，最后一条使用本地输入。以上测试没有访问真实相册或上传文件。
- 第 34 版设备构建日志中，Xcode 查询未启动的 Apple TV 模拟器架构时出现警告。包内可执行文件已核对为 iPhoneOS 27.1 SDK、最低系统 27.0、arm64。
- 未使用真实账号发帖、上传头像、签到、投票或执行管理操作。未用实体 iPhone 安装、验证后台唤醒或长时间运行。下表记录实现与差异，页面清单核对无法替代交互测试。

## 第 30 至 34 版核对要点

- 对照 ForumViewModel.kt 和 FrsPage，读取单吧签到时使用 sign_in_info.user_info 中的当前用户、签到状态、连续天数和排名。第 29 版可能把已签到显示为未签到。当前版本检测到不一致的账号会中止，写入结果无法确认时需刷新。
- [第 30 版](https://github.com/Pedrol1908/Tieba/actions/runs/49195439953)的 iOS 27.2 取消关注菜单未显示明确的保留按钮，点按用例失败。改用双按钮提醒后，[第 31 版](https://github.com/Pedrol1908/Tieba/actions/runs/49200408276)的 10 条点按用例全部通过。
- 吧页支持服务端的通用栏目、栏目排序和按吧记忆排序。只在成功获取吧资料后写入访问记录。帖子列表和详情用主题、首楼编号同步点赞。处理中的请求不会重复提交，超时后先刷新。
- 新增「打开指定贴吧」快捷指令。打包脚本检查两种快捷指令和必填参数的元数据。添加主屏幕快捷方式、重签后的系统识别和冷启动仍待真机验证。
- [第 32 版](https://github.com/Pedrol1908/Tieba/actions/runs/49204997027)按 UserLike.proto、ConcernPage.kt 和 ConcernViewModel.kt 展开 threadInfo 中 recommendType 为 1 的 threadList。热帖的同名字段仍直接读取。首屏与下一页使用不同的加载类型，重复或空游标会停止翻页。各账号的刷新时间分别保存，无痕或关闭历史时暂停持久化。清空浏览记录也会清理刷新时间。
- 按 AboutPage.kt 的规则，连续 7 次点击版本号且每次相隔小于 500 毫秒才切换实验选项。图片和视频圆角使用上游默认值 8，可在设置中调整。
- [第 33 版](https://github.com/Pedrol1908/Tieba/actions/runs/49206689582)按 OKSignBlacklist.kt、OKSignBlacklistPage.kt 和 OKSigner.kt 补上按吧名排除。去掉首尾空格，忽略大小写，保留名称本身的「吧」字。允许未登录时编辑本机名单。批量请求和单个请求前都会重新检查排除项。已经发送的请求无法撤回，单个吧页的手动签到不使用此名单。
- 第 34 版按 [Apple 的用途说明](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons)补齐隐私清单。版本号连点只在本机计算间隔（35F9.1），收藏表情按应用容器内的文件创建时间排序（C617.1），设置保存在本应用偏好中（CA92.1）。打包检查将包内声明与源码逐项比对，并检查照片写入用途、后台刷新和网络安全配置。
- [设置核对表](PREFERENCES.md)记录了 69 项声明，45 项有对应实现，18 项有平台差异，6 项尚未发现上游有效入口。静态检查会核对设置属性、页面直接使用的字符串键、Swift 标识符和旧属性是否出现新的引用。未据此推断真机验收结果。

## 第 28、29 版核对要点

- 对照 TranslucentThemeActivity.kt 和 LiteApiInterface.kt，推荐壁纸由用户主动打开。原目录会跳转到 HTTP，应用直接用 HTTPS 从 pages.huanchengfly.top 读取同路径的目录。只接受 ftp.bmp.ovh 下符合目录格式的 HTTPS 图片，不跟随重定向。两处使用与社区请求隔离的临时会话，不发送贴吧账号凭据。第三方服务仍可看到网络地址等常规请求信息。
- 目录上限 32 KiB，去重后最多显示 24 张。图片限 4 MiB、2400 万像素内的 JPEG。目录更新失败可用本机缓存，图片只在内存中临时保留，离线时不保证能加载。第 29 版联网实测 7 张均能用 ImageIO 解码、裁切、编码和再次解码。离线测试覆盖错误网址、重复目录、错误格式、缓存回退、取消和损坏图片。
- 本地选图和推荐壁纸共用按当前窗口比例裁切的界面。图片转正后再裁切，不复制原始定位和拍摄信息。点「使用」后以最高 512 KiB 的 JPEG 原子替换本地文件，取消保留旧图。清理网络缓存与移除背景图分开操作。深浅阅读底色不覆盖全局主题，正文中的背景图减淡显示。
- 对照 TranslucentThemeColorAdapter.java 的 5 种固定颜色与布局中的不透明度、模糊范围。使用像素统计推荐鲜艳色、柔和色和主色。取色、模糊半径和系统壁纸访问能力与 Android 有差异。
- 对照 PersonalizedViewModel.kt、FollowedForumsCache.kt 和 FeedCard.kt，启用「首页只推荐已关注的吧」时，按当前账号的吧 ID 筛选。切换设置或变更关注关系会重建筛选范围。没有有效吧 ID 的推荐不会通过该筛选。收起列表图片时保留图集入口，视频显示文字提示。
- 更新检查由 GitHub 公开接口读取预览版。遇到 403、429 或指定的服务端错误时，从同仓库公开订阅核对发布标签，向固定的 IPA 下载地址发送 HEAD 请求。只检查返回状态与目标域名，不跟随文件跳转。离线测试覆盖 403 后正常回退、订阅中缺少 IPA、无关重定向及其他错误。若无法确认，仍可手动打开「版本与更新」。
- [第 28 版](https://github.com/Pedrol1908/Tieba/actions/runs/49093970890)用于内部验证。保留[第 27 版公开包和原验收清单](https://github.com/Pedrol1908/Tieba/releases/tag/ios-v1.9.1-27)。第 29 版清单延续原有编号，新增阅读背景和推荐筛选。

## 第 27 版核对要点

- 对照 FollowListPage.kt、FollowListBean.kt 和 FansPageBean.kt，自己的关注列表支持查看互关，按昵称、用户名或用户 ID 过滤已加载的人。关注和粉丝列表显示接口返回的总数。仅在自己的关注列表且关闭安全模式时可以确认取消或恢复关注。已用模拟数据核对请求与回执，仍需真机验证。
- 第 26 版只作内部构建。编辑器的界面测试点中设置行的中部，右侧开关仍关闭，后续 iPad 检查被跳过。第 27 版改为点按开关控件并核对值与提示。另将 iPad 验证与 iPhone 点按结果分开记录。

- 按 ReplyPage.kt、ReplyViewModel.kt、AddPostRepository.kt 核对主题、回帖和楼中楼。新主题默认在个人主页隐藏，旧草稿保留原选择。文字草稿仍不保存图片。楼中楼用默认表情和文字，回复具体用户时写入回复标记和目标编号。旧草稿缺少头像标识或名称含分隔符时，只使用目标编号。回帖确认返回正经验值时显示增量。
- 对照 ImageUploader.kt，主题和普通回帖最多选 9 张图。图片按所选顺序逐行加入正文，小尾巴在末尾。编辑器的原图开关只影响本次发布。原文件须额外允许，提交前再次确认。每块上传前检查账号与安全模式，切换后停止后续请求。已经到达服务器的内容无法撤回。
- 按 ITiebaApi.kt 和 MixedTiebaApiImpl.kt，从第 1 页开始，每页请求 50 个吧。识别重复页、空的中间页、无效数据和登录失效。超过 200 页时停止并提示。对照 OKSigner.kt，共用手动和自动签到流程，按等级、批量上限和排除列表选取贴吧。批量结果明确未签时才转入单个签到，回执缺项或超时会停止本轮。
- 自动签到在首次写入前记录当天已尝试，避免进程中断后自动重发。当天无待签吧也会记录已检查。读取关注列表或限额失败时不会提前标为完成。每日时机由 iOS 控制。手动签到失败后先刷新列表，核对结果后再发起下一轮。
- [第 25 版与原始验收清单](https://github.com/Pedrol1908/Tieba/releases/tag/ios-v1.9.1-25)仍可下载，已重签的包不能再用原始摘要比对。

## 从第 22 版到第 25 版

- 第 23 版补上粘贴分享文案后的链接预览。按 UserReplyMapper.kt 区分镜像普通回复的 cid 与原帖首楼 postId。官方接口按每条回复的 post_type 区分普通楼层和楼中楼。使用构造数据验证这两类回复，未向第三方镜像发送真实账号信息。
- 第 24 版补上历史记录恢复、夜间配色、收藏来源和页尾更新检查。核对 ThreadViewModel.kt 后，投票请求同时检查外围和 data 内的错误。历史和配色对旧版设置保留兼容。该版测试暴露了倒序起始页错误与连续翻页可能重复的问题。
- 第 25 版按 ThreadPage.kt 将初次请求页码改为 0。实测部分 thread.pids 指回前页，正序和倒序改用最后一条实际回复的编号。点击回复数进入回复区，点标题按阅读偏好打开。按楼号跳转只适用正序或倒序，最多查找 12 页，缺失或被筛选的目标可能无法定位。
- 对照 ThreadStorePage.kt 处理 mark_pid、max_pid、post_no、count 和 is_deleted。保留失效记录，关闭安全模式并确认后可以从收藏列表中移除。NotifyJobService.kt 中的分类提醒对应 iOS 本地通知。回复、提及、赞分别计数，旧账号的通知不再打开新账号的消息。

## 第 22 版核对要点

- 进吧支持单列和自适应多列、筛选、最近访问折叠、长按固定和取消关注确认。四种排序与 HomePage.kt 对照，“最新”使用数值型吧 ID 降序。只对可见的吧名进行本地搜索。
- 沉浸阅读默认切换至只看楼主，去掉头像和楼中楼预览。支持隐藏吧简介与统计、抬高底部操作栏和夜间压暗正文及大图。屏蔽结果可选折叠提示或完全隐藏，作者屏蔽优先于关键词临时展开。
- 选图可用相册或系统文件。按上游 512,000 字节分块发送，普通图片限制 5 MiB、原图限制 10 MiB。加入三种水印、文字草稿自动保存、按回复编号定位、慢速签到及批量结果检查。构造数据覆盖了请求边界、跳转目标和异常响应。服务端能否实际发布和签到仍需账号验证。
- 「关于」可手动检查 GitHub 的 iOS 预览版，自动检查默认关闭。新增的点按测试从「我的」进入设置，检查屏蔽管理、主题色阶，逐级返回后核对页签。
- 第 22 版镜像回复定位的已知问题在第 23 版修复。

## 第 21 版核对要点

- 同步上游 ca931df。自动化测试在进吧页打开苹果吧及第一篇帖子，返回两次后验证进吧页签仍处于选中状态。另一项测试从首页查人进入昵称搜索，返回后核对查人仍被选中，再切回推荐。
- 图集按整帖位置保留同一文件的多次出现。由楼层进入时，按楼层编号和当前图片出现的次序匹配。服务器数据不完整时保留原列表。
- 新增首页分区滑动、当前栏目重复点按刷新、底栏排序和隐藏、吧内悬浮按钮。按四种图片加载策略和当前网络选择预览图或原图。离线测试覆盖 64 种底栏组合和 Wi-Fi 判断，尚未在真机上切换网络实测。
- 已为上游 54 个页面、18 个清单入口和 25 个 Protobuf 接口建立对照。它们是源码清单，不能当作交互验收通过率。

## 页面对应表

第一列为 app/src/main/java/com/huanchengfly/tieba/post/ui/page 下的相对路径，省略 Page.kt 后缀。两个同名查人页面分开核对。运行 `python3 Tools/audit.py` 可检查上游页面是否遗漏，及对应 Swift 文件、协议路径和消息是否存在。

| 上游页面 | iOS 文件 | 对应行为与边界 |
| --- | --- | --- |
| main/Main, main/explore/Explore | App.swift, Feeds.swift, Shortcuts.swift | SwiftUI 标签栏、首页分区切换与刷新、账号状态和深链。 |
| main/explore/personalized/Personalized, main/explore/concern/Concern, main/explore/hot/Hot | Feeds.swift, Repository.swift | 推荐、关注动态、热帖、分类和按帖子 ID 匹配反馈原因的「不感兴趣」入口。关注与反馈需登录。 |
| main/home/Home | Discovery.swift | 进吧、固定、最近访问、筛选、布局切换、热度/最新/等级/名称排序。 |
| hottopic/list/HotTopicList, hottopic/detail/TopicDetail | Feeds.swift, Repository.swift | 热榜、话题详情及翻页。详情依赖百度网页接口。 |
| forum/Forum, forum/threadlist/ForumThreadList, forum/generaltablist/GeneralTabList | Feeds.swift, Repository.swift | 吧页、悬浮按钮、精品分类、分批加载、排序、服务端下发的通用栏目。 |
| forum/detail/ForumDetail, forum/rule/ForumRuleDetail | ForumTools.swift | 简介、吧规、吧务团队、成员与等级。 |
| forum/searchpost/ForumSearchPost, search/Search, search/forum/SearchForum, search/thread/SearchThread | Discovery.swift, Repository.swift | 搜索历史、搜索建议、吧内检索、主题或全部、排序。精确和模糊匹配兼容字典、数组两种响应。全站与吧内使用各自的排序编号。 |
| search/user/SearchUser, searchuser/SearchUser | Discovery.swift, Profile.swift | 昵称检索和 5–12 位 UID、分享文案、游客查人。复制后使用系统粘贴按钮。 |
| thread/Thread, subposts/SubPosts | ThreadView.swift, Comments.swift, Gallery.swift | 楼层和楼中楼、沉浸阅读、只看楼主、倒序、按页或楼层跳转、回复锚点、投票、富文本及媒体。举报入口按楼层 ID 请求官方页面，由用户在网页确认。删除主题限本人。本人或楼主可在确认后请求删除回复，由服务端判断权限。 |
| dialogs/CopyDialog | Comments.swift, Feeds.swift | 系统文字选取、复制与分享。 |
| threadstore/ThreadStore | Feeds.swift, ThreadView.swift, Repository.swift, Transport.swift | 远端收藏、收藏到楼层、阅读偏好、更新楼层和清理失效记录。读取列表需登录，移除还要关闭安全模式并确认。 |
| reply/Reply | AccountActions.swift, Models.swift, Transport.swift, Emoticons.swift | 主题、回复、文字草稿、尾巴、表情和经验回执。主题和普通回帖可选原图、收藏图片和分块上传。楼中楼只支持文字和默认表情。验证挑战需回官方页面完成。 |
| login/Login, settings/account/AccountManage | AccountActions.swift, Profile.swift, Transport.swift | 百度非持久网页登录、手动和前台校验、钥匙串、多账号切换和移除。校验用户 ID，提供可选的匿名配置同步和手动初始化昵称。没有复制登录凭据入口。 |
| main/notifications/Notifications, main/notifications/list/NotificationsList | Profile.swift, Refresh.swift | 回复、提及、按事件 ID 翻页的赞、楼中楼定位、未读提示和可选后台检查。受系统权限与服务端限制。 |
| main/user/User, toolbox/Toolbox, user/UserProfile | Profile.swift, ForumTools.swift | 我的贴吧、用户卡片、个人资料编辑、社交和内容入口。可编辑昵称、性别、简介、头像，分别设置关注、互动和私信权限。吧务页可浏览团队信息，没有额外的管理员控制台。 |
| user/fanslist/FansList, user/followlist/FollowList, user/likeforum/UserLikeForumList, user/likeforum/UserLikeForum | Discovery.swift, Repository.swift, Profile.swift, Transport.swift | 关注、粉丝、关注的吧、列表内筛选与分页。个人关注列表可以筛选互关并确认取消或恢复关注。粉丝总数读取自 page.total_count，关注总数读取自 total_follow_num。 |
| user/post/UserPostList, user/post/UserPost | Repository.swift, Feeds.swift | 主题、回帖、回帖定位。可选 eztb 镜像以 cid 优先定位。默认不开启。 |
| analysis/PostAnalysis | Analysis.swift, AnalysisView.swift | 发言检索、活跃时间、贴吧分布、中文二元和三元词频，按上游 70% 规则去重。 |
| history/History, history/list/HistoryList | Settings.swift, App.swift, ThreadView.swift | 帖子、访问贴吧、搜索记录、删除与无痕。历史在本机共享。新记录附楼层与只看楼主状态，旧数据仍可读取。 |
| settings/Settings, settings/about/About | Settings.swift, App.swift | 只读模式、发布风险提示、版本信息、许可和致谢。 |
| settings/block/BlockSettings, settings/block/blocklist/BlockKeyword, settings/block/blocklist/BlockList | Settings.swift, Models.swift | 文字和正则规则、用户 ID 和用户名、本地屏蔽贴吧、视频和置顶过滤，选择折叠或完全隐藏。账号级限制在用户资料页单独管理。 |
| settings/habit/HabitSettings, settings/nav/MainNavSettings | Settings.swift, Discovery.swift | 排序、阅读偏好、双列、图片加载方式、首页栏目、启动页和底栏显示与顺序。 |
| settings/custom/CustomSettings, settings/theme/AppTheme, MonetTest | Settings.swift, Components.swift, Appearance.swift, ThemePalette.swift, Wallpapers.swift, WallpaperEditor.swift | 明暗、强调色、顶栏、字号、推荐壁纸、手动裁切、图片取色、透明度和模糊。主题色阶页按上游的五组、每组十三档展示和复制色值。iOS 无法读取系统壁纸，使用应用主题色和 CIE L\* 色阶，颜色会与 Android Monet 不同。 |
| settings/more/MoreSettings, webview/WebView | Settings.swift, AccountActions.swift, App.swift | 缓存清理、公开版本检查。登录用非持久 WKWebView，站内解析部分链接，帖子网页可选应用内 Safari 或系统浏览器。 |
| settings/oksign/OKSignSettings, settings/oksign/OKSignBlacklist | ForumTools.swift, Refresh.swift, Repository.swift, Transport.swift | 按名称或所选吧排除、延迟、批量签到、失败停止、每日签到和小组件来源参数。单吧签到显示服务器实际返回的经验增量。 |

## Protobuf 接口使用情况

25 个接口均有请求和响应定义。Tools/audit.py 直接检查 Swift 源码中的 16 个具名调用与吧资料页的 5 个动态调用，另外 4 个保留定义。其他功能还使用 JSON 表单和网页接口。下表中的“游客”指构建脚本能在未登录时探测的流程。

| 接口 | 用途和验证边界 |
| --- | --- |
| Personalized, HotThreadList, TopicList, SearchSug | 推荐、热帖、热榜、搜索建议。游客检查可读。 |
| FrsPage, ThreadList, PbPage, PbFloor | 吧内分页、追加帖子、楼层和楼中楼。游客检查包括按回复 ID 二次查询。 |
| GetForumDetail, ForumRuleDetail, GetBawuInfo, GetMemberInfo, GetLevelInfo | 吧资料页签。游客检查响应是否有数据，未逐个点击成员。 |
| Profile | 用 friend_uid 查询公开资料，使用返回的用户 ID 获取后续数据。 |
| GeneralTabList, UserPost | 服务器下发栏目、用户发言。受对应吧和用户的可见性设置限制。 |
| UserLike, AgreeMe, GetUserInfo | 关注动态、收到的赞、账号资料补全。需要登录，关注动态和赞通知用构造数据测试翻页。 |
| AddPost, AddPollPost | 回帖和投票。用本地数据检验请求封装与只读保护，未向真实账号提交。 |
| ForumGuide, ForumRecommend, GetHistoryForum, GetUserByTiebaUid | 保留定义，当前没有调用。HomeViewModel 和 OKSigner 使用 allForumGuideFlow，在 MixedTiebaApiImpl 中分页调用官方 JSON 接口。HomeViewModel 用 HistoryUtil 读取本地访问记录。查人按上游 SearchUserViewModel 使用 Profile，该文件注明旧转换接口已失效。 |

## AndroidManifest.xml 入口

这些入口不都属于 Compose 页面。Tools/audit.py 另行核对清单中的 Activity、入口别名、服务、接收器和内容提供器。

| Android 清单名称 | iOS 处理 |
| --- | --- |
| .MainActivityV2, .activities.MainActivity | SwiftUI 主应用和 NavigationStack。兼容 tblite 与 tieba-lite 两种 URL scheme。 |
| .MainActivityIconThemed, .MainActivityIconInvert, .MainActivityIconOld | 设置中的应用图标页可选择默认、主题、反色或经典图标。使用系统的备用图标接口，主题图标使用上游的固定颜色。可用性受设备和系统设置限制。 |
| .activities.AppFontSizeActivity, .activities.TranslucentThemeActivity | 设置里调整字号、选择照片或推荐壁纸、按窗口比例裁切、调整阅读底色、透明度、模糊和主题色。底色用于阅读区域，正文图片减淡。取色算法和模糊效果与 Android 有差异。 |
| .ui.page.photoview.PhotoViewActivity | 大图切换、缩放、保存、分享、收藏表情。对带贴吧、帖子及图片 ID 的内容，使用 picpage 查询前后图片、读取原图和定位所在楼层。接口失败或当前图片不匹配时保留本地列表。 |
| .ui.page.user.edit.EditProfileActivity, com.yalantis.ucrop.UCropActivity | 个人资料、系统选图和头像裁切。支持缩放、拖动和圆形预览，点保存修改后才上传。 |
| .activities.OKSignActivity, .services.OKSignTileService | 用 iOS 快捷指令打开签到页面。不会通过外部链接直接提交签到。 |
| .services.OKSignService, .receivers.BootCompleteSignReceiver, .receivers.AutoSignAlarm | 由 iOS 后台刷新和前台检查替代，系统决定后台唤醒时间。 |
| .services.NotifyJobService | 需主动开启后台消息检查并允许本地通知。分别比较回复、提及和收到的赞，点击时先核实订阅仍然属于当前账号。 |
| androidx.core.content.FileProvider, androidx.startup.InitializationProvider | 使用 iOS 系统分享、照片框架和应用生命周期。 |

## 其他固定接口的差异

对上游 Retrofit 接口中除 OfficialProtobufTiebaApi.kt 之外的固定 GET、POST 地址按路径去重，共 59 条。排除主机、查询串和运行时传入的网址。Swift 表单、上传和网页请求使用其中 38 条，8 条路径由实际使用的 Protobuf 请求覆盖，1 条为推荐壁纸目录。以下 12 条路径在当前 iOS 客户端中没有同路径请求。路径相同不能证明参数和响应相同，路径不同也不一定意味着少了一个功能。

| 上游路径 | iOS 处理方式和仍待核对的差异 |
| --- | --- |
| `/c/f/forum/forumrecommend` | 有协议定义。在当前 Android 页面中未找到直接使用该推荐接口的调用。iOS「发现更多」列出 8 个固定入口，不能当成来自服务器的推荐。 |
| `/c/c/forum/unlike` | 上游进吧和吧页调用 unlikeForumFlow，MixedTiebaApiImpl 将请求转给官方 unfavolike，与 iOS 一致。真实回执仍待验证。 |
| `/f`、`/mg/o/getForumHome`、`/mg/o/profile` | 吧页和个人资料走 FrsPage、Profile 等接口。网页分享地址不计为请求调用。 |
| `/mo/q/apubpost`、`/mo/q/cooluploadpic` | 采用客户端发帖、回帖和图片分块上传。没有网页发布备用通道。 |
| `/mo/q/hotMessage`、`/mo/q/hotMessage/forum`、`/mo/q/hotMessage/list`、`/mo/q/hotMessage/main`、`/mo/q/hotMessage/thread` | 通过 TopicList 和话题详情页展示热榜与话题内容，未逐一实现旧网页接口。 |

Tools/audit.py 对这 12 条路径的 Retrofit 方法、相关包装方法和 4 个保留的 Protobuf 接口做了静态复查。排除接口及其实现目录后，当前上游 Java 和 Kotlin 源码中匹配到的调用为 HomeViewModel、ForumViewModel 的 unlikeForumFlow 以及 HomeViewModel、OKSigner 的 allForumGuideFlow。它们分别走上述官方取消关注接口和 JSON 关注列表。未发现其他同名直接调用。扫描不覆盖反射和运行时分派，也不能验证登录后的行为。

## 使用边界

- 默认安全模式拦截社区写入。第三方回帖镜像、后台签到和消息检查均默认关闭。签名改变钥匙串访问组时，旧账号可能需要重新登录。
- 默认表情目录有 104 个 ID，其中 51 个随包带图，59 个有上游默认名称。部分名称从收到的消息补充，缺失的图片从贴吧下载。联网图片使用两个百度静态资源域名，加载成功后隐藏文字占位。未获得名称的表情不插入空代码。收藏表情只保存在当前设备。
- 帖子正文和大图支持有限帧数和内存预算下的动图。超出 200 帧、解码超出预算或开启「减弱动态效果」时可能只显示首帧。默认会重新编码发布图片。主动启用保留原图和未处理原文件后，大小符合限制的 JPEG、PNG 和 GIF 可直接上传，可能含拍摄位置等信息。草稿只保存文字。
- iOS 通过百度网页登录和会话校验获取账号信息。可选的 /c/s/sync 只使用匿名客户端，/c/s/initNickname 需登录、关闭安全模式并主动确认。未集成 Android 专用设备风控 SDK，接口可能要求重新登录或验证码。提交结果不明时请先在官方客户端核对，避免重复发布。社区接口并无持续可用保证。
- 上游三种深色背景与卡片颜色按 colors.xml 核对，应用于帖子列表、吧页和正文。系统状态栏、表单、通知渠道和快捷入口依照 iOS 的能力实现。自选背景图只能替代部分系统壁纸取色行为。
- 尚待真机验证的项目包括登录与切号、发帖和回复、图片上传、点赞与投票、收藏、关注、删除、互动权限、签到、通知唤醒、快捷指令、更换主屏幕图标、弱网重试和长时间滚动。没有据此认定所有功能都已等价或无缺陷。

## 真机验收清单

[逐项勾选的清单](CHECKLIST.md) · [下载离线填写与导出报告的页面](https://github.com/Pedrol1908/Tieba/releases/download/ios-v1.9.1-34/CHECKLIST.html)

以下各项均待真机验证。29 项清单分为 12 项游客检查（01–08、23、26、28、29）、9 项账号及系统检查（09–15、24、27）、8 项含社区操作的检查（16–22、25）。开发测试没有代替用户勾选任何真机项目。每次测试记录构建号、机型、系统版本、步骤、预期与实测结果。记录中不要包含登录凭据、个人信息或完整网络响应。

首轮可以分段进行，预留 1–2 小时，其中连续浏览至少 20 分钟。后台刷新和自动签到还需要跨日观察，iOS 可能延后或省略某次唤醒。选择跳过社区操作时，相关功能的实测状态应保留为未验证。

| 项目 | 检查方式与通过条件 |
| --- | --- |
| 开发签名和升级 | 使用有效开发签名安装，核对版本并冷启动。用相同团队和应用标识从旧版升级，确认旧偏好、历史、草稿可读。 |
| 登录和退出 | 在百度页面完成登录、取消登录或处理过期会话。核对个人主页和 UID。切换账号时，旧消息、待发草稿、自动签到和通知不能转到另一个账号。 |
| 安全模式 | 保持默认设置，确认无法提交签到、发布、上传、投票、删除、初始化昵称和互动权限变更。启用无痕后打开帖子、吧页并搜索，退出重开后核对本地记录。 |
| 长帖与图片 | 在正序与倒序各连续翻页，返回、恢复阅读位置，跳转到含缺号的楼层和楼中楼。在重复图片之间切换，检查楼号、原图保存、动图、分享和拒绝照片权限后的处理。 |
| 弱网与性能 | 切换 Wi-Fi、移动网络和离线状态。检查 4 种图片模式、取消加载、重试、持续滚动和内存压力。中途退出编辑后核对文字草稿。 |
| 社区操作 | 仅在具备授权的测试账号与内容上验证。逐项核对发帖、回帖、图文上传、点赞、收藏、关注、投票和删除回执。超时后先查服务器结果，避免重复提交。 |
| 后台与通知 | 分别检查允许和拒绝权限、关闭后台刷新、切换账号、重复点击旧通知、同日重新打开和跨日签到。只在当前账号明确启用后检查签到，排除的吧不得提交。 |
| 系统入口 | 测试快捷指令、深链、主屏幕图标更换、横竖屏、iPad 分屏、字体放大和降低透明度。快捷指令应打开目标页面，不得静默执行社区操作。 |
