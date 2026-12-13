import SwiftUI
import CryptoKit
import ImageIO

@MainActor enum Emoticons {
    private static var labels = Local.read("emoteNames",[String:String]())
    private static var icons = [String:UIImage]()
    static var options:[Emote] {
        Emote.catalog.compactMap { item in
            let name = item.name.or(labels[item.id] ?? "")
            guard !name.isEmpty else { return nil }
            return Emote(id:item.id,name:name,data:item.data)
        }
    }
    static func icon(_ id:String) -> UIImage? {
        if let existing = icons[id] { return existing }
        guard let bytes = Emote.byID[id]?.data, let image = UIImage(data:bytes) else { return nil }
        icons[id] = image
        return image
    }
    static func learn(_ parts:[Segment]) async -> Bool {
        var changed = false, loaded = false
        for segment in parts {
            let id = segment.emote, name = segment.label
            guard let item = Emote.byID[id], !Task.isCancelled else { continue }
            if item.name.isEmpty && labels[id] == nil && !name.isEmpty && name.count <= 20 &&
                !name.contains(where:{ "(),\n".contains($0) }) {
                labels[id] = name; changed = true
            }
            if icon(id) == nil, let url = item.url, let value = try? await Pictures.image(url,size:108) {
                icons[id] = value
                loaded = true
            }
        }
        if changed { Local.save("emoteNames",labels) }
        return loaded
    }
    static func inline(_ id:String, points:CGFloat) -> Image? {
        guard let source = icon(id), let cg = source.cgImage else { return nil }
        let image = UIImage(cgImage:cg,scale:CGFloat(cg.width)/max(1,points),orientation:.up)
        return Image(uiImage:image).renderingMode(.original)
    }
}

struct SavedSticker: Identifiable {
    let url:URL
    var id:String { url.lastPathComponent }
    private static var folder:URL { URL.applicationSupportDirectory.appending(path:"Stickers",directoryHint:.isDirectory) }
    static func list() -> [SavedSticker] {
        let files = (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.creationDateKey])) ?? []
        return files.filter { $0.pathExtension == "png" }.sorted {
            let left = try? $0.resourceValues(forKeys:[.creationDateKey]).creationDate
            let right = try? $1.resourceValues(forKeys:[.creationDateKey]).creationDate
            return (left ?? .distantPast) > (right ?? .distantPast)
        }.map { SavedSticker(url:$0) }
    }
    static func add(_ url:URL) async throws {
        let photo = try await Pictures.image(url,size:1024)
        guard let data = photo.pngData() else { throw Failure("无法转换这张图片") }
        let key = SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let target = folder.appending(path:key+".png")
        if !FileManager.default.fileExists(atPath:target.path) {
            try data.write(to:target,options:[.atomic,.completeFileProtection])
        }
    }
    func remove() throws { try FileManager.default.removeItem(at:url) }
    func thumbnail() async -> UIImage? {
        guard let data = try? Data(contentsOf:url), let source = CGImageSourceCreateWithData(data as CFData,nil) else { return nil }
        let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:180]
        return CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary).map { UIImage(cgImage:$0) }
    }
}

private struct StickerButton:View {
    let sticker:SavedSticker
    let insert:()->Void
    let remove:()->Void
    @State private var preview:UIImage?
    var body:some View {
        Button(action:insert) {
            Group {
                if let preview { Image(uiImage:preview).resizable().scaledToFit() }
                else { ProgressView() }
            }.frame(maxWidth:.infinity).frame(height:62)
        }.buttonStyle(.borderless).accessibilityLabel("添加收藏的表情")
        .contextMenu { Button("移除收藏",systemImage:"trash",role:.destructive,action:remove) }
        .task(id:sticker.id) { preview = await sticker.thumbnail() }
    }
}

struct EmoticonPanel:View {
    let addCode:(String)->Void
    let addSticker:(SavedSticker)->Void
    @State private var selected = 0
    @State private var stickers = SavedSticker.list()
    @State private var failure = ""
    var body:some View {
        VStack(spacing:12) {
            Picker("表情",selection:$selected) {
                Text("默认").tag(0)
                Text("收藏").tag(1)
            }.pickerStyle(.segmented)
            if selected == 0 {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:40))],spacing:6) {
                    ForEach(Emoticons.options) { item in
                        Button { addCode(item.code) } label: {
                            Group {
                                if let icon = Emoticons.icon(item.id) {
                                    Image(uiImage:icon).resizable().scaledToFit()
                                } else {
                                    RemoteImage(url:item.url,size:108)
                                        .overlay(alignment:.bottom) { Text(item.name).font(.caption2).background(.thinMaterial) }
                                }
                            }.frame(width:35,height:35).padding(4)
                        }.buttonStyle(.borderless).accessibilityLabel(item.name)
                    }
                }
            } else if stickers.isEmpty {
                Text("打开帖子中的大图，轻点「收藏表情」即可添加。").foregroundStyle(.secondary).font(.footnote)
            } else {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:70))]) {
                    ForEach(stickers) { item in
                        StickerButton(sticker:item,insert:{ addSticker(item) },remove:{
                            do { try item.remove(); stickers.removeAll { $0.id == item.id } }
                            catch { failure = error.localizedDescription }
                        })
                    }
                }
                Text("长按移除收藏。收藏保存在这台设备上，发送时上传静态图片。").font(.caption).foregroundStyle(.secondary)
            }
            if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
        }
    }
}
