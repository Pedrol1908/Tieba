import SwiftUI

struct SignView:View {
    @EnvironmentObject var store:Store
    @State private var bars = [Bar]()
    @State private var report = [String:String]()
    @State private var fetching = false
    @State private var running = false
    @State private var confirm = false
    @State private var issue = ""
    @State private var owner = ""
    @State private var task:Task<Void,Never>?
    var candidates:[Bar] {
        bars.filter { !$0.signed && !store.prefs.excluded.contains($0.id) && report[$0.id] == nil }
    }
    var body:some View {
        List {
            Section {
                Toggle("请求双倍经验",isOn:$store.prefs.doubleXP)
                Toggle("签到前确认",isOn:$store.prefs.confirmSign)
                Toggle("慢速签到",isOn:Binding(get:{ store.prefs.slowSign == true },set:{ store.prefs.slowSign = $0 }))
                    .disabled(running)
                if store.prefs.slowSign == true { Text("逐个签到间隔 3.5 至 8 秒").font(.caption).foregroundStyle(.secondary) }
                else { Stepper("间隔 \(Int(store.prefs.signDelay)) 秒",value:$store.prefs.signDelay,in:1...30,step:1) }
                if running {
                    ProgressView("已处理 \(report.count) 个吧",value:Double(report.count),total:Double(max(1,report.count+candidates.count)))
                    Button("停止签到",role:.destructive) { task?.cancel() }
                } else {
                    Button("一键签到 · \(candidates.count) 个吧") {
                        if store.prefs.confirmSign { confirm = true } else { start(candidates) }
                    }.disabled(candidates.isEmpty || !store.canWrite || fetching || store.backgroundBusy || store.manualSigning || !issue.isEmpty)
                }
            } footer: {
                Text("手动签到离开本页后停止。双倍经验使用上游的 from_widget 参数，实际奖励由贴吧决定。取消勾选可排除该吧。")
            }
            ScheduledOptions()
            if store.backgroundBusy { ProgressView("等待后台检查结束") }
            else if fetching { ProgressView("读取关注列表") }
            else if bars.isEmpty && issue.isEmpty { Text("暂无关注的吧").foregroundStyle(.secondary) }
            if !issue.isEmpty { StatusView(message:issue,retry:{ Task { await load() } }) }
            if !report.isEmpty {
                Section("本轮结果") {
                    ForEach(bars.filter { report[$0.id] != nil }) { b in
                        LabeledContent(b.name.barLabel,value:report[b.id] ?? "")
                    }
                }
            }
            Section("签到范围") {
                ForEach(bars) { b in
                    Toggle(isOn:Binding(get:{ !store.prefs.excluded.contains(b.id) },set:{ on in
                        store.prefs.excluded.removeAll { $0 == b.id }
                        if !on { store.prefs.excluded.append(b.id) }
                    })) { BarRow(bar:b) }.disabled(running)
                }
            }
        }.navigationTitle("一键签到")
        .confirmationDialog("将为 \(candidates.count) 个吧签到",isPresented:$confirm,titleVisibility:.visible) {
            Button("开始签到") { start(candidates) }
        }
        .task(id:store.selected) { await load() }.refreshable { await load() }
        .onChange(of:store.backgroundBusy) { _,busy in
            if !busy && !running { Task { await load() } }
        }
        .onDisappear { task?.cancel() }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didEnterBackgroundNotification)) { _ in task?.cancel() }
    }
    func load() async {
        guard !running && !fetching && !store.backgroundBusy else { return }
        let id = store.selected
        fetching = true; issue = ""
        owner = ""; bars = []; report = [:]
        defer { fetching = false }
        do {
            let list = try await store.client.allBars()
            guard !Task.isCancelled,id == store.selected else { return }
            owner = id; bars = list
        } catch { if !Task.isCancelled,id == store.selected { issue = error.localizedDescription } }
    }
    func start(_ list:[Bar]) {
        guard !running,!fetching,!store.manualSigning,!store.backgroundBusy,store.canWrite,!list.isEmpty,
              owner == store.selected,issue.isEmpty else { return }
        let session = store.writeSession
        running = true
        store.manualSigning = true
        task = Task {
            var sent = false
            defer {
                running = false; store.manualSigning = false
                if sent && store.writeSession == session { store.signRevision += 1 }
            }
            guard !Task.isCancelled,store.writeSession == session,store.canWrite else { return }
            do {
                let account = try await store.client.validated()
                guard !Task.isCancelled,store.writeSession == session,account.id == owner,store.canWrite else { return }
                try store.store(account,activate:false)
                let result = try await store.client.signForums(list,options:{
                    store.signOptions(session:session,automatic:false)
                },beforeFirstWrite:{ sent = true },progress:{ status in
                    report.merge(status.entries) { _,new in new }
                })
                if result.failures > 0 { issue = "有签到未成功，请先刷新核对结果。重试只会读取关注列表。" }
            } catch {
                guard store.writeSession == session else { return }
                issue = (Task.isCancelled ? "签到已停止。" : error.localizedDescription) + " 请先刷新核对结果。"
            }
        }
    }
}

struct DetailsView:View {
    let bar:Bar
    @EnvironmentObject var store:Store
    @State private var index = 0
    @State private var data = Node()
    @State private var issue = ""
    let calls = ["GetForumDetail","ForumRuleDetail","GetBawuInfo","GetMemberInfo","GetLevelInfo"]
    var body:some View {
        VStack(spacing:0) {
            Strip(titles:["简介","吧规","吧务","成员","等级"],index:$index)
            List {
                if !issue.isEmpty { StatusView(message:issue,retry:{ Task { await fetch() } }) }
                else if !data.present { ProgressView() }
                else {
                    switch index {
                    case 0:
                        let d = data["forum_info"]
                        BarRow(bar:bar)
                        if !d.text("lv1_name","lv2_name").isEmpty { LabeledContent("分类",value:d["lv1_name"].value+" · "+d["lv2_name"].value) }
                        Text(d.text("content","slogan").or(bar.summary).or("暂无简介")).textSelection(.enabled)
                        ForEach(Story.from(data,forum:bar.name)) { story in
                            Button(story.title) { store.open(story) }
                        }
                    case 1:
                        Text(data["title"].value.or("吧规")).font(.title2.bold())
                        if !data["preface"].value.isEmpty { Text(data["preface"].value) }
                        ForEach(Array(data["rules"].list.enumerated()),id:\.offset) { _,rule in
                            Section(rule["title"].value) { ContentView(parts:rule["content"].list.map(Segment.init)) }
                        }
                        if data["rules"].list.isEmpty { Text("暂无公开吧规") }
                    case 2:
                        let groups = data["bawu_team_info"]["bawu_team_list"].list
                        ForEach(groups.indices,id:\.self) { i in
                            Section(groups[i]["role_name"].value) { people(groups[i]["role_info"].list) }
                        }
                        if groups.isEmpty { Text("暂无吧务团队") }
                    case 3:
                        let groups = data["member_group_info"].list
                        ForEach(groups.indices,id:\.self) { i in
                            Section(groups[i]["member_group_type"].value) { people(groups[i]["member_group_list"].list) }
                        }
                        people(data["forum_member_info"]["member_list"].list)
                        people(data["member_god_info"]["forum_god_list"].list)
                        if groups.isEmpty && data["forum_member_info"]["member_list"].list.isEmpty { Text("暂无更多公开成员") }
                    default:
                        ForEach(Array(data["level_info"].list.enumerated()),id:\.offset) { _,level in
                            HStack {
                                LabelPill(text:"Lv.\(level["id"].value)",color:.orange)
                                Text(level["name"].value)
                                Spacer()
                                Text("\(level["score"].int) 经验").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }.listStyle(.insetGrouped)
        }.navigationTitle(bar.name.barLabel).task(id:index) { await fetch() }
    }
    func people(_ items:[Node]) -> some View {
        ForEach(items.map { Member($0) }.unique()) { m in
            NavigationLink(value:Route.profile(m.id)) { MemberRow(user:m) }
        }
    }
    func fetch() async {
        data = Node(); issue = ""
        do {
            let value = try await store.client.rpc(calls[index],["forum_id":bar.id])
            try Task.checkCancellation(); data = value
        } catch { if !Task.isCancelled { issue = error.localizedDescription } }
    }
}

struct ToolboxView:View {
    @EnvironmentObject var store:Store
    @State private var forums:[Bar] = []
    @State private var name = ""
    @State private var problem = ""
    @State private var loading = false
    var body:some View {
        List {
            Section {
                HStack {
                    TextField("输入吧名查询吧务",text:$name)
                    Button("查询") { Task { await find() } }.disabled(name.clean.isEmpty || loading)
                }
                if !problem.isEmpty { Text(problem).font(.footnote) }
            }
            Section("关注的吧") {
                if loading { ProgressView() }
                ForEach(forums) { bar in NavigationLink(value:Route.forumDetails(bar)) { BarRow(bar:bar) } }
            }
        }.navigationTitle("吧务与成员")
        .task {
            loading = true
            defer { loading = false }
            do { forums = try await store.client.allBars() }
            catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
    }
    func find() async {
        loading = true; problem = ""
        defer { loading = false }
        do {
            let batch = try await store.client.load(.forum(name.clean.withoutBar,0,-1),cursor:Cursor())
            if let b = batch.forum { store.path.append(.forumDetails(b)) }
        } catch { problem = error.localizedDescription }
    }
}
