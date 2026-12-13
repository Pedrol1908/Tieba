import Foundation

func testDiscovery() throws {
    let all = SearchResults.parameters("耳机",forum:"",page:2,order:1,only:true)
    let bar = SearchResults.parameters("耳机",forum:"数码",page:1,order:1,only:false)
    precondition(all["ct"] == "1" && all["st"] == "5" && all["tt"] == "1" && all["fname"] == nil)
    precondition(bar["ct"] == "2" && bar["st"] == "1" && bar["tt"] == "2" && bar["fname"] == "数码")
    let map = Node(["exactMatch":["forum_id":"111"],"fuzzyMatch":["10":["forum_id":"333"],"2":["forum_id":"222"]]] as Object)
    precondition(SearchResults.matches(map,listKey:"forum_list").map { Bar($0).id } == ["111","222","333"])
    let list = Node(["exactMatch":[],"fuzzyMatch":[["id":2],["id":3]]] as Object)
    precondition(SearchResults.matches(list,listKey:"user_list").map { Member($0).id } == ["2","3"])
    let row:Object = ["tid":7,"dislikeResource":[["dislikeId":19,"dislikeReason":"低质","extra":"a"],["dislikeId":17,"dislikeReason":"广告","extra":"b"]]]
    let feed = Node(["thread_personalized":[row],"thread_list":[["id":7,"forumId":5,"authorId":90],["id":8]]] as Object)
    let stories = Story.from(feed)
    precondition(stories.count == 2 && stories[0].reasons.count == 2 && stories[1].reasons.isEmpty)
    let sent = try Client.feedback(stories[0],selected:[17,19],time:123)
    let args = try Node(json:Data(sent["dislike"]!.utf8)).list[0]
    precondition(args["tid"].int == 7 && args["dislike_ids"].value == "19,17" && args["extra"].value == "a,b")
    precondition((try? Client.feedback(stories[0],selected:[999],time:123)) == nil)
    precondition(!Access.reads.contains("/c/c/excellent/submitDislike"))
    let reply = Comment(Node(["id":38,"floor":3,"author_id":42]))
    precondition(reply.canRemove(in:stories[0],viewer:"42",nested:false))
    precondition(reply.canRemove(in:stories[0],viewer:"90",nested:false))
    precondition(!reply.canRemove(in:stories[0],viewer:"91",nested:false))
    precondition(!reply.canRemove(in:stories[0],viewer:"",nested:false))
    let thread = Comment(Node(["id":28,"floor":1,"author_id":90]))
    precondition(!thread.canRemove(in:stories[0],viewer:"90",nested:false))
    let nested = Story(Node(["cid":71,"pid":62,"tid":5]),reply:true)
    precondition(nested.parentID == "62" && nested.subID == "71")
    print("PASS: search modes, fuzzy maps and arrays, feedback identity, owner and author access checks")
}
