import Foundation
import CoreGraphics

extension String {
    var plain: String {
        replacingOccurrences(of:"<br\\s*/?>", with:"\n",options:[.regularExpression,.caseInsensitive])
            .replacingOccurrences(of:"</?(?:em|span|font|b|strong|mark)(?:\\s+[^>]*)?>",with:"",options:[.regularExpression,.caseInsensitive])
            .replacingOccurrences(of:"&quot;",with:"\"").replacingOccurrences(of:"&lt;",with:"<")
            .replacingOccurrences(of:"&gt;",with:">").replacingOccurrences(of:"&nbsp;",with:" ")
            .replacingOccurrences(of:"&amp;",with:"&")
    }
    var tiebaID: String? {
        for pattern in [#"#([0-9]{5,12})#"#, #"(?<![0-9])([0-9]{5,12})(?![0-9])"#] {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let hit = regex.firstMatch(in:self,range:NSRange(startIndex...,in:self)),
                  let r = Range(hit.range(at:1),in:self) else { continue }
            let result = String(self[r])
            if result.number > 0 { return result }
        }
        return nil
    }
    var portraitURL: URL? {
        if isEmpty { return nil }
        return secureURL ?? ("https://himg.bdimg.com/sys/portrait/item/" + self).secureURL
    }
    var withoutBar: String { hasSuffix("吧") && count > 1 ? String(dropLast()) : self }
    var barLabel: String { isEmpty || hasSuffix("吧") ? self : self + "吧" }
}

extension Int {
    var brief: String {
        if self >= 100_000_000 { return String(format:"%.1f 亿",Double(self)/100_000_000) }
        if self >= 10_000 { return String(format:"%.1f 万",Double(self)/10_000) }
        return String(self)
    }
    var date: Date { Date(timeIntervalSince1970:Double(self > 10_000_000_000 ? self / 1000 : self)) }
    var relative: String {
        guard self > 0 else { return "" }
        let delta = -date.timeIntervalSinceNow
        if delta < 60 { return "刚刚" }
        if delta < 3600 { return "\(Int(delta/60)) 分钟前" }
        if delta < 86400 { return "\(Int(delta/3600)) 小时前" }
        return date.formatted(.dateTime.year().month().day().locale(Locale(identifier:"zh_CN")))
    }
}

enum SectionTab: String, Codable, CaseIterable, Identifiable {
    case home = "首页", forums = "进吧", lookup = "查人", messages = "消息", me = "我的"
    var id: Self { self }
    var icon: String {
        switch self {
        case .home: "house"
        case .forums: "square.grid.2x2"
        case .lookup: "person.crop.circle.badge.magnifyingglass"
        case .messages: "bubble.left.and.bubble.right"
        case .me: "person"
        }
    }

    static func visible(_ saved:[SectionTab], signedIn:Bool) -> [SectionTab] {
        var list = saved.filter { $0 != .messages || signedIn }.unique()
        if !list.contains(.home) { list.insert(.home,at:0) }
        if !list.contains(.me) { list.append(.me) }
        return list
    }
    static func pages(order:[SectionTab],hidden:[SectionTab],signedIn:Bool) -> [SectionTab] {
        let enabled = (order + allCases).unique().filter { !hidden.contains($0) && (signedIn || $0 != .messages) }
        return enabled.isEmpty ? [.home] : enabled
    }
    func resolved(in tabs:[SectionTab]) -> SectionTab {
        if tabs.contains(self) { return self }
        return tabs.contains(.home) ? .home : (tabs.first ?? .home)
    }
}

enum HomeSection:String,Hashable {
    case recommended = "推荐", topics = "热榜", following = "关注", lookup = "查人", hot = "热帖"
    static func pages(recommended:Bool,hot:Bool,following:Bool,lookup:Bool,signedIn:Bool) -> [Self] {
        var list:[Self] = recommended ? [.recommended,.topics] : [.topics]
        if signedIn && following { list.append(.following) }
        if lookup { list.append(.lookup) }
        if hot { list.append(.hot) }
        return list
    }
}
struct VersionTaps {
    private var previous:TimeInterval?
    private var taps = 0
    mutating func register(at time:TimeInterval) -> Bool {
        if let previous,time >= previous,time-previous < 0.5 { taps += 1 }
        else { taps = 1 }
        previous = time
        guard taps == 7 else { return false }
        taps = 0
        return true
    }
}

enum ForumAction:String,Codable,CaseIterable {
    case post, refresh, backToTop, hide
    var label:String {
        switch self {
        case .post: "发帖"
        case .refresh: "刷新"
        case .backToTop: "回到顶部"
        case .hide: "隐藏"
        }
    }
}

enum ImageLoadMode:Int,Codable,CaseIterable {
    case automatic, wifiOnly, original, manual
    var label:String {
        switch self {
        case .automatic: "智能省流量"
        case .wifiOnly: "智能无图"
        case .original: "始终高质量"
        case .manual: "始终无图"
        }
    }
    func automaticLoad(wifi:Bool) -> Bool {
        self != .manual && (self != .wifiOnly || wifi)
    }
    func preferOriginal(wifi:Bool) -> Bool {
        self == .original || (self == .automatic && wifi)
    }
}

enum EntryPoint:Equatable {
    case thread(String,String,String), forum(String), profile(String), messages(Int)
    case favorites, search(String), history, sign
    static func forumShortcut(_ text:String) -> EntryPoint? {
        let input = text.clean
        let name:String
        if let entry = shared(input) {
            guard case let .forum(value) = entry else { return nil }
            name = value
        } else {
            guard !input.contains("://") else { return nil }
            name = input
        }
        guard !name.isEmpty,name.count <= 100,name.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        // A trailing 吧 may be part of the actual name (including in a copied link).
        return .forum(name)
    }
    static func shared(_ text:String) -> EntryPoint? {
        let value = text.clean
        guard !value.isEmpty else { return nil }
        if !value.contains(where:\.isWhitespace),let url = URL(string:value),let entry = parse(url) { return entry }
        let ends = CharacterSet(charactersIn:"，。！？、；：】）〉》」』”’.,!;)]>\"'")
        for word in value.components(separatedBy:.whitespacesAndNewlines) {
            guard let start = word.range(of:"https?://",options:[.regularExpression,.caseInsensitive]) else { continue }
            let candidate = String(word[start.lowerBound...]).trimmingCharacters(in:ends)
            guard let url = URL(string:candidate),let entry = parse(url) else { continue }
            return entry
        }
        return nil
    }
    var summary:String {
        switch self {
        case let .thread(id,_,_): "帖子 \(id)"
        case let .forum(name): name.barLabel
        case let .profile(id): "用户 \(id)"
        case .messages: "我的消息"
        case .favorites: "我的收藏"
        case .search(let word): "搜索 \(word)"
        case .history: "浏览历史"
        case .sign: "签到设置"
        }
    }
    static func parse(_ url:URL) -> EntryPoint? {
        guard url.user == nil, url.password == nil, let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased() else { return nil }
        let path = url.pathComponents.filter { $0 != "/" }
        let query = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
        func value(_ key:String) -> String { query.first { $0.name == key }?.value ?? "" }
        let route:String
        var id = path.last ?? ""
        switch scheme {
        case "tblite","tieba-lite": route = host
        case "http","https":
            guard ["tieba.baidu.com","tieba.baidu.cn","wapp.baidu.com","tiebac.baidu.com"].contains(host),
                  url.port == nil || url.port == (scheme == "https" ? 443 : 80) else { return nil }
            let page = path.map { $0.lowercased() }
            if page == ["f"] || page == ["mo","q","m"] {
                let name = value("kw").clean.or(value("word").clean)
                if !name.isEmpty { return .forum(name) }
                id = value("kz")
                route = "p"
            } else {
                guard page.count == 2,["p","user"].contains(page[0]) else { return nil }
                route = page[0]
            }
        case "com.baidu.tieba" where host == "unidispatch":
            if path.first == "pb" { route = "p"; id = value("tid") }
            else if path.first == "frs" { route = "f" }
            else { return nil }
        default: return nil
        }
        switch route {
        case "p","thread":
            guard id.number > 0 else { return nil }
            let pid = value("pid").or(value("hightlight_anchor_pid")).or(url.fragment ?? "")
            let child = value("spid")
            return .thread(id,pid.number > 0 ? pid:"",child.number > 0 ? child:"")
        case "f","forum":
            let bar = value("kw").or(route == "forum" ? id : "").clean
            return bar.isEmpty ? nil : .forum(bar)
        case "user": return id.number > 0 ? .profile(id) : nil
        case "history": return .history
        case "favorite": return .favorites
        case "search": return .search(value("word"))
        case "notifications": return .messages((0...2).contains(id.number) ? id.number : 0)
        case "oksign","sign": return .sign
        default: return nil
        }
    }
}

struct Member: Identifiable, Hashable {
    var id = "", name = "", username = "", portrait = "", intro = "", age = "", ip = "", badge = "", uid = ""
    var level = 0, fans = 0, follows = 0, posts = 0, topics = 0, likes = 0, bars = 0
    var followed = false, mutual = false
    var sex = 0
    var birthday = "", birthdayVisible = ""
    init(_ n: Node = Node()) {
        id = n.text("id","user_id","uid","lz_uid")
        name = n.text("nameShow","name_show","show_nickname","showNickname","user_nickname","name","user_name","nickname").plain
        username = n.text("name","user_name")
        portrait = n.text("portrait","user_portrait","portraith")
        intro = n.text("intro","display_intro","sign")
        age = n.text("tb_age")
        uid = n.text("tieba_uid").or(id)
        ip = n.text("ip_address","ip")
        badge = n.text("bawu_type","role_name","level_name")
        level = n.text("level_id","user_level").number
        fans = n["fans_num"].int
        follows = n.text("concern_num","follow_num").number
        posts = n["post_num"].int
        topics = n["thread_num"].int
        likes = n.text("total_agree_num","agree_num").number
        bars = n["my_like_num"].int
        mutual = n["has_concerned"].int == 2
        followed = mutual || n["has_concerned"].yes || n["is_follow"].yes
        sex = n["sex"].int
        birthday = n["birthday_info"]["birthday_time"].value
        birthdayVisible = n["birthday_info"]["birthday_show_status"].value
    }
    var display: String { name.or(id.isEmpty ? "贴吧用户" : "用户 \(id)") }
    static func index(_ n: Node) -> [String:Member] {
        var result: [String:Member] = [:]
        for u in n["user_list"].list { let user = Member(u); result[user.id] = user }
        return result
    }
}

struct Bar: Identifiable, Hashable {
    var id: String, name: String, avatar: String, summary: String
    var members: Int, posts: Int, level: Int, heat:Int
    var liked: Bool, signed: Bool
    var levelName:String
    var score:Int,threshold:Int,streak:Int,rank:Int
    var levelProgress:Double? {
        guard liked,threshold > 0 else { return nil }
        return min(1,max(0,Double(score)/Double(threshold)))
    }
    var signTitle:String {
        guard signed else { return "签到" }
        return streak > 0 ? "已连续签到 \(streak) 天" : "今天已签到"
    }
    var shortcutURL:URL? {
        guard !name.clean.isEmpty else { return nil }
        return URL(string:"tieba-lite://forum?kw=\(name.encoded)")
    }
    init(_ n: Node = Node(), name fallback: String = "") {
        id = n.text("id","forum_id","fid")
        name = n.text("name","forum_name","forumName","kw").or(fallback)
        avatar = n.text("avatar","avatar_origin","image")
        summary = n.text("slogan","content","intro")
        members = n.text("member_num","memberNum","member_count","concern_num").number
        posts = n.text("post_num","postNum","thread_num","thread_count").number
        level = n.text("level_id","user_level").number
        heat = n["hot_num"].int
        liked = n["is_like"].yes || n["has_concerned"].yes
        levelName = n["level_name"].value
        score = max(0,n["cur_score"].int)
        threshold = max(0,n["levelup_score"].int)
        // FrsPage wraps SignUser inside SignInfo. The JSON followed-list flag is flat.
        let info = n["sign_in_info"]
        let user = info["user_info"]
        if user["is_sign_in"].present { signed = user["is_sign_in"].yes }
        else { signed = n["is_sign"].yes || info["is_sign_in"].yes }
        streak = max(0,user["cont_sign_num"].int)
        rank = max(0,user["user_sign_rank"].int)
    }
    static func fromPage(_ n:Node,name:String,viewer:String?) throws -> Bar {
        var forum = Bar(n,name:name)
        guard forum.id.number > 0 else { throw Failure("没有找到这个吧") }
        guard let viewer,!viewer.isEmpty else {
            forum.liked = false; forum.signed = false; forum.rank = 0; forum.streak = 0
            forum.level = 0; forum.levelName = ""; forum.score = 0; forum.threshold = 0
            return forum
        }
        let user = n["sign_in_info"]["user_info"]["user_id"].value
        if !user.isEmpty && user != "0" && user != viewer {
            throw Failure("吧页签到信息与账号不符，请刷新后核对。")
        }
        return forum
    }
    func afterFollow(_ reply:Node) -> Bar {
        var result = self
        result.liked.toggle()
        let info = reply["info"]
        if let count = Int(info["member_sum"].value),count >= 0 { result.members = count }
        if result.liked {
            if let level = Int(info["level_id"].value),level >= 0 { result.level = level }
            result.levelName = info["level_name"].value.or(result.levelName)
            if let score = Int(info["cur_score"].value),score >= 0 { result.score = score }
            if let goal = Int(info["levelup_score"].value),goal >= 0 { result.threshold = goal }
        } else {
            result.level = 0; result.levelName = ""; result.score = 0; result.threshold = 0
        }
        return result
    }
    static func followed(_ bars:[Bar],sort:Int,filter:String) -> [Bar] {
        let query = filter.clean
        return bars.filter { query.isEmpty || $0.name.barLabel.localizedCaseInsensitiveContains(query) }.sorted { a,b in
            // HomePage.kt uses the numeric forum ID for “最新”, not the time of the last post.
            switch sort {
            case 1 where a.id.number != b.id.number: return a.id.number > b.id.number
            case 2 where a.level != b.level: return a.level > b.level
            case 0 where a.heat != b.heat: return a.heat > b.heat
            default:
                if a.name != b.name { return a.name.utf16.lexicographicallyPrecedes(b.name.utf16) }
                return a.id.number < b.id.number
            }
        }
    }
}

struct ForumCommand {
    enum Action { case follow, unfollow, sign }
    let action:Action
    let forum:Bar
    let owner:String
    let session:UUID
    func matches(_ current:Bar?,owner:String,session:UUID) -> Bool {
        guard !owner.isEmpty,owner == self.owner,session == self.session,
              let current,current.id.number > 0,current.id == forum.id,
              current.name == forum.name,current.liked == forum.liked else { return false }
        switch action {
        case .sign: return current.liked && !current.signed && !forum.signed
        case .follow: return !current.liked
        case .unfollow: return current.liked
        }
    }
}

struct ForumSignReceipt {
    let bar:Bar
    let message:String
    init(_ reply:Node,for current:Bar,viewer:String?) throws {
        let user = reply["user_info"]
        guard let viewer,!viewer.isEmpty,user["is_sign_in"].yes,
              !user["user_id"].present || user["user_id"].value == viewer else {
            throw Failure("未确认当前账号已签到，请刷新核对，避免重复提交。")
        }
        var updated = current
        updated.signed = true
        let points = max(0,user["sign_bonus_point"].int)
        updated.score += min(points,Int.max-updated.score)
        if let n = Int(user["cont_sign_num"].value),n >= 0 { updated.streak = n }
        if let n = Int(user["user_sign_rank"].value),n >= 0 { updated.rank = n }
        if let n = Int(user["levelup_score"].value),n >= 0 { updated.threshold = n }
        updated.levelName = user["level_name"].value.or(updated.levelName)
        // Match ForumViewModel's threshold rule and keep the existing level for incomplete rows.
        if updated.threshold > 0,let match = user["all_level_info"].list.last(where:{ row in
            guard let score = Int(row["score"].value) else { return false }
            return score >= 0 && score < updated.threshold && row["id"].int > 0
        }) { updated.level = match["id"].int }
        bar = updated
        message = points > 0 ? "已签到 · 经验 +\(points)" : "已签到"
    }
}

enum SignPlan {
    static func eligible(_ bars:[Bar],limits:Node) -> [String] {
        if limits["can_use"].present && !limits["can_use"].yes { return [] }
        guard let level = Int(limits["level"].value),level >= 0,limits["msign_step_num"].int > 0 else { return [] }
        return bars.filter { !$0.signed && $0.id.number > 0 && $0.level >= level }
            .unique().prefix(limits["msign_step_num"].int).map(\.id)
    }
    static func confirmed(_ result:Node,requested:[String]) throws -> Set<String> {
        guard !result["is_timeout"].yes,!result["info"].list.isEmpty else {
            throw Failure(result.text("timeout_notice","sign_notice").or("批量签到结果不确定，请刷新后核对"))
        }
        let expected = Set(requested)
        var reported = Set<String>(), signed = Set<String>()
        for row in result["info"].list {
            let id = row["forum_id"].value
            guard expected.contains(id) else { continue }
            let code = row["error"].text("err_no","errno")
            guard reported.insert(id).inserted,["0","1","true","false"].contains(row["signed"].value),
                  !row["signed"].yes || code.isEmpty || code == "0" else {
                throw Failure("批量签到状态不明确，请刷新确认")
            }
            if row["signed"].yes { signed.insert(id) }
        }
        guard reported == expected else { throw Failure("部分贴吧未返回结果，请刷新确认") }
        return signed
    }
}

// OKSignBlacklist stores the exact forum name, ignoring outer whitespace and case.
// A trailing 吧 can be part of the name. Keep the original spelling for display.
struct SignNames:Codable {
    private var entries = [String:String]()
    var list:[String] { entries.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    func contains(_ name:String) -> Bool { entries[name.clean.lowercased()] != nil }
    mutating func add(_ name:String) -> Bool {
        let value = name.clean
        guard !value.isEmpty,!contains(value) else { return false }
        entries[value.lowercased()] = value
        return true
    }
    mutating func remove(_ name:String) { entries[name.clean.lowercased()] = nil }
}

struct SignExclusions {
    var ids = Set<String>()
    var names = SignNames()
    func contains(_ bar:Bar) -> Bool { ids.contains(bar.id) || names.contains(bar.name) }
}

struct SignOptions {
    let owner:String
    var excluded = SignExclusions()
    var batch = true, bonus = true, stopOnError = true
    var delay:Double = 2
}

struct SignReport {
    var entries = [String:String]()
    var failures = 0
    var successes:Int { entries.count - failures }
    func summary(total:Int) -> String {
        "成功 \(successes)，失败 \(failures)，未处理 \(max(0,total-entries.count))"
    }
}

struct HotTopic: Hashable, Identifiable {
    let id, name, summary, cover: String
    let count: Int
    init(_ n: Node) {
        id = n.text("topic_id","topicId","id")
        name = n.text("topic_name","topicName","name")
        summary = n.text("topic_desc","topicDesc")
        cover = n.text("topic_image","topicImage")
        count = n.text("discuss_num","discussNum","hot_num").number
    }
}

struct Ballot {
    struct Option: Identifiable { let id, text, picture: String; let votes: Int }
    let title: String, options: [Option], multi: Bool, voted: Bool, total: Int, deadline: Int, limit: Int
    let tips: String, status: Int, selected: Set<String>, participants:Int
    func accepting(at now: Date) -> Bool {
        status == 0 && !voted && (deadline <= 0 || deadline.date > now)
    }
    init?(_ n: Node) {
        guard !n["options"].list.isEmpty else { return nil }
        title = n.text("title").or("投票")
        options = n["options"].list.enumerated().map { i, a in
            Option(id:a["id"].value.or(String(i)), text:a["text"].value, picture:a["image"].value, votes:a["num"].int)
        }
        multi = n["is_multi"].yes
        selected = Set(n["polled_value"].value.split(separator:",").map { String($0).clean }.filter { !$0.isEmpty })
        tips = n["tips"].value.plain
        status = n["status"].int
        voted = n["is_polled"].yes
        total = n.text("total_poll","total_num").number
        participants = n.text("total_num","total_poll").number
        deadline = n["end_time"].int
        limit = n["options_count"].int
    }
}

struct Emote: Decodable,Identifiable {
    let id, name:String
    let data:Data?
    static let catalog:[Emote] = {
        guard let url = Bundle.main.url(forResource:"Emotes",withExtension:"json"),
              let data = try? Data(contentsOf:url) else { return [] }
        return (try? JSONDecoder().decode([Emote].self,from:data)) ?? []
    }()
    static let byID = Dictionary(catalog.map { ($0.id,$0) },uniquingKeysWith:{ old,_ in old })
    static func key(_ raw:String) -> String {
        if raw == "image_emoticon" { return "image_emoticon1" }
        guard raw.hasPrefix("image_emoticon"), let n = Int(raw.dropFirst("image_emoticon".count)),
              (1...9999).contains(n) else { return "" }
        return "image_emoticon\(n)"
    }
    var sources:[URL] {
        let key = Self.key(id)
        guard !key.isEmpty else { return [] }
        return ["tb2.bdstatic.com","tb1.bdstatic.com"].compactMap {
            URL(string:"https://\($0)/tb/editor/images/client/\(key).png")
        }
    }
    static func validLabel(_ value:String) -> Bool {
        !value.isEmpty && value.count <= 20 && !value.contains(where:{ "(),".contains($0) || $0.isNewline })
    }
    var code:String { "#(\(name))" }
}

struct Segment: Hashable {
    var text = "", image = "", link = "", voice = "", uid = "", emote = "", label = ""
    var preview = ""
    var voiceSeconds = 0, voiceAlternative = ""
    var video = "", videoCover = "", videoPage = ""
    init(_ n: Node) {
        let kind = n["type"].int
        text = n.text("text","content").or(n.value)
        if kind == 3 || kind == 20 || !n["originSrc"].value.isEmpty {
            image = n.text("originSrc","bigCdnSrc","bigSrc","cdnSrc","src","originPic","bigPic").or(n["memeInfo"].text("picUrl","pic_url","url","thumbnail"))
            preview = n.text("cdnSrc","bigCdnSrc","bigSrc","src","bigPic").or(n["memeInfo"].text("thumbnail"))
            if !image.isEmpty { text = "" }
        } else if kind == 2 {
            emote = Emote.key(text)
            label = n.text("c").or(Emote.byID[emote]?.name ?? "")
            if !label.isEmpty { text = "#(\(label))" }
        } else if kind == 10 || n["voiceMD5"].present {
            let md5 = n.text("voiceMD5","voice_md5")
            // Extensions.kt passes duringTime and VoicePlayerView.kt converts the milliseconds to seconds.
            let milliseconds = n.text("duringTime","during_time").number
            voiceSeconds = milliseconds > 0 ? max(1,Int((Double(milliseconds)/1000).rounded())) : 0
            if !md5.isEmpty {
                let query = "voice_md5=\(md5.encoded)&play_from=pb_voice_play"
                voice = "https://c.tieba.baidu.com/c/p/voice?" + query
                voiceAlternative = "https://tiebac.baidu.com/c/p/voice?" + query
            }
        } else if kind == 5 {
            // PbContentRender.kt reads link as the direct video, src as the cover and text as the web page.
            video = n.text("link").secureURL?.absoluteString ?? ""
            videoCover = n.text("src").secureURL?.absoluteString ?? ""
            videoPage = n.text("text").secureURL?.absoluteString ?? ""
            if !videoPage.isEmpty && text == videoPage { text = "" }
        } else if kind == 4 { uid = n.text("uid") }
        if kind != 5,n["link"].value.secureURL != nil { link = n["link"].value }
    }
}

struct DislikeReason:Identifiable,Hashable {
    let id:Int, name:String, extra:String
    init?(_ row:Node) {
        id = row["dislikeId"].int
        name = row["dislikeReason"].value.clean
        extra = row["extra"].value
        guard id > 0, !name.isEmpty else { return nil }
    }
}

struct InboxCounts:Codable,Equatable {
    var replies = 0, mentions = 0, likes = 0
    var total:Int { replies + mentions + likes }
    static func read(_ response:Node) -> Self? {
        let m = response["message"].present ? response["message"] : response
        let fields = ["replyme","atme","agreeme"]
        guard fields.contains(where:{ m[$0].present }) else { return nil }
        for key in fields where m[key].present {
            guard let count = Int32(m[key].value),count >= 0 else { return nil }
        }
        return InboxCounts(replies:m["replyme"].int,mentions:m["atme"].int,likes:m["agreeme"].int)
    }
    var values:[Int] { [replies,mentions,likes] }
    func increases(since old:Self) -> [Int] {
        let before = old.values,after = values
        return after.indices.filter { after[$0] > before[$0] }
    }
    static func destination(kind:Int,token:String,active:String?) -> EntryPoint? {
        guard (0...2).contains(kind),!token.isEmpty,token == active else { return nil }
        return .messages(kind)
    }
}

struct SavedLocation:Hashable {
    let mark:String, latest:String
    let floor:Int, deleted:Bool, updated:Bool
    init(_ row:Node) {
        mark = row["mark_pid"].int > 0 ? row["mark_pid"].value : ""
        latest = row["max_pid"].int > 0 ? row["max_pid"].value : ""
        floor = max(0,row["post_no"].int)
        deleted = row["is_deleted"].yes
        updated = !deleted && row["count"].int > 0 && floor > 0
    }
    var canJump:Bool { updated && !latest.isEmpty && latest != mark }
}

/// The Android personalized feed checks FollowedForumsCache by forum ID, never display name.
struct RecommendationScope:Hashable {
    let owner:String
    let revision:Int
    init?(owner:String?,enabled:Bool,revision:Int) {
        guard enabled,let owner,owner.number > 0 else { return nil }
        self.owner = owner; self.revision = revision
    }
    func permits(_ story:Story,followed:Set<String>) -> Bool {
        story.fid.number > 0 && followed.contains(story.fid)
    }
}

/// Keep updates for the current account in memory. Reads started before a
/// confirmation or timeout must not overwrite that newer result.
struct ThreadLikes {
    struct Value:Equatable {
        var liked:Bool
        var count:Int
        var pending = false
        var needsRefresh = false
        var enabled:Bool { !pending && !needsRefresh }
    }
    private struct Entry {
        let pid:String
        var version:Int
        var value:Value
    }
    private var entries = [String:Entry]()
    private(set) var version = 0
    func value(_ story:Story) -> Value {
        if let item = entries[story.tid],item.pid == story.pid && story.isThreadTarget { return item.value }
        return Value(liked:story.liked,count:max(0,story.likes))
    }
    mutating func begin(_ story:Story) -> Bool? {
        guard story.isThreadTarget,entries[story.tid]?.value.pending != true else { return nil }
        var state = value(story)
        guard state.enabled else { return nil }
        state.pending = true
        version += 1
        entries[story.tid] = Entry(pid:story.pid,version:version,value:state)
        return state.liked
    }
    mutating func finish(_ story:Story,confirmed:Bool) {
        guard var item = entries[story.tid],item.pid == story.pid,item.value.pending else { return }
        item.value.pending = false
        item.value.needsRefresh = !confirmed
        if confirmed {
            item.value.liked.toggle()
            let count = item.value.count
            item.value.count = item.value.liked ? (count == Int.max ? count : count + 1) : max(0,count - 1)
        }
        version += 1
        item.version = version
        entries[story.tid] = item
    }
    mutating func received(_ stories:[Story],startedAt:Int) {
        guard !entries.isEmpty else { return }
        for row in stories where row.isThreadTarget {
            guard var item = entries[row.tid],item.pid == row.pid,
                  !item.value.pending,item.version <= startedAt else { continue }
            item.value = Value(liked:row.liked,count:max(0,row.likes))
            version += 1
            item.version = version
            entries[row.tid] = item
        }
    }
}

struct Story: Identifiable {
    var saved:SavedLocation?
    var reasons:[DislikeReason] = []
    var tid = "", pid = "", fid = "", bar = "", title = "", detail = "", video = "", cover = ""
    var author = Member(), pictures: [String] = []
    var previews = [String:String]()
    var replies = 0, likes = 0, views = 0, time = 0
    var pinned = false, good = false, liked = false, collected = false, isReply = false
    var ballot: Ballot?
    var mark = ""
    var eventID = "", parentID = "", subID = "", eventLabel = ""
    var firstPostID = ""
    var isThreadTarget:Bool {
        tid.number > 0 && pid.number > 0 && pid == firstPostID && !isReply && saved == nil && eventID.isEmpty && subID.isEmpty
    }
    var id: String { eventID.or(tid + (isReply ? ":\(pid)" : "")) }
    var link: String { "https://tieba.baidu.com/p/\(tid)" + (isReply && !pid.isEmpty ? "?pid=\(pid)#\(pid)" : "") }

    /// ThreadPage.kt and SubPostsPage.kt display agree.diffAgreeNum. An explicit zero stays a value, not a missing field.
    static func agreeCount(_ n:Node) -> Int {
        let agree = n["agree"].present ? n["agree"] : n
        for key in ["diffAgreeNum","diff_agree_num"] where agree[key].present {
            return max(0,agree[key].int)
        }
        for key in ["agreeNum","agree_num"] where agree[key].present {
            return max(0,agree[key].int)
        }
        return max(0,n.text("agreeNum","agree_num","like_num").number)
    }

    init(_ item: Node = Node(), users: [String:Member] = [:], forum: String = "", reply: Bool = false) {
        let n = item["thread_info"].present ? item["thread_info"] : item
        let main = n["main_post"]
        tid = n.text("thread_id","threadId","tid","id").or(main["tid"].value)
        pid = n.text("cid","post_id","pid","postId","mark_pid","firstPostId","first_post_id","min_pid")
        if pid == "0" { pid = n.text("post_id","pid","postId","firstPostId","first_post_id") }
        firstPostID = n.text("firstPostId","first_post_id")
        if !reply && firstPostID.number > 0 { pid = firstPostID }
        if reply && n["cid"].int > 0 && !n["threadId"].present {
            let parent = n.text("post_id","pid","postId")
            if parent.number > 0 && parent != pid { parentID = parent; subID = pid }
        }
        fid = n.text("forumId","forum_id","fid")
        if fid.number <= 0 { fid = n["forumInfo"].text("id","forumId").or(n["forum_info"].text("id","forum_id")) }
        bar = n.text("forumName","forum_name","fname").or(n["forumInfo"].text("name","forum_name")).or(n["forum_info"].text("forum_name","name")).or(forum)
        title = n.text("title").or(main["title"].value).plain.clean
        let content = n["content"].list.flatMap { $0["post_content"].list.isEmpty ? [$0] : $0["post_content"].list }
        let parts = n.rows("richAbstract","rich_abstract","_abstract","abstract","firstPostContent","first_post_content")
        let segments = (content.isEmpty ? parts : content).map(Segment.init)
        detail = n.text("content","abstract","content_thread").or(segments.map(\.text).joined()).or(main["content"].value).plain.clean
        if title == detail { detail = "" }
        if title.isEmpty { title = String(detail.prefix(80)); detail = String(detail.dropFirst(80)) }
        if title.isEmpty { title = "查看帖子" }
        let who = n["author"].present ? n["author"] : (n["user"].present ? n["user"] : n["replyer"])
        let embedded = Member(who)
        let key = n.text("authorId","author_id","user_id","lz_uid").or(embedded.id)
        // The top-level id belongs to the thread, never to its author.
        if let resolved = users[key], !key.isEmpty {
            author = resolved
        } else {
            author = who.present ? embedded : Member(n)
            author.id = key.number > 0 ? key : embedded.id
        }
        for media in n["media"].list {
            if let link = media.text("originPic","bigPic","big_pic","srcPic","src","small_pic","small_Pic").secureURL?.absoluteString {
                pictures.append(link)
                previews[link] = media.text("srcPic","small_pic","small_Pic","bigPic","big_pic").secureURL?.absoluteString
            }
        }
        if pictures.isEmpty {
            for part in segments {
                if let link = part.image.secureURL?.absoluteString {
                    pictures.append(link)
                    previews[link] = part.preview.secureURL?.absoluteString
                }
            }
        }
        let movie = n["videoInfo"].present ? n["videoInfo"] : n["video_info"]
        video = movie.text("videoUrl","video_url")
        cover = movie.text("thumbnailUrl","thumbnail_url").or(n.text("tShareImg"))
        replies = n.text("replyNum","reply_num","post_num","count").number
        likes = Self.agreeCount(n)
        views = n.text("viewNum","view_num").number
        time = n.text("createTime","create_time","time","last_time","modified_time","lastTimeInt").number
        pinned = n["isTop"].yes || n["is_top"].yes
        good = n["isGood"].yes || n["is_good"].yes
        liked = n["agree"]["hasAgree"].present ? n["agree"]["hasAgree"].yes : n["user_agree"].yes
        // ThreadPage.kt checks collectStatus != 0; the protocol field is int32, not a boolean string.
        collected = n["collectStatus"].number != 0 || n["collectStatus"].yes
        mark = n.text("collectMarkPid","mark_pid")
        isReply = reply
        ballot = Ballot(n["poll_info"])
    }
    static func bookmark(_ row:Node) -> Story {
        let location = SavedLocation(row)
        var story = Story(row)
        story.saved = location
        story.collected = true
        story.pid = location.mark
        story.mark = location.mark
        if location.deleted { story.pictures = []; story.video = ""; story.detail = "" }
        return story
    }
    static func mirrorReply(_ row:Node,author:Member) -> Story? {
        // UserReplyMapper.kt: postId is the thread's first post. cid is the reply, not a nested flag.
        guard row["threadId"].int > 0,author.id.number > 0 else { return nil }
        var reply = Story(row,reply:true)
        reply.tid = row["threadId"].value
        reply.pid = row["cid"].int > 0 ? row["cid"].value : row["postId"].value
        if reply.pid.number <= 0 { reply.pid = "" }
        reply.parentID = ""; reply.subID = ""
        reply.author = author
        reply.title = row["title"].value.plain.clean.or(reply.bar.barLabel).or("查看帖子")
        reply.detail = row["content"].value.plain.clean
        let target = row["replyTo"].value.plain.clean
        if !target.isEmpty { reply.detail = "回复 " + target + "：" + reply.detail }
        if reply.detail.isEmpty { reply.detail = "（无文字内容）" }
        return reply
    }
    static func userPosts(_ row:Node,replies:Bool) -> [Story] {
        guard !row["is_post_deleted"].yes else { return [] }
        var base = Story(row,reply:replies)
        guard replies else {
            if row["post_id"].int > 0 && base.firstPostID.number <= 0 {
                base.firstPostID = row["post_id"].value
                base.pid = base.firstPostID
            }
            return [base]
        }
        let posts = row["content"].list.compactMap { item -> Story? in
            guard item["post_id"].int > 0 else { return nil }
            var post = base
            post.pid = item["post_id"].value
            post.parentID = ""
            post.subID = item["post_type"].int == 1 ? post.pid : ""
            if item["create_time"].int > 0 { post.time = item["create_time"].int }
            let parts = item["post_content"].list.map(Segment.init)
            post.title = row["title"].value.plain.clean.or(post.bar.barLabel).or("查看帖子")
            post.detail = parts.map(\.text).joined().plain.clean
            post.pictures = parts.compactMap { $0.image.secureURL?.absoluteString }
            post.previews = [:]
            for part in parts {
                if let image = part.image.secureURL { post.previews[image.absoluteString] = part.preview.secureURL?.absoluteString }
            }
            return post
        }
        return posts.isEmpty ? [base] : posts.unique()
    }
    static func notification(_ row: Node, kind: Int) -> Story? {
        var result = Story(row,reply:true)
        let nested: Bool
        let quote: String
        if kind == 2 {
            let thread = row["thread_info"], post = row["post_info"], actor = row["agreeer"]
            guard thread["id"].int > 0, post["id"].int > 0, !actor.dict.isEmpty else { return nil }
            result.tid = thread["id"].value
            result.pid = post["id"].value
            result.author = Member(actor)
            result.title = thread["title"].value.plain.clean.or("查看帖子")
            let parts = post["content"].list.map(Segment.init)
            result.detail = parts.map(\.text).joined().plain.clean
            result.pictures = parts.compactMap { $0.image.secureURL?.absoluteString }
            result.video = ""
            result.time = row["time"].int
            nested = row["type"].int == 2
            quote = post["quote_id"].value
        } else {
            guard row["thread_id"].int > 0 else { return nil }
            result.author = Member(row["replyer"])
            nested = row["is_floor"].yes
            quote = row["quote_pid"].value
            let text = row["quote_content"].value.plain.clean
            if !text.isEmpty { result.detail += "\n引用 · " + text }
        }
        if nested && result.pid.number > 0 {
            result.subID = result.pid
            result.parentID = quote.number > 0 ? quote : ""
        }
        let fallback = [result.tid,result.pid,result.author.id,String(result.time)].joined(separator:":")
        let event = row["id"].value
        result.eventID = "message:\(kind):" + (event.isEmpty || event == "0" ? fallback : event)
        result.eventLabel = kind == 2 ? "赞了我" : (kind == 1 ? "提到了我" : "回复了我")
        return result
    }
    static func from(_ data: Node, forum: String = "", concerns:Bool = false) -> [Story] {
        let users = Member.index(data)
        var feedback:[String:[DislikeReason]] = [:]
        for item in data["thread_personalized"].list {
            feedback[item["tid"].value] = item["dislikeResource"].list.compactMap(DislikeReason.init).unique()
        }
        return data.rows("thread_list","threadInfo","post_list","general_list").compactMap { n in
            // UserLike's threadInfo contains ConcernData. HotThreadList uses the
            // same key for direct ThreadInfo records, so keep the two layouts distinct.
            let row:Node
            if concerns {
                guard n["recommendType"].int == 1,n["threadList"]["threadId"].int > 0 else { return nil }
                row = n["threadList"]
            } else {
                row = n["thread"].present ? n["thread"] : n
            }
            guard !row["ala_info"].present, !row["ad_info"].present, !row["is_ad"].yes else { return nil }
            var s = Story(row, users:users, forum:forum)
            s.reasons = feedback[s.tid] ?? []
            return s.tid.number > 0 ? s : nil
        }
    }
}

struct Comment: Identifiable {
    let id: String, floor, time, count, likes: Int
    let author: Member, body: [Segment], children: [Comment], video: String
    let liked: Bool
    func canRemove(in story:Story,viewer:String,nested:Bool) -> Bool {
        guard viewer.number > 0, id.number > 0, nested || floor != 1 else { return false }
        return author.id == viewer || story.author.id == viewer
    }
    var text: String { body.map(\.text).joined() }
    init(_ n: Node, _ users: [String:Member] = [:]) {
        id = n.text("id","post_id","pid")
        floor = n["floor"].int
        time = n["time"].int
        count = n["sub_post_number"].int
        var person = users[n["author_id"].value] ?? Member(n["author"])
        if person.id.isEmpty { person.id = n["author_id"].value }
        author = person
        body = n["content"].list.map(Segment.init)
        likes = Story.agreeCount(n)
        liked = n["agree"]["hasAgree"].yes
        children = n["sub_post_list"]["sub_post_list"].list.map { Comment($0, users) }
        video = n["video_info"].text("videoUrl","video_url")
    }
}

extension Array where Element: Identifiable {
    func unique() -> [Element] {
        var seen = Set<Element.ID>()
        return filter { seen.insert($0.id).inserted }
    }
}

enum FilterDisplay:Equatable {
    case visible, placeholder, hidden
}

struct FilterRules: Codable, Equatable {
    var keywords = [String]()
    var patterns:[String]?
    var usernames:[String]?
    private static let compiled = NSCache<NSString,NSRegularExpression>()
    static func expression(_ pattern:String) -> NSRegularExpression? {
        guard !pattern.clean.isEmpty else { return nil }
        if let cached = compiled.object(forKey:pattern as NSString) { return cached }
        guard let regex = try? NSRegularExpression(pattern:pattern) else { return nil }
        compiled.countLimit = 128
        compiled.setObject(regex,forKey:pattern as NSString)
        return regex
    }
    var members = [String:String]()
    var bars = [String]()
    var hidePinned = false
    var hideRead = false
    var hideBlockedContent:Bool?
    var enabled = true
    func blocks(_ text: String, _ author: Member, forum: String = "") -> Bool {
        guard enabled else { return false }
        if hidesAuthor(author) || (!forum.isEmpty && bars.contains(forum)) { return true }
        return matches(text)
    }
    func hidesAuthor(_ author:Member) -> Bool {
        guard enabled else { return false }
        if !author.id.isEmpty && members[author.id] != nil { return true }
        let name = author.username.or(author.name)
        return !name.isEmpty && (usernames ?? []).contains(name)
    }
    func matches(_ text:String) -> Bool {
        guard enabled && !text.isEmpty else { return false }
        if keywords.contains(where:{ !$0.clean.isEmpty && text.localizedCaseInsensitiveContains($0.clean) }) { return true }
        let range = NSRange(text.startIndex...,in:text)
        return (patterns ?? []).contains { Self.expression($0)?.firstMatch(in:text,range:range) != nil }
    }
    func hides(_ s: Story) -> Bool {
        (enabled && hidePinned && s.pinned) || blocks(s.title + "\n" + s.detail, s.author, forum:s.bar)
    }
    func display(_ story:Story) -> FilterDisplay {
        guard enabled else { return .visible }
        if hidePinned && story.pinned { return .hidden }
        guard hides(story) else { return .visible }
        return hideBlockedContent == true ? .hidden : .placeholder
    }
    func display(_ post:Comment,nested:Bool = false,immersive:Bool = false,revealed:Bool = false) -> FilterDisplay {
        guard enabled else { return .visible }
        let byAuthor = hidesAuthor(post.author)
        guard byAuthor || ((nested || post.floor > 1) && matches(post.text)) else { return .visible }
        if immersive || hideBlockedContent == true { return .hidden }
        return !byAuthor && revealed ? .visible : .placeholder
    }
}

struct Visit: Identifiable, Codable, Equatable {
    var tid, title, bar, pid: String
    var at = Date()
    var authorOnly:Bool?
    var floor:Int?
    var id: String { tid }
}
struct HistoryGroup: Identifiable {
    let title:String
    let visits:[Visit]
    var id:String { title }
}
extension Array where Element == Visit {
    /// HistoryListViewModel.kt groups entries into 今天 and 更早; the DAO still pages 100 rows at a time.
    func historyGroups(now:Date = Date(),calendar:Calendar = .current) -> [HistoryGroup] {
        var today = [Visit](), earlier = [Visit]()
        for visit in self {
            if calendar.isDate(visit.at,inSameDayAs:now) { today.append(visit) } else { earlier.append(visit) }
        }
        return [HistoryGroup(title:"今天",visits:today),HistoryGroup(title:"更早",visits:earlier)].filter { !$0.visits.isEmpty }
    }
}
struct AvatarCrop {
    let source:CGSize
    var scale:CGFloat = 1
    var shift:CGSize = .zero
    var square:CGRect {
        let side = max(1,floor(min(source.width,source.height)/max(1,scale)))
        let maxX = max(0,source.width-side), maxY = max(0,source.height-side)
        let x = min(maxX,max(0,(maxX/2-shift.width*side).rounded()))
        let y = min(maxY,max(0,(maxY/2-shift.height*side).rounded()))
        return CGRect(x:x,y:y,width:side,height:side)
    }
}

struct Draft: Identifiable, Codable, Equatable {
    var uid = "", fid = "", bar = "", tid = "", pid = "", sub = "", authorID = "", target = ""
    var portrait:String?
    var title = "", text = "", hidden = true
    var id: String { [uid,bar,tid,pid,sub].joined(separator:"/") }
    var label: String { tid.isEmpty ? "发布主题" : (target.isEmpty ? "回复帖子" : "回复 \(target)") }
    var acceptsImages:Bool { pid.isEmpty && sub.isEmpty }
    /// ReplyPage.kt only accepts titles with at most 31 UTF-16 code units. The limit never applies to replies.
    static let titleLimit = 31
    var titleUnits:Int { title.utf16.count }
    var titleTooLong:Bool { tid.isEmpty && titleUnits > Draft.titleLimit }
    func validateTitle() throws {
        guard tid.isEmpty else { return }
        guard titleUnits <= Draft.titleLimit else {
            throw Failure("标题最多 \(Draft.titleLimit) 个字符，当前 \(titleUnits) 个。请缩短后再发布。")
        }
    }
    func content(pictures:[String],tail:String) throws -> String {
        guard pictures.count <= 9,acceptsImages || pictures.isEmpty else { throw Failure("楼中楼仅支持文字和默认表情，其他帖子最多 9 张图。") }
        guard !text.clean.isEmpty || !pictures.isEmpty else { throw Failure("请先输入内容") }
        var body = text
        if !sub.isEmpty,let portrait,!portrait.clean.isEmpty,!target.clean.isEmpty,
           [portrait,target].allSatisfy({ !$0.contains(where:{ ",()\r\n#".contains($0) }) }) {
            body = "回复 #(reply, \(portrait), \(target)) :" + body
        }
        let parts = [body.clean.isEmpty ? "" : body] + pictures + [tail.clean]
        return parts.filter { !$0.isEmpty }.joined(separator:"\n")
    }
    func destination(afterPublishing newID:String) -> EntryPoint? {
        guard newID.number > 0 else { return nil }
        if tid.isEmpty { return .thread(newID,"","") }
        guard tid.number > 0 else { return nil }
        if pid.isEmpty { return .thread(tid,newID,"") }
        guard pid.number > 0 else { return nil }
        return .thread(tid,pid,newID)
    }
}

struct PublishReceipt {
    let id:String
    var experience = 0
}

enum PhotoColumns {
    /// PbContentRender.kt lays consecutive pictures out in 1, 2 and 3 columns for compact, medium and expanded widths.
    static func count(width:CGFloat) -> Int {
        if width < 568 { return 1 }
        if width < 808 { return 2 }
        return 3
    }
}

enum ThreadPictures {
    /// ThreadPage.kt collects pictures from the current floor only, prefers the original and removes duplicates.
    static func floor(_ parts:[Segment],preferOriginal:Bool) -> [URL] {
        var seen = Set<String>(), pictures = [URL]()
        for part in parts {
            let raw = preferOriginal ? part.image : part.preview.or(part.image)
            guard let url = raw.secureURL else { continue }
            guard seen.insert(url.absoluteString).inserted else { continue }
            pictures.append(url)
        }
        return pictures
    }
}

enum BookmarkMark {
    /// ThreadPage.kt only offers the prompt when the thread is collected, the floor is valid and the mark differs.
    static func candidate(collected:Bool,canWrite:Bool,visible:String,mark:String,firstPost:String,floor:Int?) -> String? {
        guard collected,canWrite else { return nil }
        guard visible.number > 0,visible != firstPost,visible != mark else { return nil }
        guard let floor,floor > 0 else { return nil }
        return visible
    }
}
