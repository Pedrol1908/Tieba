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
        .onAppear { if term.isEmpty { term = initial; submitted = initial; kind = initialKind; focus = initial.isEmpty } }
        .onChange(of:term) { _,v in if v.clean != submitted { submitted = "" } }
        .task(id:term) {
            guard forum.isEmpty else { return }
            bars = []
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
            if !term.clean.isEmpty {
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
        if let url = URL(string:word),store.followURL(url) { return }
        store.rememberSearch(word)
        submitted = word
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
    var body:some View {
        List {
            Section {
                HStack {
                    Image(systemName:"number").foregroundStyle(.secondary)
                    TextField("输入吧名",text:$name).submitLabel(.go).onSubmit(go)
                    Button("进吧",action:go).disabled(name.clean.isEmpty)
                }
                if store.canWrite { NavigationLink(value:Route.sign) { Label("一键签到",systemImage:"calendar.badge.checkmark") } }
            }
            if !store.savedBars.isEmpty {
                Section("已固定") {
                    ForEach(store.savedBars,id:\.self) { name in barLink(name,"pin.fill") }
                        .onDelete { store.savedBars.remove(atOffsets:$0) }
                }
            }
            if store.prefs.showRecent && !store.recent.isEmpty {
                Section("最近访问") {
                    ForEach(store.recent.prefix(8),id:\.self) { name in barLink(name,"clock") }
                        .onDelete { store.recent.remove(atOffsets:$0) }
                }
            }
            if let a = store.account {
                Section("关注的吧") {
                    Picker("排序",selection:$store.prefs.barSort) {
                        Text("热度").tag(0); Text("最新").tag(1); Text("等级").tag(2); Text("名称").tag(3)
                    }.pickerStyle(.segmented)
                    NavigationLink("查看全部",value:Route.bars(a.id))
                    ForEach(ordered) { b in NavigationLink(value:Route.bar(b.name)) { BarRow(bar:b) } }
                    if !errorText.isEmpty { Text(errorText).font(.caption).foregroundStyle(.secondary) }
                }
            } else {
                Section("常用入口") {
                    NavigationLink(value:Route.topics) { Label("贴吧热榜",systemImage:"flame.fill").foregroundStyle(.orange) }
                    Button("登录后同步关注的吧") { store.login = true }
                }
            }
            Section("发现更多") {
                ForEach(["苹果","iPhone","摄影","旅行","数码","美食","读书","电影"],id:\.self) { title in barLink(title,"number") }
            }
        }.task(id:store.selected) { await load() }.refreshable { await load() }
    }
    var ordered:[Bar] {
        followed.sorted { a,b in
            switch store.prefs.barSort {
            case 0 where a.heat != b.heat: return a.heat > b.heat
            case 1 where a.id != b.id: return a.id.number > b.id.number
            case 2 where a.level != b.level: return a.level > b.level
            default: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }
    func barLink(_ name:String,_ icon:String) -> some View {
        NavigationLink(value:Route.bar(name)) { Label(name.barLabel,systemImage:icon) }
            .accessibilityIdentifier("forum.open." + name)
    }
    func go() {
        guard !name.clean.isEmpty else { return }
        store.path.append(.bar(name.clean.withoutBar)); name = ""
    }
    func load() async {
        guard store.account != nil else { return }
        do { errorText = ""; followed = try await store.client.allBars() }
        catch { if !Task.isCancelled { errorText = error.localizedDescription } }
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
    var body:some View {
        List {
            if !info.isEmpty { Text(info).font(.caption).foregroundStyle(.secondary) }
            ForEach(people.filter { filter.isEmpty || $0.display.localizedCaseInsensitiveContains(filter) }) { user in
                NavigationLink(value:Route.profile(user.id)) { MemberRow(user:user) }
            }
            if loading { ProgressView() }
            else if !errorText.isEmpty { StatusView(message:errorText,retry:{ Task { await fetch(page+1) } }) }
            else if more { Button("加载更多") { Task { await fetch(page+1) } } }
            else if people.isEmpty { StatusView(message:"暂无可查看的用户") }
        }.navigationTitle(fans ? "粉丝":"关注").searchable(text:$filter,prompt:"筛选当前列表")
        .task { if page == 0 { await fetch(1) } }.refreshable { await fetch(1) }
    }
    func fetch(_ pn:Int) async {
        guard !loading else { return }
        loading = true; errorText = ""
        defer { loading = false }
        do {
            let (data,hasMore,tip) = try await store.client.contacts(uid,fans:fans,page:pn)
            people = pn == 1 ? data : (people+data).unique()
            page = pn; more = hasMore; info = tip
        } catch { if !Task.isCancelled { errorText = error.localizedDescription } }
    }
}
