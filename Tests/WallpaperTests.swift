import Foundation
import CoreGraphics
import ImageIO

func testWallpapers() throws {
    let valid = "https://ftp.bmp.ovh/imgs/2021/07/abcd.jpg"
    let bad = ["http://ftp.bmp.ovh/imgs/2021/07/abcd.jpg", valid+"?id=1", valid+"#tag",
               "https://ftp.bmp.ovh.example.org/imgs/2021/07/x.jpg", "https://user@ftp.bmp.ovh/imgs/2021/07/x.jpg",
               "https://ftp.bmp.ovh:8080/imgs/2021/07/x.jpg", "https://ftp.bmp.ovh/imgs/2021/07/../x.jpg",
               "https://ftp.bmp.ovh/imgs/2021/07/%2E%2E.jpg", valid+"\n","file:///tmp/photo.jpg",""]
    precondition(WallpaperCatalog.allowed(valid) && !bad.contains(where:WallpaperCatalog.allowed))
    let mixed = try JSONEncoder().encode(bad+[valid,valid])
    let invalid = try JSONEncoder().encode(bad)
    let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:cache) }
    let result = try WallpaperCatalog.resolve(.success(mixed),cache:cache)
    precondition(!result.offline && result.links.map(\.absoluteString) == [valid])
    let saved = try JSONDecoder().decode([String].self,from:Data(contentsOf:cache))
    precondition(saved == [valid])
    for data in [invalid,Data(),Data("{}".utf8),Data("[]".utf8),Data(repeating:32,count:WallpaperCatalog.limit)+mixed] {
        precondition((try? WallpaperCatalog(data:data)) == nil)
        let fallback = try WallpaperCatalog.resolve(.success(data),cache:cache)
        precondition(fallback.offline && fallback.links == result.links)
    }
    let offline = try WallpaperCatalog.resolve(.failure(URLError(.notConnectedToInternet)),cache:cache)
    precondition(offline.offline && offline.links == result.links)
    precondition((try? WallpaperCatalog.resolve(.failure(CancellationError()),cache:cache)) == nil)
    try invalid.write(to:cache)
    precondition((try? WallpaperCatalog.resolve(.failure(URLError(.timedOut)),cache:cache)) == nil)
    let huge = try JSONEncoder().encode((0...64).map { "https://ftp.bmp.ovh/imgs/2021/07/\($0).jpg" })
    let capped = try WallpaperCatalog(data:huge)
    precondition(capped.links.count == 24)

    let source = CGSize(width:600,height:400)
    let crop = WallpaperCrop(source:source,aspect:0.5)
    precondition(crop.region() == CGRect(x:200,y:0,width:200,height:400))
    precondition(crop.region(drag:CGSize(width:50,height:-50),in:CGSize(width:100,height:200)).minX == 100)
    precondition(WallpaperCrop(source:source,aspect:2,zoom:2).region() == CGRect(x:150,y:125,width:300,height:150))
    precondition(WallpaperCrop(source:.zero,aspect:1).region() == .zero)
    for aspect:CGFloat in [0.42,0.75,1,1.3,2.2] {
        for zoom:CGFloat in [0,1,2.75,5,10] {
            for distance:CGFloat in [-10000,-13,0,23,10000] {
                let model = WallpaperCrop(source:source,aspect:aspect,zoom:zoom)
                let rect = model.region(drag:CGSize(width:distance,height:-distance),in:CGSize(width:80,height:70))
                precondition(CGRect(origin:.zero,size:source).contains(rect) && rect == rect.integral)
                precondition(rect.width > 0 && rect.height > 0 && abs(rect.width/rect.height-aspect) < 0.04)
            }
        }
    }
    let canvas = CGContext(data:nil,width:600,height:400,bitsPerComponent:8,bytesPerRow:0,
        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    canvas.setFillColor(red:0,green:0,blue:1,alpha:1)
    canvas.fill(CGRect(origin:.zero,size:source))
    canvas.setFillColor(red:1,green:0,blue:0,alpha:1)
    canvas.fill(crop.region())
    let original = canvas.makeImage()!
    let encoded = try WallpaperImage.encode(original,region:crop.region())
    let image = try WallpaperImage.decode(encoded,remote:true)
    precondition(image.width == 200 && image.height == 400 && encoded.count <= 512*1024)
    let colors = WallpaperPalette.suggestions(image)
    precondition(colors.first == 0xFF0000 && colors.suffix(5).elementsEqual(WallpaperPalette.presets))
    precondition(Set(colors).count == colors.count)
    precondition((try? WallpaperImage.decode(Data("invalid".utf8))) == nil)
    precondition((try? WallpaperImage.decode(Data(encoded.prefix(10)),remote:true)) == nil)
    precondition((try? WallpaperImage.encode(original,region:.zero)) == nil)
    let sample = NSMutableData()
    let dest = CGImageDestinationCreateWithData(sample,"public.jpeg" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,original,[kCGImagePropertyOrientation:6,
        kCGImagePropertyGPSDictionary:[kCGImagePropertyGPSLatitude:1.1,kCGImagePropertyGPSLatitudeRef:"N"]] as CFDictionary)
    precondition(CGImageDestinationFinalize(dest))
    let upright = try WallpaperImage.decode(sample as Data)
    precondition(upright.width == 400 && upright.height == 600)
    let rotated = try WallpaperImage.encode(upright,region:CGRect(x:0,y:0,width:400,height:600))
    let file = CGImageSourceCreateWithData(rotated as CFData,nil)!
    let tags = CGImageSourceCopyPropertiesAtIndex(file,0,nil) as! [CFString:Any]
    precondition(tags[kCGImagePropertyGPSDictionary] == nil && (tags[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
    print("PASS: wallpaper hosts, directory fallback, crop bounds, JPEG orientation, privacy and colors")
}
