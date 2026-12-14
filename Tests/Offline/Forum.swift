import Foundation

extension OfflineRequests {
    static func testForumTabs(client:Client,guest:Client) async throws {
        let server = FixtureServer.shared
        let wire = try Wire.bundled.get()
        let frs = wire.schema.routes["FrsPage"]!,general = wire.schema.routes["GeneralTabList"]!
        let sorts:[Object] = [["text":"热度","source_id":4],["text":"最新"],["text":"重复","source_id":4]]
        let tab:Object = ["tabId":7,"tabType":15,"tabName":"讨论","isGeneralTab":1,"isDefault":1,"sort_menu":sorts]
        let ignored:Object = ["tabId":71,"tabType":16,"tabName":"不支持","isGeneralTab":1]
        let page:Object = ["forum":["id":17,"name":"示例"] as Object,"nav_tab_info":["tab":[tab,tab,ignored]]]
        let first:Object = ["id":"9007199254740992","threadId":10,"firstPostId":21,"authorId":41,"agree":["agreeNum":12]]
        let hidden:Object = ["id":"9007199254740993","threadId":11,"ala_info":Object()]
        let body:Object = ["general_list":[first,hidden],"has_more":1,"user_list":[["id":41,"nameShow":"示例"] as Object]]
        let rows = try wire.encode(general.response,["data":body])
        func unpack(_ request:URLRequest,_ message:String) -> Node {
            let data = request.httpBody!
            let start = data.range(of:Data("filename=\"file\"\r\n\r\n".utf8))!.upperBound
            let end = data.range(of:Data("\r\n--\(Client.boundary)--\r\n".utf8),options:.backwards)!.lowerBound
            return try! wire.decode(message,data.subdata(in:start..<end))["data"]
        }
        func verify(_ request:URLRequest,_ pn:Int,_ sort:Int,_ last:String) {
            let fields = unpack(request,general.request)
            precondition(fields["forum_id"].int == 17 && fields["tab_id"].int == 7 && fields["tab_name"].value == "讨论")
            precondition(fields["is_general_tab"].yes && fields["is_default_navtab"].yes && fields["tab_type"].int == 15)
            precondition(fields["pn"].int == pn && fields["sort_type"].int == sort && fields["last_thread_id"].value == last)
        }
        let path = "/c/f/frs/generalTabList"
        let filtered:Object = ["general_list":[hidden],"has_more":1]
        await server.prepare([
            Step("/c/f/frs/page",try wire.encode(frs.response,["data":page])),
            Step(path,rows) { verify($0,1,4,"0") },Step(path,rows) { verify($0,2,4,"9007199254740993") },
            Step(path,try wire.encode(general.response,["data":filtered])) { verify($0,1,0,"0") }
        ])
        let tabs = try await guest.load(.forum("示例",1,-1),cursor:Cursor()).forumTabs
        precondition(tabs.count == 1 && tabs[0].sorts.map(\.id) == [4,0] && tabs[0].initialSort == 4)
        let feed = Feed.tab("示例","17",tabs[0],tabs[0].initialSort)
        let loaded = try await guest.load(feed,cursor:Cursor())
        precondition(loaded.stories.count == 1 && loaded.stories[0].author.id == "41" && loaded.stories[0].likes == 12)
        precondition(loaded.next.hasMore && loaded.next.last == "9007199254740993")
        let repeated = try await guest.load(feed,cursor:loaded.next)
        precondition(!repeated.next.hasMore)
        let screened = try await guest.load(.tab("示例","17",tabs[0],0),cursor:Cursor())
        precondition(screened.stories.isEmpty && screened.next.hasMore && screened.next.last == loaded.next.last)
        let list = wire.schema.routes["ThreadList"]!
        let more = try wire.encode(list.response,["data":["thread_list":[first]]])
        let next = Cursor(page:2,forumID:"17",pending:["10","11"])
        await server.prepare([
            Step("/c/f/frs/threadlist",more) {
                let fields = unpack($0,list.request)
                precondition(fields["user_id"].value == "41" && fields["pn"].int == 1 && fields["thread_ids"].value == "10,11")
            },
            Step("/c/f/frs/threadlist",more) { precondition(!unpack($0,list.request)["user_id"].present) }
        ])
        let second = try await client.load(.forum("示例",1,-1),cursor:next)
        precondition(second.next.page == 2 && second.next.pending.isEmpty && second.stories.first?.isThreadTarget == true)
        _ = try await guest.load(.forum("示例",1,-1),cursor:next)
        let story = loaded.stories[0]
        let agree = "/c/c/agree/opAgree",ok = json(["error_code":0])
        func check(_ request:URLRequest,_ flag:String) {
            let pairs = String(decoding:request.httpBody!,as:UTF8.self).split(separator:"&").map(String.init)
            precondition(["thread_id=10","post_id=21","obj_type=3","op_type="+flag,"agree_type=2"].allSatisfy { pairs.contains($0) })
        }
        await server.prepare([Step(agree,ok) { check($0,"0") }, Step(agree,ok) { check($0,"1") },
                              Step(agree,json(["error_code":0,"anti":["need_vcode":1]])),Step(agree,Data(),status:0)])
        try await client.agree(story,undo:false)
        try await client.agree(story,undo:true)
        await rejected("验证") { try await client.agree(story,undo:false) }
        await rejected { try await client.agree(story,undo:false) }
        print("PASS: server tab order, default flags, filtered cursor, repeated pages, reaction targets and no replay")
    }

    static func testForum(client:Client,locked:Client,guest:Client) async throws {
        let wire = try Wire.bundled.get()
        let response = wire.schema.routes["FrsPage"]!.response
        let page = "/c/f/frs/page", sign = "/c/c/forum/sign"
        func forum(_ uid:Int,signed:Int) throws -> Data {
            let personal:Object = ["user_id":uid,"is_sign_in":signed,"cont_sign_num":7,"user_sign_rank":12]
            let row:Object = ["id":"9007199254740993","name":"示例","is_like":1,"member_num":50,"user_level":3,
                              "level_name":"学徒","cur_score":45,"levelup_score":50,"sign_in_info":["user_info":personal]]
            return try wire.encode(response,["data":["forum":row,"anti":["tbs":"page-mock"]] as Object])
        }
        let done = try forum(41,signed:1), pending = try forum(41,signed:0)
        let reward:Object = ["user_id":"41","is_sign_in":"1","sign_bonus_point":"8","levelup_score":"100",
                             "cont_sign_num":"8","user_sign_rank":"9","level_name":"新星",
                             "all_level_info":[["id":"3","score":"20"],["id":"4","score":"50"],["id":"5","score":"100"]]]
        let info:Object = ["level_name":"新星","level_id":"4","cur_score":"53","levelup_score":"100","member_sum":"51"]
        await FixtureServer.shared.prepare([
            Step(page,done),Step(page,done),Step(page,try forum(42,signed:1)),
            Step(page,try wire.encode(response,["data":["forum":["name":"缺编号"]]])),Step(page,pending),
            Step(sign,json(["error_code":0,"user_info":reward])) {
                precondition(String(decoding:$0.httpBody!,as:UTF8.self).split(separator:"&").contains("tbs=page-mock"))
            },
            Step("/c/c/forum/unfavolike",json(["error_code":0])) {
                precondition(String(decoding:$0.httpBody!,as:UTF8.self).split(separator:"&").contains("tbs=page-mock"))
            },
            Step("/c/c/forum/like",json(["error_code":0,"info":info]))
        ])
        let feed = Feed.forum("示例",0,-1)
        let signed = try await locked.load(feed,cursor:Cursor()).forum!
        precondition(signed.id == "9007199254740993" && signed.liked && signed.signed && signed.streak == 7)
        precondition(signed.signTitle == "已连续签到 7 天" && signed.rank == 12 && signed.levelProgress == 0.9)
        precondition(signed.level == 3 && signed.levelName == "学徒" && signed.members == 50)
        await rejected("刷新") { try await client.sign(signed,bonus:true) }
        let guestPage = try await guest.load(feed,cursor:Cursor())
        let anonymous = guestPage.forum!
        precondition(guestPage.forumTBS.isEmpty)
        precondition(anonymous.id == signed.id && anonymous.members == 50 && !anonymous.signed && !anonymous.liked)
        precondition(anonymous.streak == 0 && anonymous.rank == 0 && anonymous.level == 0 && anonymous.levelProgress == nil)
        await rejected("账号不符") { _ = try await client.load(feed,cursor:Cursor()) }
        await rejected("没有找到") { _ = try await client.load(feed,cursor:Cursor()) }
        let snapshot = try await client.load(feed,cursor:Cursor())
        let initial = snapshot.forum!
        let session = UUID()
        let signAction = ForumCommand(action:.sign,forum:initial,owner:"41",session:session)
        precondition(signAction.matches(initial,owner:"41",session:session))
        precondition(!signAction.matches(signed,owner:"41",session:session))
        let receipt = try await client.sign(initial,bonus:false,forumTBS:snapshot.forumTBS)
        let updated = receipt.bar
        precondition(receipt.message == "已签到 · 经验 +8" && updated.score == 53 && updated.threshold == 100)
        precondition(updated.level == 4 && updated.levelName == "新星" && updated.streak == 8 && updated.rank == 9)
        precondition(updated.signed && updated.levelProgress == 0.53)
        await rejected("刷新") { try await client.sign(updated,bonus:false) }
        let drop = ForumCommand(action:.unfollow,forum:updated,owner:"41",session:session)
        precondition(drop.matches(updated,owner:"41",session:session))
        precondition(!drop.matches(updated,owner:"42",session:session))
        precondition(!drop.matches(updated,owner:"41",session:UUID()))
        var other = updated; other.id = "11"
        precondition(!drop.matches(other,owner:"41",session:session))
        let removed = try await client.likeBar(updated,forumTBS:snapshot.forumTBS)
        precondition(!drop.matches(removed,owner:"41",session:session) && !removed.liked && removed.levelProgress == nil)
        var unfollowed = removed; unfollowed.signed = false
        await rejected("刷新") { try await client.sign(unfollowed,bonus:false) }
        let restored = try await client.likeBar(removed)
        precondition(restored.liked && restored.signed && restored.members == 51 && restored.level == 4)
        precondition(restored.levelName == "新星" && restored.score == 53 && restored.threshold == 100)
        let capped = Bar(Node(["is_like":1,"cur_score":101,"levelup_score":100]))
        precondition(capped.levelProgress == 1 && Bar(Node(["is_like":1,"levelup_score":0])).levelProgress == nil)
        print("PASS: FrsPage nested sign state, viewer isolation, server levels, stale confirmations and no duplicate sign")
    }
}
