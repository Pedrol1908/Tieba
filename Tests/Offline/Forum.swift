import Foundation

extension OfflineRequests {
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
