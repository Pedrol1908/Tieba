import SwiftUI

struct CommentView: View {
    let post:Comment
    let story:Story
    var highlight = false
    var parent = ""
    var authorOnly = false
    var immersive = false
    var open:()->Void = {}
    var refresh:()->Void = {}
    var compose:((Draft)->Void)?
    @EnvironmentObject var store:Store
    @State private var deleting = false
    @State private var reporting = false
    @State private var busy = false
    @State private var liked:Bool?
    @State private var errorText = ""
    private var isLiked:Bool { liked ?? post.liked }
    var children:[Comment] { post.children.filter { store.prefs.blacklist.display($0,nested:true) != .hidden } }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            if !immersive { authorHeader }
            if story.collected && story.mark == post.id {
                Label("收藏位置",systemImage:"bookmark.fill").font(.caption).foregroundStyle(.tint)
            }
            ContentView(parts:post.body,context:GalleryContext(story,authorOnly:authorOnly,postID:post.id),knownVideo:story.video)
            if post.video != story.video, let url = post.video.secureURL { PlayerView(url:url) }
            if !immersive {
                if parent.isEmpty && (post.count > 0 || !post.children.isEmpty) { replies }
                actions
            }
        }
        .padding(16).background(highlight ? store.prefs.accent.opacity(0.09) : Color.clear)
        .sheet(isPresented:$reporting) { ReportView(postID:post.id) }
        .alert(errorText,isPresented:Binding(get:{ !errorText.isEmpty },set:{ if !$0 { errorText = "" } })) { Button("好",role:.cancel) {} }
        .confirmationDialog(store.selected == post.author.id ? "确定删除这条回复？此操作不可撤销。" : "以楼主身份删除他人的回复？此操作不可撤销。",isPresented:$deleting,titleVisibility:.visible) {
            Button("删除回复",role:.destructive) {
                Task {
                    do { try await store.client.remove(story,post:post,nested:!parent.isEmpty); refresh() }
                    catch { errorText = error.localizedDescription }
                }
            }
        }
    }
    private var authorHeader:some View {
        HStack(spacing:9) {
            Button {
                if post.author.id.number > 0 { store.path.append(.profile(post.author.id)) }
            } label: {
                HStack(spacing:9) {
                    Avatar(portrait:post.author.portrait)
                    VStack(alignment:.leading,spacing:4) {
                        HStack(spacing:5) {
                            Text(displayName).font(.subheadline.bold()).lineLimit(1)
                            if !story.author.id.isEmpty && post.author.id == story.author.id { LabelPill(text:"楼主") }
                            if store.prefs.showLevel && post.author.level > 0 { LabelPill(text:"Lv.\(post.author.level)",color:.orange) }
                        }
                        Text(metadata).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }.buttonStyle(.plain)
            Spacer()
            menu
        }
    }
    private var replies:some View {
        VStack(alignment:.leading,spacing:8) {
            ForEach(children.prefix(3)) { child in
                if store.prefs.blacklist.display(child,nested:true) == .placeholder {
                    BlockNotice(text:"这条回复已被屏蔽")
                } else {
                    Button(action:open) {
                        Text("\(child.author.display)  \(child.text)")
                    }.buttonStyle(.plain).font(.subheadline).multilineTextAlignment(.leading).lineLimit(3)
                    let images = child.body.map(\.image).filter { !$0.isEmpty }
                    if !images.isEmpty && store.showPhotos {
                        PhotoGrid(links:images,context:GalleryContext(story,authorOnly:authorOnly,postID:child.id)).frame(maxWidth:240)
                    }
                }
            }
            Button("查看 \(max(post.count,post.children.count)) 条楼中楼 ›",action:open).font(.subheadline.weight(.medium))
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
        .background(Color(.secondarySystemBackground),in:RoundedRectangle(cornerRadius:13))
    }
    private var actions:some View {
        HStack(spacing:18) {
            Spacer()
            if store.canWrite {
                Button("回复",systemImage:"bubble.left") { reply() }
                Button {
                    vote(false)
                } label: {
                    let diff = isLiked == post.liked ? 0 : (isLiked ? 1 : -1)
                    let total = max(0,post.likes+diff)
                    if total > 0 { Label(total.brief,systemImage:isLiked ? "hand.thumbsup.fill":"hand.thumbsup") }
                    else { Image(systemName:isLiked ? "hand.thumbsup.fill":"hand.thumbsup") }
                }.disabled(busy)
            } else if post.likes > 0 { Label(post.likes.brief,systemImage:"hand.thumbsup").foregroundStyle(.secondary) }
        }.font(.footnote)
    }
    var displayName:String {
        let author = post.author
        if store.prefs.showUsername && !author.username.isEmpty && author.username != author.display {
            return author.display + " (@" + author.username + ")"
        }
        return author.display
    }
    var metadata:String {
        [post.floor > 0 ? "\(post.floor) 楼" : "",post.time.relative,store.prefs.showIP ? post.author.ip : ""]
            .filter { !$0.isEmpty }.joined(separator:"  ·  ")
    }
    var menu:some View {
        Menu {
            Button("复制内容",systemImage:"doc.on.doc") { UIPasteboard.general.string = post.text }
            if !post.author.id.isEmpty {
                Button("复制贴吧 ID",systemImage:"person.text.rectangle") { UIPasteboard.general.string = post.author.id }
                Button("屏蔽作者",systemImage:"eye.slash") { store.prefs.blacklist.members[post.author.id] = post.author.display }
            }
            if let url = "https://tieba.baidu.com/p/\(story.tid)?pid=\(post.id)#\(post.id)".secureURL { ShareLink(item:url) }
            if store.canWrite && post.id.number > 0 {
                Button(post.floor == 1 && parent.isEmpty ? "举报主题" : "举报这条回复",systemImage:"flag") { reporting = true }
            }
            if store.canWrite {
                Button("踩",systemImage:"hand.thumbsdown") { vote(true) }
                Button("收藏到此楼",systemImage:"bookmark") {
                    Task {
                        do { try await store.client.bookmark(story,mark:post.id); errorText = "已收藏到此楼"; refresh() }
                        catch { errorText = error.localizedDescription }
                    }
                }
                if post.canRemove(in:story,viewer:store.selected,nested:!parent.isEmpty) {
                    Button("删除回复",systemImage:"trash",role:.destructive) { deleting = true }
                }
            }
        } label: { Image(systemName:"ellipsis").padding(6).foregroundStyle(.secondary) }
    }
    func vote(_ down:Bool) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await store.client.agree(story,post:post.id,nested:!parent.isEmpty,undo:!down && isLiked,dislike:down)
                liked = down ? false : !isLiked
            } catch { errorText = error.localizedDescription }
        }
    }
    func reply() {
        let draft = Draft(fid:story.fid,bar:story.bar,tid:story.tid,pid:parent.or(post.id),
                            sub:parent.isEmpty ? "" : post.id,authorID:post.author.id,target:post.author.display,
                            portrait:post.author.portrait)
        if let compose { compose(draft) } else { store.compose(draft) }
    }
}

struct ReportView:View {
    let postID:String
    @EnvironmentObject private var store:Store
    @Environment(\.dismiss) private var dismiss
    @State private var page:BrowserPage?
    @State private var problem = ""
    @State private var attempt = 0
    var body:some View {
        Group {
            if let page { BrowserView(page:page).ignoresSafeArea() }
            else {
                NavigationStack {
                    VStack(spacing:16) {
                        if problem.isEmpty { ProgressView("正在打开百度举报页面") }
                        else { StatusView(message:problem,retry:{ attempt += 1 }) }
                        Text("仅打开官方页面，提交前请核对内容。可能需要在网页中重新登录。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }.padding()
                    .toolbar { Button("关闭") { dismiss() } }
                }
            }
        }
        .task(id:attempt) {
            guard page == nil else { return }
            let owner = store.selected
            problem = ""
            do {
                guard store.canWrite else { throw Failure("请先登录并关闭安全模式。") }
                let address = try await store.client.reportLink(postID:postID)
                try Task.checkCancellation()
                guard store.selected == owner,store.canWrite else { dismiss(); return }
                page = BrowserPage(url:address)
            } catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
    }
}

private enum Block {
    case text(Text), photos([Int]), audio(URL,Int,String), video(URL,URL?), page(String,URL)
}
struct ContentView: View {
    let parts:[Segment]
    var context:GalleryContext?
    @EnvironmentObject var store:Store
    @State private var gallery:GallerySelection?
    @State private var emotesLoaded = false
    @State private var browser:BrowserPage?
    @State private var width:CGFloat = 0
    @State private var saving = false
    @State private var result = ""
    var knownVideo = ""
    var photos:[Segment] { parts.filter { $0.image.secureURL != nil } }
    private var columns:Int { PhotoColumns.count(width:width) }
    private var blocks:[Block] {
        var out:[Block] = [], line = AttributedString(), pic = 0, group = [Int]()
        var richLine:Text?
        func append(_ text:Text) {
            if let start = richLine { richLine = Text("\(start)\(text)") } else { richLine = text }
        }
        func appendText() {
            if !line.characters.isEmpty { append(Text(line)); line = AttributedString() }
        }
        func flushText() {
            appendText()
            if let text = richLine { out.append(.text(text)); richLine = nil }
        }
        func flushPhotos() {
            if !group.isEmpty { out.append(.photos(group)); group = [] }
        }
        for p in parts {
            if p.image.secureURL != nil { flushText(); group.append(pic); pic += 1; continue }
            flushPhotos()
            if let audio = p.voice.secureURL { flushText(); out.append(.audio(audio,p.voiceSeconds,p.voiceAlternative)); continue }
            if let video = p.video.secureURL {
                flushText()
                if p.video != knownVideo { out.append(.video(video,p.videoCover.secureURL)) }
                continue
            }
            if let page = p.videoPage.secureURL { flushText(); out.append(.page(p.text.isEmpty ? "打开视频网页" : p.text,page)); continue }
            if !p.emote.isEmpty && store.prefs.showPictures,
               let icon = Emoticons.inline(p.emote,points:18 * store.prefs.fontScale) {
                appendText()
                append(Text(icon).baselineOffset(-3))
                continue
            }
            var rich = AttributedString(p.text.or(p.link))
            if p.uid.number > 0 { rich.link = URL(string:"tieba-lite://user/\(p.uid)") }
            else if let url = p.link.secureURL { rich.link = url }
            line.append(rich)
        }
        flushText()
        flushPhotos()
        return out
    }
    var body:some View {
        let _ = emotesLoaded
        let items = blocks
        let images = photos
        let links = images.map(\.image)
        VStack(alignment:.leading,spacing:9) {
            ForEach(items.indices,id:\.self) { i in
                switch items[i] {
                case let .text(text):
                    text.font(.system(size:17 * store.prefs.fontScale)).lineSpacing(5)
                        .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                        .environment(\.openURL,OpenURLAction { url in
                            if store.followURL(url) { return .handled }
                            if store.prefs.browser == 1, let safe = url.absoluteString.secureURL {
                                browser = BrowserPage(url:safe)
                                return .handled
                            }
                            return .systemAction
                        })
                case let .photos(group):
                    photoGroup(group,images:images,links:links)
                case let .audio(url,seconds,alternative):
                    PlayerView(url:url,audio:true,seconds:seconds,alternative:alternative.secureURL)
                case let .video(url,cover):
                    PlayerView(url:url,cover:cover)
                case let .page(title,url):
                    Button {
                        if store.prefs.browser == 1 { browser = BrowserPage(url:url) }
                        else { UIApplication.shared.open(url) }
                    } label: { Label(title,systemImage:"play.rectangle") }
                        .buttonStyle(.borderless).font(.subheadline)
                }
            }
        }.task(id:parts) {
            if store.showPhotos && parts.contains(where:{ !$0.emote.isEmpty }) {
                if await Emoticons.learn(parts) { emotesLoaded.toggle() }
            }
        }.background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { width = proxy.size.width }
                    .onChange(of:proxy.size.width) { _,value in width = value }
            }
        }.fullScreenCover(item:$gallery) { item in GalleryView(selection:item) }
        .sheet(item:$browser) { page in BrowserView(page:page).ignoresSafeArea() }
        .alert(result,isPresented:Binding(get:{ !result.isEmpty },set:{ if !$0 { result = "" } })) { Button("好",role:.cancel) {} }
    }
    @ViewBuilder private func photoGroup(_ group:[Int],images:[Segment],links:[String]) -> some View {
        if !store.showPhotos {
            Label("查看图片 \(group.count) 张",systemImage:"photo")
        } else if group.count == 1,let index = group.first,links.indices.contains(index) {
            Button { gallery = GallerySelection(links:links,index:index,context:context) } label: {
                let preview = images[index].preview.secureURL
                InlinePhoto(url:store.preferOriginal ? links[index].secureURL : (preview ?? links[index].secureURL))
            }.buttonStyle(.plain)
            .contextMenu { photoMenu(index,images:images,links:links) }
        } else {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:columns),spacing:4) {
                ForEach(group,id:\.self) { index in
                    if links.indices.contains(index) {
                        Button { gallery = GallerySelection(links:links,index:index,context:context) } label: {
                            let preview = images[index].preview.secureURL
                            RemoteImage(url:store.preferOriginal ? links[index].secureURL : (preview ?? links[index].secureURL),size:columns == 1 ? 900 : 420)
                                .aspectRatio(columns == 1 ? 1.4 : 1,contentMode:.fit)
                        }.buttonStyle(.plain)
                        .accessibilityLabel("图片 \(index+1)，共 \(links.count) 张")
                        .contextMenu { photoMenu(index,images:images,links:links) }
                    }
                }
            }.clipShape(.rect(cornerRadius:store.prefs.mediaCorner))
        }
    }
    @ViewBuilder private func photoMenu(_ index:Int,images:[Segment],links:[String]) -> some View {
        if links.indices.contains(index) {
            Button("保存当前图片",systemImage:"square.and.arrow.down") { saveAll([links[index]]) }
            let original = images[index].image.secureURL
            if let original, original.absoluteString != links[index] {
                Button("保存原图",systemImage:"arrow.down.circle") { saveAll([original.absoluteString]) }
            }
            Button("保存本楼全部图片",systemImage:"photo.stack") {
                saveAll(ThreadPictures.floor(parts,preferOriginal:store.preferOriginal).map(\.absoluteString))
            }
            if let original {
                Button("收藏为表情",systemImage:"face.smiling") {
                    Task {
                        do { try await SavedSticker.add(original); result = "已收藏到本机表情" }
                        catch { result = error.localizedDescription }
                    }
                }
            }
        }
    }
    private func saveAll(_ values:[String]) {
        guard !saving else { return }
        var seen = Set<String>(), urls = [URL]()
        for value in values {
            guard let url = value.secureURL, seen.insert(url.absoluteString).inserted else { continue }
            urls.append(url)
        }
        guard !urls.isEmpty else { result = "没有可保存的图片"; return }
        saving = true
        Task {
            defer { saving = false }
            var saved = 0
            for url in urls {
                do { try await Pictures.save(url); saved += 1 }
                catch {
                    result = saved > 0 ? "已保存 \(saved) 张，其余失败：\(error.localizedDescription)" : error.localizedDescription
                    return
                }
            }
            result = "已保存 \(saved) 张图片到相册"
        }
    }
}
private struct AnimatedPhoto:UIViewRepresentable {
    let image:UIImage
    func makeUIView(context:Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        view.setContentCompressionResistancePriority(.defaultLow,for:.vertical)
        return view
    }
    func updateUIView(_ view:UIImageView,context:Context) {
        if view.image !== image { view.image = image }
    }
}

private struct InlinePhoto:View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var store:Store
    @Environment(\.colorScheme) private var scheme
    var url:URL?
    @State private var image:UIImage?
    @State private var failed = false
    var body:some View {
        Group {
            if let image {
                if image.images != nil {
                    AnimatedPhoto(image:image).aspectRatio(image.size,contentMode:.fit).frame(maxHeight:640)
                } else { Image(uiImage:image).resizable().scaledToFit().frame(maxHeight:640) }
            }
            else if failed { Label("轻触载入原图",systemImage:"photo") }
            else { ProgressView().frame(height:140).frame(maxWidth:.infinity) }
        }.brightness(scheme == .dark && store.prefs.darkenImages ? -0.14 : 0)
        .clipShape(.rect(cornerRadius:store.prefs.mediaCorner)).task(id:url) {
            image = nil; failed = false
            guard let url else { return }
            do { image = try await Pictures.image(url,size:1200,animate:!reduceMotion) }
            catch { if !Task.isCancelled { failed = true } }
        }
    }
}

struct SubPostsView:View {
    let story:Story
    let parent:Comment
    let anchor:String
    let compose:(Draft)->Void
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State private var children = [Comment]()
    @State private var revealed = Set<String>()
    @State private var page = 0
    @State private var firstPage = 1
    @State private var retryPage = 1
    @State private var missing = false
    @State private var total = 1
    @State private var loading = false
    @State private var problem = ""
    var body:some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:0) {
                        VStack(alignment:.leading,spacing:10) {
                            MemberRow(user:parent.author)
                            ContentView(parts:parent.body,context:GalleryContext(story,postID:parent.id))
                        }.padding().frame(maxWidth:.infinity,alignment:.leading).background(Color(.secondarySystemBackground))
                        if missing { Text("目标回复不可见或已被屏蔽").font(.footnote).foregroundStyle(.secondary).padding() }
                        if firstPage > 1 {
                            Button("加载上一页") { Task { await fetch(firstPage-1,prepend:true) } }
                                .disabled(loading).padding().frame(maxWidth:.infinity)
                        }
                        ForEach(children) { child in
                            switch store.prefs.blacklist.display(child,nested:true,revealed:revealed.contains(child.id)) {
                            case .hidden: EmptyView()
                            case .placeholder:
                                if store.prefs.blacklist.hidesAuthor(child.author) {
                                    BlockNotice(text:"这条回复的作者已被屏蔽").padding(.horizontal).id(child.id)
                                } else {
                                    Button("这条回复已按关键词折叠，点此查看",systemImage:"eye.slash") {
                                        revealed.insert(child.id)
                                    }.font(.footnote).padding().id(child.id)
                                }
                            case .visible:
                                CommentView(post:child,story:story,highlight:child.id == anchor,parent:parent.id,refresh:{ Task { await fetch(1,reset:true) } },compose:compose)
                                    .id(child.id)
                                Divider()
                            }
                        }
                        if loading { ProgressView().padding().frame(maxWidth:.infinity) }
                        else if !problem.isEmpty { StatusView(message:problem,retry:{ Task { await fetch(retryPage,reset:page == 0,prepend:retryPage < firstPage) } }) }
                        else if page < total { MoreButton(key:String(page)) { Task { await fetch(page+1) } } }
                        else if children.isEmpty { StatusView(message:"暂无回复") }
                    }
                }.refreshable { await fetch(1,reset:true) }
                .task {
                    await fetch(1,reset:true)
                    if !anchor.isEmpty && !missing {
                        try? await Task.sleep(for:.milliseconds(140))
                        if !Task.isCancelled { proxy.scrollTo(anchor,anchor:.top) }
                    }
                }
            }
            .navigationTitle("\(parent.floor) 楼的回复").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } } }
        }
        .onChange(of:store.path) { _,_ in dismiss() }
    }
    func fetch(_ pn:Int,reset:Bool = false,prepend:Bool = false) async {
        guard !loading else { return }
        loading = true; problem = ""
        defer { loading = false }
        do {
            let data = try await store.client.subcomments(story,post:parent.id,sub:reset ? anchor:"",page:pn)
            try Task.checkCancellation()
            if prepend {
                children = (data.children+children).unique()
                firstPage = data.current < firstPage ? data.current : 1
                return
            }
            let previous = children.count
            if reset {
                firstPage = data.current
                children = data.children
                missing = !anchor.isEmpty && !children.contains { $0.id == anchor && store.prefs.blacklist.display($0,nested:true) != .hidden }
            } else { children = (children+data.children).unique() }
            page = data.current
            total = data.children.isEmpty || (!reset && children.count == previous) ? page : data.total
        } catch { if !Task.isCancelled { retryPage = pn; problem = error.localizedDescription } }
    }
}
