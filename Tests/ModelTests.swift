import Foundation
import CoreGraphics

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
    let login = try locked.formFields("/c/s/login",[:])
    precondition(login["bdusstoken"] == "test-account|" && login["BDUSS"] == nil && login["stoken"] == "test-token")
    precondition((try? locked.formFields("/c/s/initNickname",[:])) == nil)
    precondition((try? guest.formFields("/c/s/initNickname",[:])) == nil)
    let initFields = try enabled.formFields("/c/s/initNickname",[:])
    precondition(initFields["BDUSS"] == "test-account")
    var refreshed = account
    refreshed.mergeProfile(Node(["user":["id":"2","nameShow":"错号"]]))
    precondition(refreshed == account)
    refreshed.mergeProfile(Node(["user":["id":"1","nameShow":"乙","portrait":"图片"]]))
    precondition(refreshed.name == "乙" && refreshed.portrait == "图片" && refreshed.id == account.id)
    let config = try ClientConfiguration(Node(["client":["client_id":"test-client_1"],"wl_config":["sample_id":"10,20"]]))
    var synced = guest
    synced.configuration = config; synced.activeTime = 123
    let discovery = try synced.formFields("/c/s/sync",[:])
    precondition(discovery["BDUSS"] == nil && discovery["stoken"] == nil && discovery["tbs"] == nil)
    precondition((try? locked.formFields("/c/s/sync",[:])) == nil)
    precondition((try? ClientConfiguration(Node(["client":["client_id":"not\nvalid"]]))) == nil)
    let syncedRead = try synced.formFields("/c/s/searchpost",[:])
    precondition(syncedRead["sample_id"] == "10,20" && syncedRead["_client_id"] == config.id && syncedRead["active_timestamp"] == "123")
    _ = try synced.protoBody(wire,"FrsPage",["kw":"测试".encoded])
    print("PASS: account refresh identity, read-only nickname guard and isolated client configuration")
    let paths = try guest.protoBody(wire,"FrsPage",["kw":"苹果".encoded,"pn":1,"rn":90,"sort_type":-1])
    precondition(paths.0.path.hasSuffix("cmd=301001"))
    precondition("分享 #123456789# 用户".tiebaID == "123456789")
    precondition("12345".tiebaID == "12345" && "1234567890123".tiebaID == nil)
    let result = Node(["user_list":[["nameShow":"甲","id":17]],"thread_list":[
        ["id":100,"authorId":17,"title":"第一条","richAbstract":[["text":"内容"]]],
        ["id":110,"ala_info":["title":"推广"]],["id":100,"title":"重复"]]])
    let items = Story.from(result).unique()
    precondition(items.count == 1 && items.first?.author.name == "甲" && items.first?.detail == "内容")
    let owner = Member(Node(["id":"99","nameShow":"甲","portrait":"测试"]))
    let mirror = Story.mirrorReply(Node(["postId":"1","threadId":"10","cid":"513","content":"原文","replyTo":"乙"]),author:owner)!
    precondition(mirror.pid == "513" && mirror.link.hasSuffix("?pid=513#513") && mirror.author == owner)
    precondition(mirror.subID.isEmpty && mirror.parentID.isEmpty && mirror.detail == "回复 乙：原文")
    let fallback = Story.mirrorReply(Node(["postId":"1","threadId":"10","cid":"0"]),author:owner)!
    precondition(fallback.pid == "1" && [fallback,mirror].unique().count == 2)
    let replies:[Object] = [["post_id":"513","post_type":0,"post_content":[["text":"普通楼层"]]],
                            ["post_id":"516","post_type":1,"post_content":[["text":"楼中楼"]]]]
    let grouped = Story.userPosts(Node(["thread_id":"10","post_id":"1","content":replies] as Object),replies:true)
    precondition(grouped.count == 2 && grouped[0].detail == "普通楼层" && grouped[0].pid == "513" && grouped[0].subID.isEmpty)
    precondition(grouped[1].pid == "516" && grouped[1].subID == "516" && grouped[1].parentID.isEmpty)
    print("PASS: archived cids resolve to regular floors, grouped official replies use per-item post types")
    for (parent,child) in [("",""),("31",""),("31","19")] {
        let draft = Draft(uid:"1",fid:"2",bar:"测试",tid:"91",pid:parent,sub:child,authorID:"123")
        let payload = enabled.replyFields(draft,content:"回复")
        _ = try enabled.protoBody(wire,"AddPost",payload)
        precondition((payload["sub_post_id"] as? String ?? "") == child)
        precondition((payload["quote_id"] as? String ?? "") == parent)
        precondition((payload["post_from"] as? String ?? "") == (parent.isEmpty ? "13" : (child.isEmpty ? "0":"")))
    }
    let rules = FilterRules(keywords:["内容"])
    precondition(rules.hides(items[0]))
    precondition(rules.blocks("屏蔽内容", Member()))
    let patterns = FilterRules(patterns:[#"版本\s*\d+"#,"["],usernames:["测试账户"])
    precondition(patterns.matches("更新到版本 17") && !patterns.matches("版本信息"))
    precondition(patterns.hidesAuthor(Member(Node(["name":"测试账户"]))))
    precondition(FilterRules.expression("[") == nil)
    let previous = #"{"keywords":["规则"],"members":{},"bars":[],"hidePinned":false,"hideRead":false,"enabled":true}"#
    let restored = try JSONDecoder().decode(FilterRules.self,from:Data(previous.utf8))
    precondition(restored.matches("现有规则") && restored.patterns == nil)
    let current = Member(Node(["nameShow":"原名","sex":1,"birthday_info":["birthday_time":1234,"birthday_show_status":0]]))
    let fields = try Client.profileChange(current,name:"新昵称",intro:"自我介绍",sex:2)
    precondition(fields["birthday_time"] == "1234" && fields["birthday_show_status"] == "0")
    precondition(fields["need_keep_nickname_flag"] == "0" && fields["sex"] == "2")
    let noDate = try Client.profileChange(Member(),name:"记录",intro:"",sex:0)
    precondition(noDate["birthday_time"] == nil && noDate["birthday_show_status"] == nil)
    let legacy = #"{"id":"123","name":"甲","portrait":"","bduss":"test-account","stoken":"test-token","tbs":""}"#
    let accountBeforeUpdate = try JSONDecoder().decode(Account.self,from:Data(legacy.utf8))
    precondition(accountBeforeUpdate.id == "123" && accountBeforeUpdate.verifiedAt == nil)
    print("PASS: legacy account and filter preferences, regular expressions, username rules and profile field preservation")
    var crop = AvatarCrop(source:CGSize(width:1000,height:600))
    precondition(crop.square == CGRect(x:200,y:0,width:600,height:600))
    crop.scale = 2; crop.shift = CGSize(width:9,height:-9)
    precondition(crop.square == CGRect(x:0,y:300,width:300,height:300))
    precondition(AvatarCrop(source:CGSize(width:501,height:999)).square.minY == 249)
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
