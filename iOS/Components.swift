import SwiftUI
import AVKit
import Photos
import ImageIO

struct DisplayMenu: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        Menu {
            if store.tab == .forums {
                Toggle("进吧多列布局",isOn:Binding(get:{ store.prefs.forumGrid ?? false },set:{ store.prefs.forumGrid = $0 }))
                Toggle("最近访问",isOn:$store.prefs.showRecent)
                Picker("关注的吧排序",selection:$store.prefs.barSort) {
                    Text("热度").tag(0); Text("最新").tag(1); Text("等级").tag(2); Text("名称").tag(3)
                }
            } else {
                Picker("排版",selection:$store.prefs.twoColumns) {
                    Label("单列",systemImage:"rectangle.grid.1x2").tag(false)
                    Label("双列",systemImage:"square.grid.2x2").tag(true)
                }
                Toggle("紧凑模式",isOn:$store.prefs.compact)
                Toggle("显示图片",isOn:$store.prefs.showPictures)
            }
            Divider()
            Button("浏览历史",systemImage:"clock") { store.path.append(.history) }
            Button("屏蔽管理",systemImage:"eye.slash") { store.path.append(.filters) }
            Button("设置",systemImage:"gearshape") { store.path.append(.settings) }
        } label: { Image(systemName:"ellipsis") }.accessibilityLabel("显示与设置")
    }
}

struct BlockNotice:View {
    let text:String
    var body:some View {
        Label(text,systemImage:"eye.slash").font(.footnote).foregroundStyle(.secondary)
            .frame(maxWidth:.infinity,alignment:.leading).padding(12)
            .background(Color(.secondarySystemFill),in:.rect(cornerRadius:12))
    }
}

struct StatusView: View {
    let message: String
    var compact = false
    var retry: (() -> Void)?
    var body: some View {
        VStack(spacing:12) {
            Image(systemName:retry == nil ? "tray" : "exclamationmark.icloud")
                .font(compact ? .title3 : .largeTitle).foregroundStyle(.secondary)
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let retry { Button("重新加载",action:retry).buttonStyle(.bordered) }
        }.frame(maxWidth:.infinity).padding(.vertical,compact ? 12 : 48).padding(.horizontal)
    }
}

struct MoreButton: View {
    @EnvironmentObject var store: Store
    let key: String
    let load: () -> Void
    var body: some View {
        Button("加载更多",action:load).frame(maxWidth:.infinity).padding()
            .onAppear { if store.prefs.autoLoad { load() } }.id(key)
    }
}

struct LabelPill: View {
    var text:String
    var color:Color = .accentColor
    var body: some View {
        Text(text).font(.caption2.bold()).foregroundStyle(color).padding(.horizontal,6).padding(.vertical,3)
            .background(color.opacity(0.11),in:.capsule)
    }
}

struct Strip: View {
    var titles:[String]
    @Binding var index:Int
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing:18) {
                ForEach(titles.indices,id:\.self) { i in
                    Button {
                        withAnimation(.snappy) { index = i }
                    } label: {
                        VStack(spacing:6) {
                            Text(titles[i]).font(.headline).foregroundStyle(index == i ? Color.primary : .secondary)
                            Capsule().fill(index == i ? Color.accentColor : .clear).frame(width:22,height:3)
                        }.padding(.top,9)
                    }.accessibilityAddTraits(index == i ? .isSelected : [])
                    .accessibilityIdentifier("strip." + titles[i])
                }
            }.padding(.horizontal,18)
        }.scrollIndicators(.hidden)
    }
}

enum Pictures {
    static let thumbnails = NSCache<NSString,UIImage>()
    static func data(_ url:URL) async throws -> Data {
        var request = URLRequest(url:url,cachePolicy:.returnCacheDataElseLoad,timeoutInterval:18)
        if url.host?.hasSuffix(".baidu.com") == true { request.setValue("https://tieba.baidu.com/",forHTTPHeaderField:"Referer") }
        request.httpShouldHandleCookies = false
        let (bytes,response) = try await URLSession.shared.data(for:request)
        guard let status = response as? HTTPURLResponse,(200..<300).contains(status.statusCode),
              bytes.count <= 64 * 1024 * 1024 else { throw Failure("图片下载失败") }
        return bytes
    }
    static func image(_ url:URL, size:Int, animate:Bool = false) async throws -> UIImage {
        let key = "\(url)|\(size)" as NSString
        if !animate, let cached = thumbnails.object(forKey:key) { return cached }
        let bytes = try await data(url)
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(bytes as CFData,nil) else { throw Failure("无法读取图片") }
        if animate, let movie = try animation(source,size:size) { return movie }
        let opts: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true, kCGImageSourceThumbnailMaxPixelSize:size,
                                    kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source,0,opts as CFDictionary) else { throw Failure("无法解码图片") }
        let result = UIImage(cgImage:cg)
        if size <= 1200 {
            thumbnails.totalCostLimit = 48 * 1024 * 1024
            thumbnails.setObject(result,forKey:key,cost:cg.bytesPerRow*cg.height)
        }
        return result
    }
    // Bound decoded memory, even for images with many frames. Larger files show the poster.
    private static func animation(_ source:CGImageSource, size:Int) throws -> UIImage? {
        let count = CGImageSourceGetCount(source)
        guard (2...200).contains(count),
              let kind = CGImageSourceGetType(source) as String?,
              ["com.compuserve.gif","public.png","org.webmproject.webp"].contains(kind) else { return nil }
        let budget = 28 * 1024 * 1024
        let dimension = min(size, Int(sqrt(Double(budget / count / 4))))
        let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:dimension,kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceShouldCacheImmediately:true]
        var frames:[UIImage] = [], seconds = 0.0, memory = 0
        for index in 0..<count {
            try Task.checkCancellation()
            guard let frame = CGImageSourceCreateThumbnailAtIndex(source,index,options as CFDictionary) else { return nil }
            memory += frame.bytesPerRow * frame.height
            if memory > budget { return nil }
            let fields = CGImageSourceCopyPropertiesAtIndex(source,index,nil) as? [String:Any]
            let meta = (fields?["{GIF}"] ?? fields?["{PNG}"] ?? fields?["{WebP}"]) as? [String:Any]
            let delay = (meta?["UnclampedDelayTime"] ?? meta?["DelayTime"]) as? Double ?? 0.1
            let duration = (0.02...10).contains(delay) ? delay : 0.1
            let repeatCount = min(100,max(1,Int((duration / 0.02).rounded())))
            frames.append(contentsOf:repeatElement(UIImage(cgImage:frame),count:repeatCount))
            seconds += duration
        }
        return UIImage.animatedImage(with:frames,duration:seconds)
    }
    static func save(_ url:URL) async throws {
        let bytes = try await data(url)
        let status = await PHPhotoLibrary.requestAuthorization(for:.addOnly)
        guard status == .authorized || status == .limited else { throw Failure("请在系统设置中允许添加到相册") }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with:.photo,data:bytes,options:nil)
        }
    }
}

struct RemoteImage: View {
    var url:URL?
    var size = 640
    var icon = "photo"
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject var store:Store
    @State private var loaded:UIImage?
    @State private var failed = false
    private var requested:URL? { store.showPhotos ? url : nil }
    var body: some View {
        Color(.tertiarySystemFill).overlay {
            if let loaded { Image(uiImage:loaded).resizable().scaledToFill() }
            else if failed || requested == nil || icon != "photo" { Image(systemName:icon).foregroundStyle(.secondary) }
            else { ProgressView().controlSize(.small) }
        }.clipped().brightness(scheme == .dark && store.prefs.darkenImages ? -0.14 : 0).task(id:requested) {
            loaded = nil; failed = false
            guard let url = requested else { return }
            do {
                let image = try await Pictures.image(url,size:size)
                try Task.checkCancellation()
                loaded = image
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}
struct Avatar: View {
    var portrait:String
    var size:CGFloat = 36
    var body: some View {
        RemoteImage(url:portrait.portraitURL,size:200,icon:"person.fill")
            .frame(width:size,height:size).clipShape(Circle())
    }
}

struct GallerySelection: Identifiable {
    let id = UUID()
    var links:[String]
    var index:Int
    var context:GalleryContext?
}
struct PhotoGrid: View {
    var links:[String]
    var maximum = 3
    var context:GalleryContext?
    var previews:[String:String] = [:]
    var collapsed = false
    @EnvironmentObject private var store:Store
    @State private var selection:GallerySelection?
    var body: some View {
        let n = min(links.count,maximum)
        if n > 0 && (collapsed || !store.showPhotos) {
            Button("查看 \(links.count) 张图片",systemImage:"photo.on.rectangle") {
                selection = GallerySelection(links:links,index:0,context:context)
            }.buttonStyle(.borderless)
            .accessibilityIdentifier("photos.openCollapsed")
            .fullScreenCover(item:$selection) { selection in GalleryView(selection:selection) }
        } else if n > 0 {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:min(n,3)),spacing:4) {
                ForEach(0..<n,id:\.self) { i in
                    Button { selection = GallerySelection(links:links,index:i,context:context) } label: {
                        let source = store.preferOriginal ? links[i] : (previews[links[i]] ?? links[i])
                        RemoteImage(url:source.secureURL,size:n == 1 ? 1050 : 512)
                            .aspectRatio(n == 1 ? 1.8 : 1,contentMode:.fit)
                            .overlay(alignment:.bottomTrailing) {
                                if i == n-1 && links.count > n {
                                    Text("+\(links.count-n)").font(.caption.bold()).foregroundStyle(.white)
                                        .padding(6).background(.black.opacity(0.55),in:Capsule()).padding(7)
                                }
                            }
                    }.buttonStyle(.plain).accessibilityLabel("图片 \(i+1)，共 \(links.count) 张")
                }
            }.clipShape(RoundedRectangle(cornerRadius:store.prefs.mediaCorner))
            .fullScreenCover(item:$selection) { selection in GalleryView(selection:selection) }
        }
    }
}

private struct ZoomImage: UIViewRepresentable {
    let image:UIImage
    final class Coordinator: NSObject, UIScrollViewDelegate {
        let photo = UIImageView()
        func viewForZooming(in scrollView:UIScrollView) -> UIView? { photo }
        @objc func doubleTap(_ gesture:UITapGestureRecognizer) {
            guard let scroll = gesture.view as? UIScrollView else { return }
            if scroll.zoomScale > 1 { scroll.setZoomScale(1,animated:true); return }
            let pt = gesture.location(in:photo), w = scroll.bounds.width/3, h = scroll.bounds.height/3
            scroll.zoom(to:CGRect(x:pt.x-w/2,y:pt.y-h/2,width:w,height:h),animated:true)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context:Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.minimumZoomScale = 1; scroll.maximumZoomScale = 6
        scroll.delegate = context.coordinator
        let photo = context.coordinator.photo
        photo.image = image; photo.contentMode = .scaleAspectFit
        photo.frame = scroll.bounds; photo.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        scroll.addSubview(photo)
        let tap = UITapGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.doubleTap(_:)))
        tap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(tap)
        return scroll
    }
    func updateUIView(_ view:UIScrollView,context:Context) { context.coordinator.photo.image = image }
}
private struct FullPhoto: View {
    var url:URL
    let dim:Bool
    @State private var image:UIImage?
    @State private var problem = ""
    @State private var reload = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Group {
            if let image { ZoomImage(image:image).brightness(dim ? -0.14 : 0) }
            else if !problem.isEmpty { StatusView(message:problem,retry:{ reload += 1 }) }
            else { ProgressView() }
        }.task(id:reload) {
            do { problem = ""; image = try await Pictures.image(url,size:5000,animate:!reduceMotion) }
            catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
    }
}
struct GalleryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store:Store
    let context:GalleryContext?
    @State private var album:GalleryAlbum
    @State private var focus:String
    @State private var originals = Set<String>()
    @State private var fetching = false
    @State private var retry = 0
    @State private var failed = false
    @State private var result = ""
    @State private var saving = false
    init(selection:GallerySelection) {
        let photos = GalleryAlbum(links:selection.links,postID:selection.context?.postID ?? "")
        _album = State(initialValue:photos)
        _focus = State(initialValue:photos.photos.first(where:{ $0.position == selection.index+1 })?.key ?? photos.photos.first?.key ?? "")
        context = selection.context
    }
    private var current:GalleryPhoto? { album.photos.first(where:{ $0.key == focus }) }
    private func displayed(_ photo:GalleryPhoto) -> URL {
        store.preferOriginal || originals.contains(photo.id) ? photo.original : (photo.preview ?? photo.original)
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if album.photos.isEmpty { Text("没有可用的图片").foregroundStyle(.secondary) }
            else {
                TabView(selection:$focus) {
                    ForEach(album.photos,id:\.key) { photo in
                        FullPhoto(url:displayed(photo),dim:scheme == .dark && store.prefs.darkenImages)
                            .id(photo.key + displayed(photo).absoluteString).tag(photo.key)
                            .onLongPressGesture { save(photo.original) }
                    }
                }.tabViewStyle(.page(indexDisplayMode:.never))
            }
        }.safeAreaInset(edge:.top) {
            HStack {
                Button("关闭",systemImage:"xmark") { dismiss() }.labelStyle(.iconOnly)
                    .accessibilityIdentifier("gallery.close")
                Spacer()
                if let current {
                    Text("\(current.position) / \(album.total)").monospacedDigit().accessibilityIdentifier("gallery.position")
                }
                Spacer()
                if let url = current?.original {
                    Button("收藏表情",systemImage:"face.smiling") {
                        guard !saving else { return }
                        saving = true
                        Task {
                            defer { saving = false }
                            do { try await SavedSticker.add(url); result = "已收藏到本机表情" }
                            catch { result = error.localizedDescription }
                        }
                    }.labelStyle(.iconOnly).disabled(saving)
                    ShareLink(item:url).labelStyle(.iconOnly)
                    Button("保存图片",systemImage:"square.and.arrow.down") { save(url) }
                        .labelStyle(.iconOnly).disabled(saving)
                }
            }.padding().foregroundStyle(.white)
        }.safeAreaInset(edge:.bottom) {
            if let current {
                HStack(spacing:16) {
                    if fetching { ProgressView().controlSize(.small) }
                    if failed {
                        Button("重新加载图集",systemImage:"arrow.clockwise") { retry += 1 }
                    }
                    if current.preview != nil && !store.preferOriginal && !originals.contains(current.id) {
                        Button("查看原图") { originals.insert(current.id) }
                    }
                    if let context, current.postID.number > 0 {
                        Button("查看楼层") {
                            dismiss()
                            store.path.append(.thread(context.tid,current.postID))
                        }
                    }
                }.font(.footnote).buttonStyle(.bordered).tint(.white).padding(.bottom,6)
            }
        }.environment(\.colorScheme,.dark)
        .task(id:"\(focus)/\(retry)") { await expand() }
        .alert(result,isPresented:Binding(get:{ !result.isEmpty },set:{ if !$0 { result = "" } })) { Button("好",role:.cancel) {} }
    }
    func expand() async {
        fetching = false; failed = false
        guard let context,let anchor = current,GalleryPhoto.validID(anchor.id) else { return }
        let owner = store.selected
        let previous = album.needsPrevious(anchor)
        guard !album.remote || previous || album.needsNext(anchor) else { return }
        fetching = true
        defer { if !Task.isCancelled { fetching = false } }
        do {
            let page = try await store.client.photoPage(context,anchor:anchor,previous:previous,
                initial:!album.remote,filters:store.prefs.blacklist)
            try Task.checkCancellation()
            guard focus == anchor.key, owner == store.selected else { return }
            let initial = !album.remote
            album.merge(page,anchor:anchor,previous:previous)
            if initial, let start = album.photos.first, album.needsPrevious(anchor) {
                let earlier = try await store.client.photoPage(context,anchor:start,
                    previous:true,initial:false,filters:store.prefs.blacklist)
                try Task.checkCancellation()
                guard focus == anchor.key, owner == store.selected else { return }
                album.merge(earlier,anchor:start,previous:true)
            }
        } catch { if !Task.isCancelled { failed = true } }
    }
    func save(_ url:URL) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do { try await Pictures.save(url); result = "已保存到相册" }
            catch { result = error.localizedDescription }
        }
    }
}

struct PlayerView: View {
    var url:URL
    var audio = false
    var seconds = 0
    var cover:URL?
    var alternative:URL?
    @EnvironmentObject private var store:Store
    @State private var player:AVPlayer?
    @State private var attempt = 0
    @State private var problem = ""
    var body: some View {
        Group {
            if let player {
                VideoPlayer(player:player).onDisappear { player.pause() }
            } else {
                VStack(spacing:6) {
                    Button { open() } label: {
                        ZStack {
                            if let cover { RemoteImage(url:cover,size:640).overlay(Color.black.opacity(0.25)) }
                            Label(label,systemImage:audio ? "waveform" : "play.circle.fill")
                                .font(.headline).foregroundStyle(.white)
                        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(.black.opacity(0.77))
                    }.buttonStyle(.plain).accessibilityIdentifier(audio ? "voice.play" : "video.play")
                    if !problem.isEmpty { Text(problem).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }.frame(height:audio ? 72 : 224).clipShape(RoundedRectangle(cornerRadius:audio ? 13 : store.prefs.mediaCorner))
    }
    private var label:String {
        guard audio else { return "播放视频" }
        return seconds > 0 ? "播放语音 · \(seconds) 秒" : "播放语音"
    }
    private func open() {
        problem = ""
        let source = attempt == 0 ? url : (alternative ?? url)
        let item = AVPlayerItem(url:source)
        let p = AVPlayer(playerItem:item)
        player = p
        p.play()
        Task { @MainActor in
            try? await Task.sleep(for:.seconds(4))
            guard player === p,item.status == .failed else { return }
            player = nil
            if attempt == 0,alternative != nil {
                attempt = 1
                open()
            } else { problem = audio ? "语音加载失败，请重试。" : "视频加载失败，请重试。" }
        }
    }
}

struct BarRow: View {
    var bar:Bar
    var showDetails = true
    var body: some View {
        HStack(spacing:12) {
            RemoteImage(url:bar.avatar.secureURL,size:180,icon:"number")
                .frame(width:46,height:46).clipShape(RoundedRectangle(cornerRadius:14))
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text(bar.name.barLabel).font(.headline).lineLimit(1)
                    if bar.level > 0 { LabelPill(text:"Lv.\(bar.level)") }
                }
                if showDetails && bar.members > 0 {
                    Text("关注 \(bar.members.brief)  ·  帖子 \(bar.posts.brief)").font(.caption).foregroundStyle(.secondary)
                } else if showDetails && !bar.summary.isEmpty { Text(bar.summary).lineLimit(1).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if bar.signed { Image(systemName:"checkmark.circle.fill").foregroundStyle(.green) }
        }.padding(.vertical,3).contentShape(Rectangle())
    }
}
struct MemberRow: View {
    var user:Member
    var body: some View {
        HStack(spacing:12) {
            Avatar(portrait:user.portrait,size:44)
            VStack(alignment:.leading,spacing:4) {
                Text(user.display).font(.headline)
                Text(user.intro.or(user.badge).or("UID \(user.id)")).foregroundStyle(.secondary).font(.caption).lineLimit(2)
            }
        }.padding(.vertical,3)
    }
}
