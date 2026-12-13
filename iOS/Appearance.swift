import SwiftUI
import SafariServices
import CoreImage

struct ThemeOptions:Codable {
    var red = 0.1, green = 0.45, blue = 0.74
    var opacity = 0.32, blur = 6.0
    var enabled = false, usePicture = false
    var night:NightPalette?
    var pictureDark:Bool?
    var color:Color { Color(red:red,green:green,blue:blue) }
    mutating func set(_ color:Color) {
        var r:CGFloat = 0, g:CGFloat = 0, b:CGFloat = 0, a:CGFloat = 0
        if UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a) {
            red = r; green = g; blue = b; enabled = true
        }
    }
    static var file:URL { URL.applicationSupportDirectory.appending(path:"ReadingBackground.jpg") }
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

private struct ReadingScheme:ViewModifier {
    @EnvironmentObject var store:Store
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceTransparency) var reduce
    func body(content:Content) -> some View {
        let style = store.prefs.theme
        let chosen = (style?.usePicture == true && store.wallpaper != nil && !reduce) ? style?.pictureDark : nil
        content.environment(\.colorScheme,chosen.map { $0 ? .dark : .light } ?? scheme)
    }
}
extension View {
    func readingScheme() -> some View { modifier(ReadingScheme()) }
}

private extension NightPalette {
    func surface(card:Bool) -> Color {
        let rgb = sample(card:card)
        return Color(.sRGB,red:rgb.red,green:rgb.green,blue:rgb.blue)
    }
}

struct ReadingCard:View {
    @EnvironmentObject private var store:Store
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        let night = store.prefs.theme?.night ?? .black
        RoundedRectangle(cornerRadius:18)
            .fill(scheme == .dark ? night.surface(card:true) : Color(uiColor:.systemBackground))
    }
}

struct ReadingBackground:View {
    @EnvironmentObject var store:Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) var reduce
    var grouped = true
    var body:some View {
        let options = store.prefs.theme ?? ThemeOptions()
        let base = scheme == .dark ? (options.night ?? .black).surface(card:false) :
            Color(uiColor:grouped ? .systemGroupedBackground : .systemBackground)
        base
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
    @State private var issue = ""
    @State private var busy = false
    @State private var candidate:WallpaperSelection?
    @State private var showRemote = false
    private var options:Binding<ThemeOptions> {
        Binding(get:{ store.prefs.theme ?? ThemeOptions() },set:{ store.prefs.theme = $0 })
    }
    var body:some View {
        Form {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["TIEBA_PREVIEW"] == "wallpaper" {
                Button("载入裁切样图") {
                    do { candidate = try WallpaperSelection.sample() }
                    catch { issue = error.localizedDescription }
                }.accessibilityIdentifier("wallpaper.fixture")
            }
            #endif
            Section("预览") {
                VStack(alignment:.leading,spacing:12) {
                    Label("贴吧 Lite",systemImage:"bubble.left.and.text.bubble.right.fill").font(.headline).foregroundStyle(.tint)
                    Text("一起聊聊今天的新鲜事").font(.title3.bold())
                    Text("图片仅保存在当前设备。").font(.subheadline).foregroundStyle(.secondary)
                    if let image = store.wallpaper?.cgImage {
                        Text("\(image.width) × \(image.height)").font(.caption.monospacedDigit())
                            .accessibilityIdentifier("wallpaper.saved")
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding()
                .readingScheme().listRowBackground(ReadingBackground(grouped:false).readingScheme())
            }
            Section("主题色") {
                Toggle("使用自定义颜色",isOn:options.enabled)
                ColorPicker("选择颜色",selection:Binding(get:{ options.wrappedValue.color },set:{ color in
                    var style = options.wrappedValue; style.set(color); options.wrappedValue = style
                }),supportsOpacity:false)
                if let image = store.wallpaper {
                    if let picture = image.cgImage {
                        WallpaperSwatches(picture:picture,style:options)
                    }
                    Button("从背景图提取主题色",systemImage:"eyedropper") {
                        if let color = ThemeOptions.extract(image) {
                            var style = options.wrappedValue; style.set(color); options.wrappedValue = style
                        } else { issue = "无法从图片取色" }
                    }
                }
                NavigationLink("查看主题色阶",value:Route.palette).accessibilityIdentifier("theme.palette")
            }
            Section {
                Picker("夜间配色",selection:Binding(get:{ options.wrappedValue.night ?? .black },
                    set:{ options.night.wrappedValue = $0 })) {
                    ForEach(NightPalette.allCases,id:\.self) { tone in
                        Text(tone.label).tag(tone)
                    }
                }.pickerStyle(.segmented).accessibilityIdentifier("theme.night")
                let selected = options.wrappedValue.night ?? .black
                HStack {
                    Image(systemName:"moon.stars.fill")
                    Text(selected.label).font(.subheadline.bold())
                    Spacer()
                }.foregroundStyle(.white).padding(12)
                    .background(selected.surface(card:true),in:RoundedRectangle(cornerRadius:10))
                    .padding(10).listRowBackground(selected.surface(card:false))
            } header: { Text("夜间配色") } footer: {
                Text("深色模式下用于帖子列表、吧页和正文。")
            }
            pictureSettings
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
        }.navigationTitle("颜色与背景")
        .fullScreenCover(item:$candidate) { item in WallpaperEditor(source:item,apply:save) }
        #if DEBUG && targetEnvironment(simulator)
        .onAppear {
            if ProcessInfo.processInfo.environment["TIEBA_PREVIEW"] == "crop" {
                candidate = try? WallpaperSelection.sample()
            }
        }
        #endif
    }
    private func save(_ jpeg:Data) throws {
        guard let image = UIImage(data:jpeg), image.cgImage != nil else { throw Failure("无法读取裁切结果") }
        try FileManager.default.createDirectory(at:URL.applicationSupportDirectory,withIntermediateDirectories:true)
        try jpeg.write(to:ThemeOptions.file,options:[.atomic,.completeFileProtection])
        store.wallpaper = image
        options.usePicture.wrappedValue = true
        issue = ""
    }
    @ViewBuilder private var pictureSettings:some View {
        Section {
            let pickerTitle = store.wallpaper == nil ? "选择背景图" : "更换背景图"
            ImagePickerButton(title:pickerTitle,icon:"photo",busy:$busy,message:$issue) { data in
                let selection = try await WallpaperSelection.local(data)
                try Task.checkCancellation()
                candidate = selection
            }.disabled(showRemote)
            if busy { ProgressView("正在读取图片") }
            Button(showRemote ? "收起推荐壁纸" : "查看推荐壁纸",systemImage:"photo.stack") {
                showRemote.toggle()
            }.disabled(busy)
            if showRemote { WallpaperRecommendations(selection:$candidate) }
        } header: { Text("阅读背景") } footer: {
            Text("打开推荐壁纸时会连接 pages.huanchengfly.top 和 ftp.bmp.ovh。不会发送你的贴吧账号信息。")
        }
        if let image = store.wallpaper?.cgImage {
            Section {
                HStack {
                    Image(decorative:image,scale:1).resizable().scaledToFit().frame(width:58,height:76)
                    Text("当前背景图").font(.subheadline)
                }
                Toggle("显示阅读背景",isOn:options.usePicture)
                Picker("阅读底色",selection:options.pictureDark) {
                    Text("随主题").tag(nil as Bool?)
                    Text("浅色").tag(false as Bool?)
                    Text("深色").tag(true as Bool?)
                }.pickerStyle(.segmented)
                LabeledContent("不透明度",value:"\(Int((options.wrappedValue.opacity*255).rounded())) / 255")
                Slider(value:options.opacity,in:0...1,step:1.0/255).accessibilityLabel("不透明度")
                LabeledContent("模糊半径",value:"\(Int(options.wrappedValue.blur))")
                Slider(value:options.blur,in:0...100,step:1).accessibilityLabel("模糊半径")
                Button("移除背景图",role:.destructive) {
                    do {
                        try FileManager.default.removeItem(at:ThemeOptions.file)
                        store.wallpaper = nil; options.usePicture.wrappedValue = false
                    } catch { issue = error.localizedDescription }
                }.accessibilityIdentifier("wallpaper.remove")
            } footer: {
                Text("底色只在显示背景图时生效。正文区域会减淡图片，系统启用「降低透明度」时自动隐藏。")
            }
        }
    }
}

struct IconSettings:View {
    @Environment(\.scenePhase) private var phase
    @State private var current = UIApplication.shared.alternateIconName
    @State private var updating = false
    @State private var issue = ""
    private enum Choice:String,CaseIterable {
        case main = "AppIcon", themed = "Themed", inverted = "Inverted", classic = "Classic"
        var name:String? { self == .main ? nil : rawValue }
        var label:String {
            switch self {
            case .main: "默认"
            case .themed: "主题"
            case .inverted: "反色"
            case .classic: "经典"
            }
        }
    }
    private func change(to choice:Choice) {
        guard !updating, choice.name != current, UIApplication.shared.supportsAlternateIcons else { return }
        issue = ""
        updating = true
        Task { @MainActor in
            defer { updating = false; current = UIApplication.shared.alternateIconName }
            do { try await UIApplication.shared.setAlternateIconName(choice.name) }
            catch { issue = "更换失败，\(error.localizedDescription)" }
        }
    }
    var body:some View {
        List {
            Section {
                ForEach(Choice.allCases,id:\.self) { choice in
                    Button {
                        change(to:choice)
                    } label: {
                        HStack(spacing:16) {
                            Image(choice.rawValue+"Preview").resizable().scaledToFit().frame(width:56,height:56)
                                .clipShape(.rect(cornerRadius:13))
                                .overlay { RoundedRectangle(cornerRadius:13).stroke(.secondary.opacity(0.18)) }
                            Text(choice.label).foregroundStyle(.primary)
                            Spacer()
                            if choice.name == current { Image(systemName:"checkmark.circle.fill").foregroundStyle(.tint) }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .disabled(updating || !UIApplication.shared.supportsAlternateIcons)
                    .accessibilityAddTraits(choice.name == current ? .isSelected : [])
                }
            } footer: {
                if !UIApplication.shared.supportsAlternateIcons {
                    Text("当前系统不支持更换图标。")
                } else {
                    Text("轻点图标即可更换。主屏幕的外观设置会影响图标的实际显示效果。")
                }
            }
            if updating { ProgressView("正在更换") }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
        }.navigationTitle("应用图标")
        .onChange(of:phase) { _,phase in
            if phase == .active { current = UIApplication.shared.alternateIconName }
        }
    }
}

struct PaletteView:View {
    @EnvironmentObject private var store:Store
    @Environment(\.self) private var environment
    private var palette:ThemePalette {
        let seed = store.prefs.accent.resolve(in:environment)
        return ThemePalette(red:Double(seed.red),green:Double(seed.green),blue:Double(seed.blue))
    }
    var body:some View {
        let colors = palette
        List {
            Text("根据当前主题色生成。轻点色值可复制。").font(.footnote).foregroundStyle(.secondary)
            ForEach(ThemePalette.Group.allCases,id:\.self) { group in
                Section(group.label) {
                    ForEach(ThemePalette.tones,id:\.self) { tone in
                        let sample = colors.swatch(group,tone)
                        HStack {
                            RoundedRectangle(cornerRadius:8)
                                .fill(Color(red:sample.red,green:sample.green,blue:sample.blue))
                                .frame(width:40,height:32)
                                .overlay { RoundedRectangle(cornerRadius:8).stroke(.secondary.opacity(0.18)) }
                            Text(group.rawValue + String(tone)).font(.callout).minimumScaleFactor(0.8)
                            Spacer()
                            Button(sample.hex) { UIPasteboard.general.string = sample.hex }
                                .font(.footnote.monospaced()).buttonStyle(.borderless)
                                .accessibilityHint("复制色值")
                        }
                    }
                }
            }
        }.navigationTitle("主题色阶")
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
