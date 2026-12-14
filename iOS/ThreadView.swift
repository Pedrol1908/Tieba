import SwiftUI

struct ThreadView:View {
    let tid:String
    let initialPID:String
    var saved:SavedLocation?
    private var bookmark:Bool { saved != nil }
    var initialSub = ""
    var scrollToReplies = false
    var restoredAuthorOnly:Bool?
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State private var story:Story?
    @State private var posts:[Comment] = []
    @State private var revealed = Set<String>()
    @State private var page = 1
    @State private var firstPage = 1
    @State private var total = 1
    @State private var order = 0
    @State private var more = false
    @State private var previous = false
    @State private var nextID = ""
    @State private var latestNote = ""
    @State private var authorOnly = false
    @State private var immersive = false
    @State private var loading = false
    @State private var started = false
    @State private var loadedRevision = ""
    @State private var issue = ""
    @State private var notice = ""
    @State private var target = ""
    @State private var active = ""
    @State private var jumpText = ""
    @State private var jump = false
    @State private var jumpPage = false
    @State private var mutatingStory = false
    @State private var suppressBookmarkPrompt = false
    @State private var delete = false
    @State private var reporting = false
    @State private var safeNotice = false
    struct Selection: Identifiable {
        let post: Comment, anchor: String
        var id: String { post.id + ":" + anchor }
    }
    @State private var selection:Selection?
    @State private var pendingDraft:Draft?
    @State private var retryAction:(() async -> Void)?
    @State private var requestID = UUID()
    @State private var reload = 0
    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    if let story {
                        header(story).id("top")
                        if previous {
                            Button("加载上一页") {
                                let pn = ThreadStep.displayPage(max(1,firstPage-1),total:total,order:order)
                                Task { await fetch(pn,prepend:true) }
                            }
                                .disabled(loading).frame(maxWidth:.infinity).padding(10)
                        }
                        ForEach(posts) { post in
                            switch store.prefs.blacklist.display(post,immersive:immersive,revealed:revealed.contains(post.id)) {
                            case .hidden:
                                EmptyView()
                            case .placeholder:
                                if store.prefs.blacklist.hidesAuthor(post.author) {
                                    BlockNotice(text:"第 \(post.floor) 楼的作者已被屏蔽").padding(.horizontal).id(post.id)
                                } else {
                                    Button("第 \(post.floor) 楼已按关键词折叠，点此查看",systemImage:"eye.slash") {
                                        revealed.insert(post.id)
                                    }.font(.footnote).padding().id(post.id)
                                }
                            case .visible:
                                CommentView(post:post,story:story,highlight:post.id == target,authorOnly:authorOnly,immersive:immersive,open:{ show(post) },refresh:{ reload += 1 })
                                    .id(post.id)
                                    .onScrollVisibilityChange(threshold:0.15) { visible in
                                        if visible && post.floor > 0 { active = post.id }
                                    }
                                if !immersive { Divider().padding(.leading,16) }
                            }
                        }
                    }
                    if loading {
                        ProgressView().padding(35).frame(maxWidth:.infinity)
                    } else if !issue.isEmpty {
                        StatusView(message:issue,compact:story != nil,retry:{ Task { await retryAction?() } })
                    } else if more {
                        MoreButton(key:"\(page)-\(posts.count)") {
                            Task { await fetch(ThreadStep.nextPage(page,total:total,order:order),append:true) }
                        }
                    } else if story != nil,order != 1,posts.last?.id.number ?? 0 > 0 {
                        VStack(spacing:8) {
                            if !latestNote.isEmpty { Text(latestNote).font(.footnote).foregroundStyle(.secondary) }
                            Button("检查新回复",systemImage:"arrow.clockwise") {
                                Task { await fetch(0,append:true,latest:true) }
                            }
                        }.frame(maxWidth:.infinity).padding()
                    } else if story != nil {
                        Text("已到最后一页").font(.footnote).foregroundStyle(.secondary).frame(maxWidth:.infinity).padding()
                    }
                }.frame(maxWidth:840).frame(maxWidth:.infinity)
            }
            .background { ReadingBackground(grouped:false) }
            .readingScheme()
            .refreshable { await fetch(0) }
            .onChange(of:target) { _,pid in
                if !pid.isEmpty {
                    Task { @MainActor in
                        try? await Task.sleep(for:.milliseconds(150))
                        reader.scrollTo(pid,anchor:.top)
                    }
                }
            }
            .onChange(of:order) { _,_ in guard story != nil else { return }; Task { await fetch(0); reader.scrollTo("top",anchor:.top) } }
            .onChange(of:authorOnly) { _,_ in guard story != nil else { return }; Task { await fetch(0); reader.scrollTo("top",anchor:.top) } }
            .alert(jumpPage ? "跳转页码" : "跳转楼层",isPresented:$jump) {
                TextField(jumpPage ? "1 到 \(total)" : "输入楼层",text:$jumpText).keyboardType(.numberPad)
                Button("取消",role:.cancel) {}
                Button("跳转") {
                    let number = jumpText.number
                    guard number > 0 && number <= 10_000_000 else { store.alert = "请输入有效数字"; return }
                    if jumpPage {
                        let pn = number == 1 ? 0 : ThreadStep.displayPage(min(number,total),total:total,order:order)
                        Task { await fetch(pn); reader.scrollTo("top",anchor:.top) }
                    }
                    else if let post = posts.first(where:{ $0.floor == number }) { target = post.id; reader.scrollTo(post.id,anchor:.top) }
                    else if order == 2 { store.alert = "请切换到正序或倒序，再按楼层跳转。" }
                    else { Task { await fetch(0,floor:number) } }
                }
            }
        }
        .safeAreaInset(edge:.bottom) {
            if let story {
                VStack(spacing:0) {
                    if let saved,saved.canJump,story.collected,target != saved.latest {
                        Button("已更新到第 \(saved.floor) 楼，查看最新回复",systemImage:"arrow.down.to.line") {
                            store.path.append(.thread(tid,saved.latest))
                        }.font(.footnote).padding(.vertical,8).frame(maxWidth:.infinity).background(.bar)
                    }
                    controls(story)
                }
            }
        }
        .onChange(of:store.prefs.blacklist) { _,_ in revealed.removeAll() }
        .navigationTitle(story?.bar.barLabel.or("帖子详情") ?? "帖子详情").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement:.topBarTrailing) { options } }
        .onChange(of:store.selected,initial:true) { _,_ in
            safeNotice = store.account != nil && store.prefs.safe && store.prefs.suppressSafeNotice != true
        }
        .alert("安全模式已开启",isPresented:$safeNotice) {
            Button("继续只读",role:.cancel) {}
            Button("用百度贴吧打开") { openOfficial() }
            Button("不再提示") { store.prefs.suppressSafeNotice = true }
            Button("关闭安全模式",role:.destructive) { store.prefs.safe = false }
        } message: {
            Text("当前仅可浏览。发帖、回复、点赞等操作需要关闭安全模式，使用第三方客户端写入可能触发账号限制。")
        }
        .task(id:"\(store.revision)-\(reload)") {
            let version = "\(store.revision)-\(reload)"
            guard loadedRevision != version else { return }
            if !started {
                started = true
                order = (bookmark ? store.prefs.bookmarkDescending : store.prefs.descending) ? 1 : 0
                let anchored = initialPID.number > 0 || initialSub.number > 0
                authorOnly = restoredAuthorOnly ?? (bookmark ? store.prefs.bookmarkLZ : (!anchored && store.prefs.lz))
            }
            if story == nil {
                await fetch(0,pid:initialPID,sub:initialSub,first:true)
            } else { await fetch(0,pid:active) }
            if !Task.isCancelled && story != nil && issue.isEmpty { loadedRevision = version }
        }
        .onDisappear {
            if let story { record(story) }
            scheduleBookmarkPrompt()
        }
        .sheet(item:$selection,onDismiss:{
            if let pendingDraft {
                self.pendingDraft = nil
                store.compose(pendingDraft)
            }
        }) { item in
            if let story {
                SubPostsView(story:story,parent:item.post,anchor:item.anchor) { draft in
                    pendingDraft = draft
                    selection = nil
                }
            }
        }
        .sheet(isPresented:$reporting) {
            if let story { ReportView(postID:story.pid) }
        }
        .confirmationDialog("确定删除整个主题？此操作不可撤销。",isPresented:$delete,titleVisibility:.visible) {
            Button("删除主题",role:.destructive) {
                guard let story else { return }
                Task {
                    do { try await store.client.remove(story,post:nil); suppressBookmarkPrompt = true; store.revision += 1; dismiss() }
                    catch { store.alert = error.localizedDescription }
                }
            }
        }
    }
    /// ThreadPage.kt asks before leaving a collected thread, then writes one addstore for the last visible floor.
    private func scheduleBookmarkPrompt() {
        guard let story,!suppressBookmarkPrompt,selection == nil,!delete,!reporting,!jump else { return }
        let visible = active.or(target)
        guard let floor = posts.first(where:{ $0.id == visible })?.floor,
              let pid = BookmarkMark.candidate(collected:story.collected,canWrite:store.canWrite,visible:visible,
                                               mark:story.mark,firstPost:story.pid,floor:floor) else { return }
        let owner = store.selected, session = store.writeSession, thread = tid
        Task { @MainActor in
            // Give a cancelled swipe-back and a pushed child view time to restore this screen.
            try? await Task.sleep(for:.milliseconds(450))
            guard UIApplication.shared.applicationState == .active else { return }
            let stillOpen = store.path.contains { route in
                switch route {
                case let .thread(id,_), let .savedThread(id,_), let .nested(id,_,_), let .replies(id), let .resumed(id,_,_):
                    return id == thread
                default: return false
                }
            }
            guard !stillOpen,store.selected == owner,store.writeSession == session,store.canWrite else { return }
            store.pendingBookmark = BookmarkUpdate(story:story,pid:pid,floor:floor,mark:story.mark,owner:owner,session:session)
        }
    }
    private func record(_ story:Story) {
        let pid = active.or(target)
        store.record(story,pid:pid,authorOnly:authorOnly,floor:posts.first(where:{ $0.id == pid })?.floor)
    }
    private func openOfficial() {
        guard tid.number > 0 else { return }
        let pid = initialPID.number > 0 ? "?pid=\(initialPID)#\(initialPID)" : ""
        guard let url = URL(string:"https://tieba.baidu.com/p/\(tid)\(pid)") else { return }
        UIApplication.shared.open(url,options:[.universalLinksOnly:true]) { opened in
            if !opened { UIApplication.shared.open(url) }
        }
    }
    @ViewBuilder func header(_ s:Story) -> some View {
        VStack(alignment:.leading,spacing:12) {
            Text(s.title).font(.system(size:23*store.prefs.fontScale,weight:.bold)).textSelection(.enabled)
                .accessibilityIdentifier("thread.title")
            HStack {
                if !s.bar.isEmpty { Button(s.bar.barLabel) { store.path.append(.bar(s.bar)) } }
                Spacer()
                Text("\(s.replies.brief) 回复").foregroundStyle(.secondary)
                if authorOnly { LabelPill(text:"只看楼主") }
            }.font(.subheadline)
            if let ballot = s.ballot { PollView(story:s,ballot:ballot) { reload += 1 } }
            if let url = s.video.secureURL { PlayerView(url:url) }
            if !notice.isEmpty { Text(notice).font(.footnote).foregroundStyle(.secondary) }
        }.padding().frame(maxWidth:.infinity,alignment:.leading)
        Divider().frame(height:6).background(Color(.systemGroupedBackground))
    }
    var options:some View {
        Menu {
            Toggle("只看楼主",isOn:$authorOnly)
            Toggle("沉浸阅读",isOn:Binding(get:{ immersive },set:{ enabled in
                immersive = enabled
                if enabled { authorOnly = true }
            })).accessibilityIdentifier("thread.immersive")
            Picker("排序",selection:$order) {
                Text("正序").tag(0); Text("倒序").tag(1); Text("热门").tag(2)
            }
            Button("跳转楼层",systemImage:"number") { jumpPage = false; jumpText = ""; jump = true }
            Button("跳转页码",systemImage:"book.pages") { jumpPage = true; jumpText = ""; jump = true }
            if let story {
                Button("复制链接",systemImage:"doc.on.doc") { UIPasteboard.general.string = story.link }
                Button("用百度贴吧打开",systemImage:"arrow.up.forward.app") { openOfficial() }
                if let link = story.link.secureURL { Link("在浏览器打开",destination:link) }
                if store.canWrite && story.pid.number > 0 {
                    Button("举报主题",systemImage:"flag") { reporting = true }
                }
                if store.canWrite && story.author.id == store.selected {
                    Button("删除主题",systemImage:"trash",role:.destructive) { delete = true }
                }
            }
        } label: { Image(systemName:"ellipsis") }.accessibilityLabel("帖子选项").accessibilityIdentifier("thread.options")
    }
    func controls(_ current:Story) -> some View {
        HStack(spacing:18) {
            if store.canWrite {
                Button {
                    store.compose(Draft(fid:current.fid,bar:current.bar,tid:tid))
                } label: {
                    Label("写回复",systemImage:"square.and.pencil").frame(maxWidth:.infinity,alignment:.leading)
                }.buttonStyle(.bordered)
                ThreadLikeButton(story:current).disabled(mutatingStory || loading)
                Button(current.collected ? "取消收藏":"收藏",systemImage:current.collected ? "star.fill":"star") {
                    changeBookmark(current)
                }.labelStyle(.iconOnly).disabled(mutatingStory)
            } else {
                Button { authorOnly.toggle() } label: {
                    Label(authorOnly ? "查看全部":"只看楼主",systemImage:authorOnly ? "person.2":"person")
                }.buttonStyle(.bordered)
                Spacer()
                Label(current.likes.brief,systemImage:current.liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Button("\(page)/\(total)") { jumpPage = true; jumpText = ""; jump = true }.font(.footnote.monospacedDigit())
            if let url = current.link.secureURL { ShareLink(item:url).labelStyle(.iconOnly) }
        }.padding(.horizontal,18).padding(.vertical,10)
        .padding(.bottom,store.prefs.liftReplyBar == false ? 0 : 16).background(.bar)
    }
    func changeBookmark(_ current:Story) {
        guard !mutatingStory,store.canWrite,current.tid == tid else { return }
        let session = store.writeSession,client = store.client
        let mark = !current.collected && active.number > 0 ? active : ""
        mutatingStory = true
        Task {
            defer { mutatingStory = false }
            guard store.writeSession == session,store.canWrite else { return }
            do {
                try await client.bookmark(current,mark:mark)
                guard store.writeSession == session,story?.tid == current.tid else { return }
                story?.collected = !current.collected
                story?.mark = current.collected ? "" : mark.or(current.pid)
                store.revision += 1
            } catch { if store.writeSession == session { store.alert = error.localizedDescription } }
        }
    }
    func show(_ post:Comment,sub:String = "") {
        guard store.prefs.blacklist.display(post,immersive:immersive,revealed:revealed.contains(post.id)) == .visible else {
            notice = "目标楼层已被屏蔽"
            return
        }
        selection = Selection(post:post,anchor:sub)
    }
    func fetch(_ pn:Int,pid:String = "",sub:String = "",floor:Int = 0,append:Bool = false,prepend:Bool = false,
               latest:Bool = false,first:Bool = false) async {
        if loading && (append || prepend) { return }
        let token = UUID()
        let likesVersion = store.threadLikes.version,owner = store.selected
        requestID = token; loading = true; issue = ""; retryAction = nil
        defer { if token == requestID { loading = false } }
        do {
            let step:ThreadStep
            if latest { step = .latest(posts.last?.id ?? "") }
            else if append { step = .forward(nextID) }
            else if prepend { step = .backward(posts.first(where:{ $0.floor != 1 })?.id ?? "") }
            else { step = first && bookmark ? .bookmark : .open }
            let response:ThreadResult
            if floor > 0 {
                response = try await store.client.locateFloor(floor,in:tid,total:total,authorOnly:authorOnly,order:order,forumID:story?.fid ?? "")
            } else {
                response = try await store.client.thread(tid,pid:pid,page:pn,authorOnly:authorOnly,order:order,
                                                         step:step,forumID:story?.fid ?? "")
            }
            try Task.checkCancellation()
            guard token == requestID,owner == store.selected else { return }
            latestNote = ""
            if prepend {
                let oldCount = posts.count
                let head = posts.filter { $0.floor == 1 }
                posts = (head + response.comments + posts).unique()
                previous = response.previous && oldCount < posts.count
                firstPage = response.page
                return
            }
            let oldCount = posts.count
            if append {
                posts = (posts+response.comments).unique()
                if latest {
                    let added = posts.count - oldCount
                    latestNote = added == 0 ? "暂无新回复" : "已加载 \(added) 条新回复"
                    if added == 0 { return }
                }
            }
            else {
                posts = response.comments
                firstPage = response.page
                previous = response.previous
                if likesVersion > 0 { store.threadLikes.received([response.story],startedAt:likesVersion) }
                story = response.story
                active = ""; target = ""
            }
            nextID = response.nextID
            page = response.page
            total = response.total
            more = response.more && (!append || posts.count > oldCount)
            notice = response.notice
            if first && scrollToReplies {
                if let focus = posts.first(where:{ $0.floor != 1 && store.prefs.blacklist.display($0) == .visible }) {
                    target = focus.id; active = focus.id
                } else { notice = "这一页暂无可见回复。" }
            } else if sub.number > 0 {
                var parent = posts.first { $0.id == pid || $0.children.contains(where: { $0.id == sub }) }
                if parent == nil {
                    let fallback = try? await store.client.subcomments(response.story,post:"",sub:sub,page:1)
                    try Task.checkCancellation()
                    guard requestID == token else { return }
                    parent = fallback?.parent
                }
                if let parent {
                    target = parent.id; active = parent.id
                    show(parent,sub:sub)
                } else { notice = "未能定位楼中楼，回复可能已被删除。" }
            } else if pid.number > 0 || floor > 0 {
                if let focus = posts.first(where:{ $0.id == pid || (floor > 0 && $0.floor == floor) }) {
                    target = focus.id; active = focus.id
                } else if let parent = posts.first(where:{ $0.children.contains(where: { $0.id == pid }) }) {
                    target = parent.id; active = parent.id; show(parent,sub:pid)
                } else {
                    notice = "已载入附近的楼层，目标回复可能不可见。"
                    store.alert = authorOnly ? "当前只看楼主。可关闭筛选后再查找这条回复。" : notice
                }
            }
            if !append { record(response.story) }
        } catch {
            if !Task.isCancelled && token == requestID {
                issue = error.localizedDescription
                retryAction = { await fetch(pn,pid:pid,sub:sub,floor:floor,append:append,prepend:prepend,latest:latest,first:first) }
            }
        }
    }
}

struct PollView:View {
    var story:Story
    var ballot:Ballot
    var update:()->Void
    @EnvironmentObject var store:Store
    @State private var checked = Set<String>()
    @State private var busy = false
    var open:Bool { ballot.accepting(at:Date()) && store.canWrite }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(ballot.title).font(.headline)
            if !ballot.tips.isEmpty { Text(ballot.tips).font(.footnote).foregroundStyle(.secondary) }
            if ballot.voted { Label("已参与",systemImage:"checkmark.seal").font(.footnote) }
            else if !ballot.accepting(at:Date()) { Text("投票已结束或暂停").font(.footnote) }
            ForEach(ballot.options) { option in
                Button {
                    if checked.contains(option.id) { checked.remove(option.id) }
                    else if !ballot.multi { checked = [option.id] }
                    else if ballot.limit <= 0 || checked.count < ballot.limit { checked.insert(option.id) }
                } label: {
                    VStack(spacing:5) {
                        HStack {
                            if open { Image(systemName:checked.contains(option.id) ? "checkmark.circle.fill":"circle") }
                            else if ballot.selected.contains(option.id) { Image(systemName:"checkmark.circle.fill").foregroundStyle(.tint) }
                            if let url = option.picture.secureURL {
                                RemoteImage(url:url,size:180).frame(width:42,height:42).clipShape(.rect(cornerRadius:8))
                            }
                            Text(option.text).multilineTextAlignment(.leading)
                            Spacer(); Text("\(option.votes) 票").font(.caption)
                        }
                        ProgressView(value:Double(max(0,option.votes)),total:Double(max(1,ballot.total,option.votes)))
                    }
                }.buttonStyle(.plain).disabled(!open)
            }
            HStack {
                Text("\(ballot.participants) 人参与 · \(ballot.multi ? "多选":"单选")").font(.footnote).foregroundStyle(.secondary)
                Spacer()
                if open {
                    Button("投票") {
                        guard open, !busy else { return }
                        busy = true
                        Task {
                            defer { busy = false }
                            do { try await store.client.vote(story,ids:checked.sorted()); update() }
                            catch { store.alert = error.localizedDescription }
                        }
                    }.buttonStyle(.borderedProminent).disabled(checked.isEmpty || busy)
                }
            }
        }.padding().background(Color(.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:14))
    }
}
