import Foundation
import ImageIO
import CoreGraphics

/// Coordinates are in upright source pixels, shared by the preview and JPEG encoder.
struct WallpaperCrop {
    let source:CGSize
    let aspect:CGFloat
    var zoom:CGFloat = 1
    var center:CGPoint = CGPoint(x:0.5,y:0.5)

    func region(drag:CGSize = .zero, in frame:CGSize = .zero) -> CGRect {
        guard source.width >= 1,source.height >= 1,aspect.isFinite,aspect > 0 else { return .zero }
        let factor = min(5,max(1,zoom))
        let w = max(1,(min(source.width,source.height*aspect) / factor).rounded())
        let h = max(1,(min(source.height,source.width/aspect) / factor).rounded())
        let x = center.x*source.width - w/2 - drag.width*w/max(1,frame.width)
        let y = center.y*source.height - h/2 - drag.height*h/max(1,frame.height)
        return CGRect(x:min(source.width-w,max(0,x.rounded())),y:min(source.height-h,max(0,y.rounded())),
                      width:w,height:h)
    }
}

enum WallpaperImage {
    static func decode(_ data:Data,edge:Int = 2400,remote:Bool = false) throws -> CGImage {
        guard !data.isEmpty, data.count <= (remote ? 4 : 48)*1024*1024,
              let src = CGImageSourceCreateWithData(data as CFData,nil),
              let info = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              w > 0,h > 0,w <= 20000,h <= 20000,w*h <= (remote ? 24 : 80)*1_000_000,
              !remote || (CGImageSourceGetType(src) as String? == "public.jpeg" &&
                          CGImageSourceGetStatusAtIndex(src,0) == .statusComplete)
        else { throw Failure("图片尺寸过大或格式无效，请换一张图片") }
        let opts:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:edge,kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceShouldCacheImmediately:true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src,0,opts as CFDictionary) else {
            throw Failure("无法解码背景图")
        }
        return image
    }
    static func encode(_ source:CGImage,region:CGRect) throws -> Data {
        guard region.width > 0,region.height > 0,
              CGRect(x:0,y:0,width:CGFloat(source.width),height:CGFloat(source.height)).contains(region),
              let crop = source.cropping(to:region) else { throw Failure("裁切区域无效") }
        // Encode pixels only. Do not copy EXIF, GPS or orientation tags from the original file.
        var image = crop
        for quality in [0.92,0.82,0.68,0.54,0.8,0.64,0.48,0.32] {
            if quality == 0.8 {
                let scale = min(1,1280 / CGFloat(max(crop.width,crop.height)))
                let w = max(1,Int((CGFloat(crop.width)*scale).rounded()))
                let h = max(1,Int((CGFloat(crop.height)*scale).rounded()))
                guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                    space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { break }
                ctx.interpolationQuality = .high
                ctx.draw(crop,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)))
                guard let smaller = ctx.makeImage() else { break }
                image = smaller
            }
            let buffer = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(buffer,"public.jpeg" as CFString,1,nil) else { break }
            let properties = [kCGImageDestinationLossyCompressionQuality:quality] as CFDictionary
            CGImageDestinationAddImage(dest,image,properties)
            guard CGImageDestinationFinalize(dest) else { break }
            if buffer.length <= 512*1024 { return buffer as Data }
        }
        throw Failure("背景图无法压缩至 512 KB，请放大裁切区域或换一张图片")
    }
}

/// Approximate Android Palette's vibrant, muted and dominant choices in sRGB.
enum WallpaperPalette {
    static let presets = [0x4477E0,0xFF9A9E,0xC51100,0x000000,0x512DA8]
    static func suggestions(_ image:CGImage) -> [Int] {
        let side = 48
        guard let space = CGColorSpace(name:CGColorSpace.sRGB),
              let ctx = CGContext(data:nil,width:side,height:side,bitsPerComponent:8,bytesPerRow:side*4,space:space,
                  bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue),
              let bytes = ctx.data?.assumingMemoryBound(to:UInt8.self) else { return presets }
        defer { withExtendedLifetime(ctx) {} }
        ctx.interpolationQuality = .medium
        ctx.draw(image,in:CGRect(x:0,y:0,width:CGFloat(side),height:CGFloat(side)))
        var counts = [Int:Int]()
        for i in stride(from:0,to:side*side*4,by:4) {
            let r = Int(bytes[i]) >> 4, g = Int(bytes[i+1]) >> 4, b = Int(bytes[i+2]) >> 4
            let key = (r*65536 + g*256 + b)*17
            counts[key,default:0] += 1
        }
        let colors = counts.keys.sorted { a,b in
            let x = counts[a] ?? 0, y = counts[b] ?? 0
            return x == y ? a < b : x > y
        }
        var vibrant:Int?, muted:Int?, dominant:Int?
        for rgb in colors {
            let r = rgb >> 16, g = rgb >> 8 & 255, b = rgb & 255
            let high = max(r,g,b), low = min(r,g,b)
            let sum = high + low
            guard sum > 26,sum < 484 else { continue }
            if dominant == nil { dominant = rgb }
            guard (153...357).contains(sum) else { continue }
            let saturation = Double(high-low) / Double(min(sum,510-sum))
            if vibrant == nil,saturation >= 0.35 { vibrant = rgb }
            if muted == nil,saturation < 0.35 { muted = rgb }
        }
        var seen = Set<Int>()
        return ([vibrant,muted,dominant].compactMap { $0 } + presets).filter { seen.insert($0).inserted }
    }
}

struct WallpaperCatalog {
    // LiteApiInterface.kt currently redirects through HTTP. Use the HTTPS destination directly.
    static let endpoint = URL(string:"https://pages.huanchengfly.top/TiebaLite/wallpapers.json")!
    static let limit = 32*1024
    let links:[URL]
    let offline:Bool

    static func allowed(_ value:String) -> Bool {
        value.utf8.count <= 120 &&
            value.range(of:#"\Ahttps://ftp\.bmp\.ovh/imgs/[0-9]{4}/[0-9]{2}/[a-zA-Z0-9_-]{1,64}\.jpg\z"#,
                        options:.regularExpression) != nil
    }
    init(data:Data,offline:Bool = false) throws {
        guard data.count <= Self.limit,let strings = try? JSONDecoder().decode([String].self,from:data) else {
            throw Failure("推荐壁纸目录无效")
        }
        var seen = Set<String>()
        let result = strings.compactMap { value -> URL? in
            guard Self.allowed(value),seen.insert(value).inserted else { return nil }
            return URL(string:value)
        }
        guard !result.isEmpty else { throw Failure("暂无可用的推荐壁纸") }
        self.links = Array(result.prefix(24))
        self.offline = offline
    }
    static func resolve(_ result:Result<Data,Error>,cache:URL) throws -> WallpaperCatalog {
        do {
            let data = try result.get()
            let fresh = try WallpaperCatalog(data:data)
            let safe = try JSONEncoder().encode(fresh.links.map(\.absoluteString))
            try? safe.write(to:cache,options:.atomic)
            return fresh
        } catch {
            guard !(error is CancellationError),
                  let saved = try? Data(contentsOf:cache,options:.mappedIfSafe),
                  let prior = try? WallpaperCatalog(data:saved,offline:true) else { throw error }
            return prior
        }
    }
}

/// This session never handles community credentials, shared cookies, redirects or disk HTTP caches.
actor WallpaperLibrary {
    static let shared = WallpaperLibrary()
    private let session:URLSession
    private let memory = NSCache<NSURL,NSData>()
    private let file = URL.cachesDirectory.appending(path:"TiebaWallpapers.json")
    private var generation = 0

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 24
        config.httpMaximumConnectionsPerHost = 3
        session = URLSession(configuration:config,delegate:NoRedirects(),delegateQueue:nil)
        memory.totalCostLimit = 12*1024*1024
    }
    func clear() throws {
        generation += 1
        memory.removeAllObjects()
        if FileManager.default.fileExists(atPath:file.path) { try FileManager.default.removeItem(at:file) }
    }
    private func read(_ url:URL,catalog:Bool) async throws -> Data {
        guard catalog ? url == WallpaperCatalog.endpoint : WallpaperCatalog.allowed(url.absoluteString)
        else { throw Failure("不支持此壁纸来源") }
        let maxBytes = catalog ? WallpaperCatalog.limit : 4*1024*1024
        var request = URLRequest(url:url)
        request.httpShouldHandleCookies = false
        request.setValue("TiebaLite/1.9.1 (iPhone; iOS 27.0)",forHTTPHeaderField:"User-Agent")
        let (stream,response) = try await session.bytes(for:request)
        defer { stream.task.cancel() }
        guard let http = response as? HTTPURLResponse,http.statusCode == 200,response.url == url,
              response.expectedContentLength <= Int64(maxBytes),
              catalog || response.mimeType == "image/jpeg" else { throw Failure("壁纸服务返回了无效内容") }
        var data = Data()
        for try await byte in stream {
            guard data.count < maxBytes else { throw Failure("壁纸文件过大") }
            if data.count % 16384 == 0 { try Task.checkCancellation() }
            data.append(byte)
        }
        return data
    }
    func catalog() async throws -> WallpaperCatalog {
        let start = generation
        let result:Result<Data,Error>
        do { result = .success(try await read(WallpaperCatalog.endpoint,catalog:true)) }
        catch { result = .failure(error) }
        guard generation == start,!Task.isCancelled else { throw CancellationError() }
        return try WallpaperCatalog.resolve(result,cache:file)
    }
    func image(_ url:URL,edge:Int = 2400) async throws -> CGImage {
        let start = generation
        let data:Data
        if let hit = memory.object(forKey:url as NSURL) {
            data = hit as Data
        } else {
            data = try await read(url,catalog:false)
        }
        guard generation == start,!Task.isCancelled else { throw CancellationError() }
        let image = try WallpaperImage.decode(data,edge:edge,remote:true)
        memory.setObject(data as NSData,forKey:url as NSURL,cost:data.count)
        return image
    }
}
