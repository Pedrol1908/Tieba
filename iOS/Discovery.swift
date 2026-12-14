import SwiftUI

struct SearchView:View {
    let forum:String
    let initial:String
    var initialKind = 0
    @EnvironmentObject var store:Store
    @State private var term = ""
    @State private var submitted = ""
    @State private var kind = 0
    @State private var order = 1
    @State private var only = true
    @State private var bars = [Bar]()
    @State private var foundBars = [Bar]()
    @State private var people = [Member]()
    @State private var topics = [HotTopic]()
    @State private var issue = ""
    @State private var loading = false
    @FocusState private var focus:Bool
    private var sharedLink:EntryPoint? { EntryPoint.shared(term) }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                HStack {
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField(forum.isEmpty ? "搜索吧、帖子、用户或粘贴链接":"在\(forum.barLabel)搜索",text:$term)
                        .focused($focus).submitLabel(.search).onSubmit(submit)
                    if !term.isEmpty {
                        Button("清空",systemImage:"xmark.circle.fill") { term = ""; submitted = ""; focus = true }
                            .labelStyle(.iconOnly).foregroundStyle(.secondary)
                    } else if forum.isEmpty {
                        PasteButton(payloadType:String.self) { values in
                            term = values.first?.clean ?? ""
                            focus = false
                        }.labelStyle(.iconOnly).buttonBorderShape(.circle).accessibilityLabel("粘贴分享内容")
                    }
                }.padding(11).background(Color(.secondarySystemFill),in:Capsule())
                Button("搜索",action:submit).disabled(term.clean.isEmpty)
            }.padding(.horizontal).padding(.vertical,10)
            if !submitted.isEmpty {
                if forum.isEmpty { Strip(titles:["帖子","贴吧","用户"],index:$kind) }
                if kind == 0 {
                    HStack {
                        Picker("排序",selection:$order) {
                            Text("相关").tag(2); Text("最新").tag(1); if forum.isEmpty { Text("最早").tag(0) }
                        }
                        Spacer()
                        Toggle("只看主题",isOn:$only).fixedSize().font(.subheadline)
                    }.padding(.horizontal).padding(.vertical,6)
                    let feed = Feed.search(submitted,forum,order,only)
                    FeedView(feed:feed).id(feed)
                } else { matches }
            } else { suggestions }
        }
        .navigationTitle(forum.isEmpty ? "搜索" : "吧内搜索").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if term.isEmpty {
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.environment["TIEBA_PREVIEW"] == "preview" {
                    term = "分享 https://wapp.baidu.com/mo/q/m?word=苹果"
                    return
                }
                #endif
                term = initial; submitted = initial; kind = initialKind; focus = initial.isEmpty
            }
        }
        .onChange(of:term) { _,v in if v.clean != submitted { submitted = "" } }
        .task(id:term) {
            guard forum.isEmpty else { return }
            bars = []
            guard sharedLink == nil && !term.contains("://") else { return }
            if term.clean.isEmpty {
                if topics.isEmpty { topics = (try? await store.client.topics()) ?? [] }
                return
            }
            do {
                try await Task.sleep(for:.milliseconds(300))
                let found = try await store.client.suggest(term.clean)
                try Task.checkCancellation()
                bars = found
            } catch {}
        }
        .task(id:"\(kind)-\(submitted)") {
            guard kind != 0 && !submitted.isEmpty else { return }
            await searchMatches()
        }
    }
    var suggestions: some View {
        List {
            if let link = sharedLink {
                LinkPreviewCard(entry:link).id(term)
            } else if !term.clean.isEmpty {
                if forum.isEmpty {
                    NavigationLink(value:Route.bar(term.clean.withoutBar)) { Label("进入 \(term.clean.barLabel)",systemImage:"number") }
                    if let id = term.tiebaID { NavigationLink(value:Route.profile(id)) { Label("查询用户 \(id)",systemImage:"person.text.rectangle") } }
                    ForEach(bars) { b in NavigationLink(value:Route.bar(b.name)) { BarRow(bar:b) } }
                }
                Button("搜索「\(term.clean)」",action:submit)
            } else {
                if !store.searches.isEmpty {
                    Section {
                        ForEach(store.searches,id:\.self) { s in
                            Button { term = s; submit() } label: { Label(s,systemImage:"clock.arrow.circlepath") }
                                .swipeActions { Button("删除",role:.destructive) { store.searches.removeAll { $0 == s } } }
                        }
                    } header: {
                        HStack { Text("搜索历史"); Spacer(); Button("清空") { store.searches = [] } }
                    }
                }
                if !topics.isEmpty {
                    Section("猜你想搜") {
                        ForEach(topics.prefix(10)) { topic in
                            Button { term = topic.name; submit() } label: { Label(topic.name,systemImage:"flame") }
                        }
                    }
                }
            }
        }.listStyle(.plain).scrollDismissesKeyboard(.interactively)
    }
    var matches:some View {
        List {
            if kind == 1 {
                NavigationLink(value:Route.bar(submitted.withoutBar)) { Label("直达 \(submitted.barLabel)",systemImage:"number") }
                ForEach((foundBars + bars).unique()) { b in NavigationLink(value:Route.bar(b.name)) { BarRow(bar:b) } }
            } else {
                if let id = submitted.tiebaID { NavigationLink(value:Route.profile(id)) { Text("查找 UID \(id)") } }
                ForEach(people) { person in NavigationLink(value:Route.profile(person.id)) { MemberRow(user:person) } }
            }
            if loading { ProgressView() }
            else if !issue.isEmpty { StatusView(message:issue,retry:{ Task { await searchMatches() } }) }
            else if kind == 2 && people.isEmpty { StatusView(message:"未找到用户") }
        }.listStyle(.plain)
    }
    func searchMatches() async {
        issue = ""; people = []; foundBars = []; loading = true
        defer { if !Task.isCancelled { loading = false } }
        do {
            if kind == 1 {
                let matches = try await store.client.findForums(submitted)
                try Task.checkCancellation(); foundBars = matches
            } else {
                let users = try await store.client.findUsers(submitted)
                try Task.checkCancellation(); people = users
            }
        } catch { if !Task.isCancelled { issue = error.localizedDescription } }
    }
    func submit() {
        let word = term.clean
        guard !word.isEmpty else { return }
        focus = false
        if let link = sharedLink { store.navigate(link); return }
        store.rememberSearch(word)
        submitted = word
    }
}

private struct LinkPreviewCard:View {
    let entry:EntryPoint
    @EnvironmentObject private var store:Store
    @State private var story:Story?
    @State private var bar:Bar?
    @State private var loading = false
    @State private var issue = ""
    var body:some View {
        Section("贴吧分享") {
            Button { store.navigate(entry) } label: {
                HStack(spacing:12) {
                    if let story {
                        if store.prefs.blacklist.display(story) == .visible {
                            Avatar(portrait:story.author.portrait,size:42)
                            VStack(alignment:.leading,spacing:5) {
                                Text(story.title).font(.headline).lineLimit(2)
                                Text("\(story.bar.barLabel) · \(story.replies.brief) 回复").font(.caption).foregroundStyle(.secondary)
                            }
                        } else { BlockNotice(text:"预览已被屏蔽") }
                    } else if let bar {
                        BarRow(bar:bar,showDetails:store.prefs.hideForumIntro != true)
                    } else {
                        Label(entry.summary,systemImage:"link")
                    }
                    Spacer(minLength:0)
                    if loading { ProgressView().controlSize(.small) }
                    else { Image(systemName:"arrow.up.right").foregroundStyle(.tint) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("link.open")
            if !issue.isEmpty { Text(issue).font(.footnote).foregroundStyle(.secondary) }
        }
        .task(id:store.selected) {
            story = nil; bar = nil; issue = ""
            loading = true
            defer { if !Task.isCancelled { loading = false } }
            do {
                try await Task.sleep(for:.milliseconds(350))
                switch entry {
                case let .thread(id,_,_):
                    let result = try await store.client.thread(id,pid:"",page:0,authorOnly:false,order:0)
                    try Task.checkCancellation()
                    story = result.story
                case .forum(let name):
                    let batch = try await store.client.load(.forum(name,0,-1),cursor:Cursor())
                    try Task.checkCancellation()
                    bar = batch.forum
                default: break
                }
            } catch { if !Task.isCancelled { issue = "暂时无法预览，仍可点按打开。" } }
        }
    }
}

struct LookupView:View {
    @EnvironmentObject var store:Store
    @State private var input = ""
    @State private var failure = ""
    @FocusState private var editing:Bool
    var body:some View {
        ScrollView {
            VStack(spacing:20) {
                Image(systemName:"person.text.rectangle").font(.system(size:54,weight:.medium)).foregroundStyle(.tint)
                    .padding(.top,50)
                Text("查找贴吧用户").font(.title2.bold())
                Text("输入 5–12 位贴吧 ID，或粘贴含 #数字# 的分享文案。")
                    .multilineTextAlignment(.center).font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    TextField("贴吧 ID 或分享文案",text:$input).focused($editing)
                        .submitLabel(.search).onSubmit(lookup)
                    if !input.isEmpty { Button("清空",systemImage:"xmark.circle.fill") { input = "" }.labelStyle(.iconOnly) }
                    PasteButton(payloadType:String.self) { values in
                        input = values.first ?? ""; lookup()
                    }.labelStyle(.iconOnly).buttonBorderShape(.circle)
                }.padding(12).background(Color(.secondarySystemGroupedBackground),in:.rect(cornerRadius:18))
                Button(action:lookup) { Label("查询资料",systemImage:"magnifyingglass").font(.headline).frame(maxWidth:.infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(input.clean.isEmpty)
                if !failure.isEmpty { Text(failure).foregroundStyle(.red).font(.footnote) }
                Button("用昵称搜索") { store.path.append(.nickname(input.clean)) }.accessibilityIdentifier("lookup.nickname")
            }.frame(maxWidth:520).padding(24).frame(maxWidth:.infinity)
        }.background(Color(.systemGroupedBackground))
    }
    func lookup() {
        editing = false
        guard let id = input.tiebaID else { failure = "没有找到有效的贴吧 ID"; return }
        failure = ""; input = id; store.path.append(.profile(id))
    }
}

struct ForumHub:View {
    @EnvironmentObject var store:Store
    @State private var name = ""
    @State private var followed = [Bar]()
    @State private var errorText = ""
    @State private var expanded = true
    @State private var loading = false
    @State private var pending:ForumCommand?
    @State private var removing = false
    @State private var request = UUID()
    @Environment(\.dynamicTypeSize) private var typeSize
    private var grid:Bool { store.prefs.forumGrid == true && !typeSize.isAccessibilitySize }
    private var query:String { name.clean }
    private func matching(_ names:[String]) -> [String] {
        names.filter { query.isEmpty || $0.barLabel.localizedCaseInsensitiveContains(query) }
    }
    var body:some View {
        List {
            Section {
                HStack {
                    Image(systemName:"number").foregroundStyle(.secondary)
                    TextField("筛选或输入吧名",text:$name).submitLabel(.go).onSubmit(go)
                        .accessibilityIdentifier("forum.filter")
                    if !name.isEmpty {
                        Button("清空",systemImage:"xmark.circle.fill") { name = "" }
                            .labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.borderless)
                    }
                    Button("进吧",action:go).disabled(query.isEmpty).buttonStyle(.borderless)
                }
                if store.canWrite { NavigationLink(value:Route.sign) { Label("一键签到",systemImage:"calendar.badge.checkmark") } }
            }
            let pinned = matching(store.savedBars)
            if !pinned.isEmpty {
                Section("已固定") {
                    barRows(pinned.map { key in followed.first { $0.name == key } ?? Bar(name:key) },pinned:true)
                }
            }
            let recent = matching(store.recent)
            if store.prefs.showRecent && !recent.isEmpty {
                Section {
                    DisclosureGroup("最近访问",isExpanded:$expanded) {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(recent,id:\.self) { title in
                                    Button { store.path.append(.bar(title)) } label: {
                                        Label(title.barLabel,systemImage:"clock").font(.subheadline)
                                    }.buttonStyle(.bordered).buttonBorderShape(.capsule).contextMenu {
                                        pinButton(title)
                                        Button("移除记录",systemImage:"trash",role:.destructive) {
                                            store.recent.removeAll { $0 == title }; store.forumOrders[title] = nil
                                        }
                                    }
                                }
                            }
                        }.scrollIndicators(.hidden)
                    }
                }
            }
            if let a = store.account {
                Section("关注的吧") {
                    Picker("排序",selection:$store.prefs.barSort) {
                        Text("热度").tag(0); Text("最新").tag(1); Text("等级").tag(2); Text("名称").tag(3)
                    }.pickerStyle(.segmented)
                    NavigationLink("查看全部",value:Route.bars(a.id))
                    let ordered = Bar.followed(followed,sort:store.prefs.barSort,filter:query)
                    barRows(ordered,pinned:false)
                    if loading { ProgressView("正在同步关注的吧") }
                    else if !errorText.isEmpty { StatusView(message:errorText,compact:true,retry:{ Task { await load() } }) }
                    else if ordered.isEmpty { Text(query.isEmpty ? "暂无关注的吧" : "已关注的吧中没有匹配项").foregroundStyle(.secondary) }
                }
            } else {
                Section("常用入口") {
                    NavigationLink(value:Route.topics) { Label("贴吧热榜",systemImage:"flame.fill").foregroundStyle(.orange) }
                    Button("登录后同步关注的吧") { store.login = true }
                }
            }
            let discover = matching(["苹果","iPhone","摄影","旅行","数码","美食","读书","电影"])
            if !discover.isEmpty {
                Section("发现更多") {
                    ForEach(discover,id:\.self) { title in
                        NavigationLink(value:Route.bar(title)) { Label(title.barLabel,systemImage:"number") }
                            .accessibilityIdentifier("forum.open." + title)
                            .contextMenu { pinButton(title) }
                    }
                }
            }
        }.scrollDismissesKeyboard(.interactively)
        .task(id:store.forumRevision) { await load() }.refreshable { await load() }
        .alert("取消关注\(pending?.forum.name.barLabel ?? "")？",
            isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } }),
            presenting:pending) { command in
                Button("确认取消关注",role:.destructive) { Task { await unfollow(command) } }
                Button("保留关注",role:.cancel) {}
            } message: { _ in
                Text("取消关注可能影响等级和连续签到记录。")
            }
    }
    @ViewBuilder private func barRows(_ bars:[Bar],pinned:Bool) -> some View {
        if grid && !bars.isEmpty {
            LazyVGrid(columns:[GridItem(.adaptive(minimum:148),spacing:10)],spacing:12) {
                ForEach(bars,id:\.name) { bar in
                    Button { store.path.append(.bar(bar.name)) } label: {
                        HStack(spacing:8) {
                            RemoteImage(url:bar.avatar.secureURL,size:128,icon:"number")
                                .frame(width:36,height:36).clipShape(.rect(cornerRadius:10))
                            VStack(alignment:.leading,spacing:3) {
                                Text(bar.name.barLabel).font(.subheadline.bold()).lineLimit(1)
                                HStack(spacing:4) {
                                    if bar.level > 0 { Text("Lv.\(bar.level)") }
                                    if bar.signed { Text("已签").foregroundStyle(.green) }
                                }.font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer(minLength:0)
                        }.frame(minHeight:46).contentShape(Rectangle())
                    }.buttonStyle(.plain).contextMenu { actions(bar) }
                }
            }.listRowInsets(EdgeInsets(top:10,leading:12,bottom:10,trailing:12))
        } else {
            ForEach(bars,id:\.name) { bar in
                NavigationLink(value:Route.bar(bar.name)) { BarRow(bar:bar) }
                    .contextMenu { actions(bar) }
                    .swipeActions {
                        if pinned { Button("取消固定",systemImage:"pin.slash") { store.togglePin(bar.name) }.tint(.orange) }
                        else { pinButton(bar.name) }
                    }
            }
        }
    }
    private func pinButton(_ name:String) -> some View {
        let pinned = store.savedBars.contains(name)
        return Button(pinned ? "取消固定" : "固定到进吧",systemImage:pinned ? "pin.slash" : "pin") { store.togglePin(name) }
    }
    @ViewBuilder private func actions(_ bar:Bar) -> some View {
        pinButton(bar.name)
        if bar.liked && store.canWrite && !removing && !loading && errorText.isEmpty && !store.manualSigning && !store.backgroundBusy {
            Button("取消关注",systemImage:"person.badge.minus",role:.destructive) {
                pending = ForumCommand(action:.unfollow,forum:bar,owner:store.selected,session:store.writeSession)
            }
        }
    }
    private func unfollow(_ command:ForumCommand) async {
        guard command.action == .unfollow,store.canWrite,!removing,!loading,errorText.isEmpty,
              !store.manualSigning,!store.backgroundBusy,
              let bar = followed.first(where:{ $0.id == command.forum.id }),
              command.matches(bar,owner:store.selected,session:store.writeSession) else { return }
        removing = true
        defer { removing = false }
        do {
            try await store.client.likeBar(bar)
            guard command.session == store.writeSession else { return }
            request = UUID(); loading = false
            followed.removeAll { $0.id == bar.id }
            store.followedRevision += 1
        } catch {
            if command.session == store.writeSession {
                errorText = "请刷新关注列表核对结果。"
                store.alert = error.localizedDescription + "\n" + errorText
            }
        }
    }
    func go() {
        guard !name.clean.isEmpty else { return }
        store.path.append(.bar(name.clean.withoutBar)); name = ""
    }
    func load() async {
        guard let owner = store.account?.id else { followed = []; return }
        let token = UUID()
        request = token; loading = true; errorText = ""
        defer { if request == token { loading = false } }
        do {
            let bars = try await store.client.allBars()
            try Task.checkCancellation()
            guard owner == store.selected && request == token else { return }
            followed = bars
        } catch { if !Task.isCancelled && request == token { errorText = error.localizedDescription } }
    }
}

struct BarList:View {
    let uid:String
    @EnvironmentObject var store:Store
    @State private var bars = [Bar]()
    @State private var loading = false
    @State private var more = true
    @State private var page = 0
    @State private var filter = ""
    @State private var errorText = ""
    var body:some View {
        List {
            ForEach(bars.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }) { bar in
                NavigationLink(value:Route.bar(bar.name)) { BarRow(bar:bar) }
            }
            if loading { ProgressView() }
            else if !errorText.isEmpty {
                StatusView(message:errorText,retry:{ Task { await fetch(page+1) } })
                if store.account == nil { Button("登录") { store.login = true } }
            } else if more { Button("加载更多") { Task { await fetch(page+1) } } }
            else if bars.isEmpty { StatusView(message:"暂无公开关注的吧") }
        }.navigationTitle("关注的吧").searchable(text:$filter,prompt:"筛选已加载的吧")
        .task { if page == 0 { await fetch(1) } }.refreshable { await fetch(1) }
    }
    func fetch(_ pn:Int) async {
        guard !loading else { return }
        loading = true; errorText = ""
        defer { loading = false }
        do {
            let (data,hasMore) = try await store.client.bars(uid,page:pn)
            bars = pn == 1 ? data : (bars+data).unique()
            page = pn; more = hasMore
        } catch { if !Task.isCancelled { errorText = error.localizedDescription } }
    }
}

struct ContactsView:View {
    let uid:String, fans:Bool
    @EnvironmentObject var store:Store
    @State private var people = [Member]()
    @State private var loading = false
    @State private var more = true
    @State private var page = 0
    @State private var filter = ""
    @State private var errorText = ""
    @State private var info = ""
    @State private var total:Int?
    @State private var mutualOnly = false
    @State private var failedPage:Int?
    @State private var pending:Member?
    @State private var changing = ""
    private var ownFollowing:Bool { !fans && store.account?.id == uid }
    private var visible:[Member] { ContactPage.filtered(people,query:filter,mutualOnly:ownFollowing && mutualOnly) }
    var body:some View {
        List {
            if let total {
                LabeledContent(fans ? "粉丝总数" : "关注总数",value:String(total))
                    .foregroundStyle(.secondary)
            }
            if ownFollowing {
                Picker("关注关系",selection:$mutualOnly) {
                    Text("全部关注").tag(false)
                    Text("互相关注").tag(true)
                }.pickerStyle(.segmented)
            }
            if !info.isEmpty { Text(info).font(.caption).foregroundStyle(.secondary) }
            ForEach(visible) { user in
                HStack {
                    NavigationLink(value:Route.profile(user.id)) { MemberRow(user:user) }
                    if ownFollowing && store.canWrite && user.id != uid && !user.portrait.isEmpty {
                        Button(user.followed ? (user.mutual ? "互相关注" : "已关注") : "关注") { pending = user }
                            .buttonStyle(.bordered).controlSize(.small)
                            .disabled(loading || !changing.isEmpty || !errorText.isEmpty)
                            .accessibilityLabel(user.followed ? "取消关注 \(user.display)" : "关注 \(user.display)")
                    }
                }
            }
            if !changing.isEmpty { ProgressView("正在更新关注关系") }
            if visible.isEmpty && !people.isEmpty && !loading { Text("已加载的用户中没有匹配项").foregroundStyle(.secondary) }
            if loading { ProgressView() }
            else if !errorText.isEmpty {
                StatusView(message:errorText,retry:{ Task { await fetch(failedPage ?? 1) } })
                if store.account == nil { Button("登录") { store.login = true } }
            }
            else if more { Button("加载更多") { Task { await fetch(page+1) } }.disabled(!changing.isEmpty) }
            else if people.isEmpty && info.isEmpty { StatusView(message:"暂无可查看的用户") }
        }.navigationTitle(fans ? "粉丝":"关注").searchable(text:$filter,prompt:"筛选当前列表")
        .task { if page == 0 { await fetch(1) } }.refreshable { await fetch(1) }
        .confirmationDialog("确认修改关注关系？",isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } }),
                            titleVisibility:.visible,presenting:pending) { user in
            if user.followed {
                Button("取消关注 \(user.display)",role:.destructive) { change(user) }
            } else {
                Button("关注 \(user.display)") { change(user) }
            }
        }
    }
    private func change(_ user:Member) {
        guard ownFollowing,store.canWrite,!loading,changing.isEmpty,errorText.isEmpty,people.contains(user) else { return }
        let session = store.writeSession,client = store.client
        changing = user.id
        Task {
            defer { changing = "" }
            guard store.writeSession == session,store.canWrite else { return }
            do {
                try await client.follow(user)
                guard store.writeSession == session,let index = people.firstIndex(of:user) else { return }
                people[index].followed.toggle()
                if let count = total {
                    if user.followed { total = max(0,count-1) }
                    else if count < Int.max { total = count+1 }
                }
            } catch {
                if store.writeSession == session {
                    errorText = error.localizedDescription + " 请先刷新核对结果。"
                    failedPage = 1
                }
            }
        }
    }
    func fetch(_ pn:Int) async {
        guard !loading,changing.isEmpty,pending == nil else { return }
        let owner = store.selected
        loading = true; errorText = ""; failedPage = nil
        defer { loading = false }
        do {
            let result = try await store.client.contacts(uid,fans:fans,page:pn)
            guard !Task.isCancelled,owner == store.selected else { return }
            let rows = pn == 1 ? result.users : (people+result.users).unique()
            guard pn == 1 || rows.count > people.count || !result.more else { throw Failure("列表出现重复页，请下拉刷新。") }
            people = rows
            page = pn; more = result.more
            if pn == 1 || !result.tip.isEmpty { info = result.tip }
            if pn == 1 || result.total != nil { total = result.total }
        } catch {
            if !Task.isCancelled,owner == store.selected { errorText = error.localizedDescription; failedPage = pn }
        }
    }
}
