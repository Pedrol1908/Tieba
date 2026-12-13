import SwiftUI
import PhotosUI
import SafariServices
import ImageIO
import CoreImage

struct ThemeOptions:Codable {
    var red = 0.1, green = 0.45, blue = 0.74
    var opacity = 0.32, blur = 6.0
    var enabled = false, usePicture = false
    var color:Color { Color(red:red,green:green,blue:blue) }
    mutating func set(_ color:Color) {
        var r:CGFloat = 0, g:CGFloat = 0, b:CGFloat = 0, a:CGFloat = 0
        if UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a) {
            red = r; green = g; blue = b; enabled = true
        }
    }
    static var file:URL { URL.applicationSupportDirectory.appending(path:"ReadingBackground.jpg") }
    static func decode(_ data:Data) async throws -> Data {
        let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:1600,kCGImageSourceCreateThumbnailWithTransform:true]
        guard let source = CGImageSourceCreateWithData(data as CFData,nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),
              let jpeg = UIImage(cgImage:image).jpegData(compressionQuality:0.85) else { throw Failure("无法读取这张图片") }
        return jpeg
    }
    static func extract(_ image:UIImage) -> Color? {
        guard let input = CIImage(image:image), let filter = CIFilter(name:"CIAreaAverage",
            parameters:[kCIInputImageKey:input,kCIInputExtentKey:CIVector(cgRect:input.extent)]),
            let pixel = filter.outputImage else { return nil }
        var rgba = [UInt8](repeating:0,count:4)
        let context = CIContext(options:[.workingColorSpace:NSNull()])
        context.render(pixel,toBitmap:&rgba,rowBytes:4,bounds:CGRect(x:0,y:0,width:1,height:1),
                       format:.RGBA8,colorSpace:CGColorSpaceCreateDeviceRGB())
        let base = UIColor(red:CGFloat(rgba[0])/255,green:CGFloat(rgba[1])/255,blue:CGFloat(rgba[2])/255,alpha:1)
        var h:CGFloat = 0, s:CGFloat = 0, b:CGFloat = 0, a:CGFloat = 0
        guard base.getHue(&h,saturation:&s,brightness:&b,alpha:&a) else { return nil }
        return Color(hue:h,saturation:max(0.45,s),brightness:min(0.78,max(0.50,b)))
    }
}

struct ReadingBackground:View {
    @EnvironmentObject var store:Store
    @Environment(\.accessibilityReduceTransparency) var reduce
    var grouped = true
    var body:some View {
        let options = store.prefs.theme ?? ThemeOptions()
        Color(grouped ? .systemGroupedBackground : .systemBackground)
            .overlay {
                if options.usePicture, let image = store.wallpaper, !reduce {
                    GeometryReader { box in
                        Image(uiImage:image).resizable().scaledToFill()
                            .frame(width:box.size.width,height:box.size.height)
                            .blur(radius:options.blur,opaque:true).clipped()
                            .opacity(grouped ? options.opacity : options.opacity * 0.50)
                    }
                }
            }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ThemeView:View {
    @EnvironmentObject var store:Store
    @State private var item:PhotosPickerItem?
    @State private var issue = ""
    @State private var busy = false
    private var options:Binding<ThemeOptions> {
        Binding(get:{ store.prefs.theme ?? ThemeOptions() },set:{ store.prefs.theme = $0 })
    }
    var body:some View {
        Form {
            Section("预览") {
                VStack(alignment:.leading,spacing:12) {
                    Label("贴吧 Lite",systemImage:"bubble.left.and.text.bubble.right.fill").font(.headline).foregroundStyle(.tint)
                    Text("一起聊聊今天的新鲜事").font(.title3.bold())
                    Text("图片仅保存在当前设备。").font(.subheadline).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading).padding()
                .listRowBackground(ReadingBackground(grouped:false))
            }
            Section("主题色") {
                Toggle("使用自定义颜色",isOn:options.enabled)
                ColorPicker("选择颜色",selection:Binding(get:{ options.wrappedValue.color },set:{ color in
                    var style = options.wrappedValue; style.set(color); options.wrappedValue = style
                }),supportsOpacity:false)
                if let image = store.wallpaper {
                    Button("从背景图提取主题色",systemImage:"eyedropper") {
                        if let color = ThemeOptions.extract(image) {
                            var style = options.wrappedValue; style.set(color); options.wrappedValue = style
                        } else { issue = "无法从图片取色" }
                    }
                }
            }
            Section {
                let pickerTitle = store.wallpaper == nil ? "选择背景图" : "更换背景图"
                PhotosPicker(selection:$item,matching:.images) {
                    Label(pickerTitle,systemImage:"photo")
                }.disabled(busy)
                if busy { ProgressView("正在保存") }
                if store.wallpaper != nil {
                    Toggle("显示阅读背景",isOn:options.usePicture)
                    LabeledContent("不透明度",value:"\(Int(options.wrappedValue.opacity*100))%")
                    Slider(value:options.opacity,in:0.05...0.7,step:0.05)
                    LabeledContent("模糊半径",value:"\(Int(options.wrappedValue.blur))")
                    Slider(value:options.blur,in:0...30,step:1)
                    Button("移除背景图",role:.destructive) {
                        do {
                            try FileManager.default.removeItem(at:ThemeOptions.file)
                            store.wallpaper = nil; options.usePicture.wrappedValue = false
                        } catch { issue = error.localizedDescription }
                    }
                }
            } header: { Text("阅读背景") } footer: {
                Text("用于帖子列表和正文。启用系统的「降低透明度」时自动隐藏。")
            }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
        }.navigationTitle("颜色与背景")
        .task(id:item) {
            guard let item else { return }
            busy = true; issue = ""
            defer { busy = false; self.item = nil }
            do {
                guard let data = try await item.loadTransferable(type:Data.self) else { throw Failure("无法获取图片") }
                let jpeg = try await ThemeOptions.decode(data)
                try Task.checkCancellation()
                try FileManager.default.createDirectory(at:URL.applicationSupportDirectory,withIntermediateDirectories:true)
                try jpeg.write(to:ThemeOptions.file,options:[.atomic,.completeFileProtection])
                store.wallpaper = UIImage(data:jpeg); options.usePicture.wrappedValue = true
            } catch { if !Task.isCancelled { issue = error.localizedDescription } }
        }
    }
}

struct BrowserPage:Identifiable {
    let url:URL
    var id:URL { url }
}
struct BrowserView:UIViewControllerRepresentable {
    let page:BrowserPage
    func makeUIViewController(context:Context) -> SFSafariViewController {
        SFSafariViewController(url:page.url)
    }
    func updateUIViewController(_ controller:SFSafariViewController,context:Context) {}
}
