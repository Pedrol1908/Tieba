import Foundation

extension OfflineRequests {
    static func testContacts(client:Client,locked:Client,guest:Client) async throws {
        let following = "/c/u/follow/followList", fans = "/c/u/fans/page"
        let drop = "/c/c/user/unfollow", add = "/c/c/user/follow"
        func fields(_ request:URLRequest) -> [String:String] {
            let body = String(decoding:request.httpBody!,as:UTF8.self)
            let pairs = URLComponents(string:"https://example.org/?"+body)!.queryItems!
            return Dictionary(uniqueKeysWithValues:pairs.map { ($0.name,$0.value ?? "") })
        }
        let a:Object = ["id":"9007199254740993","name_show":"甲","portrait":"portraitA","has_concerned":2]
        let b:Object = ["id":"52","name_show":"乙","name":"member-b","portrait":"portraitB","has_concerned":0]
        let c:Object = ["id":"53","name":"丙","portrait":"portraitC?t=19"]
        let page = json(["error_code":0,"follow_list":[a,b,a],"total_follow_num":4,"has_more":1,"pn":1])
        let info = json(["user_list":[c],"page":["has_more":1,"current_page":2,"total_count":64]])
        let server = FixtureServer.shared
        await server.prepare([
            Step(following,page) {
                let values = fields($0)
                precondition(values["uid"] == nil && values["pn"] == "1")
            },
            Step(fans,info) { precondition(fields($0)["uid"] == "52" && fields($0)["pn"] == "2") },
            Step(following,json(["tips_text":"列表未公开","total_follow_num":20])) {
                precondition(fields($0)["uid"] == "52")
            },
            Step(following,page),
            Step(fans,json(["error_code":0])),
            Step(fans,json(["page":["total_count":0]]))
        ])
        let mine = try await locked.contacts("41",fans:false,page:1)
        precondition(mine.users.count == 2 && mine.users.allSatisfy(\.followed) && mine.more && mine.total == 4)
        let mutual = ContactPage.filtered(mine.users,query:"",mutualOnly:true)
        precondition(mutual.map(\.id) == ["9007199254740993"])
        precondition(ContactPage.filtered(mine.users,query:"MEMBER-B",mutualOnly:false).first?.id == "52")
        precondition(ContactPage.filtered(mine.users,query:"乙",mutualOnly:true).isEmpty)
        let other = try await locked.contacts("52",fans:true,page:2)
        precondition(other.total == 64 && other.more && other.users.first?.portrait == "portraitC")
        let unavailable = try await locked.contacts("52",fans:false,page:1)
        precondition(unavailable.tip == "列表未公开" && unavailable.users.isEmpty && !unavailable.more)
        await rejected("页码") { _ = try await locked.contacts("41",fans:false,page:2) }
        await rejected("用户列表") { _ = try await locked.contacts("41",fans:true,page:1) }
        let empty = try await locked.contacts("41",fans:true,page:1)
        precondition(empty.users.isEmpty && empty.total == 0)
        print("PASS: self and friend queries, fan and follow totals, mutual filter, duplicates, hidden and missing lists")

        var member = mutual[0]
        for reader in [guest,locked] {
            await rejected("安全模式") { try await reader.follow(member) }
        }
        await rejected("目标用户") { try await client.follow(Member(Node(["id":"41","portrait":"test"]))) }
        let ok = json(["error_code":0])
        await server.prepare([
            Step(drop,ok) {
                let values = fields($0)
                precondition(values["portrait"] == "portraitA" && values["tbs"] == "mock" && values["timestamp"] != nil)
                precondition(values["from_type"] == "2" && values["in_live"] == "0")
            },
            Step(add,ok) { precondition(fields($0)["portrait"] == "portraitA" && fields($0)["timestamp"] == nil) },
            Step(add,json(["error_code":"12","error_msg":"无法关注"])),
            Step(add,Data(),status:0)
        ])
        try await client.follow(member)
        member.followed = false
        try await client.follow(member)
        await rejected("无法关注") { try await client.follow(member) }
        await rejected { try await client.follow(member) }
        print("PASS: follow and unfollow fields, self and read-only protections, rejected write and no timeout replay")
        let like = "/c/c/forum/like",unlike = "/c/c/forum/unfavolike"
        var forum = Bar(Node(["id":"9007199254740993","name":"测试 吧"]))
        await rejected("贴吧信息不完整") { try await client.likeBar(Bar(name:"缺编号")) }
        await rejected("安全模式") { try await locked.likeBar(forum) }
        await rejected { try await guest.likeBar(forum) }
        await server.prepare([
            Step(like,ok) {
                let values = fields($0)
                precondition(values["fid"] == "9007199254740993" && values["kw"] == "测试 吧" && values["tbs"] == "mock")
            },
            Step(unlike,ok) {
                let values = fields($0)
                precondition(values["fid"] == "9007199254740993" && values["kw"] == "测试 吧" && values["tbs"] == "mock")
            },
            Step(unlike,json(["error_code":"0","error":["errno":"12","errmsg":"取消失败"]])),
            Step(unlike,json(["info":["level_id":5]])),
            Step(unlike,Data(),status:0)
        ])
        try await client.likeBar(forum)
        forum.liked = true
        try await client.likeBar(forum)
        await rejected("12") { try await client.likeBar(forum) }
        await rejected("成功确认") { try await client.likeBar(forum) }
        await rejected { try await client.likeBar(forum) }
        print("PASS: forum follow and unfollow IDs, names, nested errors, missing acknowledgement and no timeout replay")
    }
}
