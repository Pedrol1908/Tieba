import Foundation

func testUpdates(_ wire:Wire) throws {
    let oldCounts = InboxCounts(replies:4,mentions:1,likes:2)
    let newCounts = InboxCounts.read(Node(["message":["replyme":"1","atme":"3","agreeme":"3"]]))!
    precondition(oldCounts.total == newCounts.total && newCounts.increases(since:oldCounts) == [1,2])
    precondition(oldCounts.increases(since:newCounts) == [0] && newCounts.increases(since:newCounts).isEmpty)
    precondition(InboxCounts.read(Node(["replyme":-1])) == nil)
    precondition(InboxCounts.read(Node(["atme":String(Int.max)])) == nil && InboxCounts.read(Node()) == nil)
    precondition(InboxCounts.destination(kind:1,token:"now",active:"now") == .messages(1))
    precondition(InboxCounts.destination(kind:0,token:"old",active:"now") == nil)
    precondition(InboxCounts.destination(kind:3,token:"now",active:"now") == nil)
    precondition(InboxCounts.destination(kind:0,token:"",active:nil) == nil)
    print("PASS: separate inbox counts, unchanged total, invalid payloads and stale notification destinations")
    testThemePalette()
    try testGallery()
    let account = Account(id:"1",bduss:"fake",stoken:"test-token")
    let client = Client(account:account,safe:true,useMirror:false,cuid:"TEST|0")
    var cursor = Cursor()
    let (route,request,version) = try client.protoBody(wire,"AgreeMe",cursor.likesRequest)
    precondition(route.path == "/c/u/feed/agreeme?cmd=309593&format=protobuf")
    precondition(version == "22.10.1.0" && request.range(of:Data("name=\"stoken\"".utf8)) == nil)
    let first = try wire.decode(route.request,wire.encode(route.request,["data":cursor.likesRequest]))
    precondition(first["data"]["id"].value == "0" && first["data"]["rn"].int == 20)
    let row:Object = ["thread_info":["id":100,"title":"原帖","forumName":"苹果"] as Object,
                      "post_info":["id":780,"quote_id":"750","content":[["type":0,"text":"这是一条回复"]]] as Object,
                      "agreeer":["id":21,"nameShow":"乙"] as Object,"time":1700000012,"type":2,"id":"451"]
    var second = row
    second["agreeer"] = ["id":22,"nameShow":"丙"] as Object
    second["id"] = "450"
    let raw:Object = ["has_more":1,"agree_list":[row,second,row,["id":String(UInt64.max)]]]
    let payload = try wire.encode(route.response,["data":raw])
    let data = try wire.decode(route.response,payload)["data"]
    let visible = data["agree_list"].list.compactMap { Story.notification($0,kind:2) }.unique()
    precondition(visible.count == 2 && visible.map(\.author.name) == ["乙","丙"])
    let item = visible[0]
    precondition(item.title == "原帖" && item.detail == "这是一条回复" && item.bar == "苹果")
    precondition(item.tid == "100" && item.pid == "780" && item.parentID == "750" && item.subID == "780")
    precondition(item.time == 1700000012)
    cursor.advanceLikes(data)
    precondition(cursor.hasMore && cursor.last == String(UInt64.max))
    let next = try wire.decode(route.request,wire.encode(route.request,["data":cursor.likesRequest]))
    precondition(next["data"]["id"].value == String(UInt64.max))
    cursor.advanceLikes(data)
    precondition(!cursor.hasMore)
    let reply = Story.notification(Node(["thread_id":"10","post_id":"18","is_floor":1,"replyer":["id":"2"],"quote_pid":"17"]),kind:0)
    precondition(reply?.parentID == "17" && reply?.subID == "18" && reply?.author.id == "2")
    let page = FloorPage(Node(["page":["current_page":3,"total_page":5],"post":["id":17],"subpost_list":[["id":18],["id":18]]]),requested:1)
    precondition(page.current == 3 && page.total == 5 && page.parent?.id == "17" && page.children.count == 1)
    precondition(Client.reaction(item,undo:false)["obj_type"] == "3")
    precondition(Client.reaction(item,post:"750",undo:false)["obj_type"] == "1")
    let reaction = Client.reaction(item,post:"780",nested:true,undo:true)
    precondition(reaction["obj_type"] == "2" && reaction["op_type"] == "1")
    let legacy = try Client.pictureTag(Node(["picId":"a","picInfo":["originPic":["width":"30","height":"22"]]]),width:10,height:10)
    let newer = try Client.pictureTag(Node(["pic_id":"b","pic_info":["big_pic":["width":31,"height":23]]]),width:10,height:10)
    let empty = try Client.pictureTag(Node(["pic_id":"c","pic_info":["origin_pic":["width":"0","height":"0"]]]),width:10,height:9)
    precondition([legacy,newer,empty] == ["#(pic,a,30,22)","#(pic,b,31,23)","#(pic,c,10,9)"])
    precondition((try? Client.pictureTag(Node(["pic_id":""]),width:1,height:1)) == nil)
    var poll:Object = ["status":1,"options":[["id":2],["id":3]],"tips":"已结束","end_time":200]
    precondition(Ballot(Node(poll))?.accepting(at:100.date) == false)
    poll["status"] = 0
    precondition(Ballot(Node(poll))?.accepting(at:100.date) == true)
    precondition(Ballot(Node(poll))?.accepting(at:200.date) == false)
    poll["is_polled"] = 1
    poll["polled_value"] = "2, 3"
    let voted = Ballot(Node(poll))!
    precondition(!voted.accepting(at:100.date) && voted.selected == ["2","3"])
    let tabs = SectionTab.visible([.forums,.forums,.messages,.me],signedIn:false)
    precondition(tabs == [.home,.forums,.me] && SectionTab.messages.resolved(in:tabs) == .home)
    let limits = try InteractionLimits.read(Node(["perm_list":["interact":"1","chat":"0","follow":"1"]]))
    precondition(limits.parameter == #"{"follow":1,"interact":1,"chat":0}"#)
    precondition((try? InteractionLimits.read(Node(["perm_list":["follow":1]]))) == nil)
    precondition(!Access.reads.contains("/c/c/user/setUserBlack"))
    let smile = Segment(Node(["type":2,"text":"image_emoticon25","c":"滑稽"]))
    precondition(smile.text == "#(滑稽)" && smile.emote == "image_emoticon25")
    precondition(Emote.key("image_emoticon") == "image_emoticon1" && Emote.key("image_emoticon/../") == "")
    precondition(Emote.catalog.count == 104 && Emote.byID[smile.emote]?.data?.count ?? 0 > 0)
    let remote = Emote.byID["image_emoticon77"]!
    precondition(remote.sources.count == 2 && remote.sources.allSatisfy { $0.scheme == "https" && $0.lastPathComponent == remote.id + ".png" })
    precondition(Emote(id:"../test",name:"",data:nil).sources.isEmpty)
    precondition(Emote.validLabel("滑稽") && !Emote.validLabel("a\rtest") && !Emote.validLabel("a,b"))
    precondition(Segment(Node(["type":20,"memeInfo":["picUrl":"https://example.org/a.gif"]])).image.hasSuffix(".gif"))
    print("PASS: sticker codes, upstream resources and meme images")
    print("PASS: 1.9.1 notices, cursor overflow and repeats, floor navigation, reactions, upload variants, poll states and navigation")
}
