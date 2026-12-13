import Foundation

func testGallery() throws {
    var story = Story()
    precondition(GalleryContext(story) == nil)
    story.bar = "苹果"; story.fid = "11"; story.tid = "8443331122"
    let context = GalleryContext(story,authorOnly:true)!
    let local = "https://tiebapic.baidu.com/forum/pic/item/picture2.jpg?x=y"
    var album = GalleryAlbum(links:[local,"https://example.com/picture2.jpg","invalid"])
    precondition(album.photos.count == 2 && album.photos[0].id == "picture2")
    precondition(!GalleryPhoto.validID(album.photos[1].id))
    let anchor = album.photos[0]
    let query = context.params(anchor,previous:false,initial:true)
    precondition(query["obj_type"] == "pb" && query["not_see_lz"] == "0" && query["next"] == "10")
    let prev = GalleryContext(story,fromList:true)!.params(anchor,previous:true)
    precondition(prev["obj_type"] == "index" && prev["prev"] == "10" && prev["next"] == "0")
    func make(_ positions:[Int]) -> PhotoPage {
        let rows:[Object] = positions.map { n in
            let original = ["id":"picture\(n)","original_src":"https://tiebapic.baidu.com/forum/item/o\(n).jpg",
                            "big_cdn_src":"https://tiebapic.baidu.com/forum/item/b\(n).jpg"]
            return ["overall_index":n,"img":["original":original],"show_original_btn":1,"post_id":n+100,
                    "is_blocked_pic":n == 5 ? 1 : 0,"user_id":n]
        }
        var rules = FilterRules()
        rules.members["6"] = "blocked"
        return PhotoPage(Node(["pic_amount":6,"pic_list":rows]),filters:rules)
    }
    precondition(!album.merge(make([3]),anchor:anchor,previous:false) && !album.remote)
    precondition(album.merge(make([2,3,3,5,6]),anchor:anchor,previous:false))
    precondition(album.photos.count == 2 && album.photos[0].original.lastPathComponent == "o2.jpg")
    precondition(album.photos[0].preview?.lastPathComponent == "b2.jpg" && album.photos[0].postID == "102")
    precondition(anchor.position == 1 && album.photos[0].position == 2)
    precondition(context.params(album.photos[0],previous:true)["pic_index"] == "2")
    let unrelated = GalleryPhoto(id:"unrelated",position:4,original:anchor.original)
    precondition(!album.merge(make([1]),anchor:unrelated,previous:true) && !album.reachedStart)
    precondition(album.needsPrevious(album.photos[0]) && album.needsNext(album.photos[1]))
    precondition(album.merge(make([2,1]),anchor:anchor,previous:true))
    let edge = album.photos.last!
    precondition(album.merge(make([3,4,5,6]),anchor:edge,previous:false))
    precondition(album.photos.map(\.position) == [1,2,3,4] && album.reachedStart)
    let last = album.photos.last!
    precondition(!album.merge(make([4,5,6]),anchor:last,previous:false) && album.reachedEnd)
    // The same file can occur in different posts and twice within one reply.
    func copies(_ positions:[Int]) -> PhotoPage {
        let rows:[Object] = positions.map { n in
            ["overall_index":n,"img":["original":["id":"picture2","original_src":local]],
             "post_id":n < 3 ? 100+n : 103]
        }
        return PhotoPage(Node(["pic_amount":4,"pic_list":rows]),filters:FilterRules())
    }
    let repeated = copies([2,2,3,4])
    precondition(repeated.list.map(\.position) == [2,3,4])
    var selected = GalleryAlbum(links:[local,local],postID:"103")
    let late = selected.photos[1]
    precondition(late.id == "picture2" && selected.photos[0].key != late.key)
    precondition(selected.merge(repeated,anchor:late,previous:false))
    precondition(selected.photos[2].key == late.key && selected.photos[2].position == 4)
    let leading = selected.photos[0]
    precondition(selected.merge(copies([1,2]),anchor:leading,previous:true))
    precondition(selected.photos.map(\.postID) == ["101","102","103","103"])
    precondition(Set(selected.photos.map(\.key)).count == 4 && selected.photos.last?.key == late.key)
    var other = GalleryAlbum(links:[local],postID:"900")
    let otherAnchor = other.photos[0]
    precondition(!other.merge(repeated,anchor:otherAnchor,previous:false) && !other.remote)
    print("PASS: repeated image IDs retain their posts, positions and selection across page boundaries")
    let link = try Client.reportPage(Node(["data":["url":"https://tieba.baidu.com/report"]]))
    precondition(link.host == "tieba.baidu.com")
    for bad in ["https://baidu.com.example.org/r","https://user@tieba.baidu.com/r","file:///tmp/r","https://tieba.baidu.com:8080/"] {
        precondition((try? Client.reportPage(Node(["data":["url":bad]]))) == nil)
    }
    print("PASS: gallery pagination, deduplication, blocked photos, original links, anchors and report domains")
}
