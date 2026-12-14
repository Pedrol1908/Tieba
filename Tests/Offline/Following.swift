import Foundation

extension OfflineRequests {
    static func testFollowing(client:Client,guest:Client) async throws {
        let server = FixtureServer.shared
        let wire = try Wire.bundled.get()
        let route = wire.schema.routes["UserLike"]!,hot = wire.schema.routes["HotThreadList"]!
        let path = "/c/f/concern/userlike"
        await rejected("请先登录") { _ = try await guest.load(.following,cursor:Cursor()) }
        let thread:Object = ["id":"9007199254740993","threadId":11,"firstPostId":21,"title":"关注更新",
                             "forumId":17,"forumName":"示例","author":["id":42,"nameShow":"作者"] as Object,
                             "agree":["agreeNum":8,"hasAgree":1]]
        let valid:Object = ["recommendType":1,"threadList":thread]
        let ignored:Object = ["recommendType":2,"threadList":["threadId":12]]
        let missing:Object = ["recommendType":1,"threadList":["id":15]]
        func page(_ rows:[Object],_ tag:String,_ stamp:Int) throws -> Data {
            let body:Object = ["threadInfo":rows,"pageTag":tag,"requestUnix":stamp,"hasMore":1]
            return try wire.encode(route.response,["data":body])
        }
        func check(_ request:URLRequest,_ tag:String,_ stamp:Int,_ load:Int) {
            let data = request.httpBody!
            let start = data.range(of:Data("filename=\"file\"\r\n\r\n".utf8))!.upperBound
            let end = data.range(of:Data("\r\n--\(Client.boundary)--\r\n".utf8),options:.backwards)!.lowerBound
            let fields = try! wire.decode(route.request,data.subdata(in:start..<end))["data"]
            precondition(fields["lastRequestUnix"].int == stamp && fields["pageTag"].value == tag)
            precondition(fields["followType"].int == 1 && fields["loadType"].int == load)
        }
        var refresh = FollowingRefresh()
        refresh.record(10,owner:"41",current:"41",remember:true)
        refresh.record(90,owner:"41",current:"42",remember:true)
        refresh.record(91,owner:"41",current:"41",remember:false)
        refresh.record(92,owner:"",current:"",remember:true)
        let saved = try JSONEncoder().encode(refresh)
        refresh = try JSONDecoder().decode(FollowingRefresh.self,from:saved)
        precondition(refresh.initial(owner:"41",remember:false).stamp == 0)
        precondition(refresh.initial(owner:"42",remember:true).stamp == 0)
        precondition(refresh.initial(owner:"",remember:true).stamp == 0)
        let start = refresh.initial(owner:"41",remember:true)
        precondition(start.stamp == 10 && start.page == 1 && start.tag.isEmpty)
        let direct = try wire.encode(hot.response,["data":["threadInfo":[thread]]])
        await server.prepare([
            Step(path,try page([valid,ignored,missing,valid],"a",20)) { check($0,"",10,1) },
            Step(path,try page([ignored],"b",30)) { check($0,"a",20,2) },
            Step(path,try page([valid],"a",40)) { check($0,"b",20,2) },
            Step(path,try page([ignored],"",50)) { check($0,"",20,1) },
            Step("/c/f/forum/hotThreadList",direct)
        ])
        let first = try await client.load(.following,cursor:start)
        precondition(first.stories.count == 1 && first.next.hasMore && first.next.stamp == 20)
        let story = first.stories[0]
        precondition(story.tid == "11" && story.pid == "21" && story.title == "关注更新")
        precondition(story.bar == "示例" && story.fid == "17" && story.author.id == "42")
        precondition(story.likes == 8 && story.liked && story.isThreadTarget)
        refresh.record(first.next.stamp,owner:"41",current:"41",remember:true)
        let filtered = try await client.load(.following,cursor:first.next)
        precondition(filtered.stories.isEmpty && filtered.next.hasMore && filtered.next.stamp == 20)
        let repeated = try await client.load(.following,cursor:filtered.next)
        precondition(!repeated.next.hasMore && repeated.next.stamp == 20)
        let empty = try await client.load(.following,cursor:refresh.initial(owner:"41",remember:true))
        precondition(empty.stories.isEmpty && !empty.next.hasMore)
        refresh.clear("41")
        precondition(refresh.initial(owner:"41",remember:true).stamp == 0)
        let popular = try await guest.load(.hot(""),cursor:Cursor())
        precondition(popular.stories.first?.tid == story.tid && !popular.next.hasMore)
        print("PASS: UserLike nested posts, filtered pages, timestamp privacy, cursor cycles and direct hot threads")
    }
}
