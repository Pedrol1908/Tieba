import Combine
import SwiftUI
import WebKit
import PhotosUI
import UniformTypeIdentifiers
import ImageIO

@MainActor private final class BaiduLogin: NSObject, ObservableObject, WKNavigationDelegate {
    @Published var problem = ""
    @Published var pending = false
    @Published var available: Account?
    let web:WKWebView
    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        web = WKWebView(frame:.zero,configuration:config)
        super.init()
        web.navigationDelegate = self
        start()
    }
    func start() {
        problem = ""
        guard let url = URL(string:"https://wappass.baidu.com/passport?login&u=https%3A%2F%2Ftieba.baidu.com%2Findex%2Ftbwise%2Fmine") else { return }
        web.load(URLRequest(url:url))
    }
    func webView(_ webView:WKWebView, decidePolicyFor navigationAction:WKNavigationAction,
                 decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
        let url = navigationAction.request.url
        let host = url?.host?.lowercased() ?? ""
        let allowed = url?.scheme == "https" && (host == "baidu.com" || host.hasSuffix(".baidu.com") || host.hasSuffix(".bdstatic.com"))
        decisionHandler(allowed || url?.absoluteString == "about:blank" ? .allow : .cancel)
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) {
        if webView.url?.host == "tieba.baidu.com" { collect(false) }
    }
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) {
        if (error as NSError).code != NSURLErrorCancelled { problem = error.localizedDescription }
    }
    func collect(_ manual:Bool) {
        guard !pending else { return }
        problem = ""
        web.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self else { return }
            let valid = cookies.filter {
                let host = $0.domain.lowercased().trimmingCharacters(in:CharacterSet(charactersIn:"."))
                return ["baidu.com","tieba.baidu.com","tiebac.baidu.com"].contains(host) && !$0.value.isEmpty
            }
            func value(_ name:String) -> String { valid.first { $0.name.uppercased() == name }?.value ?? "" }
            let bduss = value("BDUSS").or(value("BDUSS_BFESS"))
            if !bduss.isEmpty {
                self.available = Account(bduss:bduss,stoken:value("STOKEN").or(value("STOKEN_BFESS")))
            } else if manual { self.problem = "尚未检测到登录状态，请先在百度页面完成登录。" }
        }
    }
}

private struct LoginBrowser:UIViewRepresentable {
    let web:WKWebView
    func makeUIView(context:Context) -> WKWebView { web }
    func updateUIView(_ uiView:WKWebView,context:Context) {}
}

struct LoginView:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @StateObject private var session = BaiduLogin()
    var body:some View {
        NavigationStack {
            VStack(spacing:0) {
                Text("在百度官方页面登录。应用仅将会话凭据保存到本机钥匙串。")
                    .font(.caption).foregroundStyle(.secondary).padding()
                if !session.problem.isEmpty {
                    Text(session.problem).font(.footnote).foregroundStyle(.red).padding(.horizontal)
                    Button("重新打开登录页") { session.start() }
                }
                LoginBrowser(web:session.web)
                if session.pending { ProgressView("正在确认登录状态").padding() }
            }.navigationTitle("百度账号登录").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("已登录") { session.collect(true) }.disabled(session.pending) }
            }
        }
        .task(id:session.available) {
            guard let a = session.available, !session.pending else { return }
            session.pending = true
            defer { session.pending = false }
            do {
                let client = Client(account:a,safe:true,useMirror:false,cuid:store.cuid,
                    configuration:store.client.configuration,activeTime:store.client.activeTime)
                let verified = try await client.validated()
                try Task.checkCancellation()
                try store.store(verified)
                dismiss()
            } catch {
                if !Task.isCancelled { session.problem = error.localizedDescription; session.available = nil }
            }
        }
    }
}

struct ImagePickerButton:View {
    let title:String, icon:String
    var limit = 1
    @Binding var busy:Bool
    @Binding var message:String
    let receive:@MainActor (Data) async throws -> Void
    @EnvironmentObject private var store:Store
    @State private var importing = false
    @State private var files = [URL]()
    @State private var picks = [PhotosPickerItem]()
    var body:some View {
        Group {
            if store.prefs.filePicker == true {
                Button(title,systemImage:icon) { importing = true }.buttonStyle(.borderless)
            } else {
                PhotosPicker(selection:$picks,maxSelectionCount:max(1,limit),selectionBehavior:.ordered,
                             matching:.images,preferredItemEncoding:.current) { Label(title,systemImage:icon) }
            }
        }
        .disabled(busy || limit < 1)
        .fileImporter(isPresented:$importing,allowedContentTypes:[.image],allowsMultipleSelection:limit > 1) { result in
            do {
                let urls = try result.get()
                guard urls.count <= limit else { throw Failure("最多还可添加 \(limit) 张图片") }
                files = urls
            } catch { message = error.localizedDescription }
        }
        .task(id:files) {
            guard !files.isEmpty else { return }
            busy = true; message = ""
            defer { busy = false; files = [] }
            do {
                for url in files {
                    let data = try await Self.contents(of:url)
                    try Task.checkCancellation()
                    try await receive(data)
                }
            } catch { if !Task.isCancelled { message = error.localizedDescription } }
        }
        .task(id:picks) {
            guard !picks.isEmpty else { return }
            busy = true; message = ""
            defer { busy = false; picks = [] }
            do {
                for pick in picks {
                    guard let data = try await pick.loadTransferable(type:Data.self) else { throw Failure("无法读取所选图片") }
                    try Task.checkCancellation()
                    try await receive(data)
                }
            } catch { if !Task.isCancelled { message = error.localizedDescription } }
        }
    }
    nonisolated private static func contents(of url:URL) async throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf:url,options:.mappedIfSafe)
    }
}

private struct Attachment:Identifiable {
    let id = UUID()
    let bytes:Data, width:Int, height:Int
    let preview:UIImage
    var unchanged = false
    static func sticker(_ item:SavedSticker) throws -> Attachment {
        let data = try Data(contentsOf:item.url)
        guard let ui = UIImage(data:data), let image = ui.cgImage else { throw Failure("无法读取收藏表情") }
        return Attachment(bytes:data,width:image.width,height:image.height,preview:ui)
    }
    static func decode(_ data:Data,maximum:Int = 2560,original:Bool = false,preserve:Bool = false) async throws -> Attachment {
        guard let src = CGImageSourceCreateWithData(data as CFData,nil) else { throw Failure("无法读取所选图片") }
        func thumbnail(_ size:Int) throws -> CGImage {
            let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceThumbnailMaxPixelSize:size,kCGImageSourceCreateThumbnailWithTransform:true]
            guard let image = CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary) else { throw Failure("无法解码所选图片") }
            return image
        }
        let limit = PictureUpload.limit(original:original)
        if original && preserve && data.count <= limit,
           let type = CGImageSourceGetType(src) as String?,
           [UTType.jpeg.identifier,UTType.png.identifier,UTType.gif.identifier].contains(type),
           let properties = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Int,let height = properties[kCGImagePropertyPixelHeight] as? Int,
           width > 0 && height > 0 {
            return Attachment(bytes:data,width:width,height:height,preview:UIImage(cgImage:try thumbnail(240)),unchanged:true)
        }
        for size in [maximum,1080] {
            try Task.checkCancellation()
            let image = try thumbnail(size)
            let ui = UIImage(cgImage:image)
            if let jpeg = ui.jpegData(compressionQuality:0.95),jpeg.count <= limit {
                return Attachment(bytes:jpeg,width:image.width,height:image.height,preview:UIImage(cgImage:try thumbnail(240)))
            }
        }
        throw Failure("图片无法转换到规定大小内")
    }
}

private struct ComposerImage:Identifiable {
    let standard:Attachment
    let high:Attachment
    var id:UUID { standard.id }

    // Keep only bounded encodings in this editor. Never save source files to the draft database.
    static func prepare(_ data:Data,preserve:Bool) async throws -> Self {
        let high = try await Attachment.decode(data,maximum:4096,original:true,preserve:preserve)
        try Task.checkCancellation()
        if !high.unchanged,max(high.width,high.height) <= 2560,high.bytes.count <= PictureUpload.limit(original:false) {
            return Self(standard:high,high:high)
        }
        let standard = try await Attachment.decode(data)
        return Self(standard:standard,high:high)
    }
    static func sticker(_ item:SavedSticker) throws -> Self {
        let file = try Attachment.sticker(item)
        return Self(standard:file,high:file)
    }
}

struct Composer:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var draft:Draft
    @State private var attachments:[ComposerImage] = []
    @State private var originalOverride:Bool?
    @State private var submission:Task<Void,Never>?
    @State private var working = false
    @State private var decoding = false
    @State private var confirm = false
    @State private var sent = false
    @State private var problem = ""
    @State private var progress = ""
    @State private var emojis = false
    @State private var selection:TextSelection?
    private var original:Bool { originalOverride ?? store.prefs.original }
    private var preserve:Bool { store.prefs.original && store.prefs.preserveImageFile == true }
    private var containsSource:Bool { original && preserve && attachments.contains { $0.high.unchanged } }
    private var maySubmit:Bool {
        !working && !sent && !decoding && !draft.titleTooLong && store.canWrite && !draft.uid.isEmpty && store.selected == draft.uid &&
        (!draft.text.clean.isEmpty || !attachments.isEmpty)
    }
    init(initial:Draft) {
        _draft = State(initialValue:initial)
        #if DEBUG && targetEnvironment(simulator)
        _emojis = State(initialValue:ProcessInfo.processInfo.environment["TIEBA_PREVIEW"] == "emotes")
        #endif
    }
    var body:some View {
        NavigationStack {
            Form {
                Section(draft.bar.barLabel) {
                    if draft.tid.isEmpty {
                        TextField("标题（可选）",text:$draft.title)
                            .accessibilityIdentifier("composer.title")
                        HStack(spacing:8) {
                            Text("\(draft.titleUnits)/\(Draft.titleLimit)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(draft.titleTooLong ? Color.red : Color.secondary)
                                .accessibilityIdentifier("composer.titleCount")
                            if draft.titleTooLong {
                                Text("标题超出 \(draft.titleUnits-Draft.titleLimit) 个字符，请缩短后再发布。")
                                    .font(.caption).foregroundStyle(.red)
                                    .accessibilityIdentifier("composer.titleOverflow")
                            }
                        }
                        Toggle("在个人主页隐藏",isOn:$draft.hidden)
                    }
                    TextEditor(text:$draft.text,selection:$selection).frame(minHeight:180)
                        .accessibilityIdentifier("composer.body")
                        .overlay(alignment:.topLeading) {
                            if draft.text.isEmpty { Text("写下想说的话…").foregroundStyle(.tertiary).padding(.vertical,8).padding(.horizontal,5).allowsHitTesting(false) }
                        }
                    HStack {
                        if draft.acceptsImages {
                            ImagePickerButton(title:"图片",icon:"photo.on.rectangle",limit:9-attachments.count,busy:$decoding,message:$problem,
                                              receive:addPhoto)
                        }
                        Button("表情",systemImage:"face.smiling") { emojis.toggle() }.buttonStyle(.borderless)
                            .accessibilityIdentifier("composer.emotes")
                        Spacer()
                        Text("\(draft.text.count) 字").font(.caption).foregroundStyle(.secondary)
                    }
                    if !attachments.isEmpty {
                        Toggle("本次上传请求保留原图",isOn:Binding(get:{ original },set:{ originalOverride = $0 }))
                            .accessibilityIdentifier("composer.original")
                        if containsSource {
                            Label("包含未处理的原文件，可能保留拍摄位置等信息。",systemImage:"exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        } else if original {
                            Text("将上传重新编码的图片，原文件上传须在设置中另行允许。")
                                .font(.caption).foregroundStyle(.secondary)
                                .accessibilityIdentifier("composer.reencoded")
                        }
                        photoStrip
                    }
                    if emojis {
                        EmoticonPanel(addCode:insert,allowStickers:draft.acceptsImages,addSticker:{ item in
                            guard draft.acceptsImages,attachments.count < 9,!decoding else { problem = "最多添加 9 张图片，请等待全部图片处理完毕。"; return }
                            do { attachments.append(try ComposerImage.sticker(item)) }
                            catch { problem = error.localizedDescription }
                        })
                    }
                }
                if store.prefs.useTail && !store.prefs.tail.isEmpty { Text(store.prefs.tail).foregroundStyle(.secondary) }
                if store.prefs.rememberDrafts { Text("退出时保留文字草稿，图片需重新选择。").font(.caption).foregroundStyle(.secondary) }
                if working || decoding { ProgressView(decoding ? "正在处理图片" : progress) }
                if !problem.isEmpty { Text(problem).foregroundStyle(.red).font(.footnote) }
            }.disabled(working)
            .navigationTitle(draft.label).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() }.disabled(working).accessibilityIdentifier("composer.close") }
                ToolbarItem(placement:.confirmationAction) {
                    Button("发布") { if store.prefs.warn || containsSource { confirm = true } else { send() } }
                        .disabled(!maySubmit).accessibilityIdentifier("composer.send")
                }
            }
        }
        .interactiveDismissDisabled(working)
        .confirmationDialog(containsSource ? "原文件可能包含拍摄位置等个人信息。确认上传并发布？" : "使用第三方客户端发布可能触发账号限制。确认发布？",isPresented:$confirm,titleVisibility:.visible) {
            Button("确认发布") { send() }
        }
        .task(id:draft) {
            do {
                try await Task.sleep(for:.milliseconds(500))
                try Task.checkCancellation()
                saveText()
            } catch {}
        }
        .onChange(of:phase) { _,state in if state != .active { saveText() } }
        .onDisappear { submission?.cancel(); saveText() }
        #if DEBUG && targetEnvironment(simulator)
        .task {
            guard ProcessInfo.processInfo.environment["TIEBA_PREVIEW"] == "composer", draft.uid.isEmpty,attachments.isEmpty else { return }
            decoding = true
            defer { decoding = false }
            do {
                for item in Emote.catalog.prefix(2) {
                    if let data = item.data { try await addPhoto(data) }
                }
            } catch { problem = error.localizedDescription }
        }
        #endif
    }
    private var photoStrip:some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(Array(attachments.enumerated()),id:\.element.id) { index,photo in
                    Image(uiImage:photo.standard.preview).resizable().scaledToFill().frame(width:86,height:86)
                        .clipped().clipShape(.rect(cornerRadius:10))
                        .overlay(alignment:.topTrailing) {
                            Button { attachments.removeAll { $0.id == photo.id } } label:{
                                Image(systemName:"xmark.circle.fill").frame(width:36,height:36).contentShape(.rect)
                            }
                            .buttonStyle(.borderless).foregroundStyle(Color.white, Color.black)
                            .accessibilityLabel("移除第 \(index+1) 张图片")
                            .accessibilityIdentifier("composer.remove.\(index)")
                        }
                }
            }
        }
    }
    private func addPhoto(_ data:Data) async throws {
        let photo = try await ComposerImage.prepare(data,preserve:preserve)
        try Task.checkCancellation()
        guard draft.acceptsImages,attachments.count < 9 else { throw Failure("最多添加 9 张图片") }
        attachments.append(photo)
    }
    private func saveText() {
        guard !sent,store.prefs.rememberDrafts,!draft.uid.isEmpty,store.selected == draft.uid else { return }
        store.saveDraft(draft)
    }
    func insert(_ text:String) {
        if let selection, case let .selection(range) = selection.indices {
            let offset = draft.text.distance(from:draft.text.startIndex,to:range.lowerBound)
            draft.text.replaceSubrange(range,with:text)
            let cursor = draft.text.index(draft.text.startIndex,offsetBy:min(draft.text.count,offset+text.count))
            self.selection = TextSelection(insertionPoint:cursor)
        } else { draft.text += text }
    }
    func send() {
        guard maySubmit else { return }
        saveText()
        let session = store.writeSession, client = store.client
        let requestOriginal = original, allowFile = preserve
        let tail = store.prefs.useTail ? store.prefs.tail : ""
        let watermark = store.prefs.watermark ?? .forum
        let photos = attachments.map { photo in
            requestOriginal && (!photo.high.unchanged || allowFile) ? photo.high : photo.standard
        }
        working = true; problem = ""
        submission = Task {
            defer { working = false; submission = nil }
            do {
                var tags = [String]()
                for (i,photo) in photos.enumerated() {
                    progress = "正在上传图片 \(i+1)/\(photos.count)"
                    let tag = try await client.upload(photo.bytes,width:photo.width,height:photo.height,bar:draft.bar,
                        original:requestOriginal,watermark:watermark) {
                        store.canWrite && store.writeSession == session && store.selected == draft.uid && (!photo.unchanged || preserve)
                    }
                    tags.append(tag)
                }
                try Task.checkCancellation()
                guard store.canWrite,store.writeSession == session,store.selected == draft.uid else { throw Failure("账号或安全模式已更改，已停止发布") }
                let content = try draft.content(pictures:tags,tail:tail)
                progress = "正在提交"
                let receipt = try await client.publish(draft,content:content)
                guard store.writeSession == session,store.selected == draft.uid else { return }
                sent = true
                store.drafts.removeAll { $0.id == draft.id }
                if let destination = draft.destination(afterPublishing:receipt.id) {
                    store.published = (destination,receipt.experience)
                }
                dismiss()
            } catch {
                saveText()
                problem = error.localizedDescription + " 如已提交，请先刷新核对再重试。"
            }
        }
    }
}

struct DraftsView:View {
    @EnvironmentObject var store:Store
    var body:some View {
        let values = store.drafts.filter { $0.uid == store.selected }
        List {
            ForEach(values) { item in
                Button { store.compose(item) } label:{
                    VStack(alignment:.leading,spacing:6) {
                        Text(item.title.or(item.label)).font(.headline)
                        Text(item.bar.barLabel + "  ·  " + item.text).lineLimit(3).foregroundStyle(.secondary)
                    }
                }.swipeActions {
                    Button("删除",role:.destructive) { store.drafts.removeAll { $0.id == item.id } }
                }
            }
        }.navigationTitle("草稿箱").overlay { if values.isEmpty { StatusView(message:"没有文字草稿") } }
    }
}

struct EditView:View {
    @EnvironmentObject var store:Store
    @State private var nick = ""
    @State private var intro = ""
    @State private var message = ""
    @State private var avatar:Attachment?
    @State private var cropping:Attachment?
    @State private var working = false
    @State private var original:Member?
    @State private var sex = 0
    @State private var decodingAvatar = false
    var body:some View {
        Form {
            TextField("昵称",text:$nick)
            Picker("性别",selection:$sex) {
                Text("未设置").tag(0)
                Text("男").tag(1)
                Text("女").tag(2)
            }
            TextField("个性签名",text:$intro,axis:.vertical).lineLimit(2...5)
            ImagePickerButton(title:"选择新头像",icon:"person.crop.circle",busy:$decodingAvatar,message:$message) { data in
                let item = try await Attachment.decode(data,maximum:2048)
                try Task.checkCancellation()
                cropping = item
            }
            if let avatar { Image(uiImage:avatar.preview).resizable().scaledToFill().frame(width:88,height:88).clipShape(Circle()) }
            if !message.isEmpty { Text(message).font(.footnote) }
            Button("保存修改") {
                guard let original, original.id == store.selected, !working else { return }
                working = true; message = ""
                let client = store.client
                Task {
                    defer { working = false }
                    do {
                        if nick.clean != original.name || intro != original.intro || sex != original.sex {
                            let fields = try Client.profileChange(original,name:nick,intro:intro,sex:sex)
                            _ = try await client.form("/c/c/profile/modify",fields)
                            message = "已保存资料"
                            self.original?.name = nick.clean; self.original?.intro = intro; self.original?.sex = sex
                            store.revision += 1
                        }
                        if let avatar, store.canWrite, store.selected == original.id {
                            try await client.uploadAvatar(avatar.bytes)
                            message = message.isEmpty ? "已保存头像" : "已保存资料和头像"
                            self.avatar = nil; store.revision += 1
                        }
                        await store.refreshAccount(force:true)
                    } catch { message += " " + error.localizedDescription }
                }
            }.disabled(!store.canWrite || original == nil || nick.clean.isEmpty || working || decodingAvatar ||
                       (avatar == nil && nick.clean == original?.name && intro == original?.intro && sex == original?.sex))
        }.disabled(working).navigationTitle("编辑资料")
        .task {
            do { let p = try await store.client.person(store.selected); nick = p.name; intro = p.intro; sex = p.sex; original = p }
            catch { message = error.localizedDescription }
        }
        .sheet(item:$cropping) { item in
            AvatarEditor(source:item) { avatar = $0 }
        }
    }
}

private struct AvatarEditor:View {
    let source:Attachment
    let apply:(Attachment)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var scale:CGFloat = 1
    @State private var shift = CGSize.zero
    @GestureState private var drag = CGSize.zero
    @State private var issue = ""
    @State private var full:UIImage?
    private func crop(_ side:CGFloat, _ delta:CGSize) -> CGRect {
        let offset = CGSize(width:shift.width + delta.width/side,height:shift.height + delta.height/side)
        return AvatarCrop(source:CGSize(width:CGFloat(source.width),height:CGFloat(source.height)),scale:scale,shift:offset).square
    }
    var body:some View {
        NavigationStack {
            VStack(spacing:20) {
                Text("拖动照片调整位置，圆圈内为头像预览。").font(.subheadline).foregroundStyle(.secondary)
                GeometryReader { box in
                    let side = max(1,min(box.size.width,box.size.height))
                    let rect = crop(side,drag)
                    let ratio = side / rect.width
                    ZStack(alignment:.topLeading) {
                        Image(uiImage:full ?? source.preview).resizable()
                            .frame(width:CGFloat(source.width)*ratio,height:CGFloat(source.height)*ratio)
                            .offset(x:-rect.minX*ratio,y:-rect.minY*ratio)
                    }.frame(width:side,height:side,alignment:.topLeading)
                    .clipShape(Circle()).contentShape(Circle())
                    .gesture(DragGesture().updating($drag) { value,state,_ in state = value.translation }
                        .onEnded { value in
                            let region = crop(side,value.translation)
                            shift = CGSize(width:(CGFloat(source.width)/2-region.midX)/region.width,
                                           height:(CGFloat(source.height)/2-region.midY)/region.height)
                        })
                    .frame(width:box.size.width,height:box.size.height)
                }.aspectRatio(1,contentMode:.fit)
                HStack {
                    Image(systemName:"minus.magnifyingglass")
                    Slider(value:$scale,in:1...4).accessibilityLabel("缩放头像")
                    Image(systemName:"plus.magnifyingglass")
                }
                Button("还原") { scale = 1; shift = .zero }
                if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            }.padding(24)
            .navigationTitle("裁切头像").navigationBarTitleDisplayMode(.inline)
            .task { full = UIImage(data:source.bytes) }
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("使用") { save() } }
            }
        }
    }
    private func save() {
        guard let image = full?.cgImage?.cropping(to:crop(1,.zero)) else { issue = "无法裁切头像"; return }
        let ui = UIImage(cgImage:image)
        let output = ui.preparingThumbnail(of:CGSize(width:1024,height:1024)) ?? ui
        guard let data = output.jpegData(compressionQuality:0.92), let cg = output.cgImage else { issue = "无法生成头像"; return }
        apply(Attachment(bytes:data,width:cg.width,height:cg.height,preview:output))
        dismiss()
    }
}
