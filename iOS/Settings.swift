import SwiftUI
import UserNotifications

struct SettingsView:View {
    @EnvironmentObject var store:Store
    @State private var clear = false
    var body:some View {
        Form {
            Section {
                Toggle("安全模式",isOn:$store.prefs.safe)
                if store.prefs.safe && store.prefs.suppressSafeNotice == true {
                    Button("恢复进帖时的安全提醒") { store.prefs.suppressSafeNotice = false }
                }
                if !store.prefs.safe {
                    Toggle("发布前提示风险",isOn:$store.prefs.warn)
                    if store.account != nil { row("编辑资料","pencil",.edit) }
                }
            } footer: {
                Text("默认只读。开启时禁止发布、点赞、收藏、关注、签到、上传和资料修改，仍可登录。使用非官方客户端写入可能触发账号限制。")
            }
            Section {
                row("账号管理","person.crop.circle",.accounts)
                row("屏蔽管理","eye.slash",.filters).accessibilityIdentifier("settings.filters")
                if store.canWrite { row("一键签到","calendar",.sign) }
                NavigationLink { SignNamesView() } label: {
                    Label("签到黑名单",systemImage:"calendar.badge.minus")
                }.accessibilityIdentifier("settings.signNames")
                NavigationLink("底部导航与首页") { NavigationSettings() }
            }
            Section("外观") {
                Picker("主题",selection:$store.prefs.dark) {
                    Text("跟随系统").tag(0); Text("浅色").tag(1); Text("深色").tag(2)
                }
                Picker("强调色",selection:$store.prefs.tint) {
                    let names = ["蓝色","青色","靛蓝","橙色","粉色","绿色","紫色"]
                    ForEach(names.indices,id:\.self) { i in Text(names[i]).tag(i) }
                }
                .disabled(store.prefs.theme?.enabled == true)
                row("颜色与背景","paintpalette",.theme).accessibilityIdentifier("settings.theme")
                row("应用图标","app.dashed",.icons)
                Toggle("顶栏着色",isOn:$store.prefs.tintedBar)
                Stepper("图片与视频圆角 \(Int(store.prefs.mediaCorner)) pt",
                    value:Binding(get:{ Int(store.prefs.mediaCorner) },set:{ store.prefs.mediaRadius = $0 }),in:0...24)
                Toggle("帖子双列列表",isOn:$store.prefs.twoColumns)
                Toggle("进吧多列布局",isOn:Binding(get:{ store.prefs.forumGrid ?? false },set:{ store.prefs.forumGrid = $0 }))
                Toggle("隐藏吧简介与统计",isOn:Binding(get:{ store.prefs.hideForumIntro ?? false },set:{ store.prefs.hideForumIntro = $0 }))
                Toggle("抬高帖子底部操作栏",isOn:Binding(get:{ store.prefs.liftReplyBar ?? true },set:{ store.prefs.liftReplyBar = $0 }))
                Toggle("紧凑模式",isOn:$store.prefs.compact)
                LabeledContent("正文字号",value:"\(Int((store.prefs.fontScale*100).rounded()))%")
                Slider(value:$store.prefs.fontScale,in:0.85...1.5,step:0.05)
            }
            Section("阅读习惯") {
                Picker("吧内默认排序",selection:$store.prefs.stickySort) {
                    Text("回复时间").tag(0); Text("发布时间").tag(1); Text("精品").tag(-1)
                }
                Text("在单个吧选择回复或发布时间后，该吧会记住排序。无痕或关闭历史记录时只在本次生效。")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("收藏帖只看楼主",isOn:$store.prefs.bookmarkLZ)
                Toggle("收藏帖倒序浏览",isOn:$store.prefs.bookmarkDescending)
                Toggle("同时显示用户名和昵称",isOn:$store.prefs.showUsername)
                Toggle("深色模式压暗图片",isOn:$store.prefs.darkenImages)
                Toggle("自动加载下一页",isOn:$store.prefs.autoLoad)
                Toggle("返回上次阅读位置",isOn:$store.prefs.resume)
                Picker("吧内悬浮按钮",selection:Binding(get:{ store.prefs.forumAction ?? .post },set:{ store.prefs.forumAction = $0 })) {
                    ForEach(ForumAction.allCases,id:\.self) { action in Text(action.label).tag(action) }
                }
                Toggle("默认只看楼主",isOn:$store.prefs.lz)
                Toggle("默认倒序",isOn:$store.prefs.descending)
                Toggle("显示 IP 属地",isOn:$store.prefs.showIP)
                Toggle("显示吧等级",isOn:$store.prefs.showLevel)
                Toggle("显示图片预览",isOn:$store.prefs.showPictures)
                if store.prefs.showPictures {
                    Picker("图片加载方式",selection:Binding(get:{ store.imageMode },set:{ store.prefs.imageLoadMode = $0 })) {
                        ForEach(ImageLoadMode.allCases,id:\.self) { mode in Text(mode.label).tag(mode) }
                    }
                    Text("智能省流量在普通 Wi-Fi 下优先原图，其他网络优先预览图。智能无图仅在普通 Wi-Fi 下自动加载。无图时仍可轻点查看。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle("收起帖子列表中的图片和视频",isOn:Binding(get:{ store.prefs.collapseMedia ?? false },set:{ store.prefs.collapseMedia = $0 }))
                    Picker("列表预览图数量",selection:$store.prefs.thumbnails) {
                        Text("1 张").tag(1); Text("3 张").tag(3); Text("6 张").tag(6); Text("9 张").tag(9)
                    }
                }
            }
            Section("发布") {
                Toggle("保存文字草稿",isOn:$store.prefs.rememberDrafts)
                Toggle("从「文件」选图",isOn:Binding(get:{ store.prefs.filePicker ?? false },set:{ store.prefs.filePicker = $0 }))
                Picker("上传图片水印",selection:Binding(get:{ store.prefs.watermark ?? .forum },set:{ store.prefs.watermark = $0 })) {
                    ForEach(PictureWatermark.allCases,id:\.self) { choice in Text(choice.label).tag(choice) }
                }
                Toggle("上传时请求保留原图",isOn:$store.prefs.original)
                if store.prefs.original {
                    Toggle("允许上传未处理的原文件",isOn:Binding(get:{ store.prefs.preserveImageFile ?? false },set:{ store.prefs.preserveImageFile = $0 }))
                    Text("未处理的图片可能包含拍摄位置等信息。仅支持 10 MB 内的 JPEG、PNG 和 GIF，其他图片会转为静态 JPEG。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("添加小尾巴",isOn:$store.prefs.useTail)
                if store.prefs.useTail { TextField("小尾巴内容",text:$store.prefs.tail,axis:.vertical) }
            }
            Section {
                if store.account != nil {
                    Toggle("后台检查新消息",isOn:Binding(get:{ store.notificationsEnabled },set:{ on in
                        if !on { store.setNotifications(false); store.scheduleRefresh(); return }
                        let owner = store.selected
                        Task {
                            if (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])) == true,
                               owner == store.selected {
                                store.setNotifications(true); store.scheduleRefresh()
                            } else { store.alert = "请在系统设置中开启通知权限" }
                        }
                    }))
                }
                Picker("帖子中的网页链接",selection:$store.prefs.browser) {
                    Text("系统浏览器").tag(0)
                    Text("应用内浏览").tag(1)
                }
                Toggle("无痕浏览",isOn:$store.prefs.privateHistory)
                Toggle("记录浏览历史",isOn:$store.prefs.history)
                Toggle("记录搜索历史",isOn:$store.prefs.saveSearch)
                Toggle("允许第三方回帖镜像",isOn:$store.prefs.mirror)
            } header: { Text("隐私") } footer: {
                Text("开启后，当官方回帖列表为空时，将向上游使用的 eztb 镜像发送公开用户 ID 与页码。不会转发百度登录信息。无痕浏览暂停本机历史记录。")
            }
            Section {
                row("浏览历史","clock",.history)
                Button("清理图片和网络缓存") {
                    Pictures.thumbnails.removeAllObjects()
                    URLCache.shared.removeAllCachedResponses()
                    Task {
                        do {
                            try await WallpaperLibrary.shared.clear()
                            store.alert = "缓存已清理"
                        } catch { store.alert = "推荐壁纸缓存清理失败，\(error.localizedDescription)" }
                    }
                }
                Button("清空浏览和搜索记录",role:.destructive) { clear = true }
                row("关于与致谢","info.circle",.about)
            }
        }.navigationTitle("设置")
        .confirmationDialog("清空本机浏览、进吧、各吧排序与搜索记录？",isPresented:$clear,titleVisibility:.visible) {
            Button("清空",role:.destructive) {
                store.searches = []; store.visits = []; store.recent = []; store.forumOrders = ForumOrders()
                store.followingRefresh = FollowingRefresh()
            }
        }
    }
}
struct NavigationSettings:View {
    @EnvironmentObject var store:Store
    var body:some View {
        List {
            Section("首页") {
                Toggle("显示推荐",isOn:$store.prefs.showRecommended)
                Toggle("显示首页刷新按钮",isOn:$store.prefs.refreshButton)
                Toggle("进吧显示最近访问",isOn:$store.prefs.showRecent)
                Toggle("显示热帖",isOn:$store.prefs.showHot)
                Toggle("显示关注动态",isOn:$store.prefs.showFollowing)
                Toggle("在首页显示查人",isOn:Binding(get:{ store.prefs.showHomeLookup ?? true },set:{ store.prefs.showHomeLookup = $0 }))
                Picker("启动时打开",selection:Binding(get:{ store.prefs.homepage.resolved(in:store.tabs) },set:{ store.prefs.homepage = $0 })) {
                    ForEach(store.tabs) { tab in Text(tab.rawValue).tag(tab) }
                }
            }
            Section("拖动调整底部顺序") {
                ForEach(store.prefs.tabs) { item in
                    Label(item.rawValue,systemImage:item.icon)
                }.onMove { store.prefs.tabs.move(fromOffsets:$0,toOffset:$1) }
            }
            Section("可选入口") {
                ForEach(store.prefs.tabs) { item in
                    Toggle(item.rawValue,isOn:Binding(get:{ !(store.prefs.hiddenTabs ?? []).contains(item) },set:{ on in
                        var hidden = store.prefs.hiddenTabs ?? []
                        hidden.removeAll { $0 == item }
                        if !on { hidden.append(item) }
                        store.prefs.hiddenTabs = hidden
                        if !on && store.prefs.homepage == item { store.prefs.homepage = SectionTab.home.resolved(in:store.tabs) }
                    }))
                }
                if store.tabs.count == 1 {
                    Text("仅有一个可用页面时收起底栏。全部隐藏时保留首页，右上角仍可进入设置。").font(.footnote).foregroundStyle(.secondary)
                }
                Button("恢复默认导航") {
                    store.prefs.tabs = SectionTab.allCases; store.prefs.hiddenTabs = []; store.prefs.homepage = .home
                    store.prefs.showHomeLookup = true; store.prefs.showRecommended = true
                    store.prefs.showFollowing = true; store.prefs.showHot = true
                }
            }
        }.environment(\.editMode,.constant(.active)).navigationTitle("导航")
    }
}
struct HistoryView:View {
    @EnvironmentObject var store:Store
    @State private var text = ""
    @State private var index = 0
    @State private var clear = false
    @State private var limit = 100
    var body:some View {
        List {
            Picker("历史类型",selection:$index) { Text("帖子").tag(0); Text("贴吧").tag(1); Text("搜索").tag(2) }.pickerStyle(.segmented)
            if index == 0 {
                let filtered = store.visits.filter { text.isEmpty || ($0.title+$0.bar).localizedCaseInsensitiveContains(text) }
                ForEach(Array(filtered.prefix(limit)).historyGroups()) { group in
                    Section(group.title) {
                        ForEach(group.visits) { h in
                            NavigationLink(value:store.prefs.resume ? Route.resumed(h.tid,h.pid,h.authorOnly ?? store.prefs.lz) : Route.thread(h.tid,"")) {
                                VStack(alignment:.leading,spacing:6) {
                                    Text(h.title).lineLimit(2)
                                    if let floor = h.floor,floor > 0 {
                                        Text("上次读到第 \(floor) 楼" + (h.authorOnly == true ? " · 只看楼主" : "")).font(.caption).foregroundStyle(.tint)
                                    }
                                    Text(h.bar.barLabel + " · " + h.at.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                            }.swipeActions { Button("删除",role:.destructive) { store.visits.removeAll { $0.tid == h.tid } } }
                        }
                    }
                }
                if filtered.count > limit {
                    Button("加载更多（\(min(limit+100,filtered.count))/\(filtered.count)）") { limit += 100 }
                        .accessibilityIdentifier("history.more")
                }
                if filtered.isEmpty { StatusView(message:"暂无浏览历史") }
                Section {
                    Text("按今天和更早分组，每页 100 条，最多保留 500 条。").font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                let rows = index == 1 ? store.recent : store.searches
                ForEach(rows.filter { text.isEmpty || $0.localizedCaseInsensitiveContains(text) },id:\.self) { value in
                    NavigationLink(value: index == 1 ? Route.bar(value) : Route.search("",value)) { Text(value) }
                        .swipeActions {
                            Button("删除",role:.destructive) {
                                if index == 1 { store.recent.removeAll { $0 == value }; store.forumOrders[value] = nil }
                                else { store.searches.removeAll { $0 == value } }
                            }
                        }
                }
                if rows.isEmpty { StatusView(message:"暂无记录") }
            }
        }.navigationTitle("浏览历史").searchable(text:$text)
        .onChange(of:text) { _,_ in limit = 100 }
        .onChange(of:index) { _,_ in limit = 100 }
        .toolbar { Button("清空",systemImage:"trash") { clear = true } }
        .confirmationDialog("确定清空当前分类？",isPresented:$clear,titleVisibility:.visible) {
            Button("清空",role:.destructive) {
                if index == 0 { store.visits = [] }
                else if index == 1 { store.recent = []; store.forumOrders = ForumOrders() }
                else { store.searches = [] }
            }
        }
    }
}
struct FiltersView:View {
    @EnvironmentObject var store:Store
    @State private var word = ""
    @State private var regex = false
    @State private var username = ""
    @State private var forum = ""
    @State private var uid = ""
    var body:some View {
        Form {
            Toggle("启用屏蔽",isOn:$store.prefs.blacklist.enabled)
            Toggle("完全隐藏已屏蔽内容",isOn:Binding(get:{ store.prefs.blacklist.hideBlockedContent ?? false },set:{ store.prefs.blacklist.hideBlockedContent = $0 }))
                .disabled(!store.prefs.blacklist.enabled).accessibilityIdentifier("filters.hide")
            Toggle("屏蔽视频帖",isOn:$store.prefs.blockVideos)
            Toggle("首页只推荐已关注的吧",isOn:$store.prefs.onlyFollowing).disabled(store.account == nil)
            Toggle("隐藏置顶帖",isOn:$store.prefs.blacklist.hidePinned)
            Toggle("首页隐藏已读帖",isOn:$store.prefs.blacklist.hideRead)
            Section("关键词 · 同时过滤帖子、楼层和楼中楼") {
                Toggle("正则表达式",isOn:$regex)
                if regex {
                    TextField("输入正则表达式",text:$word).textInputAutocapitalization(.never).autocorrectionDisabled()
                    let valid = FilterRules.expression(word.clean) != nil
                    if !valid && !word.clean.isEmpty { Text("表达式无效，请检查括号和转义符。").foregroundStyle(.red).font(.caption) }
                    Button("添加正则规则") {
                        let old = store.prefs.blacklist.patterns ?? []
                        if !old.contains(word.clean) { store.prefs.blacklist.patterns = old + [word.clean] }
                        word = ""
                    }.disabled(!valid)
                } else {
                    entry("输入关键词，多个词用空格隔开",$word) {
                        for part in word.split(whereSeparator:\.isWhitespace).map(String.init) {
                            if !store.prefs.blacklist.keywords.contains(part) { store.prefs.blacklist.keywords.append(part) }
                        }
                    }
                }
                ForEach(store.prefs.blacklist.patterns ?? [],id:\.self) { pattern in
                    Label(pattern,systemImage:"textformat.abc").monospaced().foregroundStyle(.tint)
                }.onDelete { store.prefs.blacklist.patterns?.remove(atOffsets:$0) }
                ForEach(store.prefs.blacklist.keywords,id:\.self) { Text($0) }.onDelete { store.prefs.blacklist.keywords.remove(atOffsets:$0) }
            }
            Section("屏蔽的吧") {
                entry("输入吧名",$forum) {
                    let name = forum.clean.withoutBar
                    if !store.prefs.blacklist.bars.contains(name) { store.prefs.blacklist.bars.append(name) }
                }
                ForEach(store.prefs.blacklist.bars,id:\.self) { Text($0.barLabel) }.onDelete { store.prefs.blacklist.bars.remove(atOffsets:$0) }
            }
            Section("本地屏蔽用户") {
                entry("输入完整用户名",$username) {
                    let old = store.prefs.blacklist.usernames ?? []
                    if !old.contains(username.clean) { store.prefs.blacklist.usernames = old + [username.clean] }
                }
                ForEach(store.prefs.blacklist.usernames ?? [],id:\.self) { name in Text(name) }
                    .onDelete { store.prefs.blacklist.usernames?.remove(atOffsets:$0) }
                entry("输入用户 ID",$uid) {
                    if uid.clean.number > 0 { store.prefs.blacklist.members[uid.clean] = uid.clean }
                }
                ForEach(store.prefs.blacklist.members.keys.sorted(),id:\.self) { key in
                    LabeledContent(store.prefs.blacklist.members[key] ?? key,value:key)
                        .swipeActions { Button("移除",role:.destructive) { store.prefs.blacklist.members[key] = nil } }
                }
            }
        }.navigationTitle("屏蔽管理")
    }
    func entry(_ label:String,_ text:Binding<String>,action:@escaping ()->Void) -> some View {
        HStack {
            TextField(label,text:text)
            Button("添加") { action(); text.wrappedValue = "" }.disabled(text.wrappedValue.clean.isEmpty)
        }
    }
}
struct AboutView:View {
    @EnvironmentObject private var store:Store
    @State private var license = ""
    @State private var versionTaps = VersionTaps()
    @State private var experimentalNotice = ""
    var body:some View {
        List {
            Section {
                VStack(spacing:10) {
                    Image(systemName:"bubble.left.and.text.bubble.right.fill").font(.largeTitle).foregroundStyle(.tint)
                    Text("贴吧 Lite").font(.title2.bold())
                    Button {
                        if versionTaps.register(at:ProcessInfo.processInfo.systemUptime) {
                            let enable = store.prefs.showExperimentalFeatures != true
                            store.prefs.showExperimentalFeatures = enable
                            experimentalNotice = enable ? "已显示实验功能" : "已隐藏实验功能"
                        }
                    } label: {
                        Text("iOS 1.9.1 · 构建 \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1")")
                            .font(.caption).frame(minHeight:44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("about.version")
                    if !experimentalNotice.isEmpty {
                        Text(experimentalNotice).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("非官方第三方客户端，与百度公司无关。仅供学习交流，禁止商业用途。").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.padding(.vertical).frame(maxWidth:.infinity)
            }
            Section {
                Button("检查 iOS 更新",systemImage:"arrow.triangle.2.circlepath") { Task { await store.checkUpdate(manual:true) } }
                    .disabled(store.checkingUpdate)
                // Keep an existing opt-in visible until it is switched off, including after an upgrade.
                if store.prefs.showExperimentalFeatures == true || store.prefs.checkPreviews == true {
                    Toggle("自动检查预览版",isOn:Binding(get:{ store.prefs.checkPreviews == true },set:{ store.prefs.checkPreviews = $0 }))
                        .accessibilityIdentifier("about.previews")
                }
                if store.checkingUpdate { ProgressView("检查中") }
                if let version = store.availableUpdate {
                    Link("查看 \(version.version) · 构建 \(version.build)",destination:version.page)
                }
                if !store.updateMessage.isEmpty { Text(store.updateMessage).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("版本更新") } footer: {
                if store.prefs.showExperimentalFeatures == true || store.prefs.checkPreviews == true {
                    Text("自动检查默认关闭。开启后会在前台向 GitHub 查询本项目公开发布的 IPA，不发送贴吧账号信息，也不会自动安装。")
                } else {
                    Text("手动检查只查询 GitHub 上本项目公开发布的 IPA，不会自动安装。")
                }
            }
            Section("项目") {
                Link("iOS 源码",destination:URL(string:"https://github.com/Pedrol1908/Tieba")!)
                Link("版本与更新",destination:URL(string:"https://github.com/Pedrol1908/Tieba/releases")!)
                Link("问题反馈",destination:URL(string:"https://github.com/Pedrol1908/Tieba/issues")!)
                NavigationLink("GNU GPL v3") {
                    ScrollView { Text(license).textSelection(.enabled).font(.footnote.monospaced()).padding() }.navigationTitle("GPL v3")
                }
            }
            Section("致谢") {
                Link("Aur5411 · TiebaApp 1.9.1",destination:URL(string:"https://github.com/Aur5411/TiebaApp")!)
                Link("HuanCheng65 · TiebaLite",destination:URL(string:"https://github.com/HuanCheng65/TiebaLite")!)
                Link("makise2060 · FluxTie",destination:URL(string:"https://github.com/makise2060/FluxTie")!)
                Text("感谢上游贡献者、公开协议维护者、eztb 和参与反馈的用户。").font(.subheadline)
            }
        }.navigationTitle("关于").task {
            if let url = Bundle.main.url(forResource:"LICENSE",withExtension:nil) { license = (try? String(contentsOf:url,encoding:.utf8)) ?? "" }
        }
    }
}
