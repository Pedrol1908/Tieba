import SwiftUI

struct ProfileCard:View {
    let member:Member
    @EnvironmentObject var store:Store
    @State private var popup: GallerySelection?
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:14) {
                Button {
                    if let url = member.portrait.portraitURL { popup = GallerySelection(links:[url.absoluteString],index:0) }
                } label:{ Avatar(portrait:member.portrait,size:70) }.buttonStyle(.plain)
                VStack(alignment:.leading,spacing:6) {
                    Text(member.display).font(.title3.bold()).lineLimit(2)
                    Button { UIPasteboard.general.string = member.uid } label: {
                        Label("贴吧 ID \(member.uid)",systemImage:"doc.on.doc").font(.caption)
                    }.buttonStyle(.borderless)
                    if member.uid != member.id {
                        Button("用户 ID \(member.id)") { UIPasteboard.general.string = member.id }
                            .font(.caption).buttonStyle(.borderless)
                    }
                    HStack {
                        if !member.age.isEmpty { Text("吧龄 \(member.age) 年") }
                        if store.prefs.showIP && !member.ip.isEmpty { Text(member.ip) }
                    }.font(.caption).foregroundStyle(.secondary)
                }
            }
            if !member.intro.isEmpty { Text(member.intro).font(.subheadline).textSelection(.enabled) }
            HStack(spacing:0) {
                stat("关注",member.follows,.contacts(member.id,false))
                stat("粉丝",member.fans,.contacts(member.id,true))
                stat("主题",member.topics,.list(.posts(member.id,false),"主题帖"))
                stat("回帖",member.posts,.list(.posts(member.id,true),"回帖"))
                stat("获赞",member.likes,.analysis(member.id))
            }
        }.padding(.vertical,6).fullScreenCover(item:$popup) { item in GalleryView(selection:item) }
    }
    func stat(_ name:String,_ value:Int,_ route:Route) -> some View {
        Button { store.path.append(route) } label: {
            VStack(spacing:4) {
                Text(value.brief).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
                Text(name).font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity)
        }.buttonStyle(.plain)
    }
}

struct ProfileView:View {
    let uid:String
    @EnvironmentObject var store:Store
    @State private var person:Member?
    @State private var problem = ""
    @State private var busy = false
    @State private var confirmBlock = false
    var body:some View {
        List {
            if let member = person {
                let uid = member.id
                Section { ProfileCard(member:member) }
                if store.canWrite && uid != store.selected {
                    Button(member.followed ? "取消关注":"关注用户",systemImage:member.followed ? "person.badge.minus":"person.badge.plus") {
                        busy = true
                        let session = store.writeSession,client = store.client
                        Task {
                            defer { busy = false }
                            guard store.writeSession == session,store.canWrite else { return }
                            do {
                                try await client.follow(member)
                                guard store.writeSession == session,person?.id == member.id else { return }
                                person?.followed = !member.followed
                            } catch { if store.writeSession == session { store.alert = error.localizedDescription } }
                        }
                    }.disabled(busy)
                }
                Section("发言") {
                    row("主题帖","doc.text",.list(.posts(uid,false),"主题帖"))
                    row("回帖","bubble.left.and.text.bubble.right",.list(.posts(uid,true),"回帖"))
                    row("发言分析","chart.bar.xaxis",.analysis(uid))
                }
                Section("社交") {
                    row("关注","person.2",.contacts(uid,false))
                    row("粉丝","person.2.fill",.contacts(uid,true))
                    row("关注的吧","square.grid.2x2",.bars(uid))
                }
                if uid != store.selected {
                    Section {
                        let blocked = store.prefs.blacklist.members[uid] != nil
                        Button(blocked ? "取消本地屏蔽" : "本地屏蔽",systemImage:"eye.slash") {
                            store.prefs.blacklist.members[uid] = blocked ? nil : member.display
                        }
                        if store.account != nil {
                            NavigationLink("管理账号互动权限") { InteractionSettings(user:member) }
                        }
                        if store.canWrite {
                            Button("加入账号黑名单",role:.destructive) { confirmBlock = true }.disabled(busy)
                        }
                    }
                } else if store.canWrite { row("编辑资料","square.and.pencil",.edit) }
            } else if problem.isEmpty { ProgressView().frame(maxWidth:.infinity) }
            if !problem.isEmpty { StatusView(message:problem,retry:{ Task { await load() } }) }
        }
        .navigationTitle(person?.display ?? "用户资料").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let person {
                ShareLink(item:"贴吧用户 \(person.display) #\(person.uid)#")
            }
        }
        .task(id:store.revision) { await load() }.refreshable { await load() }
        .confirmationDialog("将阻止该用户关注、互动和私信。",isPresented:$confirmBlock,titleVisibility:.visible) {
            Button("加入黑名单",role:.destructive) {
                if let person, !busy {
                    busy = true
                    Task {
                        defer { busy = false }
                        do {
                            try await store.client.restrict(person.id,to:.all)
                            store.prefs.blacklist.members[person.id] = person.display
                            store.alert = "已加入黑名单"
                        } catch { store.alert = error.localizedDescription }
                    }
                }
            }
        }
    }
    func load() async {
        do { problem = ""; person = try await store.client.person(uid) }
        catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }
}

private struct InteractionSettings:View {
    let user:Member
    @EnvironmentObject var store:Store
    @State private var original:InteractionLimits?
    @State private var edited = InteractionLimits()
    @State private var issue = ""
    @State private var busy = false
    @State private var confirm = false
    @State private var saved = false
    var body:some View {
        Form {
            Section { MemberRow(user:user) }
            if let original {
                Section {
                    Toggle("禁止关注我",isOn:$edited.follow)
                    Toggle("禁止与我互动",isOn:$edited.interact)
                    Toggle("禁止给我发私信",isOn:$edited.chat)
                    Button("解除全部限制") { edited = InteractionLimits() }
                } footer: {
                    Text("这里更改当前百度账号的权限。本地屏蔽可在用户主页单独取消。")
                }.disabled(!store.canWrite || busy)
                if !store.canWrite { Text("安全模式下只能查看权限。").foregroundStyle(.secondary) }
                Button("保存更改") { confirm = true }.disabled(busy || !store.canWrite || edited == original)
                if saved && edited == original { Label("已保存",systemImage:"checkmark.circle").foregroundStyle(.green) }
            }
            if busy { ProgressView() }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            Button("重新读取权限") { Task { await load() } }.disabled(busy)
        }.navigationTitle("账号互动权限")
        .task(id:store.selected) { await load() }
        .confirmationDialog("确认更新对 \(user.display) 的互动限制？",isPresented:$confirm,titleVisibility:.visible) {
            Button("确认保存") {
                guard store.canWrite, !busy, original != nil else { return }
                busy = true; saved = false; issue = ""
                let value = edited, client = store.client
                Task {
                    defer { busy = false }
                    do {
                        try await client.restrict(user.id,to:value)
                        original = value; saved = true
                    } catch { issue = error.localizedDescription + " 请重新读取权限后再试。" }
                }
            }
        }
    }
    func load() async {
        guard !busy else { return }
        busy = true; saved = false; issue = ""; original = nil
        defer { busy = false }
        do {
            let response = try await store.client.limits(user.id)
            try Task.checkCancellation()
            edited = response; original = response
        } catch { if !Task.isCancelled { issue = error.localizedDescription } }
    }
}

func row(_ title:String,_ icon:String,_ route:Route) -> some View {
    NavigationLink(value:route) { Label(title,systemImage:icon) }
}

struct MyView:View {
    @EnvironmentObject var store:Store
    @State private var user:Member?
    var body:some View {
        List {
            if let a = store.account {
                Section {
                    if let user { ProfileCard(member:user) }
                    NavigationLink(value:Route.profile(a.id)) {
                        if user == nil { Label(a.name.or(a.id),systemImage:"person.crop.circle") }
                        else { Text("个人主页") }
                    }
                }
                Section("社交") {
                    row("我的关注","person.2",.contacts(a.id,false))
                    row("我的粉丝","person.2.fill",.contacts(a.id,true))
                    Button {
                        if store.tabs.contains(.messages) { store.tab = .messages }
                        else { store.path.append(.inbox(0)) }
                    } label: { Label("我的消息",systemImage:"bell") }.badge(store.unread)
                }
                Section("我的内容") {
                    row("我的主题帖","doc.text",.list(.posts(a.id,false),"我的主题帖"))
                    row("我的回帖","bubble.left",.list(.posts(a.id,true),"我的回帖"))
                    row("我的收藏","star",.list(.bookmarks,"我的收藏"))
                    row("发言分析","chart.bar",.analysis(a.id))
                    row("草稿箱","square.and.pencil",.drafts)
                }
                Section("贴吧") {
                    row("关注的吧","heart",.bars(a.id))
                    row("我的吧务","wrench.and.screwdriver",.toolbox)
                    if store.canWrite { row("一键签到","calendar.badge.checkmark",.sign) }
                }
            } else {
                Section {
                    HStack(spacing:15) {
                        Avatar(portrait:"",size:60)
                        VStack(alignment:.leading,spacing:5) {
                            Text("我的贴吧").font(.title3.bold())
                            Text("登录后查看关注、消息与收藏").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("登录") { store.login = true }.buttonStyle(.borderedProminent)
                    }.padding(.vertical,10)
                }
            }
            Section("应用") {
                if let version = store.availableUpdate {
                    Link("有新版本 · \(version.version) 构建 \(version.build)",destination:version.page)
                }
                row("浏览历史","clock",.history)
                row("账号管理","person.crop.circle.badge.checkmark",.accounts)
                row("设置","gearshape",.settings)
                row("关于贴吧 Lite","info.circle",.about)
            }
        }.task(id:store.selected) { await refresh() }.refreshable { await refresh() }
    }
    func refresh() async {
        guard let a = store.account else { user = nil; return }
        user = try? await store.client.person(a.id)
        await store.updateInbox()
    }
}
struct MessagesView:View {
    @State private var kind:Int
    init(kind:Int = 0) { _kind = State(initialValue:kind) }
    @EnvironmentObject var store:Store
    var body:some View {
        VStack(spacing:0) {
            Strip(titles:["回复我的","@ 我的","收到的赞"],index:$kind)
            FeedView(feed:.messages(kind)).id(kind)
        }.task { await store.updateInbox() }
    }
}

struct AccountsView:View {
    @EnvironmentObject var store:Store
    @State private var removing:Account?
    @State private var initialize = false
    var body:some View {
        List {
            Section {
                ForEach(store.accounts) { account in
                    Button {
                        store.switchTo(account.id)
                    } label: {
                        HStack {
                            Avatar(portrait:account.portrait)
                            Text(account.name.or(account.id))
                            Spacer()
                            if store.selected == account.id { Image(systemName:"checkmark.circle.fill") }
                        }
                    }.swipeActions {
                        Button("移除",role:.destructive) { removing = account }
                    }
                }
                Button("添加百度账号",systemImage:"person.badge.plus") { store.login = true }
                if store.account != nil {
                    Button("验证并刷新当前账号") { Task { await store.refreshAccount(force:true) } }.disabled(store.checkingSession)
                    if store.canWrite {
                        Button("初始化贴吧昵称") { initialize = true }.disabled(store.checkingSession)
                    }
                    if store.checkingSession { ProgressView("正在确认登录状态") }
                    if !store.sessionNote.isEmpty { Text(store.sessionNote).font(.footnote).foregroundStyle(.secondary) }
                    Button("切换为游客") { store.switchTo("") }
                    Button("退出并移除当前账号",role:.destructive) { removing = store.account }
                }
            } footer: {
                Text("登录凭据保存在本机钥匙串。左滑移除账号将同时删除该账号的文字草稿。")
            }
            Section {
                Toggle("同步贴吧客户端配置",isOn:Binding(get:{ store.prefs.syncClient == true },set:{ store.prefs.syncClient = $0 }))
                if store.prefs.syncClient == true {
                    if let config = store.config { Text("上次同步 \(config.updated.formatted())").font(.footnote) }
                    if store.syncing { ProgressView("同步中") }
                    else { Button("立即同步") { Task { await store.syncConfiguration(manual:true) } } }
                    if !store.syncNote.isEmpty { Text(store.syncNote).font(.footnote).foregroundStyle(.secondary) }
                }
            } footer: {
                Text("开启后，前台运行时可向百度同步客户端配置。同步使用本应用生成的安装标识，不包含账号凭据。关闭后清除已同步的配置。")
            }
        }.navigationTitle("账号管理")
        .confirmationDialog("为当前账号初始化贴吧昵称？",isPresented:$initialize,titleVisibility:.visible) {
            Button("初始化昵称") { Task { await store.initializeNickname() } }
        } message: { Text("此操作会向贴吧提交请求，可能会更改尚未设置的昵称。") }
        .confirmationDialog("移除本机登录信息和关联草稿？",isPresented:Binding(get:{ removing != nil },set:{ if !$0 { removing = nil } }),titleVisibility:.visible) {
            if let a = removing { Button("移除 \(a.name)",role:.destructive) { store.removeAccount(a.id) } }
        }
    }
}
