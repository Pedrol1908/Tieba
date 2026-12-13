import Foundation

func testReadingAndUpload() throws {
    let original = Visit(tid:"11",title:"示例",bar:"苹果",pid:"13",authorOnly:true,floor:4)
    let savedVisit = try JSONEncoder().encode(original)
    let readVisit = try JSONDecoder().decode(Visit.self,from:savedVisit)
    precondition(readVisit.floor == 4 && readVisit.authorOnly == true && readVisit.pid == "13")
    let oldData = Data(#"{"tid":"11","title":"示例","bar":"苹果","pid":"13","at":0}"#.utf8)
    let old = try JSONDecoder().decode(Visit.self,from:oldData)
    precondition(old.authorOnly == nil && old.floor == nil && old.pid == "13")
    print("PASS: old reading history and persisted floor with author-only filter")
    let rows = [Comment(Node(["id":100,"floor":1])),Comment(Node(["id":101,"floor":2])),
                Comment(Node(["id":9007199254740993,"floor":3]))]
    precondition(ThreadStep.nextID(rows:rows,order:0) == "9007199254740993")
    precondition(ThreadStep.nextID(rows:Array(rows.reversed()),order:1) == "101")
    precondition(ThreadStep.nextID(rows:rows,order:2).isEmpty)
    precondition(ThreadStep.displayPage(0,total:212,order:1) == 1)
    precondition(ThreadStep.displayPage(211,total:212,order:1) == 2)
    precondition(ThreadStep.nextPage(2,total:212,order:1) == 210)
    var jump = FloorLookup(target:1000,total:212)
    precondition(jump.page == 67)
    precondition(jump.advance([1,1056,1068,1070],total:212) && jump.page == 63)
    precondition(!jump.advance([1,996,1000,1006],total:212))
    var hole = FloorLookup(target:1000,total:212)
    precondition(!hole.advance([1,999,1001],total:212))
    var sparse = FloorLookup(target:1000,total:10)
    var visited = Set<Int>()
    while true {
        let page = sparse.page
        precondition(visited.insert(page).inserted && (1...10).contains(page))
        if !sparse.advance([1,page*200],total:10) { break }
    }
    precondition(sparse.page == 5 && visited.count <= 5)
    print("PASS: chronological boundaries, descending page conversion, gaps, deleted floors and sparse jumps")
    precondition(ThreadStep.nextPage(1,total:10,order:1) == 9)
    precondition(ThreadStep.nextPage(1,total:10,order:0) == 2)
    let wire = try Wire.bundled.get()
    func query(_ step:ThreadStep,_ pid:String = "") throws -> Node {
        let type = "tieba.pbPage.PbPageRequestData"
        return try wire.decode(type,wire.encode(type,step.fields(page:3,pid:pid)))
    }
    let deep = try query(.open,"101"), saved = try query(.bookmark,"102")
    let next = try query(.forward("9007199254740993")), previous = try query(.backward("101"))
    let latest = try query(.latest("103"))
    precondition(deep["pid"].int == 101 && deep["pn"].int == 0 && !deep["mark"].yes)
    precondition(saved["st_type"].value == "store_thread" && saved["mark"].yes)
    precondition(next["pn"].int == 3 && next["pid"].value == "9007199254740993")
    precondition(previous["pn"].int == 3 && previous["pid"].int == 101 && previous["back"].yes)
    precondition(latest["pn"].int == 0 && latest["pid"].int == 103 && latest["last_pid"].int == 103)
    print("PASS: anchored, saved, backward, forward, reverse and latest thread queries")
    func release(_ tag:String,draft:Bool = false,asset:String = "Tieba-unsigned.ipa") -> Object {
        ["tag_name":tag,"draft":draft,"assets":[["name":asset,"state":"uploaded"]],"html_url":"https://example.org/"]
    }
    let result = try AppRelease.newest(in:Node([release("ios-v1.9.1-20"),release("ios-v1.9.1-21"),release("ios-v1.9.1-9"),
        release("ios-v1.9.2-30",draft:true),release("ios-v1.9.1-90",asset:"test.apk"),release("ios-v1.9/2-99")]))
    precondition(result.build == 21 && result.page.absoluteString == "https://github.com/Pedrol1908/Tieba/releases/tag/ios-v1.9.1-21")
    precondition((try? AppRelease.newest(in:Node([]))) == nil)
    print("PASS: update checks use published iOS builds with uploaded IPA assets and a fixed release host")
    let prefix = "https://github.com/Pedrol1908/Tieba/releases/tag/"
    func atom(_ rows:[String]) -> Data {
        let entries = rows.map { "<entry><link rel=\"alternate\" href=\"\($0)\"/></entry>" }.joined()
        return Data("<feed xmlns=\"http://www.w3.org/2005/Atom\">\(entries)</feed>".utf8)
    }
    let list = atom([prefix+"ios-v1.9.1-9",prefix+"ios-v1.9.1-21",prefix+"ios-v1.9.1-0042",
                     "https://example.org/ios-v9.9.9-100",prefix+"ios-v1.9.1-88?t=x",prefix+"ios-v1.9.1-20"])
    let selected = try AppRelease.candidate(in:list)
    precondition(selected == result)
    for bad in [atom([]),Data("<feed><entry>".utf8),Data("<!DOCTYPE x><feed/>".utf8),Data(repeating:32,count:524289),
                atom([prefix+"ios-v1.9.invalid-30"]),atom([prefix+"ios-v1.9.1-22/path"])] {
        precondition((try? AppRelease.candidate(in:bad)) == nil)
    }
    func asset(_ code:Int,_ location:String) -> Bool {
        let r = HTTPURLResponse(url:result.page,statusCode:code,httpVersion:"HTTP/1.1",headerFields:["Location":location])!
        return AppRelease.confirmsAsset(r)
    }
    let cdn = "https://release-assets.githubusercontent.com/github-production-release-asset/12/a"
    precondition(asset(302,cdn) && !asset(403,cdn) && !asset(200,cdn))
    precondition(!asset(307,"https://example.com/github-production-release-asset/12/a"))
    precondition(!asset(302,cdn.replacingOccurrences(of:"https://",with:"http://")))
    precondition(!asset(302,cdn.replacingOccurrences(of:".com/",with:".com.example.org/")))
    print("PASS: GitHub release feed, exact tags, public IPA confirmation and unrelated redirects")
    precondition(Draft(bar:"苹果").destination(afterPublishing:"42") == .thread("42","",""))
    precondition(Draft(tid:"42").destination(afterPublishing:"72") == .thread("42","72",""))
    precondition(Draft(tid:"42",pid:"72").destination(afterPublishing:"73") == .thread("42","72","73"))
    precondition(Draft(tid:"42",pid:"72",sub:"73").destination(afterPublishing:"74") == .thread("42","72","74"))
    precondition(Draft(tid:"42",pid:"72").destination(afterPublishing:"0") == nil)
    print("PASS: published thread, floor and nested reply use the new server ID and preserve the parent")
    let oldDraft = Data(#"{"uid":"1","fid":"2","bar":"测试","tid":"11","pid":"31","sub":"19","authorID":"9","target":"旧","title":"","text":"草稿","hidden":false}"#.utf8)
    var nested = try JSONDecoder().decode(Draft.self,from:oldDraft)
    let legacy = try nested.content(pictures:[],tail:"")
    precondition(legacy == "草稿" && !nested.hidden && !nested.acceptsImages)
    nested.target = "收件人"; nested.portrait = "tb.1.mock"
    let addressed = try nested.content(pictures:[],tail:"尾巴")
    precondition(addressed == "回复 #(reply, tb.1.mock, 收件人) :草稿\n尾巴")
    nested.target = "甲)#(pic,22,1,1"
    let plain = try nested.content(pictures:[],tail:"")
    precondition(plain == "草稿" && (try? nested.content(pictures:["图"],tail:"")) == nil)
    let topic = Draft(bar:"测试",text:"正文")
    let text = try topic.content(pictures:["第一张","第二张"],tail:" 尾巴 ")
    precondition(topic.hidden && text == "正文\n第一张\n第二张\n尾巴")
    precondition((try? topic.content(pictures:Array(repeating:"图",count:10),tail:"")) == nil)
    precondition((try? Draft().content(pictures:[],tail:"尾巴")) == nil)
    print("PASS: compatible drafts, addressed nested text, attachment rules, picture order, privacy default and tail")

    let one = Bar(Node(["forum_id":"9007199254740993","forum_name":"B","level_id":2,"hot_num":27] as Object))
    let two = Bar(Node(["forum_id":"9007199254740994","forum_name":"a","level_id":5,"hot_num":27] as Object))
    let three = Bar(Node(["forum_id":"10","forum_name":"苹果","level_id":3,"hot_num":29] as Object))
    let bars = [one,two,three]
    precondition(Bar.followed(bars,sort:0,filter:"") == [three,one,two])
    precondition(Bar.followed(bars,sort:1,filter:"") == [two,one,three])
    precondition(Bar.followed(bars,sort:2,filter:"") == [two,three,one])
    precondition(Bar.followed(bars,sort:3,filter:"") == [one,two,three])
    precondition(Bar.followed(bars,sort:3,filter:" 苹果吧 ") == [three])
    precondition(Bar.followed(bars,sort:1,filter:"A") == [two])
    print("PASS: forum heat, 64-bit ID, level, UTF-16 name order and local filtering")
    var done = two
    done.id = "19"; done.signed = true
    let candidates = SignPlan.eligible([done,one,two,two,three],limits:Node(["level":"3","msign_step_num":1] as Object))
    precondition(candidates == [two.id])
    let ok = ["forum_id":two.id,"signed":"1"]
    let fail = ["forum_id":three.id,"signed":"0"]
    let report = try SignPlan.confirmed(Node(["info":[ok,fail]]),requested:[two.id,three.id])
    precondition(report == [two.id])
    for result in [Node(["info":[ok,ok]]),Node(["info":[fail]]),Node(["info":[["forum_id":two.id]]]),
                   Node(["is_timeout":"1","info":[ok]] as Object)] {
        precondition((try? SignPlan.confirmed(result,requested:[two.id])) == nil)
    }
    print("PASS: batch sign-in limits and ambiguous, missing, duplicate or timed-out results")

    var rules = FilterRules()
    rules.keywords = ["折叠"]
    func post(_ floor:Int) -> Comment {
        Comment(Node(["id":101,"author_id":73,"floor":floor,"content":[["text":"折叠文字"]]] as Object))
    }
    var story = Story(Node(["id":11]))
    story.title = "折叠"
    precondition(rules.display(story) == .placeholder)
    precondition(rules.display(post(1)) == .visible && rules.display(post(2)) == .placeholder)
    precondition(rules.display(post(1),nested:true) == .placeholder)
    precondition(rules.display(post(0),nested:true,revealed:true) == .visible)
    precondition(rules.display(post(2),immersive:true,revealed:true) == .hidden)
    rules.members = ["73":"屏蔽"]
    precondition(rules.display(post(2),revealed:true) == .placeholder)
    rules.hideBlockedContent = true
    precondition(rules.display(post(1)) == .hidden && rules.display(story) == .hidden)
    let data = try JSONEncoder().encode(rules)
    let restored = try JSONDecoder().decode(FilterRules.self,from:data)
    precondition(restored == rules)
    rules.enabled = false
    precondition(rules.display(post(1)) == .visible && rules.display(story) == .visible)
    print("PASS: first floor exception, nested replies, author precedence, immersive reading and hide preference")

    for original in [false,true] {
        let limit = PictureUpload.limit(original:original)
        precondition(limit == (original ? 10_485_760 : 5_242_880))
        for (index,mark) in PictureWatermark.allCases.enumerated() {
            let plan = PictureUpload(width:640,height:480,bar:original ? "苹果" : "",original:original,watermark:mark)
            for invalid in [-1,0,limit+1] { precondition((try? plan.chunks(count:invalid)) == nil) }
            for count in [1,511_999,512_000,512_001,1_024_000,limit] {
                let chunks = try plan.chunks(count:count)
                precondition(chunks.count == (count+511_999)/512_000)
                var offset = 0
                for (n,chunk) in chunks.enumerated() {
                    let f = plan.fields(range:chunk,total:count,resource:"test")
                    precondition(chunk.lowerBound == offset && chunk.count <= 512_000 && !chunk.isEmpty)
                    precondition(f["isFinish"] == (n == chunks.count-1 ? "1":"0") && f["chunkNo"] == String(n+1))
                    precondition(f["size"] == String(count) && f["saveOrigin"] == (original ? "1":"0"))
                    precondition(f["pic_water_type"] == String(index) && f["forum_name"] == (original ? "苹果":nil))
                    precondition(f["small_flow_fname"] == f["forum_name"] && f["resourceId"] == "test")
                    offset = chunk.upperBound
                }
                precondition(offset == count)
            }
        }
    }
    print("PASS: three watermarks, 512000-byte chunks, empty forum fields, last part and 5/10 MiB limits")
}
