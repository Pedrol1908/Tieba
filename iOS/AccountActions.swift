import Combine
import SwiftUI
import WebKit
import PhotosUI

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
                let client = Client(account:a,safe:true,useMirror:false,cuid:store.cuid)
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

private struct Attachment:Identifiable {
    let id = UUID()
    let bytes:Data, width:Int, height:Int
    let preview:UIImage
    static func sticker(_ item:SavedSticker) throws -> Attachment {
        let data = try Data(contentsOf:item.url)
        guard let ui = UIImage(data:data), let image = ui.cgImage else { throw Failure("无法读取收藏表情") }
        return Attachment(bytes:data,width:image.width,height:image.height,preview:ui)
    }
    static func decode(_ item:PhotosPickerItem, maximum:Int = 2560) async throws -> Attachment {
        guard let data = try await item.loadTransferable(type:Data.self),
              let src = CGImageSourceCreateWithData(data as CFData,nil) else { throw Failure("无法读取所选图片") }
        let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:maximum,kCGImageSourceCreateThumbnailWithTransform:true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary) else { throw Failure("无法解码所选图片") }
        let ui = UIImage(cgImage:image)
        guard let jpeg = ui.jpegData(compressionQuality:0.89) else { throw Failure("无法转换图片") }
        return Attachment(bytes:jpeg,width:image.width,height:image.height,preview:ui.preparingThumbnail(of:CGSize(width:240,height:240)) ?? ui)
    }
}

struct Composer:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State private var draft:Draft
    @State private var picks:[PhotosPickerItem] = []
    @State private var attachments:[Attachment] = []
    @State private var working = false
    @State private var decoding = false
    @State private var confirm = false
    @State private var sent = false
    @State private var problem = ""
    @State private var progress = ""
    @State private var emojis = false
    @State private var selection:TextSelection?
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
                        Toggle("在个人主页隐藏",isOn:$draft.hidden)
                    }
                    TextEditor(text:$draft.text,selection:$selection).frame(minHeight:180)
                        .overlay(alignment:.topLeading) {
                            if draft.text.isEmpty { Text("写下想说的话…").foregroundStyle(.tertiary).padding(.vertical,8).padding(.horizontal,5).allowsHitTesting(false) }
                        }
                    HStack {
                        PhotosPicker(selection:$picks,maxSelectionCount:max(1,9-attachments.count),matching:.images) {
                            Label("图片",systemImage:"photo.on.rectangle")
                        }.disabled(attachments.count >= 9 || decoding)
                        Button("表情",systemImage:"face.smiling") { emojis.toggle() }.buttonStyle(.borderless)
                        Spacer()
                        Text("\(draft.text.count) 字").font(.caption).foregroundStyle(.secondary)
                    }
                    if emojis {
                        EmoticonPanel(addCode:insert,addSticker:{ item in
                            guard attachments.count < 9, !decoding else { problem = "最多添加 9 张图片，请等待全部图片处理完毕。"; return }
                            do { attachments.append(try Attachment.sticker(item)) }
                            catch { problem = error.localizedDescription }
                        })
                    }
                    if !attachments.isEmpty {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(attachments) { photo in
                                    Image(uiImage:photo.preview).resizable().scaledToFill().frame(width:86,height:86)
                                        .clipped().clipShape(.rect(cornerRadius:10))
                                        .overlay(alignment:.topTrailing) {
                                            Button { attachments.removeAll { $0.id == photo.id } } label:{ Image(systemName:"xmark.circle.fill") }
                                                .buttonStyle(.borderless).foregroundStyle(Color.white, Color.black)
                                        }
                                }
                            }
                        }
                    }
                }
                if store.prefs.useTail && !store.prefs.tail.isEmpty { Text(store.prefs.tail).foregroundStyle(.secondary) }
                if store.prefs.rememberDrafts { Text("退出时保留文字草稿，图片需重新选择。").font(.caption).foregroundStyle(.secondary) }
                if working || decoding { ProgressView(decoding ? "正在处理图片" : progress) }
                if !problem.isEmpty { Text(problem).foregroundStyle(.red).font(.footnote) }
            }.disabled(working)
            .navigationTitle(draft.label).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() }.disabled(working) }
                ToolbarItem(placement:.confirmationAction) {
                    Button("发布") { if store.prefs.warn { confirm = true } else { send() } }
                        .disabled(working || decoding || !store.canWrite || (draft.text.clean.isEmpty && attachments.isEmpty))
                }
            }
        }
        .interactiveDismissDisabled(working)
        .confirmationDialog("使用第三方客户端发布可能触发账号限制。确认发布？",isPresented:$confirm,titleVisibility:.visible) {
            Button("确认发布") { send() }
        }
        .task(id:picks) {
            guard !picks.isEmpty else { return }
            decoding = true
            defer { decoding = false; picks = [] }
            do {
                for item in picks.prefix(max(0,9-attachments.count)) {
                    attachments.append(try await Attachment.decode(item,maximum:store.prefs.original ? 4096 : 2560))
                }
            } catch { problem = error.localizedDescription }
        }
        .onDisappear { if !sent && store.prefs.rememberDrafts { store.saveDraft(draft) } }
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
        guard !working && store.canWrite && draft.uid == store.selected else { return }
        working = true; problem = ""
        Task {
            defer { working = false }
            do {
                let client = store.client
                var content = draft.text.clean
                for (i,photo) in attachments.enumerated() {
                    progress = "正在上传图片 \(i+1)/\(attachments.count)"
                    content += try await client.upload(photo.bytes,width:photo.width,height:photo.height,bar:draft.bar,original:store.prefs.original)
                }
                if store.prefs.useTail && !store.prefs.tail.clean.isEmpty { content += "\n" + store.prefs.tail.clean }
                progress = "正在提交"
                let id = try await client.publish(draft,content:content)
                sent = true
                store.drafts.removeAll { $0.id == draft.id }
                store.revision += 1
                dismiss()
                if draft.tid.isEmpty && id.number > 0 { store.path.append(.thread(id,"")) }
                else { store.alert = "发布成功" }
            } catch {
                if store.prefs.rememberDrafts { store.saveDraft(draft) }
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
    @State private var image:PhotosPickerItem?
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
            PhotosPicker(selection:$image,matching:.images) { Label("选择新头像",systemImage:"person.crop.circle") }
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
                            self.avatar = nil; image = nil; store.revision += 1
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
        .sheet(item:$cropping,onDismiss:{ image = nil }) { item in
            AvatarEditor(source:item) { avatar = $0 }
        }
        .task(id:image) {
            if let image {
                decodingAvatar = true
                defer { decodingAvatar = false }
                do {
                    let item = try await Attachment.decode(image,maximum:2048)
                    try Task.checkCancellation(); cropping = item
                }
                catch { message = error.localizedDescription }
            }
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
