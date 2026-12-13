import Foundation

@main enum GuestCheck {
    static func main() async throws {
        let guest = Client(account:nil,safe:true,useMirror:false,cuid:UUID().uuidString.replacingOccurrences(of:"-",with:"")+"|0")
        var passes = 0
        func check(_ name:String, _ run:() async throws -> Int) async {
            do {
                let count = try await run()
                if count > 0 { passes += 1 }
                print(count > 0 ? "GUEST PASS" : "GUEST EMPTY", name, count)
            } catch { print("GUEST UNAVAILABLE",name,error.localizedDescription) }
        }
        await check("Personalized") {
            let rows = try await guest.load(.recommended,cursor:Cursor()).stories
            print("FEEDBACK reasons",rows.flatMap(\.reasons).count)
            return rows.count
        }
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
            if let target = thread.comments.first(where:{ $0.floor > 1 && $0.author.id != thread.story.author.id }) {
                await check("PbPage by post ID") {
                    let located = try await guest.thread(story.tid,pid:target.id,page:1,authorOnly:false,order:0)
                    return located.comments.filter { $0.id == target.id && $0.floor == target.floor }.count
                }
                await check("PbPage by floor") {
                    let located = try await guest.thread(story.tid,pid:"",page:1,authorOnly:false,order:0,floor:target.floor)
                    return located.comments.filter { $0.id == target.id }.count
                }
            }
            await check("PbPage author only") {
                let filtered = try await guest.thread(story.tid,pid:"",page:1,authorOnly:true,order:0)
                let uid = filtered.story.author.id
                guard uid.number > 0 && filtered.comments.allSatisfy({ $0.author.id == uid }) else { return 0 }
                return filtered.comments.count
            }
            if thread.more {
                await check("PbPage forward") {
                    let next = try await guest.thread(story.tid,pid:"",page:2,authorOnly:false,order:0,
                                                      step:.forward(thread.nextID),forumID:thread.story.fid)
                    let shown = Set(thread.comments.map(\.id))
                    print("PAGES current",next.page,"total",next.total,"previous",next.previous,"more",next.more)
                    if let head = next.comments.first {
                        await check("PbPage back") {
                            let back = try await guest.thread(story.tid,pid:"",page:1,authorOnly:false,order:0,
                                                              step:.backward(head.id),forumID:thread.story.fid)
                            return back.comments.filter { shown.contains($0.id) }.count
                        }
                    }
                    return next.comments.filter { !shown.contains($0.id) }.count
                }
            }
            await check("PbPage descending") {
                let descending = try await guest.thread(story.tid,pid:"",page:1,authorOnly:false,order:1)
                let numbers = descending.comments.map(\.floor).filter { $0 > 1 }
                print("DESC current",descending.page,"total",descending.total,"more",descending.more)
                return numbers == numbers.sorted(by:>) ? numbers.count : 0
            }
            await check("Photo gallery") {
                guard let post = thread.comments.first(where:{ $0.body.contains(where:{ $0.image.secureURL != nil }) }),
                      let context = GalleryContext(thread.story,postID:post.id) else { return 0 }
                var album = GalleryAlbum(links:post.body.map(\.image).filter { !$0.isEmpty },postID:post.id)
                guard let photo = album.photos.first else { return 0 }
                let gallery = try await guest.photoPage(context,anchor:photo,previous:false,initial:true)
                print("GALLERY total",gallery.total,"positions",gallery.list.count,"files",Set(gallery.list.map(\.id)).count)
                guard album.merge(gallery,anchor:photo,previous:false),
                      Set(album.photos.map(\.key)).count == album.photos.count,
                      album.photos.first(where:{ $0.key == photo.key })?.postID == post.id else { return 0 }
                return album.photos.count
            }
            if let post = thread.comments.first(where: { $0.count > 0 }) {
                await check("PbFloor") {
                    let floor = try await guest.subcomments(thread.story,post:post.id,sub:"",page:1)
                    if let child = floor.children.last {
                        await check("anchored PbFloor") {
                            let anchored = try await guest.subcomments(thread.story,post:post.id,sub:child.id,page:1)
                            return anchored.children.filter { $0.id == child.id }.count
                        }
                    }
                    return floor.children.count
                }
            }
            if !thread.story.author.id.isEmpty {
                await check("Profile") {
                    let member = try await guest.person(thread.story.author.id)
                    return member.id == thread.story.author.id ? 1 : 0
                }
            }
            if let bar = first.forum {
                for call in ["GetForumDetail","ForumRuleDetail","GetBawuInfo","GetLevelInfo","GetMemberInfo"] {
                    await check(call) { try await guest.rpc(call,["forum_id":bar.id]).dict.count }
                }
            }
            return min(first.stories.count,next.stories.count,thread.comments.count)
        }
        await check("HotThreadList") { try await guest.load(.hot("1"),cursor:Cursor()).stories.count }
        await check("Search threads") { try await guest.load(.search("苹果","",1,true),cursor:Cursor()).stories.count }
        await check("Topic detail") {
            guard let topic = try await guest.topics().first else { return 0 }
            return try await guest.load(.topic(topic),cursor:Cursor()).stories.count
        }
        await check("Search in forum") { try await guest.load(.search("手机","苹果",1,false),cursor:Cursor()).stories.count }
        await check("Search forums") { try await guest.findForums("苹果").count }
        await check("Search users") { try await guest.findUsers("百度").count }
        await check("Remote emoticons") {
            let rows = Emote.catalog.filter { $0.data == nil && !$0.name.isEmpty }
            var found = 0
            for item in rows {
                for url in item.sources {
                    var request = URLRequest(url:url,timeoutInterval:8)
                    request.httpShouldHandleCookies = false
                    if let (data,_) = try? await URLSession.shared.data(for:request),
                       data.starts(with:[137,80,78,71,13,10,26,10]) {
                        found += 1
                        break
                    }
                }
            }
            print("EMOTES available",found,"expected",rows.count)
            return found == rows.count ? found : 0
        }
        await check("Anonymous client configuration") {
            let config = try await guest.syncedConfiguration()
            return config.id.isEmpty ? 0 : 1
        }
        await check("Published iOS releases") {
            let version = try await AppRelease.check()
            return version.build > 0 ? 1 : 0
        }
        print("GUEST successful checks",passes)
        if passes == 0 { throw Failure("网络检查全部失败") }
    }
}
