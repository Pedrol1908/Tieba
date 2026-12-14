# 贴吧 Lite 设置核对

以 [Android 1.9.1 的 AppPreferencesUtils.kt](https://github.com/Aur5411/TiebaApp/blob/ca931dfe092e064e894bbf51152e86cb7a8dcf6b/app/src/main/java/com/huanchengfly/tieba/post/utils/AppPreferencesUtils.kt) 为基线。共 69 个委托属性，包含用户选项、内部状态和旧代码。账号管理页的 switch_account 是切号操作，单独对应 App.swift 的 switchTo。

- **对应** 45 项。已定位到相应代码，具体行为仍需按场景验证。
- **系统** 18 项。平台处理方式不同，详见各行的限制。
- **待核** 6 项。在当前上游中未定位到使用该值的有效页面。保留记录，后续继续核对。

运行 `python3 Tools/audit.py` 可核对属性清单、设置页直接引用的键，以及表中 Swift 文件与标识符。静态匹配无法判断所有运行时分支是否正确，也没有折算为完成功能的百分比。实机测试见[验收清单](CHECKLIST.md)。

| Android 属性 | 分类 | iOS 源码位置 | 行为和差异 |
| --- | --- | --- | --- |
| `userLikeLastRequestUnix` | 对应 | [Repository.swift](iOS/Repository.swift) · `FollowingRefresh` | 关注动态按账号记录首屏刷新时间，翻页使用同一时间。无痕和关闭历史时不保存。 |
| `ignoreBatteryOptimizationsDialog` | 系统 | [Refresh.swift](iOS/Refresh.swift) · `BGTaskScheduler` | Android 的电池优化豁免提示在 iOS 无对应授权。系统决定是否唤醒。 |
| `appIcon` | 系统 | [Appearance.swift](iOS/Appearance.swift) · `setAlternateIconName` | 可更换主屏幕图标，需系统支持。 |
| `useThemedIcon` | 系统 | [Appearance.swift](iOS/Appearance.swift) · `themed` | 可选主题图标，颜色来自资源包，不随 Android 启动器自动变化。 |
| `autoSign` | 系统 | [Refresh.swift](iOS/Refresh.swift) · `autoEnabled` | 当前账号主动开启后检查。切号或开启安全模式时停用。 |
| `autoSignTime` | 系统 | [Refresh.swift](iOS/Refresh.swift) · `signMinute` | 使用本地时间，默认 09:00，实际执行可能延后至下次打开应用。 |
| `blockVideo` | 对应 | [Feeds.swift](iOS/Feeds.swift) · `blockVideos` | 启用屏蔽后过滤带视频的帖子。 |
| `showFollowedOnly` | 对应 | [Feeds.swift](iOS/Feeds.swift) · `onlyFollowing` | 首页推荐按当前账号已关注吧的 ID 过滤。 |
| `checkCIUpdate` | 对应 | [App.swift](iOS/App.swift) · `checkPreviews` | 可选检查本仓库有 IPA 的公开预览版，不自动安装。 |
| `collectThreadSeeLz` | 对应 | [ThreadView.swift](iOS/ThreadView.swift) · `bookmarkLZ` | 从收藏打开时默认只看楼主。 |
| `collectThreadDescSort` | 对应 | [ThreadView.swift](iOS/ThreadView.swift) · `bookmarkDescending` | 收藏来源有独立的倒序选项。 |
| `customPrimaryColor` | 对应 | [Appearance.swift](iOS/Appearance.swift) · `ThemeOptions` | 主题颜色可自选或从背景图提取。 |
| `customStatusBarFontDark` | 系统 | [App.swift](iOS/App.swift) · `preferredColorScheme` | 状态栏前景由系统根据当前界面决定，没有独立字体颜色开关。 |
| `toolbarPrimaryColor` | 系统 | [App.swift](iOS/App.swift) · `tintedBar` | 导航栏使用低透明度的强调色，与 Android 顶栏样式不同。 |
| `defaultSortType` | 对应 | [Feeds.swift](iOS/Feeds.swift) · `stickySort` | 可设置回复时间、发布时间或精品。单吧可记住前两种排序。 |
| `darkTheme` | 对应 | [Appearance.swift](iOS/Appearance.swift) · `night` | 提供静谧蓝、深邃灰、纯黑三种阅读配色。 |
| `doNotUsePhotoPicker` | 对应 | [AccountActions.swift](iOS/AccountActions.swift) · `filePicker` | 发布图片时可以使用系统文件选择器。 |
| `useDynamicColorTheme` | 系统 | [Appearance.swift](iOS/Appearance.swift) · `extract` | 无法直接读取系统壁纸。用自选图片生成颜色，色阶算法有差异。 |
| `followSystemNight` | 系统 | [App.swift](iOS/App.swift) · `preferredColorScheme` | 跟随系统或选浅色、深色。iOS 默认跟随系统。 |
| `notifyPermissionDenied` | 系统 | [Settings.swift](iOS/Settings.swift) · `requestAuthorization` | 主动开启后台提醒时向系统申请权限，拒绝后提示到系统设置修改。 |
| `fontScale` | 系统 | [Comments.swift](iOS/Comments.swift) · `fontScale` | 支持调整正文和卡片的字号。系统控件仍遵循动态字体。 |
| `forumFabFunction` | 对应 | [Feeds.swift](iOS/Feeds.swift) · `forumAction` | 发帖、刷新、回到顶部或隐藏。写入入口受安全模式限制。 |
| `hideBlockedContent` | 对应 | [Models.swift](iOS/Models.swift) · `hideBlockedContent` | 屏蔽结果可以完全隐藏或保留提示。 |
| `hideExplore` | 对应 | [Settings.swift](iOS/Settings.swift) · `hiddenTabs` | Android 的发现页对应首页，可通过底部导航隐藏。 |
| `defaultStart` | 对应 | [Settings.swift](iOS/Settings.swift) · `homepage` | 可选启动时显示的页面。目标被隐藏时回退到可用页面。 |
| `hideExplorePersonalized` | 对应 | [Settings.swift](iOS/Settings.swift) · `showRecommended` | 切换首页推荐栏目。 |
| `hideExploreConcern` | 对应 | [Settings.swift](iOS/Settings.swift) · `showFollowing` | 登录后可显示关注动态。 |
| `hideExploreSearchUser` | 对应 | [Settings.swift](iOS/Settings.swift) · `showHomeLookup` | 切换首页查人栏目，底部查人可另外设置。 |
| `mainNavOrder` | 对应 | [Settings.swift](iOS/Settings.swift) · `tabs` | 在导航设置中拖动排序。 |
| `mainNavHidden` | 对应 | [Settings.swift](iOS/Settings.swift) · `hiddenTabs` | 控制底部入口的可见性，全部隐藏时保留首页。 |
| `homeRefreshFab` | 对应 | [Feeds.swift](iOS/Feeds.swift) · `refreshButton` | 首页悬浮刷新按钮，查人栏目除外。 |
| `oksignBlacklist` | 对应 | [Refresh.swift](iOS/Refresh.swift) · `signExclusions` | 一键和自动签到都检查按名排除与已有的 ID 排除。名单由本机各账号共用，单个吧页手动签到独立。 |
| `hideForumIntroAndStat` | 对应 | [Feeds.swift](iOS/Feeds.swift) · `hideForumIntro` | 可隐藏吧简介和统计。 |
| `incognitoMode` | 对应 | [App.swift](iOS/App.swift) · `privateHistory` | 暂停新增浏览、搜索、进吧记录、单吧排序和关注刷新时间。原记录仍在。 |
| `hideMedia` | 对应 | [Feeds.swift](iOS/Feeds.swift) · `collapseMedia` | 列表可收起图片和视频，保留图集入口。 |
| `homePageScroll` | 待核 | — | 未发现有效引用。首页栏目本身支持滑动。 |
| `homePageShowHistoryForum` | 对应 | [Discovery.swift](iOS/Discovery.swift) · `showRecent` | 进吧页可显示最近访问。 |
| `imageDarkenWhenNightMode` | 对应 | [Comments.swift](iOS/Comments.swift) · `darkenImages` | 深色模式下压暗图片，在正文和图集生效。 |
| `imageLoadType` | 对应 | [Settings.swift](iOS/Settings.swift) · `imageLoadMode` | 四种加载方式。蜂窝网络、低数据模式和普通 Wi-Fi 的实际切换仍需真机验证。 |
| `imeHeight` | 系统 | [AccountActions.swift](iOS/AccountActions.swift) · `Composer` | 使用系统键盘及安全区域，不把 Android 键盘高度写入 iOS。 |
| `liftUpBottomBar` | 对应 | [ThreadView.swift](iOS/ThreadView.swift) · `liftReplyBar` | 可抬高帖子底部操作栏。 |
| `listItemsBackgroundIntermixed` | 待核 | — | 仅发现 utils.kt 中的 getIntermixedColorBackground 读取该值，未找到页面调用。 |
| `listSingle` | 对应 | [Discovery.swift](iOS/Discovery.swift) · `forumGrid` | 进吧默认单列，可启用多列，大号辅助字体下使用单列。 |
| `homeSortType` | 对应 | [Discovery.swift](iOS/Discovery.swift) · `barSort` | 进吧提供热度、最新、等级和名称排序。最新按吧 ID 降序。 |
| `littleTail` | 对应 | [AccountActions.swift](iOS/AccountActions.swift) · `useTail` | 支持编辑并选用发帖和回帖尾巴。 |
| `loadPictureWhenScroll` | 待核 | — | 未找到当前页面读取。iOS 使用惰性列表和按网络选择的图片加载方式。 |
| `oldTheme` | 系统 | [Appearance.swift](iOS/Appearance.swift) · `ThemeOptions` | 明暗模式和颜色配置分别保存，系统切换外观时保留主题选择。 |
| `oksignSlowMode` | 对应 | [App.swift](iOS/App.swift) · `nextSignDelay` | 慢速单吧请求间随机等待 3.5 至 8 秒。 |
| `oksignUseOfficialOksign` | 对应 | [Refresh.swift](iOS/Refresh.swift) · `useMSign` | 可选择优先按服务端等级和数量限额批量签到。 |
| `oksignFailAutoStop` | 对应 | [Refresh.swift](iOS/Refresh.swift) · `failStop` | 逐个签到遇错可停止。批量回执缺失或结果不明确时终止本轮。 |
| `picWatermarkType` | 对应 | [AccountActions.swift](iOS/AccountActions.swift) · `watermark` | 可选不加、用户名或吧名，默认吧名。 |
| `safeMode` | 对应 | [App.swift](iOS/App.swift) · `canWrite` | 默认开启只读模式。请求层另行阻止写入。 |
| `safeModeDialogDontShow` | 对应 | [ThreadView.swift](iOS/ThreadView.swift) · `suppressSafeNotice` | 允许关闭进帖提醒，退出安全模式重置。 |
| `radius` | 对应 | [Components.swift](iOS/Components.swift) · `mediaCorner` | 图片和视频圆角默认 8 点，可在 0 到 24 点之间调整。 |
| `signDay` | 对应 | [Refresh.swift](iOS/Refresh.swift) · `lastAutoDay` | 用完整本地日期区分不同月份和年份，按账号保存自动签到尝试日。 |
| `showBlockTip` | 待核 | — | 没有找到独立开关的有效引用。折叠提示由隐藏已屏蔽内容选项控制。 |
| `showBothUsernameAndNickname` | 对应 | [Comments.swift](iOS/Comments.swift) · `showUsername` | 回复作者的昵称和用户名不同时可同时显示。 |
| `showExperimentalFeatures` | 对应 | [Settings.swift](iOS/Settings.swift) · `showExperimentalFeatures` | 在关于页连续点版本号 7 次，间隔必须小于 500 毫秒。已开启的自动检查可随时关闭。 |
| `showShortcutInThread` | 待核 | — | HabitSettingsPage.kt 中对应的设置项已注释。 |
| `showTopForumInNormalList` | 待核 | — | 未找到读取属性或存储键的页面。iOS 的固定列表和已关注列表可以同时显示同一个吧。 |
| `statusBarDarker` | 系统 | [App.swift](iOS/App.swift) · `toolbarBackground` | 顶栏可着色，系统状态栏无独立压暗选项。 |
| `theme` | 系统 | [Appearance.swift](iOS/Appearance.swift) · `ThemeView` | 主题使用 SwiftUI 和本机颜色，系统表单外观由 iOS 控制。 |
| `translucentBackgroundAlpha` | 对应 | [Appearance.swift](iOS/Appearance.swift) · `opacity` | 阅读背景可调不透明度，正文额外减淡。 |
| `translucentBackgroundBlur` | 对应 | [Appearance.swift](iOS/Appearance.swift) · `blur` | 阅读背景可调模糊半径。 |
| `translucentBackgroundTheme` | 对应 | [Appearance.swift](iOS/Appearance.swift) · `pictureDark` | 阅读底色可随主题、浅色或深色。 |
| `translucentThemeBackgroundPath` | 系统 | [Appearance.swift](iOS/Appearance.swift) · `file` | 裁切并重新编码后保存在应用支持目录，不依赖用户原图路径。 |
| `translucentPrimaryColor` | 对应 | [Appearance.swift](iOS/Appearance.swift) · `color` | 支持自选、预设和从图片提取颜色。 |
| `useCustomTabs` | 系统 | [Appearance.swift](iOS/Appearance.swift) · `SFSafariViewController` | 用应用内 Safari 查看网页，系统负责浏览器控件。 |
| `useWebView` | 系统 | [Comments.swift](iOS/Comments.swift) · `browser` | 正文外链可以在应用内浏览或交给系统浏览器。登录有独立的非持久网页会话。 |
