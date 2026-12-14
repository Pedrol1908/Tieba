import SwiftUI
import Combine
import Security
import Network

enum Route: Hashable {
    case bar(String), thread(String,String), savedThread(String,SavedLocation), profile(String), analysis(String), contacts(String,Bool), bars(String)
    case search(String,String), topics, list(Feed,String), settings, accounts, history, filters, sign, toolbox
    case nested(String,String,String), replies(String), nickname(String), inbox(Int), theme, palette, icons
    case resumed(String,String,Bool)
    case forumDetails(Bar), edit, drafts, about, myPage
}
struct Preferences: Codable {
    var safe = true, mirror = false, history = true, saveSearch = true, warn = false
    var dark = 0, tint = 0, tintedBar = false, twoColumns = false, fontScale = 1.0
    var showPictures = true, thumbnails = 3, original = false, showIP = true, showLevel = true
    var compact = false, autoLoad = true, resume = true, descending = false, lz = false
    var showHot = true, showFollowing = true, homepage = SectionTab.home, tabs = SectionTab.allCases
    var hiddenTabs:[SectionTab]?
    var showHomeLookup:Bool?
    var forumAction:ForumAction?
    var imageLoadMode:ImageLoadMode?
    var collapseMedia:Bool?
    var forumGrid:Bool?
    var hideForumIntro:Bool?
    var liftReplyBar:Bool?
    var filePicker:Bool?
    var watermark:PictureWatermark?
    var preserveImageFile:Bool?
    var suppressSafeNotice:Bool?
    var checkPreviews:Bool?
    var showExperimentalFeatures:Bool?
    var mediaRadius:Int?
    var mediaCorner:CGFloat { CGFloat(min(24,max(0,mediaRadius ?? 8))) }
    var syncClient:Bool?
    var confirmSign = true, doubleXP = true, excluded = [String](), signDelay = 2.0
    var excludedNames:SignNames?
    var signExclusions:SignExclusions { SignExclusions(ids:Set(excluded),names:excludedNames ?? SignNames()) }
    var blacklist = FilterRules()
    var tail = "", useTail = false, rememberDrafts = true
    var privateHistory = false, useMSign = true, failStop = true
    var signMinute = 540, autoOwner = "", lastAutoDay = "", autoReport = "", notifyOwner = ""
    var slowSign:Bool? = true
    var nextSignDelay:Double {
        slowSign == true ? Double(Int.random(in:3500..<8000))/1000 : max(1,min(30,signDelay))
    }
    var previousSignDays:[String:String]?
    var noticeToken:String?
    var notificationCounts:InboxCounts?
    var darkenImages = true, showUsername = false, showRecent = true, blockVideos = false
    var onlyFollowing = false, refreshButton = false, stickySort = 0, barSort = 0
    var bookmarkLZ = true, bookmarkDescending = false, browser = 0, showRecommended = true
    var theme:ThemeOptions?
    var accent: Color {
        if let theme, theme.enabled { return theme.color }
        return [.blue,.teal,.indigo,.orange,.pink,.green,.purple][min(max(tint,0),6)]
    }
}
enum Keychain {
    private static var base: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:Bundle.main.bundleIdentifier ?? "Tieba",
         kSecAttrAccount as String:"tieba-accounts-v1"]
    }
    static func read() -> [Account] {
        var q = base
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result) == errSecSuccess, let data = result as? Data else { return [] }
        return (try? JSONDecoder().decode([Account].self, from:data)) ?? []
    }
    static func save(_ accounts:[Account]) throws {
        let q = base as CFDictionary
        if accounts.isEmpty {
            let result = SecItemDelete(q)
            if result != errSecSuccess && result != errSecItemNotFound { throw Failure("无法移除钥匙串中的账号") }
            return
        }
        let attrs: [String:Any] = [kSecValueData as String:try JSONEncoder().encode(accounts),
            kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var result = SecItemUpdate(q,attrs as CFDictionary)
        if result == errSecItemNotFound { result = SecItemAdd(base.merging(attrs){ _,new in new } as CFDictionary,nil) }
        guard result == errSecSuccess else { throw Failure("钥匙串不可用（\(result)），请检查应用签名。") }
    }
}
enum Local {
    static func read<T:Decodable>(_ key:String,_ initial:T) -> T {
        guard let data = UserDefaults.standard.data(forKey:key) else { return initial }
        return (try? JSONDecoder().decode(T.self,from:data)) ?? initial
    }
    static func save<T:Encodable>(_ key:String,_ value:T) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data,forKey:key) }
    }
}

struct BookmarkUpdate: Identifiable {
    let story:Story
    let pid:String
    let floor:Int
    let mark:String
    let owner:String
    let session:UUID
    var id:String { story.tid + "/" + pid + "/" + mark }
}

@MainActor final class Store: ObservableObject {
    static let shared = Store()
    @Published var path = [Route]()
    @Published var wallpaper = UIImage(contentsOfFile:ThemeOptions.file.path)
    @Published var prefs = Local.read("preferences",Preferences()) {
        didSet {
            if prefs.safe && !oldValue.safe { writeSession = UUID(); threadLikes = ThreadLikes() }
            Local.save("preferences",prefs)
        }
    }
    @Published var visits = Local.read("visits",[Visit]()) { didSet { Local.save("visits",visits) } }
    @Published var recent = Local.read("recent",[String]()) { didSet { Local.save("recent",recent) } }
    @Published var forumOrders = Local.read("forumOrders",ForumOrders()) { didSet { Local.save("forumOrders",forumOrders) } }
    var followingRefresh = Local.read("followingRefresh",FollowingRefresh()) {
        didSet { Local.save("followingRefresh",followingRefresh) }
    }
    @Published var searches = Local.read("searches",[String]()) { didSet { Local.save("searches",searches) } }
    @Published var drafts = Local.read("drafts",[Draft]()) { didSet { Local.save("drafts",drafts) } }
    @Published var savedBars = Local.read("pinnedBars",[String]()) { didSet { Local.save("pinnedBars",savedBars) } }
    @Published private(set) var accounts = Keychain.read()
    @Published private(set) var selected = UserDefaults.standard.string(forKey:"selectedID") ?? ""
    @Published var tab = SectionTab.home
    @Published var homeSection = HomeSection.recommended
    @Published var homeRefresh = 0
    @Published var login = false
    @Published var draft: Draft?
    var published:(destination:EntryPoint,experience:Int)?
    @Published var alert = ""
    @Published var pendingBookmark:BookmarkUpdate?
    @Published var revision = 0
    @Published var followedRevision = 0
    @Published var threadLikes = ThreadLikes()
    @Published var signRevision = 0
    var forumRevision:String { "\(selected)/\(followedRevision)/\(signRevision)" }
    @Published var inbox = InboxCounts()
    var unread:Int { inbox.total }
    private var inboxRequest = UUID()
    @Published var lastBackgroundError = ""
    @Published var backgroundBusy = false
    @Published var checkingSession = false
    @Published var sessionNote = ""
    @Published var availableUpdate:AppRelease?
    @Published var checkingUpdate = false
    @Published var updateMessage = ""
    @Published var syncing = false
    @Published var syncNote = ""
    @Published private(set) var config = Local.read("tiebaClientConfig",Optional<ClientConfiguration>.none)
    private var activeTime = Int(Date().timeIntervalSince1970 * 1000)
    private var checkedAt:Date?
    @Published var manualSigning = false
    private(set) var writeSession = UUID()
    @Published private(set) var wifi = false
    private let network = NWPathMonitor()
    var imageMode:ImageLoadMode { prefs.imageLoadMode ?? .automatic }
    var showPhotos:Bool { prefs.showPictures && imageMode.automaticLoad(wifi:wifi) }
    var preferOriginal:Bool { imageMode.preferOriginal(wifi:wifi) }
    let cuid: String
    var account: Account? { accounts.first { $0.id == selected } }
    var client: Client { Client(account:account,safe:prefs.safe,useMirror:prefs.mirror,cuid:cuid,
                               configuration:prefs.syncClient == true ? config : nil,activeTime:activeTime) }
    var canWrite: Bool { account != nil && !prefs.safe }
    var tabs: [SectionTab] {
        SectionTab.pages(order:prefs.tabs,hidden:prefs.hiddenTabs ?? [],signedIn:account != nil)
    }
    var homePages:[HomeSection] {
        HomeSection.pages(recommended:prefs.showRecommended,hot:prefs.showHot,following:prefs.showFollowing,
                          lookup:prefs.showHomeLookup ?? true,signedIn:account != nil)
    }
    init() {
        let id = UserDefaults.standard.string(forKey:"installation") ?? (UUID().uuidString.replacingOccurrences(of:"-",with:"")+"|0")
        cuid = id
        UserDefaults.standard.set(id,forKey:"installation")
        // Build 20 stored the visible tabs only. Keep their order and hidden state.
        if prefs.hiddenTabs == nil {
            let visible = SectionTab.visible(prefs.tabs,signedIn:true)
            prefs.hiddenTabs = SectionTab.allCases.filter { !visible.contains($0) }
        }
        prefs.tabs = (prefs.tabs + SectionTab.allCases).unique()
        if notificationsEnabled {
            if prefs.noticeToken == nil { prefs.noticeToken = UUID().uuidString }
            inbox = prefs.notificationCounts ?? InboxCounts()
        }
        tab = prefs.homepage.resolved(in:tabs)
        homeSection = homePages.first ?? .topics
        network.pathUpdateHandler = { [weak self] path in
            let unmetered = path.status == .satisfied && !path.isConstrained && !path.isExpensive &&
                (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
            Task { @MainActor in self?.wifi = unmetered }
        }
        network.start(queue:DispatchQueue(label:"io.github.pedrol1908.tieba.path"))
    }
    deinit { network.cancel() }
    func switchTo(_ id:String) {
        writeSession = UUID()
        threadLikes = ThreadLikes()
        if selected != id {
            published = nil
            draft = nil
            var days = prefs.previousSignDays ?? [:]
            if !selected.isEmpty { days[selected] = prefs.lastAutoDay }
            prefs.previousSignDays = days.filter { pair in accounts.contains { $0.id == pair.key } }
            prefs.lastAutoDay = days[id] ?? ""
            prefs.autoOwner = ""; prefs.autoReport = ""; sessionNote = ""
            setNotifications(false)
        }
        selected = id
        UserDefaults.standard.set(id,forKey:"selectedID")
        inboxRequest = UUID()
        inbox = prefs.notificationCounts ?? InboxCounts()
        path = []
        tab = SectionTab.me.resolved(in:tabs)
        homeSection = homePages.first ?? .topics
        revision += 1
        scheduleRefresh()
    }
    func store(_ a:Account, activate:Bool = true) throws {
        let all = [a] + accounts.filter { $0.id != a.id }
        try Keychain.save(all)
        accounts = all
        if activate { switchTo(a.id) }
    }
    func checkUpdate(manual:Bool = false) async {
        guard !checkingUpdate else { return }
        if !manual {
            guard prefs.checkPreviews == true else { availableUpdate = nil; updateMessage = ""; return }
            if let checkedAt,Date().timeIntervalSince(checkedAt) < 86_400 { return }
        }
        checkingUpdate = true
        checkedAt = Date()
        updateMessage = ""
        defer { checkingUpdate = false }
        do {
            let latest = try await AppRelease.check()
            try Task.checkCancellation()
            guard manual || prefs.checkPreviews == true else { return }
            availableUpdate = latest.build > AppRelease.currentBuild ? latest : nil
            if availableUpdate == nil { updateMessage = "已是最新构建" }
        } catch {
            if !Task.isCancelled { updateMessage = error.localizedDescription }
        }
    }
    func syncConfiguration(manual:Bool = false) async {
        guard prefs.syncClient == true else {
            config = nil; syncNote = ""
            UserDefaults.standard.removeObject(forKey:"tiebaClientConfig")
            return
        }
        guard !syncing, manual || config == nil || Date().timeIntervalSince(config?.updated ?? .distantPast) > 86_400 else { return }
        syncing = true; syncNote = ""
        defer { syncing = false }
        do {
            let latest = try await client.syncedConfiguration()
            try Task.checkCancellation()
            guard prefs.syncClient == true else { return }
            Local.save("tiebaClientConfig",latest)
            config = latest
        } catch {
            if !Task.isCancelled && prefs.syncClient == true { syncNote = "未能同步配置，继续使用本机配置。" + error.localizedDescription }
        }
    }
    func becameActive() {
        activeTime = Int(Date().timeIntervalSince1970 * 1000)
        if prefs.syncClient == true { Task { await syncConfiguration() } }
    }
    func initializeNickname() async {
        guard let selectedAccount = account,canWrite,!checkingSession else { return }
        checkingSession = true; sessionNote = ""
        defer { checkingSession = false }
        do {
            let updated = try await client.initializeNickname()
            guard selectedAccount == account else { return }
            try store(updated,activate:false)
            sessionNote = "已从贴吧更新昵称"
        } catch { if selectedAccount == account { sessionNote = error.localizedDescription } }
    }
    func refreshAccount(force:Bool = false) async {
        guard let current = account, !checkingSession else { return }
        if !force, let stamp = current.verifiedAt, Date().timeIntervalSince(stamp) < 3600 { return }
        checkingSession = true; sessionNote = ""
        defer { checkingSession = false }
        do {
            let refreshed = try await client.validated()
            guard account == current else { return }
            try store(refreshed,activate:false)
            if force { sessionNote = "账号状态已更新" }
        } catch {
            if !Task.isCancelled && account == current {
                sessionNote = "暂时无法验证登录状态。" + error.localizedDescription
            }
        }
    }
    func removeAccount(_ id:String) {
        do {
            let all = accounts.filter { $0.id != id }
            try Keychain.save(all)
            accounts = all
            drafts.removeAll { $0.uid == id }
            followingRefresh.clear(id)
            prefs.previousSignDays?[id] = nil
            if selected == id { switchTo("") }
        } catch { alert = error.localizedDescription }
    }
    func compose(_ input:Draft) {
        if account == nil { login = true; return }
        guard !prefs.safe else { alert = "安全模式已开启"; return }
        var value = input
        value.uid = selected
        if let saved = drafts.first(where:{ $0.id == value.id }) {
            // Preserve the edited text and privacy choice, but refresh the target from the opened post.
            value.title = saved.title; value.text = saved.text; value.hidden = saved.hidden
        }
        draft = value
    }
    func saveDraft(_ value:Draft) {
        guard !value.uid.isEmpty, value.uid == selected else { return }
        drafts.removeAll { $0.id == value.id }
        if prefs.rememberDrafts && (!value.title.clean.isEmpty || !value.text.clean.isEmpty) { drafts.insert(value,at:0) }
    }
    func finishPosting() {
        guard let receipt = published,case let .thread(tid,pid,sub) = receipt.destination else { return }
        published = nil
        let destination:Route = sub.isEmpty ? .thread(tid,pid) : .nested(tid,pid,sub)
        switch path.last {
        case let .thread(open,_), let .savedThread(open,_), let .nested(open,_,_), let .replies(open), let .resumed(open,_,_):
            if open == tid { path[path.count-1] = destination }
            else { path.append(destination) }
        default: path.append(destination)
        }
        revision += 1
        if receipt.experience > 0 { alert = "回复成功 · 经验 +\(receipt.experience)" }
    }
    func record(_ story:Story,pid:String,authorOnly:Bool,floor:Int?) {
        guard prefs.history && !prefs.privateHistory else { return }
        let item = Visit(tid:story.tid,title:story.title,bar:story.bar,pid:pid,authorOnly:authorOnly,floor:floor)
        visits = [item] + visits.filter { $0.id != item.id }.prefix(499)
    }
    func applyBookmark(_ update:BookmarkUpdate) {
        pendingBookmark = nil
        guard canWrite,selected == update.owner,writeSession == update.session,update.story.collected else { return }
        let session = writeSession, api = client
        Task {
            do {
                try await api.bookmark(update.story,mark:update.pid)
                guard session == writeSession else { return }
                alert = "已更新收藏位置到第 \(update.floor) 楼"
            } catch {
                guard session == writeSession else { return }
                alert = error.localizedDescription
            }
        }
    }
    func reactToThread(_ story:Story) {
        guard canWrite,let undo = threadLikes.begin(story) else { return }
        let session = writeSession,owner = selected,api = client
        Task {
            guard session == writeSession,owner == selected,canWrite else { return }
            do {
                try await api.agree(story,undo:undo)
                guard session == writeSession,owner == selected else { return }
                threadLikes.finish(story,confirmed:true)
            } catch {
                guard session == writeSession,owner == selected else { return }
                threadLikes.finish(story,confirmed:false)
                alert = error.localizedDescription + "\n请先刷新，核对点赞状态后再操作。"
            }
        }
    }
    func remember(_ name:String) {
        guard prefs.history && !prefs.privateHistory && !name.isEmpty else { return }
        recent = [name] + recent.filter { $0 != name }.prefix(49)
    }
    func togglePin(_ name:String) {
        guard !name.clean.isEmpty else { return }
        if savedBars.contains(name) { savedBars.removeAll { $0 == name } }
        else { savedBars.insert(name,at:0) }
    }
    func rememberSearch(_ word:String) {
        if prefs.saveSearch && !prefs.privateHistory && !word.isEmpty {
            searches = [word] + searches.filter { $0 != word }.prefix(39)
        }
    }
    func open(_ story:Story) {
        if !story.subID.isEmpty { path.append(.nested(story.tid,story.parentID,story.subID)) }
        else if !story.isReply,prefs.resume,let visit = visits.first(where:{ $0.tid == story.tid }) {
            path.append(.resumed(story.tid,visit.pid,visit.authorOnly ?? prefs.lz))
        } else { path.append(.thread(story.tid,story.isReply ? story.pid : "")) }
    }
    func followURL(_ url:URL) -> Bool {
        guard let link = EntryPoint.parse(url) else { return false }
        navigate(link)
        return true
    }
    func navigate(_ route:EntryPoint) {
        switch route {
        case let .thread(id,pid,sub):
            path.append(sub.isEmpty ? .thread(id,pid) : .nested(id,pid,sub))
        case let .forum(name): path.append(.bar(name))
        case let .profile(id): path.append(.profile(id))
        case let .search(word): path.append(.search("",word))
        case .history: path.append(.history)
        case .favorites:
            if account == nil { login = true } else { path.append(.list(.bookmarks,"我的收藏")) }
        case .messages(let kind):
            if account == nil { login = true } else { path.append(.inbox(kind)) }
        case .sign:
            if account == nil { login = true }
            else if prefs.safe { alert = "安全模式已开启，签到功能暂不可用。" }
            else { path.append(.sign) }
        }
    }
    func updateInbox() async {
        guard let a = account else { return }
        let request = UUID()
        inboxRequest = request
        if let d = try? await client.form("/c/s/msg",["bookmark":"1"]),selected == a.id,
           inboxRequest == request,!Task.isCancelled,let current = InboxCounts.read(d) {
            inbox = current
            if notificationsEnabled {
                prefs.notificationCounts = current
                InboxDelegate.clearRead(current)
            }
        }
    }
}

@main struct TiebaApp: App {
    @StateObject private var store = Store.shared
    init() { InboxDelegate.install() }
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(store.prefs.accent)
                .preferredColorScheme(store.prefs.dark == 0 ? nil : (store.prefs.dark == 1 ? .light : .dark))
                .onOpenURL { _ = store.followURL($0) }
        }.backgroundTask(.appRefresh(RefreshPolicy.identifier)) { await store.runScheduled() }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) var phase
    #if DEBUG && targetEnvironment(simulator)
    @State private var sampleGallery:GallerySelection?
    #endif
    var body: some View {
        NavigationStack(path:$store.path) {
            TabView(selection:Binding(get:{ store.tab.resolved(in:store.tabs) },set:{ next in
                if next == .home && store.tab == .home && store.path.isEmpty { store.homeRefresh += 1 }
                store.tab = next
            })) {
                ForEach(store.tabs) { entry in
                    Tab(entry.rawValue,systemImage:entry.icon,value:entry) {
                        root(entry).id(store.selected + entry.rawValue)
                    }.badge(entry == .messages ? store.unread : 0)
                }
            }
            .tabBarMinimizeBehavior(.onScrollDown)
            .toolbar(store.tabs.count == 1 ? .hidden : .automatic,for:.tabBar)
            .navigationTitle(store.tab == .home ? "贴吧 Lite" : store.tab.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(store.prefs.tintedBar ? store.prefs.accent.opacity(0.14) : Color.clear, for:.navigationBar)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    Button {
                        if store.tabs.contains(.me) { store.tab = .me }
                        else { store.path.append(.myPage) }
                    } label: { Avatar(portrait:store.account?.portrait ?? "",size:31) }
                        .accessibilityLabel("我的贴吧")
                }
                ToolbarItemGroup(placement:.topBarTrailing) {
                    Button { store.path.append(.search("","")) } label: { Image(systemName:"magnifyingglass") }.accessibilityLabel("搜索")
                    if store.tab == .me {
                        Button { store.path.append(.settings) } label: { Image(systemName:"gearshape") }
                            .accessibilityLabel("设置").accessibilityIdentifier("account.settings")
                    } else { DisplayMenu() }
                }
            }
            .navigationDestination(for:Route.self) { route in destination(route) }
        }
        .sheet(isPresented:$store.login) { LoginView() }
        .sheet(item:$store.draft,onDismiss:store.finishPosting) { draft in Composer(initial:draft) }
        .alert("贴吧 Lite",isPresented:Binding(get:{ !store.alert.isEmpty },set:{ if !$0 { store.alert = "" } })) {
            Button("好",role:.cancel) {}
        } message: { Text(store.alert) }
        .confirmationDialog("更新收藏位置",isPresented:Binding(get:{ store.pendingBookmark != nil },set:{ if !$0 { store.pendingBookmark = nil } }),titleVisibility:.visible,presenting:store.pendingBookmark) { update in
            Button("更新到第 \(update.floor) 楼") { store.applyBookmark(update) }
            Button("不更新",role:.cancel) { store.pendingBookmark = nil }
        } message: { update in
            Text("这是已收藏的帖子，要把远端收藏位置更新到第 \(update.floor) 楼吗？")
        }
        .task(id:store.selected) { await store.refreshAccount(); await store.updateInbox() }
        .onChange(of:store.prefs.checkPreviews) { _,_ in Task { await store.checkUpdate() } }
        .onChange(of:store.prefs.syncClient) { _,_ in Task { await store.syncConfiguration() } }
        .onChange(of:phase,initial:true) { _,phase in
            if phase == .active {
                store.becameActive()
                Task { await store.runScheduled(); await store.refreshAccount(); await store.updateInbox() }
                if store.prefs.checkPreviews == true { Task { await store.checkUpdate() } }
            }
            if phase == .background { store.scheduleRefresh() }
        }
        .onChange(of:store.prefs.safe) { _,safe in
            if safe { store.prefs.autoOwner = ""; store.scheduleRefresh() }
            else { store.prefs.suppressSafeNotice = false }
        }
        #if DEBUG && targetEnvironment(simulator)
        .fullScreenCover(item:$sampleGallery) { selection in GalleryView(selection:selection) }
        .task {
            guard let preview = ProcessInfo.processInfo.environment["TIEBA_PREVIEW"] else { return }
            switch preview {
            case "forum": store.path = [.bar("苹果")]
            case "gallery":
                if let first = try? await store.client.load(.forum("苹果",0,-1),cursor:Cursor()).stories.first(where:{ !$0.pictures.isEmpty }) {
                    sampleGallery = GallerySelection(links:first.pictures,index:0,context:GalleryContext(first,fromList:true))
                }
            case "thread":
                if let first = try? await store.client.load(.forum("苹果",0,-1),cursor:Cursor()).stories.first {
                    store.path = [.thread(first.tid,"")]
                }
            case "nested":
                if let first = try? await store.client.load(.forum("苹果",0,-1),cursor:Cursor()).stories.first,
                   let thread = try? await store.client.thread(first.tid,pid:"",page:0,authorOnly:false,order:0),
                   let post = thread.comments.first(where: { $0.count > 0 }),
                   let child = try? await store.client.subcomments(thread.story,post:post.id,sub:"",page:1).children.first {
                    store.path = [.nested(first.tid,post.id,child.id)]
                }
            case "theme","wallpaper","crop": store.path = [.theme]
            case "palette": store.path = [.palette]
            case "icons": store.path = [.icons]
            case "emotes": store.draft = Draft(bar:"苹果",tid:"1")
            case "composer": store.draft = Draft(bar:"苹果",tid:"1",text:"本地图片预览")
            case "search": store.path = [.search("苹果","手机")]
            case "preview": store.path = [.search("","")]
            case "lookup": store.tab = .lookup
            case "settings": store.path = [.settings]
            default: break
            }
        }
        #endif
        .onChange(of:store.tabs) { _,tabs in if !tabs.contains(store.tab) { store.tab = store.prefs.homepage.resolved(in:tabs) } }
        .onChange(of:store.prefs.homepage) { _,page in store.tab = page.resolved(in:store.tabs) }
        .onChange(of:store.homePages) { _,pages in
            if !pages.contains(store.homeSection) { store.homeSection = pages.first ?? .topics }
        }
    }
    @ViewBuilder func root(_ tab: SectionTab) -> some View {
        switch tab {
        case .home:
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["TIEBA_PREVIEW"] == "forum-fixture" {
                ForumControlsPreview()
            } else if ProcessInfo.processInfo.environment["TIEBA_PREVIEW"] == "like-fixture" {
                ThreadLikePreview()
            } else if ProcessInfo.processInfo.environment["TIEBA_PREVIEW"] == "following-fixture" {
                FeedView(feed:.following)
            } else if ProcessInfo.processInfo.environment["TIEBA_PREVIEW"] == "collapsed-gallery" {
                let urls = Emote.catalog.compactMap { $0.sources.first?.absoluteString }
                PhotoGrid(links:Array(urls.prefix(2)),collapsed:true)
            } else { HomeView() }
            #else
            HomeView()
            #endif
        case .forums: ForumHub()
        case .lookup: LookupView()
        case .messages: MessagesView()
        case .me: MyView()
        }
    }
    @ViewBuilder func destination(_ route:Route) -> some View {
        switch route {
        case .bar(let name): ForumView(name:name)
        case .thread(let tid,let pid): ThreadView(tid:tid,initialPID:pid).id(route)
        case .replies(let tid): ThreadView(tid:tid,initialPID:"",scrollToReplies:true).id(route)
        case .resumed(let tid,let pid,let lz): ThreadView(tid:tid,initialPID:pid,restoredAuthorOnly:lz).id(route)
        case .nested(let tid,let pid,let sub): ThreadView(tid:tid,initialPID:pid,initialSub:sub).id(route)
        case .savedThread(let tid,let location): ThreadView(tid:tid,initialPID:location.mark,saved:location).id(route)
        case .profile(let uid): ProfileView(uid:uid)
        case .analysis(let uid): AnalysisView(uid:uid)
        case .contacts(let uid,let fans): ContactsView(uid:uid,fans:fans)
        case .bars(let uid): BarList(uid:uid)
        case .search(let name,let query): SearchView(forum:name,initial:query)
        case .nickname(let query): SearchView(forum:"",initial:query,initialKind:2)
        case .inbox(let tab): MessagesView(kind:tab).navigationTitle("我的消息")
        case .theme: ThemeView()
        case .palette: PaletteView()
        case .icons: IconSettings()
        case .topics: TopicsView()
        case .list(let feed,let title): FeedView(feed:feed).navigationTitle(title)
        case .settings: SettingsView()
        case .accounts: AccountsView()
        case .history: HistoryView()
        case .filters: FiltersView()
        case .sign: SignView()
        case .toolbox: ToolboxView()
        case .forumDetails(let bar): DetailsView(bar:bar)
        case .edit: EditView()
        case .drafts: DraftsView()
        case .about: AboutView()
        case .myPage: MyView().navigationTitle("我的贴吧")
        }
    }
}
