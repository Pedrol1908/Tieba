import Foundation
import CryptoKit

struct AppRelease:Equatable {
    let version:String, build:Int, page:URL
    private static let root = "https://github.com/Pedrol1908/Tieba/releases"
    static var currentBuild:Int { (Bundle.main.infoDictionary?["CFBundleVersion"] as? String)?.number ?? 0 }
    private static func parse(_ tag:String) -> AppRelease? {
        let fields = tag.split(separator:"-",omittingEmptySubsequences:false)
        guard fields.count == 3, fields[0] == "ios", fields[1].hasPrefix("v"),
              let build = Int(fields[2]),build > 0,String(build) == String(fields[2]) else { return nil }
        let version = String(fields[1].dropFirst())
        let digits = version.split(separator:".",omittingEmptySubsequences:false)
        guard digits.count == 3,digits.allSatisfy({ Int($0) != nil && $0.allSatisfy(\.isNumber) }),
              let page = URL(string:root+"/tag/"+tag) else { return nil }
        return AppRelease(version:version,build:build,page:page)
    }
    static func newest(in data:Node) throws -> AppRelease {
        let releases:[AppRelease] = data.list.compactMap { row in
            guard !row["draft"].yes,row["assets"].list.contains(where:{
                $0["name"].value == "Tieba-unsigned.ipa" && $0["state"].value == "uploaded"
            }) else { return nil }
            return parse(row["tag_name"].value)
        }
        guard let latest = releases.max(by:{ $0.build < $1.build }) else { throw Failure("没有找到包含 IPA 的 iOS 发行版") }
        return latest
    }
    private final class Entries:NSObject,XMLParserDelegate {
        var path = [String]()
        var links = [String]()
        func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,
                    qualifiedName:String?,attributes attrs:[String:String] = [:]) {
            guard path.count < 32 else { parser.abortParsing(); return }
            path.append(name)
            if path == ["feed","entry","link"],attrs["rel"] == "alternate",let url = attrs["href"] {
                links.append(url)
            }
        }
        func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?) {
            if !path.isEmpty { path.removeLast() }
        }
    }
    static func candidate(in feed:Data) throws -> AppRelease {
        let error = Failure("未能读取 GitHub 公开发布订阅。")
        guard feed.count <= 512*1024,!feed.contains(0),let text = String(data:feed,encoding:.utf8),
              !text.contains("<!DOCTYPE"),!text.contains("<!ENTITY") else { throw error }
        let parser = XMLParser(data:feed), entries = Entries()
        parser.shouldResolveExternalEntities = false
        parser.delegate = entries
        guard parser.parse(),entries.path.isEmpty else { throw error }
        let prefix = root+"/tag/"
        let versions = entries.links.compactMap { link -> AppRelease? in
            guard link.hasPrefix(prefix),let release = parse(String(link.dropFirst(prefix.count))),
                  link == release.page.absoluteString else { return nil }
            return release
        }
        guard let latest = versions.max(by:{ $0.build < $1.build }) else { throw error }
        return latest
    }
    static func confirmsAsset(_ response:HTTPURLResponse) -> Bool {
        if response.statusCode == 200 {
            return response.expectedContentLength > 0 && response.mimeType == "application/octet-stream"
        }
        guard [302,307].contains(response.statusCode),let target = response.value(forHTTPHeaderField:"Location"),
              let url = URL(string:target),url.scheme == "https",url.user == nil,url.password == nil,url.port == nil
        else { return false }
        return url.host == "release-assets.githubusercontent.com" && url.path.hasPrefix("/github-production-release-asset/")
    }
    private static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 15
        return URLSession(configuration:config,delegate:NoRedirects(),delegateQueue:nil)
    }
    private static func read(_ request:URLRequest,using session:URLSession) async throws -> (Data,URLResponse) {
        try Task.checkCancellation()
        #if OFFLINE_TRANSPORT
        return try await FixtureServer.shared.receive(request)
        #else
        return try await session.data(for:request)
        #endif
    }
    static func fromFeed() async throws -> AppRelease {
        let session = Self.session()
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url:URL(string:root+".atom")!)
        request.setValue("TiebaLite-iOS",forHTTPHeaderField:"User-Agent")
        let (data,response) = try await read(request,using:session)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("GitHub 公开发布订阅暂不可用。") }
        let release = try candidate(in:data)
        try Task.checkCancellation()
        // Only verify the fixed public asset name. Never follow, save or log the signed redirect.
        let tag = release.page.lastPathComponent
        var head = URLRequest(url:URL(string:root+"/download/"+tag+"/Tieba-unsigned.ipa")!)
        head.httpMethod = "HEAD"
        head.setValue("TiebaLite-iOS",forHTTPHeaderField:"User-Agent")
        let (_,asset) = try await read(head,using:session)
        guard let meta = asset as? HTTPURLResponse,confirmsAsset(meta) else { throw Failure("未能确认 iOS 发行版的 IPA 文件。") }
        return release
    }
    static func check(reportStatus:((Int)->Void)? = nil) async throws -> AppRelease {
        let session = Self.session()
        defer { session.finishTasksAndInvalidate() }
        let url = URL(string:"https://api.github.com/repos/Pedrol1908/Tieba/releases?per_page=20")!
        var request = URLRequest(url:url)
        request.setValue("TiebaLite-iOS",forHTTPHeaderField:"User-Agent")
        request.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
        let (data,response) = try await read(request,using:session)
        guard let http = response as? HTTPURLResponse else { throw Failure("未收到 GitHub 的版本信息。") }
        reportStatus?(http.statusCode)
        guard http.statusCode == 200 else {
            if [403,429,500,502,503,504].contains(http.statusCode) {
                try Task.checkCancellation()
                if let latest = try? await fromFeed() { return latest }
                try Task.checkCancellation()
            }
            throw Failure("GitHub 版本检查失败（HTTP \(http.statusCode)）。请稍后重试或打开「版本与更新」。")
        }
        guard data.count < 4 * 1024 * 1024 else { throw Failure("版本信息过大，请打开「版本与更新」。") }
        return try newest(in:Node(json:data))
    }
}

enum PictureWatermark:String,Codable,CaseIterable {
    case off = "0", user = "1", forum = "2"
    var label:String {
        switch self { case .off:"不添加"; case .user:"用户名"; case .forum:"吧名" }
    }
}

struct PictureUpload {
    static let chunkSize = 512_000
    static func limit(original:Bool) -> Int { (original ? 10 : 5) * 1024 * 1024 }
    let width:Int, height:Int, bar:String, original:Bool, watermark:PictureWatermark
    func chunks(count:Int) throws -> [Range<Int>] {
        guard width > 0, height > 0, count > 0, count <= Self.limit(original:original) else {
            throw Failure("图片尺寸无效或超过\(original ? 10 : 5) MB 限制")
        }
        return stride(from:0,to:count,by:Self.chunkSize).map { $0..<min(count,$0+Self.chunkSize) }
    }
    func fields(range:Range<Int>,total:Int,resource:String) -> [String:String] {
        var values = ["alt":"json","chunkNo":String(range.lowerBound/Self.chunkSize+1),
                      "groupId":"1","height":String(height),"isFinish":range.upperBound == total ? "1":"0",
                      "is_bjh":"0","pic_water_type":watermark.rawValue,"resourceId":resource,
                      "saveOrigin":original ? "1":"0","size":String(total),"width":String(width)]
        if !bar.isEmpty { values["forum_name"] = bar; values["small_flow_fname"] = bar }
        return values
    }
}

struct ClientConfiguration:Codable,Equatable {
    let id:String, sample:String
    let updated:Date
    init(_ root:Node,at date:Date = Date()) throws {
        let client = root["client"]["client_id"].value
        let sample = root["wl_config"]["sample_id"].value
        let legal = CharacterSet(charactersIn:"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_-.:,|")
        guard !client.isEmpty,client.utf8.count <= 192,sample.utf8.count <= 2048,
              client.rangeOfCharacter(from:legal.inverted) == nil,
              sample.rangeOfCharacter(from:legal.inverted) == nil else { throw Failure("服务没有返回可用的客户端配置") }
        id = client; self.sample = sample; updated = date
    }
}

struct Account: Codable, Identifiable, Equatable {
    var id = "", name = "", portrait = "", bduss = "", stoken = "", tbs = ""
    var verifiedAt:Date?
    var cookie: String { "BDUSS=\(bduss); STOKEN=\(stoken)" }
    mutating func mergeProfile(_ response:Node) {
        let profile = response["user"]
        guard id.number > 0, profile["id"].value == id else { return }
        name = profile.text("nameShow","name_show","name").or(name)
        portrait = profile["portrait"].value.or(portrait)
    }
}

struct InteractionLimits: Equatable {
    var follow = false, interact = false, chat = false
    static let all = InteractionLimits(follow:true,interact:true,chat:true)
    var parameter:String {
        "{\"follow\":\(follow ? 1:0),\"interact\":\(interact ? 1:0),\"chat\":\(chat ? 1:0)}"
    }
    static func read(_ root:Node) throws -> Self {
        let flags = root["perm_list"]
        guard ["follow","interact","chat"].allSatisfy({ ["0","1"].contains(flags[$0].value) }) else {
            throw Failure("未收到完整的互动权限，请稍后重试。")
        }
        return Self(follow:flags["follow"].yes,interact:flags["interact"].yes,chat:flags["chat"].yes)
    }
}

enum Access {
    static let reads: Set<String> = [
        "/c/s/login", "/c/s/sync", "/c/s/msg", "/c/s/searchpost", "/c/u/feed/replyme", "/c/f/pb/picpage",
        "/c/f/ueg/checkjubao",
        "/c/u/feed/atme", "/c/f/post/threadstore", "/c/u/follow/followList",
        "/c/u/fans/page", "/c/f/forum/getforumlist", "/c/f/forum/like", "/c/f/forum/forumGuide",
        "/c/u/user/getUserBlackInfo", "/c/u/user/profile", "/mo/q/search/user", "/mo/q/search/forum",
        "/mo/q/search/thread", "/mo/q/newtopic/topicDetail", "/mo/q/newmoindex", "/dc/common/tbs"
    ]
    static let readRPCs: Set<String> = [
        "Personalized", "UserLike", "HotThreadList", "TopicList", "ForumRecommend", "ForumGuide",
        "FrsPage", "ThreadList", "Profile", "PbPage", "PbFloor", "SearchSug", "GetForumDetail",
        "GetBawuInfo", "GetLevelInfo", "GetMemberInfo", "ForumRuleDetail", "UserPost", "GetUserInfo",
        "GetUserByTiebaUid", "GetHistoryForum", "GeneralTabList", "AgreeMe"
    ]
    static func check(_ read: Bool, safe: Bool, account: Account?) throws {
        if read { return }
        guard !safe else { throw Failure("安全模式已拦截写入，请在设置中关闭后再试。") }
        guard let a = account, !a.bduss.isEmpty, !a.id.isEmpty else { throw Failure("请先登录百度账号") }
    }
}

final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct Client {
    let account: Account?
    let safe: Bool
    let useMirror: Bool
    let cuid: String
    var configuration:ClientConfiguration?
    var activeTime:Int?
    static let hosts = ["c.tieba.baidu.com", "tiebac.baidu.com"]
    static let boundary = "--------7da3d81520810*"
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.timeoutIntervalForResource = 30
        return URLSession(configuration: cfg, delegate: NoRedirects(), delegateQueue: nil)
    }()
    var now: Int { Int(Date().timeIntervalSince1970 * 1000) }
    var clientID: String { configuration?.id ?? ("wappc_" + String(cuid.prefix(16))) }
    func agent(_ version: String) -> String { "TiebaLite/1.9.1 (iPhone; iOS 27.0) tieba/" + version }

    static func query(_ params: [String:String]) -> String {
        params.keys.sorted().map { $0.encoded + "=" + (params[$0] ?? "").encoded }.joined(separator: "&")
    }
    static func signature(_ params: [String:String]) -> String {
        let text = params.keys.sorted().map { $0 + "=" + (params[$0] ?? "") }.joined() + "tiebaclient!!!"
        return Insecure.MD5.hash(data: Data(text.utf8)).map { String(format:"%02x",$0) }.joined()
    }
    static func multipart(_ payload: Data, token: String?, key: String = "data", filename: String = "file",
                          fields: [String:String] = [:]) -> Data {
        var data = Data()
        func line(_ s: String) { data.append(contentsOf: (s + "\r\n").utf8) }
        var values = fields
        if let token, !token.isEmpty { values["stoken"] = token }
        for key in values.keys.sorted() {
            line("--\(boundary)")
            line("Content-Disposition: form-data; name=\"\(key)\"")
            line("")
            line(values[key] ?? "")
        }
        line("--\(boundary)")
        line("Content-Disposition: form-data; name=\"\(key)\"; filename=\"\(filename)\"")
        if filename.hasSuffix(".jpg") { line("Content-Type: image/jpeg") }
        line("")
        data.append(payload)
        line("")
        line("--\(boundary)--")
        return data
    }

    private static func fetch(_ request: URLRequest) async throws -> Data {
        try Task.checkCancellation()
        #if OFFLINE_TRANSPORT
        // The standalone regression executable has no network fallback.
        let (data,response) = try await FixtureServer.shared.receive(request)
        #else
        let (data, response) = try await session.data(for: request)
        #endif
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw Failure("网络响应无效") }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 302 || http.statusCode == 403 { throw Failure("百度要求验证访问权限，请在官方页面完成验证。") }
            throw Failure("服务暂时不可用（HTTP \(http.statusCode)）")
        }
        guard !data.isEmpty, data.count <= 24 * 1024 * 1024 else { throw Failure("数据为空或过大") }
        return data
    }

    static func checkedJSON(_ data: Data) throws -> Node {
        guard let root = try? Node(json:data), !root.dict.isEmpty else { throw Failure("服务未返回有效数据，可能需要登录或验证。") }
        let codes = [root["error_code"],root["no"],root["errno"],root["err_code"],root["error"]["errno"]]
        if let code = codes.map(\.value).first(where:{ !$0.isEmpty && $0 != "0" }) {
            let reason = root.text("user_msg","error_msg","error","errmsg","msg").or(root["error"].text("errmsg"))
            throw Failure(reason.or("请求失败") + " (\(code))")
        }
        return root
    }
    static func checkChallenge(_ result:Node) throws {
        for info in [result,result["anti"],result["info"],result["anti_stat"]] {
            if info["need_vcode"].yes || !info["vcode_pic_url"].value.isEmpty {
                throw Failure("需要在贴吧官方页面完成验证，请先核对提交结果。")
            }
        }
    }

    private func basic(_ host: String, _ path: String, version: String, timeout: Double = 14) throws -> URLRequest {
        guard (Self.hosts + ["tieba.baidu.com"]).contains(host), path.hasPrefix("/"),
              let url = URL(string:"https://\(host)\(path)"), url.host == host else { throw Failure("无效接口") }
        var req = URLRequest(url:url, timeoutInterval:timeout)
        req.httpMethod = "POST"
        var headers = ["User-Agent":agent(version), "Charset":"UTF-8", "client_type":"2", "cuid":cuid,
                       "cuid_galaxy2":cuid, "client_logid":String(now), "Cookie":"ka=open; CUID=\(cuid)"]
        if let a = account { headers["client_user_token"] = a.id }
        req.allHTTPHeaderFields = headers
        return req
    }

    func protoBody(_ wire: Wire, _ name: String, _ fields: Object) throws -> (Schema.RPC, Data, String) {
        let read = Access.readRPCs.contains(name)
        try Access.check(read, safe:safe, account:account)
        guard let rpc = wire.schema.routes[name] else { throw Failure("未知接口") }
        let version = ["GetUserByTiebaUid","PbFloor","AgreeMe"].contains(name) ? "22.10.1.0" : (read ? "12.52.1.0" : "12.35.1.0")
        var common: Object = [
            "_client_type":2, "_client_version":version, "_client_id":clientID, "_timestamp":now,
            "from":"1020031h", "cuid":cuid, "cuid_galaxy2":cuid, "net_type":1, "pversion":"1.0.3",
            "brand":"Apple", "model":"iPhone", "scr_dip":3, "scr_w":1179, "scr_h":2556,
            "personalized_rec_switch":1, "user_agent":agent(version)
        ]
        if let configuration,!configuration.sample.isEmpty { common["sample_id"] = configuration.sample }
        if let activeTime { common["active_timestamp"] = activeTime }
        if let a = account {
            common["BDUSS"] = a.bduss
            if !a.stoken.isEmpty { common["stoken"] = a.stoken }
            if !a.tbs.isEmpty { common["tbs"] = a.tbs }
        }
        var body = fields
        if let kind = wire.schema.messages[rpc.request]?.first(where: { $0.name == "data" })?.kind,
           wire.schema.messages[kind]?.contains(where: { $0.name == "common" && $0.kind == "tieba.CommonRequest" }) == true {
            body["common"] = common
        }
        let message = try wire.encode(rpc.request, ["data":body])
        return (rpc, Self.multipart(message, token:["PbFloor","AgreeMe"].contains(name) ? nil : account?.stoken), version)
    }

    func rpc(_ name: String, _ fields: Object = [:]) async throws -> Node {
        let wire = try Wire.bundled.get()
        let (route,body,version) = try protoBody(wire,name,fields)
        let read = Access.readRPCs.contains(name)
        // Do not replay a write on timeout. Its outcome might already be committed.
        for (index,host) in Self.hosts.enumerated() {
            var req = try basic(host,route.path,version:version,timeout:read ? 9 : 25)
            req.setValue("protobuf", forHTTPHeaderField:"x_bd_data_type")
            req.setValue("multipart/form-data; boundary=\(Self.boundary)", forHTTPHeaderField:"Content-Type")
            if name == "FrsPage" { req.setValue(fields["kw"] as? String, forHTTPHeaderField:"forum_name") }
            req.httpBody = body
            let bytes: Data
            do { bytes = try await Self.fetch(req) }
            catch {
                try Task.checkCancellation()
                if read && index == 0 { continue }
                throw error
            }
            if bytes.first == 123 {
                _ = try Self.checkedJSON(bytes)
                throw Failure("贴吧返回了未预期的 JSON")
            }
            let result = try wire.decode(route.response, bytes)
            let err = result["error"]
            if name == "AddPollPost" && result["data"]["error_code"].int != 0 {
                let code = result["data"]["error_code"].value
                throw Failure(result["data"].text("error_msg").or(err.text("user_msg","error_msg")).or("投票未成功") + " (\(code))")
            }
            if err["error_code"].int != 0 {
                throw Failure(err.text("user_msg","error_msg").or("贴吧服务错误") + " (\(err["error_code"].value))")
            }
            guard result["data"].present || (!read && err.present) else { throw Failure("没有可显示的数据") }
            if !read { try Self.checkChallenge(result["data"]) }
            return result["data"]
        }
        throw Failure("无法访问贴吧")
    }

    func formFields(_ path:String,_ params:[String:String]) throws -> [String:String] {
        let read = Access.reads.contains(path)
        try Access.check(read, safe:safe, account:account)
        if path == "/c/s/sync",account != nil { throw Failure("仅允许匿名同步客户端配置") }
        let version = params["_client_version"] ?? "12.52.1.0"
        var fields = ["_client_type":"2", "_client_version":version, "_client_id":clientID, "_timestamp":String(now),
                      "cuid":cuid, "cuid_galaxy2":cuid, "from":"1020031h", "net_type":"1", "model":"iPhone"]
        if path != "/c/s/sync",let configuration,!configuration.sample.isEmpty { fields["sample_id"] = configuration.sample }
        if let activeTime { fields["active_timestamp"] = String(activeTime) }
        if let a = account {
            if path != "/c/s/login" { fields["BDUSS"] = a.bduss }
            if !a.stoken.isEmpty { fields["stoken"] = a.stoken }
            if !read && !a.tbs.isEmpty { fields["tbs"] = a.tbs }
            if path == "/c/s/login" {
                fields["bdusstoken"] = a.bduss + "|"
                fields["channel_id"] = ""; fields["channel_uid"] = ""; fields["authsid"] = "null"
            }
        }
        fields.merge(params) { _, new in new }
        fields["sign"] = Self.signature(fields)
        return fields
    }
    func form(_ path: String, _ params: [String:String] = [:]) async throws -> Node {
        let fields = try formFields(path,params)
        let read = Access.reads.contains(path)
        let version = fields["_client_version"] ?? "12.52.1.0"
        var req = try basic("c.tieba.baidu.com",path,version:version,timeout:read ? 12 : 25)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField:"Content-Type")
        req.httpBody = Data(Self.query(fields).utf8)
        let reply = try Self.checkedJSON(await Self.fetch(req))
        if !read && reply.text("error_code","no","errno").isEmpty && !reply["error"]["errno"].present {
            throw Failure("没有收到成功确认，请刷新后核对结果。")
        }
        try Self.checkChallenge(reply)
        return reply
    }

    static func reportPage(_ data:Node) throws -> URL {
        guard let url = data["data"]["url"].value.secureURL, let host = url.host?.lowercased(),
              host == "baidu.com" || host.hasSuffix(".baidu.com"), url.port == nil || url.port == 443 else {
            throw Failure("没有收到有效的百度举报页面。")
        }
        return url
    }
    func reportLink(postID:String) async throws -> URL {
        guard postID.number > 0, account != nil else { throw Failure("请先登录，再打开举报页面。") }
        let data = try await form("/c/f/ueg/checkjubao",["category":"1","pid":postID])
        return try Self.reportPage(data)
    }
    func web(_ path: String, _ params: [String:String] = [:]) async throws -> Node {
        guard Access.reads.contains(path) else { throw Failure("未允许的网页接口") }
        var req = try basic("tieba.baidu.com",path + "?" + Self.query(params),version:"12.35.1.0",timeout:10)
        req.httpMethod = "GET"
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 tieba/12.35.1.0",forHTTPHeaderField:"User-Agent")
        let referer = path.hasPrefix("/mo/q/search/") ?
            "https://tieba.baidu.com/mo/q/hybrid/search?keyword=\((params["word"] ?? "").encoded)&_webview_time=\(now)" :
            "https://tieba.baidu.com/"
        req.setValue(referer,forHTTPHeaderField:"Referer")
        req.setValue("application/json, text/plain, */*",forHTTPHeaderField:"Accept")
        req.setValue(account?.cookie,forHTTPHeaderField:"Cookie")
        return try Self.checkedJSON(await Self.fetch(req))
    }

    func mirror(_ uid: String, page: Int) async throws -> [Node] {
        guard useMirror, uid.number > 0, page > 0 else { return [] }
        for host in ["zwrcjbwbskoa.sealosbja.site","cf.eztb.org"] {
            // No account, session cookies, device identifier or referrer from the original request.
            guard let url = URL(string:"https://\(host)/user/posts?method=id&id=\(uid.number)&page=\(page)") else { continue }
            var req = URLRequest(url:url, timeoutInterval:10)
            req.setValue("https://www.eztb.org/",forHTTPHeaderField:"Referer")
            req.setValue("https://www.eztb.org",forHTTPHeaderField:"Origin")
            req.setValue("application/json",forHTTPHeaderField:"Accept")
            do {
                let rows = try Node(json: await Self.fetch(req))
                if rows.raw is [Any] { return rows.list }
            } catch { try Task.checkCancellation() }
        }
        throw Failure("官方回帖为空，备用回帖源暂不可用。")
    }

    func syncedConfiguration() async throws -> ClientConfiguration {
        let guest = Client(account:nil,safe:true,useMirror:false,cuid:cuid,configuration:configuration)
        let response = try await guest.form("/c/s/sync",["_msg_status":"1","_pic_quality":"0","brand":"Apple",
            "package":Bundle.main.bundleIdentifier ?? "io.github.pedrol1908.tieba","running_abi":"64","support_abi":"64"])
        return try ClientConfiguration(response)
    }
    func initializeNickname() async throws -> Account {
        try Access.check(false,safe:safe,account:account)
        guard var current = account,current.id.number > 0 else { throw Failure("请先验证当前账号") }
        let response = try await form("/c/s/initNickname")
        let name = response["user_info"].text("name_show","user_nickname","user_name").clean
        guard !name.isEmpty else { throw Failure("未收到昵称，请在官方页面核对账号资料。") }
        current.name = name
        return current
    }
    func validated() async throws -> Account {
        var current = try await verifySession()
        if let expected = account?.id, !expected.isEmpty, current.id != expected {
            throw Failure("当前登录账号已变化，请重新登录。")
        }
        let active = Client(account:current,safe:true,useMirror:false,cuid:cuid,configuration:configuration,activeTime:activeTime)
        if let info = try? await active.rpc("GetUserInfo",["uid":current.id,"scr_w":1179]) {
            current.mergeProfile(info)
        }
        try Task.checkCancellation()
        current.verifiedAt = Date()
        return current
    }
    private func verifySession() async throws -> Account {
        guard var a = account, !a.bduss.isEmpty else { throw Failure("登录尚未完成") }
        do {
            let info = try await form("/c/s/login")
            a.id = info["user"]["id"].value
            a.name = info["user"].text("name_show","name")
            a.portrait = info["user"]["portrait"].value
            a.tbs = info["anti"]["tbs"].value
            if a.id.number > 0 && !a.tbs.isEmpty { return a }
        } catch { try Task.checkCancellation() }
        let info = try await web("/mo/q/newmoindex",["need_user":"1"])
        let user = info["data"]["user"].present ? info["data"]["user"] : info["user"]
        a.id = user.text("id","user_id")
        a.name = user.text("name_show","name","user_name")
        a.portrait = user["portrait"].value
        let check = try await web("/dc/common/tbs")
        guard check["is_login"].yes, a.id.number > 0, !check["tbs"].value.isEmpty else { throw Failure("登录状态已失效，请重新登录。") }
        a.tbs = check["tbs"].value
        return a
    }
}

extension Client {
    static func profileChange(_ initial:Member, name:String, intro:String, sex:Int) throws -> [String:String] {
        guard !name.clean.isEmpty, (0...2).contains(sex) else { throw Failure("请核对昵称和性别") }
        var value = ["nick_name":name.clean,"intro":intro,"sex":String(sex),"cam":"",
                     "need_cam_decrypt":"1","need_keep_nickname_flag":initial.name == name.clean ? "1":"0"]
        // Preserve fields supplied by the server. Do not invent a birthday or change its visibility.
        if !initial.birthday.isEmpty { value["birthday_time"] = initial.birthday }
        if !initial.birthdayVisible.isEmpty { value["birthday_show_status"] = initial.birthdayVisible }
        return value
    }
    @discardableResult func sign(_ bar:Bar, bonus:Bool,forumTBS:String = "") async throws -> ForumSignReceipt {
        guard bar.id.number > 0,!bar.name.clean.isEmpty,bar.liked,!bar.signed else { throw Failure("请刷新贴吧信息并核对签到状态。") }
        var fields = ["fid":bar.id,"kw":bar.name,"from_widget":bonus ? "1":"0"]
        if !forumTBS.isEmpty { fields["tbs"] = forumTBS }
        let reply = try await form("/c/c/forum/sign",fields)
        return try ForumSignReceipt(reply,for:bar,viewer:account?.id)
    }
    @discardableResult func likeBar(_ bar:Bar,forumTBS:String = "") async throws -> Bar {
        guard bar.id.number > 0,!bar.name.clean.isEmpty else { throw Failure("贴吧信息不完整，请刷新后再试。") }
        var fields = ["fid":bar.id,"kw":bar.name]
        if !forumTBS.isEmpty { fields["tbs"] = forumTBS }
        let reply = try await form(bar.liked ? "/c/c/forum/unfavolike":"/c/c/forum/like",fields)
        return bar.afterFollow(reply)
    }
    func follow(_ user:Member) async throws {
        guard user.id.number > 0,user.id != account?.id,!user.portrait.clean.isEmpty else { throw Failure("请核对目标用户") }
        var fields = ["portrait":user.portrait,"authsid":"null","from_type":"2","in_live":"0"]
        if user.followed { fields["timestamp"] = String(now) }
        _ = try await form(user.followed ? "/c/c/user/unfollow":"/c/c/user/follow",fields)
    }
    func limits(_ uid:String) async throws -> InteractionLimits {
        guard account != nil, uid.number > 0, uid != account?.id else { throw Failure("请确认当前账号与目标用户") }
        return try InteractionLimits.read(await form("/c/u/user/getUserBlackInfo",["black_uid":uid]))
    }
    func restrict(_ uid:String, to limits:InteractionLimits) async throws {
        guard uid.number > 0, uid != account?.id else { throw Failure("目标用户无效") }
        _ = try await form("/c/c/user/setUserBlack",["black_uid":uid,"perm_list":limits.parameter])
    }
    func vote(_ story:Story, ids:[String]) async throws {
        guard story.tid.number > 0, !ids.isEmpty,Set(ids).count == ids.count,
              ids.allSatisfy({ UInt64($0) != nil }) else { throw Failure("请选择有效的投票选项") }
        if let poll = story.ballot {
            guard poll.accepting(at:Date()), Set(ids).isSubset(of:Set(poll.options.map(\.id))),
                  poll.multi ? (poll.limit <= 0 || ids.count <= poll.limit) : ids.count == 1 else {
                throw Failure("投票已结束或选择的选项无效，请刷新后再试。")
            }
        }
        _ = try await rpc("AddPollPost",["thread_id":story.tid,"forum_id":story.fid.number,"options":ids.joined(separator:",")])
    }
    static func reaction(_ story:Story, post:String = "", nested:Bool = false, undo:Bool, dislike:Bool = false) -> [String:String] {
        ["thread_id":story.tid,"post_id":post.or(story.pid),"op_type":undo ? "1":"0",
         "obj_type":post.isEmpty ? "3" : (nested ? "2" : "1"),"agree_type":dislike ? "5":"2","forum_id":story.fid]
    }
    func agree(_ story:Story, post:String = "", nested:Bool = false, undo:Bool, dislike:Bool = false) async throws {
        let params = Self.reaction(story,post:post,nested:nested,undo:undo,dislike:dislike)
        guard story.tid.number > 0, params["post_id"]?.number ?? 0 > 0 else { throw Failure("无法获取目标楼层，请刷新帖子。") }
        _ = try await form("/c/c/agree/opAgree",params)
    }
    func bookmark(_ story:Story, mark:String = "") async throws {
        guard story.tid.number > 0,mark.isEmpty || mark.number > 0 else { throw Failure("收藏位置无效，请重新打开帖子。") }
        if story.collected && mark.isEmpty {
            let fid = story.fid.number > 0 ? story.fid : "null"
            _ = try await form("/c/c/post/rmstore",["tid":story.tid,"fid":fid,"user_id":account?.id ?? ""])
        } else {
            let json = try JSONSerialization.data(withJSONObject:[["tid":story.tid,"pid":mark.or(story.pid).or("0"),"status":1] as Object])
            _ = try await form("/c/c/post/addstore",["data":String(decoding:json,as:UTF8.self)])
        }
    }
    static func feedback(_ story:Story, selected:Set<Int>, time:Int) throws -> [String:String] {
        let chosen = story.reasons.filter { selected.contains($0.id) }
        guard !chosen.isEmpty, chosen.count == selected.count, story.tid.number > 0 else { throw Failure("请选择反馈原因") }
        let value:Object = ["tid":story.tid,"fid":story.fid,"click_time":time,
            "dislike_ids":chosen.map { String($0.id) }.joined(separator:","),
            "extra":chosen.map(\.extra).joined(separator:",")]
        let bytes = try JSONSerialization.data(withJSONObject:[value])
        return ["dislike":String(decoding:bytes,as:UTF8.self),"dislike_from":"homepage"]
    }
    func submitFeedback(_ story:Story,selected:Set<Int>,time:Int) async throws {
        _ = try await form("/c/c/excellent/submitDislike",Self.feedback(story,selected:selected,time:time))
    }
    func remove(_ story:Story, post:Comment?, nested:Bool = false) async throws {
        guard let viewer = account?.id, viewer.number > 0, story.fid.number > 0, story.tid.number > 0 else {
            throw Failure("请确认当前账号与帖子")
        }
        var fields = ["fid":story.fid,"word":story.bar,"z":story.tid,"src":"1","is_vipdel":"0"]
        let path:String
        if let post {
            path = "/c/c/bawu/delpost"
            guard post.canRemove(in:story,viewer:viewer,nested:nested) else { throw Failure("没有删除该回复的权限") }
            let own = post.author.id == viewer
            fields["pid"] = post.id
            fields["isfloor"] = nested ? "1":"0"
            fields["src"] = nested ? "3":"1"
            fields["is_vipdel"] = own ? "0":"1"
            fields["delete_my_post"] = own ? "1":"0"
        } else {
            path = "/c/c/bawu/delthread"
            guard story.author.id == viewer else { throw Failure("只能删除自己的主题") }
            fields["delete_my_thread"] = "1"
            fields["is_frs_mask"] = "0"
        }
        _ = try await form(path,fields)
    }

    private func uploadPart(_ path:String, data:Data, name:String, fields:[String:String]) async throws -> Node {
        try Access.check(false,safe:safe,account:account)
        guard let a = account else { throw Failure("请先登录") }
        var values = ["_client_version":"12.52.1.0","_client_type":"2","_client_id":clientID,"_timestamp":String(now),
                      "BDUSS":a.bduss,"stoken":a.stoken,"tbs":a.tbs,"cuid":cuid,"net_type":"1"]
        values.merge(fields){ _,new in new }
        values["sign"] = Self.signature(values)
        var request = try basic("c.tieba.baidu.com",path,version:"12.52.1.0",timeout:25)
        request.setValue("multipart/form-data; boundary=\(Self.boundary)",forHTTPHeaderField:"Content-Type")
        request.httpBody = Self.multipart(data,token:nil,key:name,fields:values)
        let result = try Self.checkedJSON(await Self.fetch(request))
        try Self.checkChallenge(result)
        guard result["error_code"].value == "0" else { throw Failure("服务器没有确认图片上传") }
        return result
    }
    func uploadAvatar(_ bytes:Data) async throws {
        _ = try await uploadPart("/c/c/img/portrait",data:bytes,name:"pic",fields:[:])
    }
    func upload(_ image:Data,width:Int,height:Int,bar:String,original:Bool,watermark:PictureWatermark,
                allowed:@MainActor () -> Bool = { true }) async throws -> String {
        try Access.check(false,safe:safe,account:account)
        let plan = PictureUpload(width:width,height:height,bar:bar,original:original,watermark:watermark)
        let chunks = try plan.chunks(count:image.count)
        let resource = Insecure.MD5.hash(data:image).map { String(format:"%02x",$0) }.joined() + String(PictureUpload.chunkSize)
        var result = Node()
        for range in chunks {
            try Task.checkCancellation()
            guard await allowed() else { throw Failure("账号或安全模式已更改，已停止上传") }
            let fields = plan.fields(range:range,total:image.count,resource:resource)
            result = try await uploadPart("/c/s/uploadPicture",data:image.subdata(in:range),name:"chunk",fields:fields)
        }
        return try Self.pictureTag(result,width:width,height:height)
    }
    static func pictureTag(_ result:Node,width:Int,height:Int) throws -> String {
        let info = result["picInfo"].dict.isEmpty ? result["pic_info"] : result["picInfo"]
        let id = result.text("picId","pic_id").or(info.text("picId","pic_id"))
        guard !id.isEmpty, id != "0", !id.contains(where: { ",()\r\n".contains($0) }) else {
            throw Failure("没有收到有效图片编号，草稿已保留")
        }
        for key in ["originPic","origin_pic","bigPic","big_pic","smallPic","small_pic"] {
            let w = info[key]["width"].int, h = info[key]["height"].int
            if w > 0 && h > 0 { return "#(pic,\(id),\(w),\(h))" }
        }
        guard width > 0 && height > 0 else { throw Failure("无法获取图片尺寸") }
        return "#(pic,\(id),\(width),\(height))"
    }
    func replyFields(_ draft:Draft, content:String) -> Object {
        var data: Object = ["content":content,"fid":draft.fid,"kw":draft.bar,"tid":draft.tid,"name_show":account?.name ?? "",
                            "anonymous":"1","entrance_type":"0","can_no_forum":"0","is_ad":"0","floor_num":"0",
                            "new_vcode":"1","vcode_tag":"12","takephoto_num":"0","is_barrage":"0","is_feedback":"0"]
        if draft.pid.isEmpty { data["post_from"] = "13"; data["barrage_time"] = "0" }
        else {
            data["quote_id"] = draft.pid; data["repostid"] = draft.pid; data["reply_uid"] = draft.authorID
            if draft.sub.isEmpty { data["post_from"] = "0" } else { data["sub_post_id"] = draft.sub }
        }
        data["is_addition"] = "0"; data["is_giftpost"] = "0"; data["is_pictxt"] = "0"
        data["is_show_bless"] = 0; data["is_twzhibo_thread"] = "0"; data["show_custom_figure"] = 0
        if draft.pid.isEmpty { data["v_fid"] = ""; data["v_fname"] = "" }
        return data
    }
    func publish(_ draft:Draft, content:String) async throws -> PublishReceipt {
        guard draft.uid == account?.id,draft.fid.number > 0,!draft.bar.clean.isEmpty,!content.clean.isEmpty,
              draft.tid.isEmpty || draft.tid.number > 0,
              draft.pid.isEmpty || (draft.pid.number > 0 && draft.tid.number > 0),
              draft.sub.isEmpty || (draft.sub.number > 0 && draft.pid.number > 0) else {
            throw Failure("请重新确认发帖账号、内容和目标贴吧或楼层")
        }
        try draft.validateTitle()
        if draft.tid.isEmpty {
            let params = ["content":content,"kw":draft.bar,"fid":draft.fid,"title":draft.title,"is_hide":draft.hidden ? "1":"0",
                          "is_ntitle":draft.title.clean.isEmpty ? "1":"0","is_feedback":"0","reply_uid":"null","takephoto_num":"0",
                          "name_show":account?.name ?? "","entrance_type":"1","vcode_tag":"12","new_vcode":"1",
                          "anonymous":"1","call_from":"2","can_no_forum":"0"]
            let d = try await form("/c/c/thread/add",params)
            let id = d.text("tid","thread_id").or(d["thread"]["id"].value)
            guard id.number > 0 else { throw Failure("未收到帖子编号，请先在个人主页确认发布结果。") }
            return PublishReceipt(id:id)
        }
        let data = replyFields(draft,content:content)
        let result = try await rpc("AddPost",data)
        if result["tid"].int > 0 && result["tid"].value != draft.tid { throw Failure("回帖确认的主题编号不符，请先核对结果。") }
        guard result["pid"].value.number > 0 else { throw Failure(result.text("msg","pre_msg").or("回帖未得到确认，请刷新后核对。")) }
        return PublishReceipt(id:result["pid"].value,experience:max(0,result["exp"]["inc"].int))
    }
}
