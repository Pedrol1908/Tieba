import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store:Store
    @State private var visited = Set<HomeSection>()
    private var sectionIndex:Binding<Int> {
        Binding(get:{ store.homePages.firstIndex(of:store.homeSection) ?? 0 },set:{ index in
            guard store.homePages.indices.contains(index) else { return }
            let next = store.homePages[index]
            if store.homeSection == next { store.homeRefresh += 1 }
            else { store.homeSection = next }
        })
    }
    var body: some View {
        VStack(spacing:0) {
            Strip(titles:store.homePages.map(\.rawValue),index:sectionIndex).padding(.bottom,6)
            TabView(selection:$store.homeSection) {
                ForEach(store.homePages,id:\.self) { page in
                    ZStack {
                        if page == store.homeSection || visited.contains(page) { content(page) }
                        else { Color.clear }
                    }.tag(page)
                }
            }.tabViewStyle(.page(indexDisplayMode:.never))
            .onChange(of:store.homeSection,initial:true) { _,page in visited.insert(page) }
        }.overlay(alignment:.bottomTrailing) {
            if store.prefs.refreshButton && store.homeSection != .lookup {
                Button("刷新",systemImage:"arrow.clockwise") { store.homeRefresh += 1 }
                    .labelStyle(.iconOnly).buttonStyle(.borderedProminent).buttonBorderShape(.circle).controlSize(.large).padding()
            }
        }
    }
    @ViewBuilder private func content(_ section:HomeSection) -> some View {
        switch section {
        case .recommended:
            let scope = RecommendationScope(owner:store.account?.id,
                enabled:store.prefs.onlyFollowing && store.prefs.blacklist.enabled,revision:store.followedRevision)
            FeedView(feed:.recommended,section:section,scope:scope).id(scope)
        case .topics: TopicsView(embedded:true)
        case .hot: FeedView(feed:.hot("1"),section:section)
        case .following: FeedView(feed:.following,section:section)
        case .lookup: LookupView()
        }
    }
}

struct ForumView: View {
    let name:String
    @EnvironmentObject var store:Store
    @State private var selectedSort:Int?
    @State private var category = 0
    @State private var extra:Feed?
    @State private var bar:Bar?
    @State private var categories:[String:Int] = [:]
    @State private var tabs:[ForumTab] = []
    @State private var busy = false
    @State private var loadedRevision = ""
    @State private var forumTBS = ""
    @State private var reload = 0
    @State private var needsRefresh = false
    private var sort:Int { selectedSort ?? store.forumOrders.order(for:name,default:store.prefs.stickySort) }
    private var feed:Feed { extra ?? .forum(name,sort,sort == -1 ? category : -1) }
    private func order(_ value:Int?,category:Int = 0) {
        selectedSort = value
        self.category = category
        extra = nil
        if store.prefs.history && !store.prefs.privateHistory && (value == nil || value == 0 || value == 1) {
            store.forumOrders[name] = value
        }
    }
    @ViewBuilder private func tabMenu(_ bar:Bar) -> some View {
        ForEach(tabs) { tab in
            if tab.sorts.isEmpty {
                Button(tab.title) { extra = .tab(name,bar.id,tab,tab.initialSort) }
            } else {
                Menu(tab.title) {
                    ForEach(tab.sorts) { option in
                        Button(option.title) { extra = .tab(name,bar.id,tab,option.id) }
                    }
                }
            }
        }
    }
    var body: some View {
        FeedView(feed:feed,header:bar,onBatch:{ batch in
            if let b = batch.forum,!busy {
                if bar == nil { store.remember(b.name) }
                bar = b
                forumTBS = batch.forumTBS
                loadedRevision = store.forumRevision
                needsRefresh = false
                categories = batch.categories
                tabs = batch.forumTabs
            }
        },onCommand:action,forumBusy:busy,refreshForum:needsRefresh ? refresh : nil)
        .id(feed).id(reload)
        .navigationTitle(name.barLabel)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement:.topBarTrailing) {
                Button("吧内搜索",systemImage:"magnifyingglass") { store.path.append(.search(name,"")) }
                if store.canWrite, let bar {
                    Button("发帖",systemImage:"square.and.pencil") { store.compose(Draft(fid:bar.id,bar:bar.name)) }
                }
                Menu {
                    Section("排序") {
                        Button("回复时间",systemImage:"clock") { order(0) }
                        Button("发布时间",systemImage:"calendar") { order(1) }
                        if store.forumOrders[name] != nil && store.prefs.history && !store.prefs.privateHistory {
                            Button("恢复默认排序",systemImage:"arrow.uturn.backward") { order(nil) }
                        }
                        if store.account != nil {
                            Button("仅看关注",systemImage:"person.2") { order(2) }
                        }
                        Menu("精品",systemImage:"star") {
                            Button("全部精品") { order(-1) }
                            ForEach(categories.keys.sorted(),id:\.self) { key in
                                if let value = categories[key], value > 0 {
                                    Button(key) { order(-1,category:value) }
                                }
                            }
                        }
                        if let bar { tabMenu(bar) }
                    }
                    Toggle("双列浏览",isOn:$store.prefs.twoColumns)
                    if let bar {
                        Button("贴吧资料与吧规",systemImage:"info.circle") { store.path.append(.forumDetails(bar)) }
                        if let link = bar.shortcutURL {
                            Button("复制本吧快捷链接",systemImage:"link") {
                                UIPasteboard.general.string = link.absoluteString
                                store.alert = "已复制。在「快捷指令」中添加「打开指定贴吧」，粘贴此链接，再将快捷指令添加到主屏幕。"
                            }
                        }
                    }
                    Button(store.savedBars.contains(name) ? "取消固定" : "固定到进吧",systemImage:"pin") {
                        store.togglePin(name)
                    }
                    if let url = "https://tieba.baidu.com/f?kw=\(name.encoded)".secureURL { ShareLink(item:url) }
                } label:{ Image(systemName:"ellipsis") }.disabled(busy)
                    .accessibilityLabel("吧页选项").accessibilityIdentifier("forum.options")
            }
        }
        .onAppear {
            if bar != nil && loadedRevision != store.forumRevision { needsRefresh = true }
        }
        .onChange(of:store.forumRevision) { _,value in
            if bar != nil && loadedRevision != value { needsRefresh = true }
        }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.significantTimeChangeNotification)) { _ in
            if bar != nil && store.account != nil { needsRefresh = true }
        }
    }
    private func refresh() {
        extra = nil
        reload += 1
    }
    private func valid(_ command:ForumCommand) -> Bool {
        store.canWrite && !needsRefresh && loadedRevision == store.forumRevision &&
            command.matches(bar,owner:store.selected,session:store.writeSession)
    }
    private func action(_ command:ForumCommand) {
        guard let current = bar,!busy,valid(command),!store.manualSigning,!store.backgroundBusy else { return }
        let client = store.client, signing = command.action == .sign
        if signing { store.manualSigning = true }
        busy = true
        Task {
            defer { busy = false; if signing { store.manualSigning = false } }
            guard valid(command) else { return }
            do {
                if signing {
                    let result = try await client.sign(current,bonus:store.prefs.doubleXP,forumTBS:forumTBS)
                    guard store.writeSession == command.session else { return }
                    bar = result.bar
                    store.signRevision += 1
                    store.alert = result.message
                } else {
                    let result = try await client.likeBar(current,forumTBS:forumTBS)
                    guard store.writeSession == command.session else { return }
                    bar = result
                    store.followedRevision += 1
                }
                loadedRevision = store.forumRevision
            } catch {
                guard store.writeSession == command.session else { return }
                needsRefresh = true
                store.alert = error.localizedDescription + "\n请先刷新吧页，核对结果后再操作。"
            }
        }
    }
}

struct ForumProgress:View {
    let bar:Bar
    var body:some View {
        VStack(alignment:.leading,spacing:5) {
            if !bar.levelName.isEmpty { Text(bar.levelName).fontWeight(.medium) }
            if let progress = bar.levelProgress {
                ProgressView(value:progress).accessibilityLabel("等级进度")
                Text("经验 \(bar.score) / \(bar.threshold)").monospacedDigit()
                    .accessibilityIdentifier("forum.experience")
            }
            if bar.signed {
                Text(bar.signTitle + (bar.rank > 0 ? " · 今日第 \(bar.rank) 位" : ""))
                    .foregroundStyle(.green).accessibilityIdentifier("forum.streak")
            }
        }.font(.subheadline).foregroundStyle(.secondary)
    }
}

struct ForumControls:View {
    let bar:Bar
    let owner:String
    let session:UUID
    let perform:(ForumCommand) -> Void
    @State private var pending:ForumCommand?
    private func command(_ action:ForumCommand.Action) -> ForumCommand {
        ForumCommand(action:action,forum:bar,owner:owner,session:session)
    }
    var body:some View {
        HStack(spacing:12) {
            if bar.liked {
                Button(bar.signed ? "今天已签到" : "签到",systemImage:"calendar.badge.checkmark") {
                    perform(command(.sign))
                }.buttonStyle(.borderedProminent).disabled(bar.signed).accessibilityIdentifier("forum.sign")
                Spacer(minLength:0)
                Button("取消关注") { pending = command(.unfollow) }
                    .buttonStyle(.bordered).accessibilityIdentifier("forum.unfollow")
                    .alert("取消关注\(pending?.forum.name.barLabel ?? "")？",
                        isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } }),
                        presenting:pending) { selected in
                            Button("确认取消关注",role:.destructive) { perform(selected) }
                            Button("保留关注",role:.cancel) {}
                        } message: { _ in
                            Text("取消关注可能影响等级和连续签到记录。")
                        }
            } else {
                Button("关注本吧",systemImage:"person.badge.plus") { perform(command(.follow)) }
                    .buttonStyle(.borderedProminent).accessibilityIdentifier("forum.follow")
            }
        }.controlSize(.regular)
    }
}

#if DEBUG && targetEnvironment(simulator)
struct ForumControlsPreview:View {
    @State private var bar = Bar(Node(["id":17,"name":"示例","is_like":1,"cur_score":42,"levelup_score":100,
        "level_name":"新星","sign_in_info":["user_info":["is_sign_in":1,"cont_sign_num":7,"user_sign_rank":12]]] as Object))
    @State private var session = UUID()
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            if bar.liked { ForumProgress(bar:bar) }
            ForumControls(bar:bar,owner:"41",session:session) { command in
                if command.matches(bar,owner:"41",session:session),command.action == .unfollow {
                    bar = bar.afterFollow(Node())
                }
            }
        }.padding()
    }
}
#endif

struct FeedView: View {
    let feed:Feed
    var header:Bar?
    var onBatch:((Batch)->Void)?
    var onCommand:((ForumCommand)->Void)?
    var forumBusy = false
    var refreshForum:(()->Void)?
    var section:HomeSection?
    var scope:RecommendationScope?
    @EnvironmentObject var store:Store
    @State private var rows:[Story] = []
    @State private var feedback:Story?
    @State private var cursor = Cursor()
    @State private var problem = ""
    @State private var loading = false
    @State private var started = false
    @State private var token = UUID()
    @State private var note = ""
    @State private var topics:[HotTopic] = []
    @State private var hotTabs:[Node] = []
    @State private var hotCode = ""
    @State private var count = 0
    @State private var following = Set<String>()
    @State private var lastRevision:Int?
    @State private var position = ScrollPosition(edge:.top)
    var isHome: Bool {
        switch feed { case .recommended,.following,.hot: true; default:false }
    }
    private struct FeedItem:Identifiable {
        let story:Story, blocked:Bool
        var id:String { story.id }
    }
    private var visible:[FeedItem] {
        let rules = store.prefs.blacklist
        let read = rules.enabled && rules.hideRead && isHome ? Set(store.visits.map(\.tid)) : []
        return rows.compactMap { s in
            if rules.enabled && store.prefs.blockVideos && !s.video.isEmpty { return nil }
            if let scope,!scope.permits(s,followed:following) { return nil }
            let display = rules.display(s)
            guard display != .hidden && !read.contains(s.tid) else { return nil }
            return FeedItem(story:s,blocked:display == .placeholder)
        }
    }
    var body: some View {
        ScrollView {
            LazyVStack(spacing:10) {
                if let header { forumHeader(header) }
                if case .hot = feed { hotHeader }
                if !note.isEmpty {
                    Text(note).font(.caption).foregroundStyle(.secondary).padding(.horizontal)
                }
                if case .topic(let topic) = feed {
                    Text(topic.summary).font(.subheadline).foregroundStyle(.secondary).padding(.horizontal)
                }
                let stories = visible
                if !stories.isEmpty {
                    let dual = store.prefs.twoColumns
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10,alignment:.top),count:dual ? 2 : 1),spacing:10) {
                        ForEach(stories) { item in
                            if item.blocked {
                                BlockNotice(text:"已按屏蔽规则折叠")
                            } else {
                                StoryCard(story:item.story,dual:dual,allowLike:feed.allowsThreadLikes,
                                          onFeedback:{ feedback = item.story })
                            }
                        }
                    }.padding(.horizontal,dual ? 10 : 12)
                }
                if loading {
                    ProgressView(rows.isEmpty ? "正在加载" : "").padding(.vertical,rows.isEmpty ? 60 : 12)
                } else if !problem.isEmpty {
                    StatusView(message:problem,compact:!rows.isEmpty,retry:{ Task { await fetch(rows.isEmpty) } })
                } else if started {
                    if stories.isEmpty { StatusView(message:rows.isEmpty ? "暂无内容" : "当前内容已被屏蔽规则隐藏",compact:!rows.isEmpty) }
                    if stories.isEmpty && (cursor.hasMore || !cursor.pending.isEmpty) {
                        Button("继续查找") { Task { await fetch(false) } }.padding()
                            .accessibilityIdentifier("feed.continue")
                    } else if cursor.hasMore || !cursor.pending.isEmpty {
                        MoreButton(key:String(count)) { Task { await fetch(false) } }
                    } else if !stories.isEmpty {
                        Text("已显示全部").font(.footnote).foregroundStyle(.secondary).padding()
                    }
                }
            }.frame(maxWidth:980).padding(.vertical,10).frame(maxWidth:.infinity)
        }
        .background { ReadingBackground() }
        .readingScheme()
        .scrollPosition($position)
        .overlay(alignment:.bottomTrailing) {
            if let header { forumButton(header) }
        }
        .refreshable { await fetch(true) }
        .sheet(item:$feedback) { story in
            FeedbackView(story:story) { rows.removeAll { $0.id == story.id } }
        }
        .task(id:store.revision) { if lastRevision != store.revision { await fetch(true) } }
        .onChange(of:store.homeRefresh) { _,_ in
            guard section == store.homeSection else { return }
            refreshAtTop()
        }
    }
    private func forumHeader(_ header:Bar) -> some View {
        VStack(alignment:.leading,spacing:10) {
            NavigationLink(value:Route.forumDetails(header)) {
                VStack(alignment:.leading,spacing:5) {
                    BarRow(bar:header,showDetails:store.prefs.hideForumIntro != true)
                    if store.prefs.hideForumIntro != true && !header.summary.isEmpty && header.members > 0 {
                        Text(header.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                    if case .forum(_,let sort,let cid) = feed {
                        LabelPill(text:cid >= 0 ? "精品" : (sort == 1 ? "发布时间" : (sort == 2 ? "仅看关注" : "回复时间")))
                    } else if case .tab(_,_,let tab,let sort) = feed {
                        let label = tab.sorts.first { $0.id == sort }?.title
                        LabelPill(text:tab.title + (label.map { " · " + $0 } ?? ""))
                    }
                }
            }.buttonStyle(.plain)
            if let refreshForum {
                Button("刷新吧页并核对状态",systemImage:"arrow.clockwise",action:refreshForum)
                    .buttonStyle(.bordered).disabled(loading || forumBusy)
            } else {
                if header.liked && store.prefs.hideForumIntro != true { ForumProgress(bar:header) }
                if store.canWrite,let onCommand {
                    ForumControls(bar:header,owner:store.selected,session:store.writeSession,perform:onCommand)
                        .disabled(loading || forumBusy || store.manualSigning || store.backgroundBusy)
                }
            }
        }.padding().background { ReadingCard() }.padding(.horizontal,12)
    }
    private func refreshAtTop() {
        position.scrollTo(edge:.top)
        Task { await fetch(true) }
    }
    @ViewBuilder private func forumButton(_ forum:Bar) -> some View {
        let action = store.prefs.forumAction ?? .post
        if action != .hide && (action != .post || store.canWrite) {
            let symbol = action == .refresh ? "arrow.clockwise" : (action == .post ? "square.and.pencil" : "arrow.up.to.line")
            Button(action.label,systemImage:symbol) {
                switch action {
                case .post: store.compose(Draft(fid:forum.id,bar:forum.name))
                case .refresh: refreshAtTop()
                case .backToTop: withAnimation { position.scrollTo(edge:.top) }
                case .hide: break
                }
            }.labelStyle(.iconOnly).buttonStyle(.borderedProminent).buttonBorderShape(.circle)
                .controlSize(.large).padding().disabled(loading && action == .refresh)
        }
    }
    @ViewBuilder var hotHeader: some View {
        if !hotTabs.isEmpty {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(hotTabs.indices,id:\.self) { i in
                        let tab = hotTabs[i]
                        let code = tab.text("tabCode","tab_code")
                        let label = tab.text("tabName","tab_name","name")
                        if !label.isEmpty {
                            Button(label) { hotCode = code; Task { await fetch(true) } }
                                .buttonStyle(.bordered).tint(hotCode == code ? Color.accentColor : .secondary)
                        }
                    }
                }.padding(.horizontal)
            }.scrollIndicators(.hidden)
        }
        if let item = topics.first, !item.name.isEmpty {
            Button { store.path.append(.topics) } label: {
                Label(item.name,systemImage:"flame.fill").lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal)
            }
        }
    }
    private func page(_ client:Client,_ start:Cursor) async throws -> Batch {
        #if DEBUG && targetEnvironment(simulator)
        if feed == .following && ProcessInfo.processInfo.environment["TIEBA_PREVIEW"] == "following-fixture" {
            let first = start.page == 1
            let row:Object = ["threadId":first ? 171 : 172,"firstPostId":221,"title":"关注动态测试帖","forumName":"示例"]
            let entry:Object = ["recommendType":first ? 2 : 1,"threadList":row]
            let data:Object = ["threadInfo":[entry],"pageTag":"fixture-next","hasMore":1,"requestUnix":25]
            return Batch.following(Node(data),cursor:start)
        }
        #endif
        return try await client.load(hotCode.isEmpty ? feed : .hot(hotCode),cursor:start)
    }
    func fetch(_ reset:Bool) async {
        guard reset || (!loading && (cursor.hasMore || !cursor.pending.isEmpty)) else { return }
        let revision = store.revision
        let forumRevision = store.forumRevision
        let id = UUID(); token = id; loading = true; problem = ""
        defer { if token == id { loading = false } }
        let remember = store.prefs.history && !store.prefs.privateHistory
        var start = reset ? Cursor() : cursor
        if reset && feed == .following {
            start = store.followingRefresh.initial(owner:store.selected,remember:remember)
        }
        do {
            let client = store.client
            if let scope,scope.owner != client.account?.id { return }
            if reset,let scope {
                let forums = try await client.allBars()
                try Task.checkCancellation()
                guard token == id,scope.owner == store.selected,scope.revision == store.followedRevision else { return }
                following = Set(forums.map(\.id))
                if forums.isEmpty { throw Failure("请先关注贴吧，或在屏蔽管理中关闭只推荐已关注的吧。") }
            }
            let likesVersion = store.threadLikes.version
            let response = try await page(client,start)
            try Task.checkCancellation()
            guard token == id,client.account?.id == store.account?.id else { return }
            if let scope,scope.revision != store.followedRevision { return }
            if reset,feed == .following,let owner = client.account?.id {
                store.followingRefresh.record(response.next.stamp,owner:owner,current:store.selected,
                    remember:remember && store.prefs.history && !store.prefs.privateHistory)
            }
            if feed.allowsThreadLikes && likesVersion > 0 {
                store.threadLikes.received(response.stories,startedAt:likesVersion)
            }
            let updated = reset ? response.stories : (rows + response.stories).unique()
            cursor = response.next
            if !reset && updated.count == rows.count && cursor.pending.isEmpty && !feed.hasIndependentCursor { cursor.hasMore = false }
            rows = updated
            note = response.note
            if reset { topics = response.topics; hotTabs = response.tabs }
            if reset && forumRevision == store.forumRevision { onBatch?(response) }
            if reset { lastRevision = revision }
            started = true
            count += 1
        } catch {
            if token == id && !Task.isCancelled { problem = error.localizedDescription }
        }
    }
}

private struct FeedbackView:View {
    let story:Story
    let done:()->Void
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State private var selected = Set<Int>()
    @State private var start = Int(Date().timeIntervalSince1970 * 1000)
    @State private var busy = false
    @State private var issue = ""
    var body:some View {
        NavigationStack {
            List {
                Section { Text(story.title).lineLimit(2) }
                Section("选择原因，可多选") {
                    ForEach(story.reasons) { reason in
                        Button {
                            if !selected.insert(reason.id).inserted { selected.remove(reason.id) }
                        } label: {
                            Label(reason.name,systemImage:selected.contains(reason.id) ? "checkmark.circle.fill" : "circle")
                        }
                    }
                }
                if !issue.isEmpty { Text(issue).font(.footnote).foregroundStyle(.red) }
            }.disabled(busy)
            .navigationTitle("不感兴趣").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() }.disabled(busy) }
                ToolbarItem(placement:.confirmationAction) {
                    Button("提交") {
                        guard !busy && store.canWrite else { return }
                        busy = true
                        Task {
                            defer { busy = false }
                            do { try await store.client.submitFeedback(story,selected:selected,time:start); done(); dismiss() }
                            catch { issue = error.localizedDescription }
                        }
                    }.disabled(busy || selected.isEmpty || !store.canWrite)
                }
            }
        }.interactiveDismissDisabled(busy)
    }
}

struct ThreadLikeButton:View {
    let story:Story
    @EnvironmentObject private var store:Store
    var body:some View {
        ThreadLikeControl(tid:story.tid,value:store.threadLikes.value(story)) {
            store.reactToThread(story)
        }.disabled(!store.canWrite || !story.isThreadTarget)
    }
}

struct ThreadLikeControl:View {
    let tid:String
    let value:ThreadLikes.Value
    let perform:()->Void
    var body:some View {
        Button(action:perform) {
            Group {
                if value.pending { ProgressView().controlSize(.small) }
                else if value.needsRefresh { Label("待核对",systemImage:"arrow.clockwise") }
                else {
                    Label(value.count.brief,systemImage:value.liked ? "hand.thumbsup.fill":"hand.thumbsup")
                        .foregroundStyle(value.liked ? Color.accentColor : Color.secondary)
                }
            }.frame(minWidth:44,minHeight:44).contentShape(Rectangle())
        }
        .accessibilityLabel(value.needsRefresh ? "请刷新核对点赞状态" : (value.liked ? "取消点赞" : "点赞"))
        .accessibilityValue(value.pending ? "处理中" : "\(value.count) 个赞")
        .accessibilityIdentifier("story.like." + tid)
        .disabled(!value.enabled)
    }
}

#if DEBUG && targetEnvironment(simulator)
struct ThreadLikePreview:View {
    private let story = Story(Node(["threadId":10,"firstPostId":21,"agreeNum":12]))
    @State private var likes = ThreadLikes()
    @State private var attempts = 0
    var body:some View {
        VStack(spacing:20) {
            ThreadLikeControl(tid:story.tid,value:likes.value(story)) {
                guard likes.begin(story) != nil else { return }
                attempts += 1
                likes.finish(story,confirmed:attempts != 3)
            }
            Button("刷新模拟结果") { likes.received([story],startedAt:likes.version) }
                .accessibilityIdentifier("like.fixture.reload")
        }
    }
}
#endif

struct StoryCard: View {
    let story:Story
    var dual = false
    var allowLike = false
    var onFeedback:()->Void = {}
    @State private var remove = false
    @State private var removing = false
    @EnvironmentObject private var store:Store
    var body: some View {
        VStack(alignment:.leading,spacing:store.prefs.compact ? 5 : 10) {
            HStack(spacing:8) {
                Button { if story.author.id.number > 0 { store.path.append(.profile(story.author.id)) } } label: {
                    HStack(spacing:8) {
                        Avatar(portrait:story.author.portrait,size:dual || store.prefs.compact ? 24 : 34)
                        VStack(alignment:.leading,spacing:2) {
                            Text(story.author.display).font(.subheadline.weight(.medium)).lineLimit(1)
                            if !store.prefs.compact && !dual { Text(story.time.relative).font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                }.buttonStyle(.plain).disabled(story.author.id.number == 0)
                Spacer(minLength:2)
                if !dual { barLink }
                if !story.reasons.isEmpty && store.canWrite {
                    Button("不感兴趣",systemImage:"xmark") { onFeedback() }
                        .labelStyle(.iconOnly).font(.footnote).foregroundStyle(.secondary).padding(6)
                }
            }
            if dual { barLink }
            if let saved = story.saved {
                HStack {
                    if saved.deleted { LabelPill(text:"原帖已删除",color:.secondary) }
                    else if saved.updated { LabelPill(text:"更新到 \(saved.floor) 楼") }
                    Spacer()
                    if removing { ProgressView() }
                    else if store.canWrite {
                        Button("取消收藏",systemImage:"star.slash") { remove = true }
                            .font(.caption).labelStyle(.iconOnly).accessibilityIdentifier("bookmark.remove")
                    }
                }
            }
            Button { openStory() } label: {
                VStack(alignment:.leading,spacing:6) {
                    HStack(spacing:6) {
                        if !story.eventLabel.isEmpty { LabelPill(text:story.eventLabel) }
                        if story.pinned { LabelPill(text:"置顶",color:.orange) }
                        if story.good { LabelPill(text:"精华",color:.pink) }
                        if story.ballot != nil { LabelPill(text:"投票",color:.indigo) }
                    }
                    Text(story.title).font(.system(size:(dual ? 16 : 18) * store.prefs.fontScale,weight:.semibold))
                        .lineLimit(dual ? 3 : 4).multilineTextAlignment(.leading).foregroundStyle(.primary)
                    if !story.detail.isEmpty && !store.prefs.compact {
                        Text(story.detail).font(.system(size:15 * store.prefs.fontScale))
                            .foregroundStyle(.secondary).lineLimit(dual ? 2 : 3).multilineTextAlignment(.leading)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(story.saved?.deleted == true).accessibilityIdentifier("story.open." + story.tid)
            if store.prefs.showPictures && !store.prefs.compact {
                if let url = story.video.secureURL {
                    if store.prefs.collapseMedia == true {
                        Label("视频",systemImage:"play.rectangle").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        PlayerView(url:url)
                    }
                } else if !story.pictures.isEmpty {
                    PhotoGrid(links:story.pictures,maximum:dual ? 1 : store.prefs.thumbnails,
                              context:GalleryContext(story,fromList:true),previews:story.previews,
                              collapsed:store.prefs.collapseMedia == true)
                }
            }
            HStack(spacing:dual ? 10 : 22) {
                if !dual && story.views > 0 { Label(story.views.brief,systemImage:"eye") }
                Button {
                    if story.isReply || story.saved != nil { openStory() }
                    else { store.path.append(.replies(story.tid)) }
                } label: {
                    Label(story.replies.brief,systemImage:"bubble.left").frame(minHeight:32).contentShape(Rectangle())
                }.accessibilityLabel("查看 \(story.replies) 条回复").accessibilityIdentifier("story.replies." + story.tid)
                if allowLike && store.canWrite && story.isThreadTarget {
                    ThreadLikeButton(story:story)
                } else {
                    let likes = store.threadLikes.value(story)
                    Label(likes.count.brief,systemImage:likes.liked ? "hand.thumbsup.fill":"hand.thumbsup")
                        .accessibilityLabel("\(likes.count) 个赞")
                }
                Spacer(minLength:0)
                if !dual {
                    Button { openStory() } label: {
                        Image(systemName:"chevron.right").font(.caption2)
                            .frame(width:32,height:32).contentShape(Rectangle())
                    }.accessibilityLabel("打开帖子")
                }
            }.buttonStyle(.plain).foregroundStyle(.secondary).font(.caption).disabled(story.saved?.deleted == true)
        }
        .padding(dual ? 11 : 15)
        .background { ReadingCard() }
        .contextMenu {
            if story.saved?.deleted != true {
                Button("打开帖子",systemImage:"arrow.up.right") { openStory() }
                if let link = story.link.secureURL { ShareLink(item:link) }
            }
            if let saved = story.saved {
                if saved.canJump {
                    Button("跳到第 \(saved.floor) 楼",systemImage:"arrow.down.to.line") {
                        store.path.append(.thread(story.tid,saved.latest))
                    }
                }
                if store.canWrite {
                    Button("取消收藏",systemImage:"star.slash",role:.destructive) { remove = true }.disabled(removing)
                }
            }
            Button("复制标题",systemImage:"doc.on.doc") { UIPasteboard.general.string = story.title }
            if story.isReply {
                Button("查看原帖",systemImage:"text.bubble") { store.path.append(.thread(story.tid,"")) }
                if !story.detail.isEmpty { Button("复制回复",systemImage:"doc.on.doc") { UIPasteboard.general.string = story.detail } }
            }
            if !story.author.id.isEmpty {
                Button("屏蔽作者",systemImage:"person.slash") { store.prefs.blacklist.members[story.author.id] = story.author.display }
            }
            if !story.bar.isEmpty {
                Button("屏蔽这个吧",systemImage:"eye.slash") {
                    if !store.prefs.blacklist.bars.contains(story.bar) { store.prefs.blacklist.bars.append(story.bar) }
                }
            }
        }.confirmationDialog("从当前账号的收藏中移除这条记录？",isPresented:$remove,titleVisibility:.visible) {
            Button("取消收藏",role:.destructive) {
                guard store.canWrite,story.saved != nil,!removing else { return }
                removing = true
                let owner = store.selected
                Task {
                    defer { removing = false }
                    guard store.selected == owner else { return }
                    do {
                        try await store.client.bookmark(story)
                        if owner == store.selected { store.revision += 1 }
                    } catch { if owner == store.selected { store.alert = error.localizedDescription } }
                }
            }
            Button("保留",role:.cancel) {}
        } message: { Text(story.title) }
    }
    func openStory() {
        if let saved = story.saved {
            guard !saved.deleted else { return }
            store.path.append(.savedThread(story.tid,saved))
        }
        else { store.open(story) }
    }
    @ViewBuilder var barLink: some View {
        if !story.bar.isEmpty {
            Button { store.path.append(.bar(story.bar)) } label: {
                Text(story.bar.barLabel).font(.caption.weight(.medium)).lineLimit(1)
                    .padding(.horizontal,9).padding(.vertical,5).background(.tint.opacity(0.1),in:Capsule())
            }.buttonStyle(.borderless)
        }
    }
}

struct TopicsView: View {
    @EnvironmentObject var store:Store
    var embedded = false
    @State private var position = ScrollPosition(edge:.top)
    @State private var topics:[HotTopic] = []
    @State private var errorText = ""
    var body: some View {
        List {
            ForEach(Array(topics.enumerated()),id:\.offset) { i,item in
                NavigationLink(value:Route.list(.topic(item),item.name)) {
                    HStack(spacing:12) {
                        Text(String(i+1)).font(.title3.bold().monospacedDigit()).foregroundStyle(i<3 ? Color.orange : .secondary).frame(width:29)
                        VStack(alignment:.leading,spacing:5) {
                            Text(item.name).font(.headline)
                            Text("\(item.count.brief) 讨论").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if store.showPhotos && !item.cover.isEmpty {
                            RemoteImage(url:item.cover.secureURL,size:200).frame(width:60,height:52).clipShape(.rect(cornerRadius:10))
                        }
                    }.padding(.vertical,4)
                }
            }
        }.listStyle(.plain).navigationTitle(embedded ? "贴吧 Lite" : "贴吧热榜")
        .scrollPosition($position)
        .onChange(of:store.homeRefresh) { _,_ in
            if embedded && store.homeSection == .topics {
                position.scrollTo(edge:.top)
                Task { await load() }
            }
        }
        .overlay {
            if topics.isEmpty {
                if errorText.isEmpty { ProgressView() } else { StatusView(message:errorText,retry:{ Task { await load() } }) }
            }
        }
        .task { if topics.isEmpty { await load() } }.refreshable { await load() }
    }
    func load() async {
        do { errorText = ""; topics = try await store.client.topics(); if topics.isEmpty { errorText = "暂无话题" } }
        catch { if !Task.isCancelled { errorText = error.localizedDescription } }
    }
}
