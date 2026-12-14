import Foundation
import CoreGraphics

func testDifferences() throws {
    // D01: ReplyPage.kt accepts titles of at most 31 UTF-16 code units and never limits replies.
    var draft = Draft(uid:"1",fid:"2",bar:"测试",tid:"")
    precondition(Draft.titleLimit == 31)
    draft.title = String(repeating:"中",count:30)
    precondition(draft.titleUnits == 30 && !draft.titleTooLong)
    try draft.validateTitle()
    draft.title = String(repeating:"中",count:31)
    precondition(draft.titleUnits == 31 && !draft.titleTooLong)
    try draft.validateTitle()
    draft.title = String(repeating:"中",count:32)
    precondition(draft.titleUnits == 32 && draft.titleTooLong)
    do { try draft.validateTitle(); preconditionFailure("32 个汉字必须在发布前被拦截") } catch {}
    draft.title = String(repeating:"中",count:29) + "😀"
    precondition(draft.titleUnits == 31 && !draft.titleTooLong)
    draft.title = String(repeating:"中",count:30) + "😀"
    precondition(draft.titleUnits == 32 && draft.titleTooLong)
    var reply = Draft(uid:"1",fid:"2",bar:"测试",tid:"9",pid:"3")
    reply.title = String(repeating:"长",count:80)
    precondition(!reply.titleTooLong)
    try reply.validateTitle()
    var stored = draft
    stored.title = "旧草稿" + String(repeating:"拖",count:40)
    precondition(stored.titleTooLong && !stored.title.clean.isEmpty)
    print("PASS: 标题 30/31/32 码元、29+😀、30+😀、旧草稿与回帖不受限")

    // D02: ThreadPage.kt and SubPostsPage.kt read agree.diffAgreeNum; zero and negative values keep their meaning.
    precondition(Story(Node(["threadId":10,"firstPostId":21,"agree":["agreeNum":12,"diffAgreeNum":9]])).likes == 9)
    precondition(Story(Node(["threadId":11,"firstPostId":22,"agree":["agreeNum":12,"diffAgreeNum":0]])).likes == 0)
    precondition(Story(Node(["threadId":12,"firstPostId":23,"agree":["agreeNum":12]])).likes == 12)
    precondition(Story(Node(["threadId":13,"firstPostId":24,"agreeNum":7])).likes == 7)
    precondition(Story(Node(["threadId":14,"firstPostId":25,"agree":["agreeNum":12,"diffAgreeNum":-3]])).likes == 0)
    precondition(Story(Node(["threadId":15,"firstPostId":26])).likes == 0)
    precondition(Comment(Node(["id":"31","floor":2,"agree":["agreeNum":12,"diffAgreeNum":9]])).likes == 9)
    precondition(Comment(Node(["id":"32","floor":3,"agree":["agreeNum":5]])).likes == 5)
    precondition(Comment(Node(["id":"33","floor":4,"agree":["agreeNum":5,"diffAgreeNum":0]])).likes == 0)
    print("PASS: 赞数优先 diffAgreeNum，兼容旧字段、零值与负值")

    // V01: ThreadPage.kt treats any non-zero collectStatus as collected.
    for (value,expected) in [("0",false),("1",true),("2",true),("true",true)] as [(String,Bool)] {
        precondition(Story(Node(["threadId":40,"firstPostId":41,"collectStatus":value])).collected == expected,"collectStatus \(value)")
    }
    precondition(!Story(Node(["threadId":42,"firstPostId":43])).collected)
    print("PASS: 收藏状态 0/1/2/true 与缺失值")

    // D03: only a collected thread, a valid changed floor and write access produce a prompt.
    precondition(BookmarkMark.candidate(collected:true,canWrite:true,visible:"42",mark:"",firstPost:"1",floor:3) == "42")
    precondition(BookmarkMark.candidate(collected:true,canWrite:true,visible:"42",mark:"41",firstPost:"1",floor:3) == "42")
    precondition(BookmarkMark.candidate(collected:false,canWrite:true,visible:"42",mark:"",firstPost:"1",floor:3) == nil)
    precondition(BookmarkMark.candidate(collected:true,canWrite:false,visible:"42",mark:"",firstPost:"1",floor:3) == nil)
    precondition(BookmarkMark.candidate(collected:true,canWrite:true,visible:"42",mark:"42",firstPost:"1",floor:3) == nil)
    precondition(BookmarkMark.candidate(collected:true,canWrite:true,visible:"1",mark:"",firstPost:"1",floor:1) == nil)
    precondition(BookmarkMark.candidate(collected:true,canWrite:true,visible:"0",mark:"",firstPost:"1",floor:0) == nil)
    precondition(BookmarkMark.candidate(collected:true,canWrite:true,visible:"42",mark:"",firstPost:"1",floor:nil) == nil)
    print("PASS: 收藏位置提示只在已收藏、可写、楼层有效且与标记不同时成立")

    // D04: ThreadPage.kt collects the current floor, prefers the original and removes duplicates.
    let parts = [Segment(Node(["type":3,"originSrc":"https://img.example/a.jpg","cdnSrc":"https://img.example/a_s.jpg"])),
                 Segment(Node(["type":3,"originSrc":"https://img.example/a.jpg"])),
                 Segment(Node(["type":3,"src":"https://img.example/b.jpg"])),
                 Segment(Node(["type":1,"text":"文字"])),
                 Segment(Node(["type":3,"originSrc":"javascript:alert(1)"]))]
    precondition(ThreadPictures.floor(parts,preferOriginal:true).map(\.absoluteString) == ["https://img.example/a.jpg","https://img.example/b.jpg"])
    let previews = ThreadPictures.floor(parts,preferOriginal:false)
    precondition(previews.count == 3)
    precondition(previews[0].absoluteString == "https://img.example/a_s.jpg")
    precondition(previews[1].absoluteString == "https://img.example/a.jpg")
    precondition(ThreadPictures.floor([Segment(Node(["type":1,"text":"无图"]))],preferOriginal:true).isEmpty)
    print("PASS: 本楼图片去重、优先原图、无效链接跳过")

    // D05: PbContentRender.kt reads link as the direct video, src as the cover and text as the web page.
    let clip = Segment(Node(["type":5,"link":"https://v.example/a.mp4","src":"https://v.example/a.jpg","text":"https://tieba.baidu.com/p/1"]))
    precondition(clip.video == "https://v.example/a.mp4")
    precondition(clip.videoCover == "https://v.example/a.jpg")
    precondition(clip.videoPage == "https://tieba.baidu.com/p/1")
    precondition(clip.text.isEmpty && clip.link.isEmpty)
    let pageOnly = Segment(Node(["type":5,"text":"https://tieba.baidu.com/p/2"]))
    precondition(pageOnly.video.isEmpty && pageOnly.videoPage.hasSuffix("/p/2"))
    let broken = Segment(Node(["type":5,"link":"not a url","text":"ftp://example.com/x"]))
    precondition(broken.video.isEmpty && broken.videoPage.isEmpty)
    precondition(Segment(Node(["type":1,"text":"https://tieba.baidu.com/p/3"])).video.isEmpty)
    print("PASS: 正文视频直链、封面、网页回退与坏链接")

    // D06: Extensions.kt passes duringTime and the player converts milliseconds to seconds.
    let voice = Segment(Node(["type":10,"voiceMD5":"abc","duringTime":"12000"]))
    precondition(voice.voiceSeconds == 12)
    precondition(voice.voice.contains("c.tieba.baidu.com") && voice.voiceAlternative.contains("tiebac.baidu.com"))
    precondition(Segment(Node(["type":10,"voiceMD5":"abc"])).voiceSeconds == 0)
    precondition(Segment(Node(["type":10,"voiceMD5":"abc","duringTime":"0"])).voiceSeconds == 0)
    precondition(Segment(Node(["type":10,"voiceMD5":"abc","duringTime":"999"])).voiceSeconds == 1)
    print("PASS: 语音 0/缺失/12000 毫秒时长与两个音频主机")

    // D07: PbContentRender.kt uses 1, 2 and 3 columns for compact, medium and expanded widths.
    precondition(PhotoColumns.count(width:320) == 1)
    precondition(PhotoColumns.count(width:567) == 1)
    precondition(PhotoColumns.count(width:568) == 2)
    precondition(PhotoColumns.count(width:807) == 2)
    precondition(PhotoColumns.count(width:808) == 3)
    precondition(PhotoColumns.count(width:1024) == 3)
    print("PASS: 图片 1/2/3 列按宽度切换")

    // D08: HistoryListViewModel.kt groups 今天 and 更早 while the DAO pages 100 rows at a time.
    var calendar = Calendar(identifier:.gregorian)
    calendar.timeZone = TimeZone(identifier:"Asia/Shanghai")!
    let now = calendar.date(from:DateComponents(year:2026,month:12,day:14,hour:10))!
    let midnight = calendar.date(from:DateComponents(year:2026,month:12,day:14,hour:0,minute:0))!
    let yesterday = calendar.date(from:DateComponents(year:2026,month:12,day:13,hour:23,minute:59))!
    let visits = [Visit(tid:"1",title:"今天",bar:"吧",pid:"",at:now),
                  Visit(tid:"2",title:"午夜",bar:"吧",pid:"",at:midnight),
                  Visit(tid:"3",title:"昨天",bar:"吧",pid:"",at:yesterday)]
    let groups = visits.historyGroups(now:now,calendar:calendar)
    precondition(groups.map(\.title) == ["今天","更早"])
    precondition(groups[0].visits.map(\.tid) == ["1","2"])
    precondition(groups[1].visits.map(\.tid) == ["3"])
    precondition(Array(visits.prefix(2)).historyGroups(now:now,calendar:calendar)[0].visits.count == 2)
    precondition(Array(visits.prefix(1)).historyGroups(now:yesterday,calendar:calendar).map(\.title) == ["更早"])
    print("PASS: 历史今天/更早分组、跨午夜与分页切片")
}
