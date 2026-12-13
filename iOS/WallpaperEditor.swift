import SwiftUI

struct WallpaperSelection:Identifiable {
    let id = UUID()
    let image:CGImage
    var size:CGSize { CGSize(width:CGFloat(image.width),height:CGFloat(image.height)) }
    static func local(_ data:Data) async throws -> WallpaperSelection {
        WallpaperSelection(image:try WallpaperImage.decode(data))
    }
    func jpeg(_ region:CGRect) async throws -> Data { try WallpaperImage.encode(image,region:region) }
}

struct WallpaperEditor:View {
    let source:WallpaperSelection
    let apply:(Data) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var zoom:CGFloat = 1
    @State private var center = CGPoint(x:0.5,y:0.5)
    @State private var grid = true
    @State private var saving = false
    @State private var issue = ""
    @GestureState private var pinch:CGFloat = 1
    @GestureState private var drag = CGSize.zero
    private var scale:CGFloat { min(5,max(1,zoom*pinch)) }
    private func crop(_ aspect:CGFloat) -> WallpaperCrop {
        WallpaperCrop(source:source.size,aspect:aspect,zoom:scale,center:center)
    }
    private func preview(_ aspect:CGFloat) -> some View {
        GeometryReader { box in
            let w = max(1,min(box.size.width,box.size.height*aspect))
            let viewport = CGSize(width:w,height:w/aspect)
            let rect = crop(aspect).region(drag:drag,in:viewport)
            let sx = w/rect.width, sy = viewport.height/rect.height
            Color.black
                .frame(width:w,height:viewport.height)
                .overlay(alignment:.topLeading) {
                    Image(decorative:source.image,scale:1).resizable()
                        .frame(width:source.size.width*sx,height:source.size.height*sy)
                        .offset(x:-rect.minX*sx,y:-rect.minY*sy)
                }
                .clipped()
                .overlay {
                    if grid {
                        Path { path in
                            for t:CGFloat in [1/3,2/3] {
                                path.move(to:CGPoint(x:t*w,y:0))
                                path.addLine(to:CGPoint(x:t*w,y:viewport.height))
                                path.move(to:CGPoint(x:0,y:t*viewport.height))
                                path.addLine(to:CGPoint(x:w,y:t*viewport.height))
                            }
                        }.stroke(.white.opacity(0.75),lineWidth:0.75)
                        Rectangle().strokeBorder(.white,lineWidth:1.5)
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture().updating($drag) { value,state,_ in state = value.translation }
                    .onEnded { value in
                        let r = crop(aspect).region(drag:value.translation,in:viewport)
                        center = CGPoint(x:r.midX/source.size.width,y:r.midY/source.size.height)
                    })
                .simultaneousGesture(MagnifyGesture().updating($pinch) { value,state,_ in state = value.magnification }
                    .onEnded { value in zoom = min(5,max(1,zoom*value.magnification)) })
                .accessibilityElement(children:.ignore).accessibilityLabel("裁切预览")
                .accessibilityValue("\(Int(rect.minX)),\(Int(rect.minY)) · \(Int(rect.width)) × \(Int(rect.height))")
                .accessibilityIdentifier("wallpaper.crop")
                .frame(width:box.size.width,height:box.size.height)
        }
    }
    private var controls:some View {
        VStack(spacing:12) {
            HStack {
                Image(systemName:"minus.magnifyingglass")
                Slider(value:$zoom,in:1...5,step:0.05).accessibilityLabel("缩放图片")
                    .accessibilityIdentifier("wallpaper.zoom")
                Text("\(scale,specifier:"%.2f")×").font(.callout.monospacedDigit())
            }
            HStack {
                Button(grid ? "隐藏网格" : "显示网格",systemImage:"grid") { grid.toggle() }
                Spacer()
                Button("还原",systemImage:"arrow.counterclockwise") {
                    zoom = 1; center = CGPoint(x:0.5,y:0.5)
                }.accessibilityIdentifier("wallpaper.reset")
            }.font(.subheadline)
            Text("拖动或捏合调整画面，按当前窗口比例裁切。").font(.footnote).foregroundStyle(.secondary)
        }
    }
    var body:some View {
        GeometryReader { window in
            let width = window.size.width + window.safeAreaInsets.leading + window.safeAreaInsets.trailing
            let height = window.size.height + window.safeAreaInsets.top + window.safeAreaInsets.bottom
            let aspect = max(1,width)/max(1,height)
            NavigationStack {
                Group {
                    if aspect > 1.2 {
                        HStack(spacing:20) {
                            preview(aspect)
                            ScrollView { controls }.frame(maxWidth:min(window.size.width*0.42,340))
                        }
                    } else {
                        VStack(spacing:18) { preview(aspect); controls.frame(maxWidth:480) }
                    }
                }
                .padding().disabled(saving)
                .navigationTitle("裁切背景图").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) {
                        Button("取消") { dismiss() }.disabled(saving).accessibilityIdentifier("wallpaper.cancel")
                    }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("使用") { save(crop(aspect).region()) }
                            .disabled(saving).accessibilityIdentifier("wallpaper.apply")
                    }
                }
                .overlay { if saving { ProgressView("正在保存").padding().background(.regularMaterial,in:.rect(cornerRadius:18)) } }
                .alert("无法保存",isPresented:Binding(get:{ !issue.isEmpty },set:{ if !$0 { issue = "" } })) {
                    Button("好") { issue = "" }
                } message: { Text(issue) }
            }
        }.interactiveDismissDisabled(saving)
    }
    private func save(_ region:CGRect) {
        guard !saving else { return }
        saving = true
        Task { @MainActor in
            defer { saving = false }
            do {
                let data = try await source.jpeg(region)
                try Task.checkCancellation()
                try apply(data)
                dismiss()
            } catch { issue = error.localizedDescription }
        }
    }
}

struct WallpaperRecommendations:View {
    @Binding var selection:WallpaperSelection?
    @State private var reload = 0
    @State private var directory:WallpaperCatalog?
    @State private var issue = ""
    @State private var chosen:URL?
    @State private var reading = false

    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if let directory {
                if directory.offline { Text("目录更新失败，正在使用上次的列表。图片可能需要联网。").font(.footnote) }
                ScrollView(.horizontal) {
                    LazyHStack(spacing:12) {
                        ForEach(Array(directory.links.enumerated()),id:\.element) { index,url in
                            WallpaperTile(index:index,url:url) { issue = ""; chosen = url }
                        }
                    }
                }.frame(height:172).disabled(chosen != nil)
            }
            if reading || chosen != nil {
                ProgressView(chosen == nil ? "正在获取目录" : "正在读取图片")
            } else {
                if !issue.isEmpty { Text(issue).font(.footnote).foregroundStyle(.red) }
                Button("刷新推荐壁纸",systemImage:"arrow.clockwise") { reload += 1 }.buttonStyle(.borderless)
            }
        }
        .task(id:reload) {
            reading = true; issue = ""
            do {
                let list = try await WallpaperLibrary.shared.catalog()
                try Task.checkCancellation()
                directory = list
            } catch { if !Task.isCancelled { issue = error.localizedDescription } }
            if !Task.isCancelled { reading = false }
        }
        .task(id:chosen) {
            guard let chosen else { return }
            defer { self.chosen = nil }
            do {
                let image = try await WallpaperLibrary.shared.image(chosen)
                try Task.checkCancellation()
                selection = WallpaperSelection(image:image)
            } catch { if !Task.isCancelled { issue = error.localizedDescription } }
        }
    }
}

private struct WallpaperTile:View {
    let index:Int
    let url:URL
    let select:()->Void
    @State private var thumbnail:CGImage?
    @State private var retry = 0
    @State private var failed = false
    var body:some View {
        Button {
            if failed { retry += 1 }
            else if thumbnail != nil { select() }
        } label: {
            ZStack {
                Color.secondary.opacity(0.1)
                if let thumbnail {
                    Image(decorative:thumbnail,scale:1).resizable().scaledToFill()
                } else if failed {
                    Label("重试",systemImage:"arrow.clockwise").font(.footnote)
                } else { ProgressView() }
            }.frame(width:94,height:164).clipShape(.rect(cornerRadius:12))
        }.buttonStyle(.borderless)
        .accessibilityLabel(failed ? "重新加载壁纸 \(index+1)" : "推荐壁纸 \(index+1)")
        .task(id:retry) {
            guard thumbnail == nil else { return }
            failed = false
            do {
                let image = try await WallpaperLibrary.shared.image(url,edge:480)
                try Task.checkCancellation()
                thumbnail = image
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

struct WallpaperSwatches:View {
    let picture:CGImage
    @Binding var style:ThemeOptions
    @State private var colors = WallpaperPalette.presets
    var body:some View {
        ScrollView(.horizontal) {
            HStack(spacing:12) {
                ForEach(colors,id:\.self) { rgb in
                    let r = Double(rgb >> 16)/255, g = Double(rgb >> 8 & 255)/255, b = Double(rgb & 255)/255
                    let chosen = style.enabled && abs(r-style.red)+abs(g-style.green)+abs(b-style.blue) < 0.001
                    Button {
                        var updated = style
                        updated.red = r; updated.green = g; updated.blue = b; updated.enabled = true
                        style = updated
                    } label: {
                        Circle().fill(Color(.sRGB,red:r,green:g,blue:b)).frame(width:38,height:38)
                            .overlay { Circle().stroke(.secondary.opacity(0.4),lineWidth:1) }
                            .padding(3).overlay { if chosen { Circle().stroke(.primary,lineWidth:2) } }
                    }.buttonStyle(.borderless)
                    .accessibilityLabel(String(format:"主题色 #%06X",rgb))
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }.padding(2)
        }.scrollIndicators(.hidden)
        .task(id:ObjectIdentifier(picture)) { colors = WallpaperPalette.suggestions(picture) }
    }
}

#if DEBUG && targetEnvironment(simulator)
extension WallpaperSelection {
    static func sample() throws -> WallpaperSelection {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = true
        let data = UIGraphicsImageRenderer(size:CGSize(width:960,height:1280),format:format).jpegData(withCompressionQuality:0.9) { canvas in
            for (i,color) in [UIColor.systemIndigo,.systemBlue,.systemTeal,.systemOrange].enumerated() {
                color.setFill()
                canvas.fill(CGRect(x:0,y:CGFloat(i)*320,width:960,height:320))
            }
            UIColor.white.setFill()
            canvas.cgContext.fillEllipse(in:CGRect(x:315,y:290,width:330,height:330))
            UIColor.systemYellow.setFill()
            canvas.cgContext.fillEllipse(in:CGRect(x:430,y:740,width:220,height:220))
        }
        return WallpaperSelection(image:try WallpaperImage.decode(data))
    }
}
#endif
