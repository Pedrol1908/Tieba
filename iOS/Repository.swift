import Foundation

enum SearchResults {
    static func matches(_ data:Node, listKey:String) -> [Node] {
        let exact = data["exactMatch"].dict.isEmpty ? data["exact_match"] : data["exactMatch"]
        var rows = exact.dict.isEmpty ? [] : [exact]
        for key in ["fuzzyMatch","fuzzy_match",listKey] {
            let group = data[key]
            if !group.list.isEmpty { rows += group.list; break }
            if !group.dict.isEmpty {
                let keys = group.dict.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                rows += keys.map { group[$0] }.filter { !$0.dict.isEmpty }
                break
            }
        }
        return rows
    }
    static func parameters(_ word:String, forum:String, page:Int, order:Int, only:Bool) -> [String:String] {
        var fields = ["word":word,"pn":String(page),"tt":only ? "1":"2","rn":"30"]
        if forum.isEmpty {
            fields["st"] = order == 1 ? "5" : String(order)
            fields["ct"] = "1"; fields["is_use_zonghe"] = "1"; fields["cv"] = "99.9.101"
        } else {
            fields["st"] = order == 1 ? "1" : "2"
            fields["ct"] = "2"; fields["fname"] = forum; fields["cv"] = "12.52.1.0"
        }
        return fields
    }
}

struct ForumOrders:Codable,Equatable {
    private var values:[String:Int] = [:]
    subscript(_ name:String) -> Int? {
        get { values[name.clean].flatMap { (0...1).contains($0) ? $0 : nil } }
        set {
            guard !name.clean.isEmpty else { return }
            values[name.clean] = newValue.flatMap { (0...1).contains($0) ? $0 : nil }
        }
    }
    func order(for name:String,default fallback:Int) -> Int {
        self[name] ?? ([-1,0,1].contains(fallback) ? fallback : 0)
    }
}

struct ForumTab:Identifiable,Hashable {
    struct Sort:Identifiable,Hashable {
        let id:Int
        let title:String
    }
    let id:Int
    let title:String
    let isDefault:Bool
    let sorts:[Sort]
    var initialSort:Int { sorts.first?.id ?? -1 }
    init?(_ row:Node) {
        guard row["isGeneralTab"].yes,row["tabType"].int == 15 else { return nil }
        id = row["tabId"].int
        title = row["tabName"].value.clean
        guard id > 0,!title.isEmpty else { return nil }
        isDefault = row["isDefault"].yes
        sorts = row["sort_menu"].list.compactMap { item -> Sort? in
            let label = item["text"].value.clean
            // An omitted proto3 integer has the default value zero.
            guard !label.isEmpty else { return nil }
            return Sort(id:item["source_id"].int,title:label)
        }.unique()
    }
    func parameters(forumID:String,sort:Int,cursor:Cursor) -> Object {
        ["forum_id":forumID,"tab_id":id,"tab_name":title,"tab_type":15,"is_general_tab":1,
         "pn":cursor.page,"rn":30,"last_thread_id":cursor.last.or("0"),"sort_type":sort,
         "is_default_navtab":isDefault ? 1 : 0,"scr_w":1179,"scr_h":2556,"scr_dip":3,"is_newfrs":1]
    }
}

enum Feed: Hashable {
    case recommended, hot(String), following
    case forum(String, Int, Int), tab(String, String, ForumTab, Int)
    case topic(HotTopic), search(String, String, Int, Bool)
    case posts(String, Bool), bookmarks, messages(Int)
    var allowsThreadLikes:Bool {
        switch self {
        case .recommended,.hot,.following,.forum,.tab,.topic,.posts(_,false): return true
        case .search,.posts(_,true),.bookmarks,.messages: return false
        }
    }
    var hasIndependentCursor:Bool {
        switch self { case .tab,.messages(2),.following: true; default: false }
    }
}

struct ContactPage {
    let users:[Member], more:Bool, tip:String, total:Int?
    init(_ data:Node, fans:Bool, page:Int, own:Bool) throws {
        let meta = fans ? data["page"] : data
        let number = meta[fans ? "current_page":"pn"].int
        if number > 0 && number != page { throw Failure("列表页码不符，请下拉刷新。") }
        tip = data["tips_text"].value.clean
        total = Int(meta[fans ? "total_count":"total_follow_num"].value).flatMap { $0 >= 0 ? $0 : nil }
        let rows = data[fans ? "user_list":"follow_list"]
        if !(rows.raw is [Any]) && tip.isEmpty && total != 0 {
            throw Failure("未收到可用的用户列表，请登录或刷新后重试。")
        }
        users = rows.list.compactMap { raw -> Member? in
            var user = Member(raw)
            guard user.id.number > 0 else { return nil }
            if fans {
                user.portrait = String(user.portrait.prefix { $0 != "?" })
            } else if own { user.followed = true }
            return user
        }.unique()
        more = meta["has_more"].yes && !users.isEmpty
    }
    static func filtered(_ members:[Member],query:String,mutualOnly:Bool) -> [Member] {
        let key = query.clean
        return members.filter { member in
            (!mutualOnly || member.mutual) && (key.isEmpty || member.display.localizedCaseInsensitiveContains(key) ||
                member.username.localizedCaseInsensitiveContains(key) || member.id == key)
        }
    }
}

struct FollowingRefresh:Codable {
    private var stamps:[String:Int] = [:]
    func initial(owner:String,remember:Bool) -> Cursor {
        Cursor(stamp:remember && owner.number > 0 ? max(0,stamps[owner] ?? 0) : 0)
    }
    mutating func record(_ stamp:Int,owner:String,current:String,remember:Bool) {
        guard remember,owner.number > 0,owner == current,stamp > 0 else { return }
        stamps[owner] = stamp
    }
    mutating func clear(_ owner:String) { stamps[owner] = nil }
}

struct Cursor {
    var page = 1, stamp = 0
    var tag = "", last = "", forumID = ""
    var pending = [String]()
    var hasMore = true
    var seen = Set<String>()
    var replyAuthor:Member?
    var likesRequest: Object { ["id":last.or("0"),"rn":20,"scr_w":1179,"scr_h":2556,"scr_dip":3] }
    mutating func advanceLikes(_ d: Node) {
        let value = d["agree_list"].list.last?["id"].value ?? ""
        hasMore = d["has_more"].yes && (UInt64(value) ?? 0) > 0 && value != last && seen.insert(value).inserted
        last = value
    }
}
struct Batch {
    var stories = [Story]()
    var next = Cursor()
    var forum: Bar?
    var forumTBS = ""
    var categories = [String:Int]()
    var tabs = [Node]()
    var forumTabs = [ForumTab]()
    var topics = [HotTopic]()
    var note = ""
    var recent: [String] = []

    static func following(_ data:Node,cursor:Cursor) -> Batch {
        var next = cursor
        next.page += 1
        next.tag = data["pageTag"].value
        // ConcernViewModel carries the first refresh's request time across all pages.
        if cursor.page == 1 { next.stamp = max(0,data["requestUnix"].int) }
        next.hasMore = data["hasMore"].yes && !next.tag.clean.isEmpty
            && next.tag != cursor.tag && next.seen.insert(next.tag).inserted
        let stories = Story.from(data,concerns:true).unique()
        return Batch(stories:stories,next:next)
    }
}

struct FloorPage {
    let parent: Comment?
    let children: [Comment]
    let current, total: Int
    init(_ data:Node, requested:Int) {
        let item = Comment(data["post"])
        parent = item.id.number > 0 ? item : nil
        children = data["subpost_list"].list.map { Comment($0) }.filter { $0.id.number > 0 }.unique()
        let pn = data["page"]["current_page"].int
        current = pn > 0 ? pn : max(1,requested)
        total = max(current,data["page"]["total_page"].int)
    }
}

struct ThreadResult {
    var story: Story
    var comments: [Comment]
    var page, total: Int
    var more, previous: Bool
    var nextID:String
    var notice: String
}

// A reply being opened and a cursor used for pagination have different pn semantics.
enum ThreadStep:Equatable {
    case open, bookmark, forward(String), backward(String), latest(String)
    static func nextID(rows:[Comment],order:Int) -> String {
        // thread.pids can refer to a deleted reply or to an earlier page.
        // Both chronological orders continue from the final row actually received.
        guard order != 2 else { return "" }
        return rows.last(where:{ $0.floor > 1 && $0.id.number > 0 })?.id ?? ""
    }
    static func displayPage(_ page:Int,total:Int,order:Int) -> Int {
        if page <= 0 { return 1 }
        return order == 1 ? max(1,total-page+1) : page
    }
    static func nextPage(_ page:Int,total:Int,order:Int) -> Int {
        displayPage(page+1,total:total,order:order)
    }
    func fields(page:Int,pid:String) -> Object {
        switch self {
        case .open,.bookmark:
            return ["pid":pid.number,"pn":pid.number > 0 ? 0 : page,
                    "st_type":self == .bookmark ? "store_thread" : "","mark":self == .bookmark ? 1 : 0]
        case .forward(let id): return ["pid":id.number,"pn":page]
        case .backward(let id): return ["pid":id.number,"pn":page,"back":1]
        case .latest(let id): return ["pid":id.number,"pn":0,"last_pid":id.number]
        }
    }
}

/// Floor numbers include deleted replies. Page indexes count visible posts instead.
struct FloorLookup {
    let target:Int
    private var lower = 1
    private var upper:Int
    private var count = 0
    private(set) var page:Int
    init(target:Int,total:Int) {
        self.target = target
        upper = max(1,total)
        page = min(upper,(max(1,target)-1)/15+1)
    }
    mutating func advance(_ floors:[Int],total:Int) -> Bool {
        count += 1
        guard count < 12,target > 1,!floors.contains(target) else { return false }
        let replies = floors.filter { $0 > 1 }
        guard let first = replies.min(),let last = replies.max() else { return false }
        upper = min(upper,total)
        let estimate:Int
        if target < first {
            upper = min(upper,page-1)
            estimate = page-max(1,(first-target+14)/15)
        } else if target > last {
            lower = page+1
            estimate = page+max(1,(target-last+14)/15)
        } else {
            // A hole inside the current page is not a reason to show another reply.
            return false
        }
        guard lower <= upper else { return false }
        page = count <= 2 && (lower...upper).contains(estimate) ? estimate : lower+(upper-lower)/2
        return true
    }
}

extension Client {
    func load(_ feed: Feed, cursor c: Cursor) async throws -> Batch {
        var result = Batch()
        let pn = c.page
        let load = pn == 1 ? 1 : 2
        var next = c
        next.page += 1
        switch feed {
        case .recommended:
            let obj = try await rpc("Personalized",["load_type":load,"pn":pn,"page_thread_count":11,"q_type":1,"new_net_type":1])
            result.stories = Story.from(obj)
        case let .hot(code):
            let data = try await rpc("HotThreadList",["tabId":"1","tabCode":code])
            result.stories = Story.from(data)
            result.tabs = data["hotThreadTabInfo"].list
            result.topics = data["topicList"].list.map(HotTopic.init)
            next.hasMore = false
        case .following:
            guard account != nil else { throw Failure("请先登录后查看关注动态。") }
            let d = try await rpc("UserLike",["pageTag":c.tag,"lastRequestUnix":c.stamp,"followType":1,"loadType":load])
            return Batch.following(d,cursor:c)
        case let .forum(name,sort,cid):
            if !c.pending.isEmpty {
                let ids = Array(c.pending.prefix(30))
                var body: Object = ["forum_id":c.forumID,"forum_name":name,"pn":max(1,pn-1),"q_type":2,
                                    "thread_ids":ids.joined(separator:","),"sort_type":sort]
                if let owner = account?.id,owner.number > 0 { body["user_id"] = owner }
                let data = try await rpc("ThreadList",body)
                next.page = pn
                next.pending = Array(c.pending.dropFirst(ids.count))
                result.stories = Story.from(data,forum:name)
                next.hasMore = c.hasMore
            } else {
                let query: Object = ["kw":name.encoded,"pn":pn,"rn":90,"rn_need":30,"q_type":2,"load_type":load,
                                      "st_type":"recom_flist","with_group":1,"sort_type":sort,
                                      "is_good":cid >= 0 ? 1 : 0,"cid":max(cid,0)]
                let data = try await rpc("FrsPage",query)
                let forum = try Bar.fromPage(data["forum"],name:name,viewer:account?.id)
                result.forum = forum
                if account != nil { result.forumTBS = data["anti"]["tbs"].value }
                result.stories = Story.from(data,forum:name)
                for k in data["forum"]["good_classify"].list {
                    result.categories[k.text("class_name","name").or("全部")] = k.text("class_id","id").number
                }
                result.forumTabs = data["nav_tab_info"]["tab"].list.compactMap(ForumTab.init).unique()
                next.forumID = forum.id
                next.pending = data["thread_id_list"].list.map(\.value).filter { $0.number > 0 }
                next.hasMore = data["page"]["has_more"].yes
            }
        case let .tab(name,fid,tab,sort):
            let fields = tab.parameters(forumID:fid,sort:sort,cursor:c)
            let data = try await rpc("GeneralTabList",fields)
            result.stories = Story.from(data,forum:name)
            // Pagination uses the last server item, including a filtered advertisement.
            next.last = data["general_list"].list.last?.text("id","threadId","thread_id") ?? ""
            next.hasMore = data["has_more"].yes && next.last.number > 0 && next.last != c.last && next.seen.insert(next.last).inserted
        case let .topic(topic):
            let data = try await web("/mo/q/newtopic/topicDetail",["topic_id":topic.id,"topic_name":topic.name,"is_new":"1",
                "is_share":"1","pn":String(pn),"rn":"10","offset":String((pn-1)*10),"last_id":c.last])
            let related = data["data"]["relate_thread"]
            let rows = related["thread_list"].list
            result.stories = rows.map { Story($0) }
            next.hasMore = related["has_more"].yes || data["data"]["has_more"].yes
            next.last = rows.last?["feed_id"].value ?? ""
        case let .posts(uid,reply):
            let data = try await rpc("UserPost",["uid":uid,"pn":pn,"rn":20,"need_content":1,"q_type":1,
                                                 "is_thread":reply ? 0 : 1,"is_view_card":reply ? 0 : 1])
            let rows = data["post_list"].list
            if reply && rows.isEmpty && useMirror {
                let archived = try await mirror(uid,page:pn)
                if !archived.isEmpty {
                    if next.replyAuthor?.id != uid {
                        let user = try? await person(uid)
                        try Task.checkCancellation()
                        next.replyAuthor = user?.id == uid ? user : Member(Node(["id":uid]))
                    }
                    if let author = next.replyAuthor {
                        result.stories = archived.compactMap { Story.mirrorReply($0,author:author) }
                    }
                }
                result.note = "来自 eztb 只读镜像，可能有延迟"
                next.hasMore = !archived.isEmpty
            } else {
                result.stories = rows.flatMap { Story.userPosts($0,replies:reply) }
                if reply && rows.isEmpty && !useMirror {
                    result.note = "官方接口未返回回帖。可在隐私设置中选择使用第三方只读镜像。"
                }
            }
        case let .search(word,forum,order,only):
            let params = ["word":word,"kw":forum,"pn":String(pn),"rn":"30","only_thread":only ? "1":"0","sm":String(order)]
            let data: Node
            do {
                let query = SearchResults.parameters(word,forum:forum,page:pn,order:order,only:only)
                let root = try await web("/mo/q/search/thread",query)
                guard root["data"]["post_list"].present else { throw Failure("搜索未返回帖子列表") }
                data = root["data"]
            } catch {
                try Task.checkCancellation()
                data = try await form("/c/s/searchpost",params)
                if forum.isEmpty { result.note = "网页搜索暂不可用，已切换到客户端搜索，排序和结果可能不同。" }
            }
            result.stories = data["post_list"].list.map { Story($0,forum:forum,reply:!only) }
            next.hasMore = data["has_more"].yes || data["page"]["has_more"].yes
        case .bookmarks:
            guard let owner = account?.id,owner.number > 0 else { throw Failure("请先登录，再查看收藏。") }
            let d = try await form("/c/f/post/threadstore",["rn":"20","offset":String((pn-1)*20),"user_id":owner])
            guard d["store_thread"].raw is [Any] else { throw Failure("未收到收藏列表，请检查登录状态。") }
            let rows = d["store_thread"].list
            result.stories = rows.map(Story.bookmark)
            next.hasMore = !rows.isEmpty
        case .messages(let kind):
            if kind == 2 {
                let d = try await rpc("AgreeMe",c.likesRequest)
                result.stories = d["agree_list"].list.compactMap { Story.notification($0,kind:kind) }
                next.advanceLikes(d)
            } else {
                let path = kind == 0 ? "replyme" : "atme"
                let d = try await form("/c/u/feed/"+path,["pn":String(pn)])
                result.stories = d.rows("reply_list","at_list").compactMap { Story.notification($0,kind:kind) }
                next.hasMore = d["page"]["has_more"].yes
            }
        }
        result.stories = result.stories.filter { $0.tid.number > 0 }.unique()
        if result.stories.isEmpty && next.pending.isEmpty && !feed.hasIndependentCursor { next.hasMore = false }
        result.next = next
        return result
    }

    func locateFloor(_ floor:Int,in tid:String,total:Int,authorOnly:Bool,order:Int,forumID:String) async throws -> ThreadResult {
        guard floor > 0, floor <= 10_000_000 else { throw Failure("楼层编号无效") }
        guard order != 2 else { throw Failure("请切换到正序或倒序，再按楼层跳转。") }
        var lookup = FloorLookup(target:floor,total:total)
        while true {
            try Task.checkCancellation()
            let result = try await thread(tid,pid:"",page:lookup.page,authorOnly:authorOnly,order:order,forumID:forumID)
            if !lookup.advance(result.comments.map(\.floor),total:result.total) { return result }
        }
    }

    func thread(_ tid: String, pid: String, page: Int, authorOnly: Bool, order: Int,
                step:ThreadStep = .open,forumID:String = "") async throws -> ThreadResult {
        guard tid.number > 0 else { throw Failure("帖子编号无效") }
        var query: Object = ["kz":tid,"r":order,"lz":authorOnly ? 1 : 0,"forum_id":forumID.number,
                             "rn":15,"with_floor":1,"floor_rn":4,"floor_sort_type":1,"q_type":2,"source_type":2,
                             "obj_param1":"10"]
        query.merge(step.fields(page:page,pid:pid)) { _,new in new }
        let data = try await rpc("PbPage",query)
        let users = Member.index(data)
        var story = Story(data["thread"],users:users)
        if case .latest = step,story.tid.number == 0,data["post_list"].list.isEmpty {
            // PbPage sends an empty data message for a last_pid with no later replies.
            story.tid = tid
            return ThreadResult(story:story,comments:[],page:1,total:1,more:false,previous:false,nextID:"",notice:"")
        }
        guard story.tid.number > 0 || !data["post_list"].list.isEmpty else { throw Failure("帖子已删除，或没有查看权限") }
        guard story.tid.number == 0 || story.tid.number == tid.number else { throw Failure("返回的主题编号不符，请刷新后再试。") }
        story.tid = tid
        story.bar = data["forum"]["name"].value.or(story.bar)
        story.fid = data["forum"]["id"].value.or(story.fid)
        let rows = data["post_list"].list.map { Comment($0, users) }.filter { $0.id.number > 0 }
        let nextID = ThreadStep.nextID(rows:rows,order:order)
        var posts = rows.filter { $0.floor != 1 }
        if let first = rows.first(where: { $0.floor == 1 }) ?? (data["first_floor_post"].present ? Comment(data["first_floor_post"],users) : nil),
           first.id.number > 0 {
            if story.author.id.isEmpty { story.author = first.author }
            story.pid = first.id
            story.firstPostID = first.id
            if step == .open || step == .bookmark { posts.insert(first,at:0) }
        }
        let meta = data["page"]
        let physical = max(1,meta["current_page"].int)
        let total = max(physical,meta.text("new_total_page","total_page").number)
        let initial = page == 0 && pid.number == 0 && (step == .open || step == .bookmark)
        let current = ThreadStep.displayPage(initial ? 0 : physical,total:total,order:order)
        return ThreadResult(story:story,comments:posts.unique(),page:current,total:total,
                            more:meta["has_more"].present ? meta["has_more"].yes : current < total,
                            previous:meta["has_prev"].present ? meta["has_prev"].yes : (current > 1 && order != 1),
                            nextID:nextID,notice:posts.isEmpty ? data["partial_visible_toast"].value : "")
    }

    func subcomments(_ story: Story, post: String, sub: String, page: Int) async throws -> FloorPage {
        let data = try await rpc("PbFloor",["forum_id":story.fid.number,"kz":story.tid,"pid":post.number,"spid":sub.number,
            "pn":page,"scr_dip":3,"scr_h":2556,"scr_w":1179,"is_comm_reverse":0,"ori_ugc_type":0])
        return FloorPage(data,requested:page)
    }
    func person(_ id: String) async throws -> Member {
        guard id.number > 0 else { throw Failure("用户 ID 无效") }
        var fields: Object = ["has_plist":1,"is_from_usercenter":1,"need_post_count":1,"page":1,"pn":1,"rn":20]
        if let a = account { fields["uid"] = a.id }
        if id != account?.id { fields["friend_uid"] = id; fields["is_guest"] = 1 }
        let data = try await rpc("Profile",fields)
        var member = Member(data["user"])
        if member.likes == 0 { member.likes = data["user_agree_info"]["total_agree_num"].int }
        guard member.id.number > 0 else { throw Failure("未找到该用户，请核对贴吧 ID") }
        return member
    }
    func topics() async throws -> [HotTopic] {
        let data = try await rpc("TopicList",["list_type":"all","call_from":"newbang","need_tab_list":"0"])
        return data["topic_list"].list.map(HotTopic.init).unique()
    }
    func suggest(_ word: String) async throws -> [Bar] {
        guard !word.isEmpty else { return [] }
        let data = try await rpc("SearchSug",["word":word,"isforum":"1"])
        return data["forum_list"].list.map { Bar($0) }.unique()
    }
    func findUsers(_ word: String) async throws -> [Member] {
        let d = try await web("/mo/q/search/user",["word":word])["data"]
        return SearchResults.matches(d,listKey:"user_list").map { Member($0) }.filter { $0.id.number > 0 }.unique()
    }
    func findForums(_ word:String) async throws -> [Bar] {
        let d = try await web("/mo/q/search/forum",["word":word])["data"]
        return SearchResults.matches(d,listKey:"forum_list").map { Bar($0) }.filter { !$0.name.isEmpty }.unique()
    }
    func contacts(_ id: String, fans: Bool, page: Int) async throws -> ContactPage {
        guard id.number > 0,page > 0 else { throw Failure("用户或页码无效") }
        let own = id == account?.id
        var params = ["pn":String(page)]
        if !own { params["uid"] = id }
        let d = try await form(fans ? "/c/u/fans/page" : "/c/u/follow/followList",params)
        return try ContactPage(d,fans:fans,page:page,own:own)
    }
    func bars(_ uid: String, page: Int) async throws -> ([Bar],Bool) {
        if uid == account?.id {
            guard let account,uid.number > 0,page > 0 else { throw Failure("请先登录") }
            // ITiebaApi.allForumGuideFlow uses 3/3 for the followed list and requests 50 rows at a time.
            let data = try await form("/c/f/forum/forumGuide",["sort_type":"3","call_from":"3","page_no":String(page),
                                                               "res_num":"50","top_forum_num":"0","tbs":account.tbs])
            if data["is_login"].present && !data["is_login"].yes { throw Failure("登录状态已失效，请重新登录。") }
            let more = data["like_forum_has_more"]
            guard data["like_forum"].raw is [Any], !more.present || ["0","1","true","false"].contains(more.value) else {
                throw Failure("未收到完整的关注列表，请刷新后重试。")
            }
            let bars = try data["like_forum"].list.map { row -> Bar in
                var bar = Bar(row)
                guard bar.id.number > 0 && !bar.name.clean.isEmpty else { throw Failure("关注列表中的贴吧信息不完整。") }
                bar.liked = true
                return bar
            }
            guard !bars.isEmpty || !more.yes else { throw Failure("关注列表缺页，请刷新后重试。") }
            return (bars,more.yes)
        }
        let d = try await form("/c/f/forum/like",["page_no":String(page),"page_size":"50","uid":account?.id ?? "",
                                                  "friend_uid":uid,"is_guest":"1"])
        let users = (d["forum_list"]["non-gconforum"].list + d["common_forum_list"]["non-gconforum"].list).map { Bar($0) }.unique()
        return (users,!users.isEmpty && d["has_more"].yes)
    }
    func allBars(pageLimit:Int = 200) async throws -> [Bar] {
        guard let account else { throw Failure("请先登录") }
        var result = [Bar](), index = [String:Int]()
        var page = 1
        while page <= pageLimit {
            try Task.checkCancellation()
            let (items,more) = try await bars(account.id,page:page)
            let before = result.count
            for item in items {
                if let i = index[item.id] {
                    if item.signed { result[i].signed = true }
                } else {
                    index[item.id] = result.count
                    result.append(item)
                }
            }
            if !items.isEmpty && result.count == before { throw Failure("关注列表出现重复页，请刷新后重试。") }
            if !more { return result }
            page += 1
        }
        throw Failure("关注列表分页过多，无法确认完整范围，已停止。")
    }

    // Recheck the live owner's permission and exclusions after each await, including the limits lookup.
    @MainActor func signForums(_ bars:[Bar], options:() -> SignOptions?, beforeFirstWrite:() -> Void,
                               progress:(SignReport) -> Void) async throws -> SignReport {
        try Access.check(false,safe:safe,account:account)
        func current() throws -> SignOptions {
            try Task.checkCancellation()
            guard let value = options(),value.owner == account?.id else { throw Failure("账号或签到设置已改变，已停止签到。") }
            return value
        }
        let initial = try current()
        let pending = bars.filter { $0.liked && !$0.signed && !initial.excluded.contains($0.id) }.unique()
        guard !pending.isEmpty else { return SignReport() }
        var report = SignReport(), started = false
        if initial.batch {
            let limits = try await form("/c/f/forum/getforumlist",["user_id":initial.owner])
            let config = try current()
            let ids = SignPlan.eligible(pending.filter { !config.excluded.contains($0.id) },limits:limits)
            if config.batch && !ids.isEmpty {
                beforeFirstWrite()
                started = true
                let reply = try await form("/c/c/forum/msign",["forum_ids":ids.joined(separator:","),
                                                               "authsid":"null","user_id":initial.owner])
                _ = try current()
                for id in try SignPlan.confirmed(reply,requested:ids) { report.entries[id] = "已批量签到" }
                progress(report)
            }
        }
        var wait = false
        for bar in pending where report.entries[bar.id] == nil {
            let config = try current()
            if config.excluded.contains(bar.id) { continue }
            if wait && config.delay > 0 { try await Task.sleep(for:.seconds(config.delay)) }
            let active = try current()
            if active.excluded.contains(bar.id) { continue }
            if !started { beforeFirstWrite(); started = true }
            wait = true
            do {
                let result = try await sign(bar,bonus:active.bonus)
                _ = try current()
                report.entries[bar.id] = result.message
            } catch {
                let latest = try current()
                report.entries[bar.id] = error.localizedDescription
                report.failures += 1
                progress(report)
                if latest.stopOnError { break }
                continue
            }
            progress(report)
        }
        return report
    }
}
