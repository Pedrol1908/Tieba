import Foundation

func testForumPreferencesAndLikes() throws {
    var taps = VersionTaps()
    for tick in 0..<6 { precondition(!taps.register(at:Double(tick)/4)) }
    // Exactly 500 ms starts a new sequence. Seven fast taps toggle only once.
    for tick in 7..<13 { precondition(!taps.register(at:Double(tick)/4)) }
    precondition(taps.register(at:3.25))
    for tick in 14..<20 { precondition(!taps.register(at:Double(tick)/4)) }
    precondition(taps.register(at:5))
    precondition(!taps.register(at:0))
    print("PASS: experimental settings require seven consecutive taps less than half a second apart")

    var orders = ForumOrders()
    precondition(orders.order(for:"测试",default:-1) == -1 && orders.order(for:"测试",default:9) == 0)
    orders[" 测试 "] = 1
    orders["测试吧"] = 0
    let encoded = try JSONEncoder().encode(orders)
    var restored = try JSONDecoder().decode(ForumOrders.self,from:encoded)
    precondition(restored.order(for:"测试",default:0) == 1 && restored.order(for:"测试吧",default:1) == 0)
    restored["测试"] = nil
    precondition(restored.order(for:"测试",default:0) == 0 && restored["测试吧"] == 0)
    restored["测试吧"] = 2
    precondition(restored["测试吧"] == nil)
    let empty = ForumTab(Node(["tabId":8,"tabType":15,"tabName":"栏目","isGeneralTab":1] as Object))!
    precondition(empty.initialSort == -1 && !empty.isDefault)
    precondition(ForumTab(Node(["tabId":9,"tabType":16,"tabName":"其他","isGeneralTab":1] as Object)) == nil)
    precondition(ForumTab(Node(["tabId":9,"tabType":15,"tabName":"其他","isGeneralTab":0] as Object)) == nil)
    print("PASS: per-forum order persistence, reset, default fallback and general tab selection")

    let source = Story(Node(["threadId":10,"firstPostId":21,"pid":999,"agree":["agreeNum":12,"hasAgree":0]] as Object))
    let topic = Story(Node(["thread_info":["tid":"10","first_post_id":"21","agree_num":"13","user_agree":"1"]]))
    precondition(source.pid == "21" && source.likes == 12 && !source.liked && source.isThreadTarget)
    precondition(topic.pid == "21" && topic.likes == 13 && topic.liked && topic.isThreadTarget)
    precondition(Feed.recommended.allowsThreadLikes && Feed.posts("41",false).allowsThreadLikes)
    precondition(!Feed.posts("41",true).allowsThreadLikes && !Feed.bookmarks.allowsThreadLikes)
    precondition(!Feed.messages(0).allowsThreadLikes && !Feed.search("测试","",0,false).allowsThreadLikes)
    var state = ThreadLikes()
    let before = state.version
    precondition(state.begin(source) == false && state.value(source).pending)
    precondition(state.begin(source) == nil && state.begin(topic) == nil)
    state.received([topic],startedAt:state.version)
    precondition(state.value(source).count == 12)
    state.finish(source,confirmed:true)
    state.received([source],startedAt:before)
    precondition(state.value(source) == ThreadLikes.Value(liked:true,count:13))
    precondition(state.begin(topic) == true)
    let during = state.version
    state.finish(topic,confirmed:false)
    state.received([source],startedAt:during)
    precondition(state.value(source).needsRefresh && state.begin(source) == nil)
    state.received([topic],startedAt:state.version)
    precondition(state.begin(source) == true)
    state.finish(source,confirmed:true)
    precondition(state.value(topic) == ThreadLikes.Value(liked:false,count:12))
    var reply = source; reply.isReply = true
    var event = source; event.eventID = "test"
    let saved = Story.bookmark(Node(["thread_id":10,"mark_pid":21]))
    let ambiguous = Story(Node(["threadId":10,"cid":21,"mark_pid":21]))
    let authored = Story.userPosts(Node(["thread_id":10,"post_id":21]),replies:false)
    precondition(authored.first?.isThreadTarget == true)
    for row in [reply,event,saved,ambiguous,Story()] { precondition(state.begin(row) == nil) }
    var limit = source; limit.tid = "3"; limit.likes = Int.max
    precondition(state.begin(limit) == false)
    state.finish(limit,confirmed:true)
    precondition(state.value(limit).count == Int.max)
    precondition(ThreadLikes().value(source) == ThreadLikes.Value(liked:false,count:12))
    print("PASS: like and undo across list and detail, stale responses, timeout lock, safe counts and reply exclusion")
}
