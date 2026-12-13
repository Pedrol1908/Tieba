import Foundation

@main enum GuestCheck {
    static func main() async throws {
        let guest = Client(account:nil,safe:true,useMirror:false,cuid:UUID().uuidString.replacingOccurrences(of:"-",with:"")+"|0")
        func check(_ name:String, _ run:() async throws -> Int) async {
            do {
                let count = try await run()
                print(count > 0 ? "GUEST PASS" : "GUEST EMPTY", name, count)
            } catch { print("GUEST UNAVAILABLE",name,error.localizedDescription) }
        }
        await check("Personalized") { try await guest.load(.recommended,cursor:Cursor()).stories.count }
        await check("TopicList") { try await guest.topics().count }
        await check("SearchSug") { try await guest.suggest("苹果").count }
        await check("FrsPage + ThreadList + PbPage") {
            let feed = Feed.forum("苹果",0,-1)
            let first = try await guest.load(feed,cursor:Cursor())
            print("FrsPage",first.stories.count,"pending",first.next.pending.count)
            guard let story = first.stories.first else { return 0 }
            let next = try await guest.load(feed,cursor:first.next)
            print("ThreadList",next.stories.count)
            let thread = try await guest.thread(story.tid,pid:"",page:1,authorOnly:false,order:0)
            print("PbPage",thread.comments.count)
            if let post = thread.comments.first(where: { $0.count > 0 }) {
                await check("PbFloor") { try await guest.subcomments(thread.story,post:post.id,sub:"",page:1).children.count }
            }
            return min(first.stories.count,next.stories.count,thread.comments.count)
        }
    }
}
