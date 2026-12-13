import Foundation

struct GalleryContext {
    let tid, fid, name, postID:String
    let fromList, authorOnly:Bool
    init?(_ story:Story,fromList:Bool = false,authorOnly:Bool = false,postID:String = "") {
        guard story.tid.number > 0, story.fid.number > 0, !story.bar.isEmpty else { return nil }
        tid = story.tid; fid = story.fid; name = story.bar
        self.fromList = fromList; self.authorOnly = authorOnly
        self.postID = postID
    }
    func params(_ photo:GalleryPhoto,previous:Bool,initial:Bool = false) -> [String:String] {
        ["forum_id":fid,"kw":name,"tid":tid,"pic_id":photo.id,
         "pic_index":String(initial && !fromList ? 1 : photo.position),
         "obj_type":fromList ? "index" : "pb","page_name":"PB","q_type":"2",
         "prev":previous ? "10":"0","next":previous ? "0":"10",
         "scr_h":"2556","scr_w":"1179","not_see_lz":authorOnly ? "0":"1"]
    }
}

struct GalleryPhoto {
    // id is the server's file ID. Several floors can embed the same file.
    let id:String
    let position:Int
    let original:URL
    var preview:URL?
    var postID = ""
    var localPosition:Int?
    var key:String {
        if let localPosition { return "local:\(localPosition)" }
        return "thread:\(position):\(postID):\(id)"
    }
    static func validID(_ id:String) -> Bool {
        (8...128).contains(id.utf8.count) && id.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95 || $0 == 45
        }
    }
    static func localID(_ url:URL) -> String? {
        guard let host = url.host?.lowercased(), host.hasSuffix(".baidu.com") || host.hasSuffix(".bdimg.com"),
              url.path.hasPrefix("/forum/") else { return nil }
        let id = url.deletingPathExtension().lastPathComponent
        return validID(id) ? id : nil
    }
    static func read(_ row:Node,filters:FilterRules) -> Self? {
        let image = row["img"]["original"], id = image["id"].value
        guard validID(id), !row["is_blocked_pic"].yes, row["overall_index"].int > 0,
              let url = image.text("original_src","url","waterurl","big_cdn_src").secureURL else { return nil }
        var author = Member(row["author"])
        author.id = row["user_id"].value.or(author.id)
        author.username = row["user_name"].value.or(author.username)
        guard !filters.blocks(row.text("post_content","descr"),author) else { return nil }
        let preview = row["show_original_btn"].yes ? image["big_cdn_src"].value.secureURL : nil
        return Self(id:id,position:row["overall_index"].int,original:url,
                    preview:preview == url ? nil : preview,postID:row["post_id"].value)
    }
}

struct PhotoPage {
    let list:[GalleryPhoto]
    let total:Int
    init(_ data:Node,filters:FilterRules) {
        var positions = Set<Int>()
        list = data["pic_list"].list.compactMap { GalleryPhoto.read($0,filters:filters) }
            .filter { positions.insert($0.position).inserted }.sorted { $0.position < $1.position }
        total = max(data["pic_amount"].int,list.last?.position ?? 0)
    }
}

struct GalleryAlbum {
    private(set) var photos:[GalleryPhoto]
    private(set) var total:Int
    private(set) var remote = false
    private(set) var reachedStart = false
    private(set) var reachedEnd = false
    init(links:[String],postID:String = "") {
        photos = links.enumerated().compactMap { index,link -> GalleryPhoto? in
            guard let url = link.secureURL else { return nil }
            return GalleryPhoto(id:GalleryPhoto.localID(url) ?? "",position:index+1,original:url,
                                postID:postID,localPosition:index+1)
        }
        total = links.count
    }
    func needsPrevious(_ photo:GalleryPhoto) -> Bool {
        remote && photo.key == photos.first?.key && !reachedStart
    }
    func needsNext(_ photo:GalleryPhoto) -> Bool {
        remote && photo.key == photos.last?.key && !reachedEnd
    }
    // Keep the current tag stable during prepends and never replace a local
    // gallery with unrelated images when the server cannot find the anchor.
    @discardableResult
    mutating func merge(_ page:PhotoPage,anchor:GalleryPhoto,previous:Bool) -> Bool {
        if !remote {
            guard let source = photos.first(where:{ $0.key == anchor.key && $0.id == anchor.id }) else { return false }
            let matches = page.list.indices.filter { page.list[$0].id == anchor.id }
            let onPost = matches.filter { page.list[$0].postID == anchor.postID }
            let candidates = anchor.postID.number > 0 ? onPost : matches
            let occurrence = photos.prefix { $0.key != source.key }.filter { $0.id == source.id }.count
            guard candidates.indices.contains(occurrence) else { return false }
            let selected = candidates[occurrence]
            photos = page.list
            photos[selected].localPosition = source.localPosition
            remote = true
        } else {
            // The first tap can be item 1 in a reply but item 27 in the thread.
            // Re-resolve the ID in the current album before comparing global positions.
            guard let pivot = photos.first(where:{ $0.key == anchor.key && $0.id == anchor.id }) else { return false }
            let more = page.list.filter { previous ? $0.position < pivot.position : $0.position > pivot.position }
            let before = photos.count
            var positions = Set(photos.map(\.position))
            photos = (photos + more.filter { positions.insert($0.position).inserted }).sorted { $0.position < $1.position }
            if photos.count == before {
                if previous { reachedStart = true } else { reachedEnd = true }
                return false
            }
        }
        total = max(page.total,photos.last?.position ?? 0)
        if photos.first?.position == 1 { reachedStart = true }
        if photos.last?.position == total { reachedEnd = true }
        return true
    }
}

extension Client {
    func photoPage(_ context:GalleryContext,anchor:GalleryPhoto,previous:Bool,initial:Bool,
                   filters:FilterRules = FilterRules()) async throws -> PhotoPage {
        guard GalleryPhoto.validID(anchor.id) else { throw Failure("图片编号无效") }
        var fields = context.params(anchor,previous:previous,initial:initial)
        fields["user_id"] = account?.id
        let response = try await form("/c/f/pb/picpage",fields)
        let forum = response["forum"]["id"].value, thread = response["thread"].text("thread_id","tid")
        guard (forum.isEmpty || forum == context.fid), (thread.isEmpty || thread == context.tid) else {
            throw Failure("该图集不属于当前帖子")
        }
        return PhotoPage(response,filters:filters)
    }
}
