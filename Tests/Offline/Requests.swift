import Foundation

// Standalone executable built with -D OFFLINE_TRANSPORT. Never part of the app or guest probe.
actor FixtureServer {
    static let shared = FixtureServer()
    struct Step {
        let path:String, data:Data, status:Int, host:String
        let headers:[String:String]?
        let check:(URLRequest) -> Void
        init(_ path:String,_ data:Data,status:Int = 200,host:String = "c.tieba.baidu.com",headers:[String:String]? = nil,
             check:@escaping (URLRequest)->Void = { _ in }) {
            self.headers = headers
            self.path = path; self.data = data; self.status = status; self.host = host; self.check = check
        }
    }
    private var remaining = [Step]()
    private var total = 0
    func prepare(_ steps:[Step]) {
        precondition(remaining.isEmpty,"An expected request was never sent")
        remaining = steps
    }
    func receive(_ request:URLRequest) throws -> (Data,URLResponse) {
        guard let url = request.url,!remaining.isEmpty else { fatalError("Unexpected request or automatic write retry") }
        let step = remaining.removeFirst()
        total += 1
        precondition(url.scheme == "https" && url.host == step.host && url.path == step.path,"Unexpected endpoint \(url.path)")
        step.check(request)
        if step.status == 0 { throw URLError(.timedOut) }
        return (step.data,HTTPURLResponse(url:url,statusCode:step.status,httpVersion:"HTTP/1.1",headerFields:step.headers)!)
    }
    func finish() -> Int {
        precondition(remaining.isEmpty)
        return total
    }
}

@main enum OfflineRequests {
    typealias Step = FixtureServer.Step
    static func json(_ fields:Object) -> Data { try! JSONSerialization.data(withJSONObject:fields) }
    static func rejected(_ message:String = "",_ run:() async throws -> Void) async {
        do {
            try await run()
            fatalError("Operation reported success unexpectedly")
        } catch {
            precondition(message.isEmpty || error.localizedDescription.contains(message),"Unexpected error \(error.localizedDescription)")
        }
    }
    static func main() async throws {
        let server = FixtureServer.shared
        let wire = try Wire.bundled.get()
        func proto(_ name:String,_ fields:Object) throws -> Data {
            try wire.encode(wire.schema.routes[name]!.response,["data":fields])
        }
        let account = Account(id:"41",name:"测试",bduss:"fixture-only",stoken:"mock",tbs:"mock")
        let client = Client(account:account,safe:false,useMirror:false,cuid:"OFFLINE")
        let locked = Client(account:account,safe:true,useMirror:false,cuid:"OFFLINE")
        let guest = Client(account:nil,safe:true,useMirror:false,cuid:"OFFLINE")
        let story = Story(Node(["tid":11,"pid":12,"forum_id":17,"author_id":41,"forum_name":"示例"] as Object))
        let bar = Bar(Node(["forum_id":17,"forum_name":"示例","is_like":1] as Object))
        let draft = Draft(uid:"41",fid:"17",bar:"示例",tid:"11")
        let topic = Draft(uid:"41",fid:"17",bar:"示例")
        let ok = json(["error_code":"0"])
        // No requests are queued. Any attempt to reach the transport fails the process.
        for readOnly in [locked,guest] {
            await rejected { try await readOnly.sign(bar,bonus:true) }
            await rejected { try await readOnly.agree(story,undo:false) }
            await rejected { try await readOnly.vote(story,ids:["1"]) }
            await rejected { try await readOnly.bookmark(story) }
            await rejected { _ = try await readOnly.publish(draft,content:"测试") }
            await rejected { _ = try await readOnly.publish(topic,content:"测试") }
            await rejected { _ = try await readOnly.initializeNickname() }
            await rejected { try await readOnly.likeBar(bar) }
            await rejected { try await readOnly.restrict("42",to:.all) }
            await rejected { try await readOnly.uploadAvatar(Data([1,2])) }
            await rejected { _ = try await readOnly.upload(Data([0]),width:1,height:1,bar:"测试",original:false,watermark:.off) }
            await rejected { try await readOnly.remove(story,post:nil) }
        }
        await rejected { try await client.vote(story,ids:["1","1"]) }
        var openPoll = story
        let choices = [["id":"1"],["id":"2"],["id":"3"]]
        openPoll.ballot = Ballot(Node(["options":choices]))
        await rejected("选项无效") { try await client.vote(openPoll,ids:["3","1"]) }
        await rejected("选项无效") { try await client.vote(openPoll,ids:["5"]) }
        openPoll.ballot = Ballot(Node(["options":choices,"is_multi":1,"options_count":2] as Object))
        await rejected("选项无效") { try await client.vote(openPoll,ids:["3","2","1"]) }
        openPoll.ballot = Ballot(Node(["options":choices,"status":1] as Object))
        await rejected("结束") { try await client.vote(openPoll,ids:["1"]) }
        await rejected { try await client.remove(Story(Node(["tid":3,"author_id":99,"forum_id":17])),post:nil) }
        print("PASS: guest and safe-mode operations are rejected before the transport is reached")

        let poll = "/c/c/post/addPollPost"
        await server.prepare([
            Step(poll,try proto("AddPollPost",["error_code":26,"error_msg":"投票已关闭"])),
            Step(poll,try wire.encode(wire.schema.routes["AddPollPost"]!.response,["error":["error_code":9,"user_msg":"无法投票"] as Object])),
            Step(poll,try proto("AddPollPost",["error_code":0])),
            Step(poll,Data(),status:0)
        ])
        await rejected("投票已关闭") { try await client.vote(story,ids:["1"]) }
        await rejected("无法投票") { try await client.vote(story,ids:["1"]) }
        try await client.vote(story,ids:["1"])
        await rejected { try await client.vote(story,ids:["1"]) }
        print("PASS: poll errors in data and envelope, success and no replay after timeout")

        let add = "/c/c/post/add"
        let thread = "/c/c/thread/add"
        await server.prepare([
            Step(add,try proto("AddPost",["tid":"11","pid":"37","info":["need_vcode":"1"]])),
            Step(add,try proto("AddPost",["tid":"12","pid":"37"])),
            Step(add,try proto("AddPost",["msg":"请先核对"])),
            Step(add,try proto("AddPost",["tid":"11","pid":"38","exp":["inc":"3"]])),
            Step(add,Data(),status:0),
            Step(thread,json(["error_code":0,"anti":["need_vcode":"1"],"tid":"99"])),
            Step(thread,json(["error_code":0,"error":["errno":78,"errmsg":"需验证"],"tid":"99"])),
            Step(thread,json(["tid":99])),
            Step(thread,json(["error_code":0,"tid":"99"]))
        ])
        await rejected("验证") { _ = try await client.publish(draft,content:"测试") }
        await rejected("主题编号") { _ = try await client.publish(draft,content:"测试") }
        await rejected("请先核对") { _ = try await client.publish(draft,content:"测试") }
        let replyID = try await client.publish(draft,content:"测试")
        precondition(replyID.id == "38" && replyID.experience == 3)
        await rejected { _ = try await client.publish(draft,content:"测试") }
        await rejected("验证") { _ = try await client.publish(topic,content:"测试") }
        await rejected("需验证") { _ = try await client.publish(topic,content:"测试") }
        await rejected("成功确认") { _ = try await client.publish(topic,content:"测试") }
        let threadID = try await client.publish(topic,content:"测试")
        precondition(threadID.id == "99" && threadID.experience == 0)
        var invalid = draft; invalid.sub = "13"
        await rejected("楼层") { _ = try await client.publish(invalid,content:"测试") }
        print("PASS: thread and reply confirmations, wrong thread ID, verification, missing ID and no retry")

        let upload = "/c/s/uploadPicture"
        let photo = Data(repeating:42,count:512_001)
        await server.prepare([
            Step(upload,ok) { request in
                let text = String(decoding:request.httpBody!,as:UTF8.self)
                precondition(text.contains("name=\"chunkNo\"\r\n\r\n1\r\n") && text.contains("name=\"isFinish\"\r\n\r\n0\r\n"))
                precondition(text.contains("name=\"pic_water_type\"\r\n\r\n1\r\n"))
            },
            Step(upload,json(["error_code":"0","pic_id":"77"])) { request in
                let text = String(decoding:request.httpBody!,as:UTF8.self)
                precondition(text.contains("name=\"chunkNo\"\r\n\r\n2\r\n") && text.contains("name=\"isFinish\"\r\n\r\n1\r\n"))
            },
            Step(upload,json(["error_code":"0","need_vcode":"1"])),
            Step(upload,Data(),status:0)
        ])
        let tag = try await client.upload(photo,width:30,height:40,bar:"测试",original:false,watermark:.user)
        precondition(tag == "#(pic,77,30,40)")
        await rejected("验证") { _ = try await client.upload(photo,width:30,height:40,bar:"测试",original:false,watermark:.user) }
        await rejected { _ = try await client.upload(photo,width:30,height:40,bar:"测试",original:false,watermark:.user) }
        await server.prepare([Step(upload,ok)])
        var checks = 0
        await rejected("停止上传") {
            _ = try await client.upload(photo,width:30,height:40,bar:"测试",original:true,watermark:.off) {
                checks += 1
                return checks == 1
            }
        }
        precondition(checks == 2)
        print("PASS: multipart final byte, watermark, interrupted photo upload and no partial publish")

        let login = "/c/s/login"
        let profile = "/c/u/user/getuserinfo"
        await server.prepare([
            Step(login,json(["error_code":0,"user":["id":"42"],"anti":["tbs":"test"]])),
            Step(login,json(["error_code":0,"user":["id":"41","name_show":"旧名"],"anti":["tbs":"test"]])),
            Step(profile,try proto("GetUserInfo",["user":["id":"41","nameShow":"新名","portrait":"示例"]])),
            Step("/c/c/forum/sign",json(["error_code":0,"user_info":["user_id":41,"is_sign_in":1]])),
            Step("/c/c/forum/sign",ok),
            Step("/c/c/forum/sign",Data(),status:403),
            Step("/c/c/forum/unfavolike",ok),
            Step("/c/c/user/setUserBlack",ok),
            Step("/c/c/post/addstore",ok),
            Step("/c/c/agree/opAgree",ok)
        ])
        await rejected("账号已变化") { _ = try await locked.validated() }
        let refreshed = try await locked.validated()
        precondition(refreshed.id == "41" && refreshed.name == "新名" && refreshed.verifiedAt != nil)
        try await client.sign(bar,bonus:true)
        await rejected("未确认") { try await client.sign(bar,bonus:true) }
        await rejected("验证") { try await client.sign(bar,bonus:false) }
        try await client.likeBar(bar)
        try await client.restrict("42",to:.all)
        try await client.bookmark(story)
        try await client.agree(story,undo:false)
        print("PASS: login identity, profile, sign, unfollow, interaction permissions, bookmark and reaction")

        let page = "/c/f/pb/page"
        let first = ["id":100,"floor":1,"author_id":41]
        let second = ["id":101,"floor":2,"author_id":42]
        let third = ["id":102,"floor":3,"author_id":41]
        let data = try proto("PbPage",["thread":["id":"11","pids":"101,102,103"],"first_floor_post":first,
            "post_list":[second,second,third],"page":["has_prev":1,"has_more":1,"current_page":2,"new_total_page":4]])
        await server.prepare([
            Step(page,Data(),status:0),Step(page,data,host:"tiebac.baidu.com"),
            Step(page,data),Step(page,try proto("PbPage",["thread":["id":12],"post_list":[first]]))
        ])
        let located = try await guest.thread("11",pid:"102",page:1,authorOnly:false,order:0)
        precondition(located.comments.map(\.id) == ["100","101","102"] && located.nextID == "102")
        precondition(located.story.pid == "100" && located.more && located.previous && located.page == 2 && located.total == 4)
        let backward = try await guest.thread("11",pid:"",page:1,authorOnly:false,order:0,step:.backward("103"))
        precondition(backward.comments.map(\.id) == ["101","102"])
        await rejected("主题编号") { _ = try await guest.thread("11",pid:"",page:1,authorOnly:false,order:0) }
        let empty = try proto("PbPage",[:])
        await server.prepare([Step(page,empty),Step(page,empty)])
        let noChange = try await guest.thread("11",pid:"",page:0,authorOnly:false,order:0,step:.latest("103"))
        precondition(noChange.comments.isEmpty && !noChange.more)
        await rejected("已删除") { _ = try await guest.thread("11",pid:"",page:0,authorOnly:false,order:0) }
        print("PASS: read timeout fallback, first floor restored once, repeated replies and wrong thread rejected")
        let savedRow:Object = ["thread_id":"9007199254740993","mark_pid":"12","max_pid":"46","post_no":"30","count":"3",
            "forum_name":"示例","title":"收藏","author":["lz_uid":"41","name_show":"测试","user_portrait":"example"]]
        let gone:Object = ["thread_id":"81","is_deleted":"1","min_pid":"41","mark_pid":"0","count":"2","post_no":"9","max_pid":"91"]
        let storePath = "/c/f/post/threadstore"
        let removePath = "/c/c/post/rmstore"
        func hasParam(_ request:URLRequest,_ pair:String) -> Bool {
            String(decoding:request.httpBody ?? Data(),as:UTF8.self).split(separator:"&").contains(Substring(pair))
        }
        await rejected("请先登录") { _ = try await guest.load(.bookmarks,cursor:Cursor()) }
        await server.prepare([
            Step(storePath,json(["error_code":0,"store_thread":[savedRow,gone]])) { request in
                precondition(hasParam(request,"rn=20") && hasParam(request,"offset=0") && hasParam(request,"user_id=41"))
            },
            Step(storePath,json(["error_code":0,"store_thread":[Object]()])) { request in
                precondition(hasParam(request,"offset=20"))
            },
            Step(storePath,ok),
            Step(removePath,json(["error_code":0,"error":["errno":13,"errmsg":"无法移除"]])),
            Step(removePath,ok) { request in
                precondition(hasParam(request,"tid=81") && hasParam(request,"fid=null") && hasParam(request,"user_id=41"))
            }
        ])
        let saved = try await locked.load(.bookmarks,cursor:Cursor())
        precondition(saved.stories.count == 2 && saved.next.hasMore)
        let updated = saved.stories[0], removed = saved.stories[1]
        precondition(updated.collected && updated.tid == "9007199254740993" && updated.author.id == "41" && updated.pid == "12")
        precondition(updated.saved?.canJump == true && updated.saved?.latest == "46" && updated.saved?.floor == 30)
        precondition(removed.collected && removed.pid.isEmpty && removed.saved?.deleted == true && removed.saved?.canJump == false)
        let end = try await locked.load(.bookmarks,cursor:saved.next)
        precondition(end.stories.isEmpty && !end.next.hasMore)
        await rejected("未收到收藏") { _ = try await locked.load(.bookmarks,cursor:Cursor()) }
        await rejected("安全模式") { try await locked.bookmark(removed) }
        await rejected("无法移除") { try await client.bookmark(updated) }
        try await client.bookmark(removed)
        print("PASS: bookmark metadata, page offsets, retained tombstones, safe mode and removal confirmations")
        try await testSigning(client:client,locked:locked,guest:guest)
        try await testForum(client:client,locked:locked,guest:guest)
        try await testForumTabs(client:client,guest:guest)
        try await testFollowing(client:locked,guest:guest)
        try await testContacts(client:client,locked:locked,guest:guest)
        try await testReleaseFallback()
        let total = await server.finish()
        print("PASS: \(total) offline transport responses, no real requests")
    }
}
