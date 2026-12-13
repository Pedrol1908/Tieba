import Foundation

func testModels(_ wire: Wire) throws {
    let guest = Client(account:nil,safe:true,useMirror:false,cuid:"TEST|0")
    let account = Account(id:"1",name:"甲",bduss:"test-account",stoken:"test-token")
    let locked = Client(account:account,safe:true,useMirror:false,cuid:"TEST|0")
    let enabled = Client(account:account,safe:false,useMirror:false,cuid:"TEST|0")
    for name in ["AddPost","AddPollPost"] {
        precondition((try? guest.protoBody(wire,name,[:])) == nil)
        precondition((try? locked.protoBody(wire,name,[:])) == nil)
        precondition((try? enabled.protoBody(wire,name,[:])) != nil)
    }
    precondition(Access.readRPCs == Set(wire.schema.routes.keys).subtracting(["AddPost","AddPollPost"]))
    precondition(!Access.reads.contains("/c/c/forum/sign") && Access.reads.contains("/c/s/login"))
    let paths = try guest.protoBody(wire,"FrsPage",["kw":"苹果".encoded,"pn":1,"rn":90,"sort_type":-1])
    precondition(paths.0.path.hasSuffix("cmd=301001"))
    precondition("分享 #123456789# 用户".tiebaID == "123456789")
    precondition("12345".tiebaID == "12345" && "1234567890123".tiebaID == nil)
    let result = Node(["user_list":[["nameShow":"甲","id":17]],"thread_list":[
        ["id":100,"authorId":17,"title":"第一条","richAbstract":[["text":"内容"]]],
        ["id":110,"ala_info":["title":"推广"]],["id":100,"title":"重复"]]])
    let items = Story.from(result).unique()
    precondition(items.count == 1 && items.first?.author.name == "甲" && items.first?.detail == "内容")
    let mirror = Story(Node(["postId":"1","threadId":"10","cid":"513","title":"楼中楼"]),reply:true)
    precondition(mirror.pid == "513" && mirror.link.hasSuffix("?pid=513#513"))
    let rules = FilterRules(keywords:["内容"])
    precondition(rules.hides(items[0]))
    precondition(rules.blocks("屏蔽内容", Member()))
    let words = Statistics.words(["小熊猫小熊猫","小熊猫吧","的了他"])
    precondition(words == [Bucket(name:"小熊猫",count:3)])
    let report = Statistics([mirror,items[0]])
    precondition(report.total == 2 && report.threads == 1 && report.hours.count == 24)
    precondition((try? guest.protoBody(wire,"PbPage",["kz":"1","pid":1,"floor_rn":4,"is_jumpfloor":1,"jumpfloor_num":15])) != nil)
    precondition((try? enabled.protoBody(wire,"AddPollPost",["thread_id":1,"forum_id":2,"options":"1"])) != nil)
    precondition((try? enabled.protoBody(wire,"AddPost",["tid":"1","fid":"2","content":"测试","quote_id":"3","sub_post_id":"4"])) != nil)
    print("PASS: Chinese keyword analysis, statistics and reply, floor and poll payloads")
    print("PASS: guest, safe mode, ID lookup, ad filtering, author resolution, mirror post anchors and blocking")
}
