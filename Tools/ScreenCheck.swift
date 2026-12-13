import Foundation
import CoreGraphics
import ImageIO

// A live app process may still be showing only a blank launch frame.
// Ignore both status and tab bars. Require contrast along several rows of the content.
func hasContent(_ file:String) -> Bool {
    let url = URL(fileURLWithPath:file)
    guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
          let image = CGImageSourceCreateImageAtIndex(source,0,nil) else { return false }
    let width = 180, height = 380
    var pixels = [UInt8](repeating:0,count:width * height)
    return pixels.withUnsafeMutableBytes { bytes in
        guard let canvas = CGContext(data:bytes.baseAddress,width:width,height:height,bitsPerComponent:8,
            bytesPerRow:width,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else { return false }
        canvas.interpolationQuality = .high
        canvas.draw(image,in:CGRect(x:0,y:0,width:CGFloat(width),height:CGFloat(height)))
        let samples = bytes.bindMemory(to:UInt8.self)
        var contentRows = 0
        for row in 54..<(height-54) {
            let start = row*width
            let values = samples[(start+5)..<(start+width-5)]
            if let high = values.max(), let low = values.min(), Int(high) - Int(low) > 55 {
                contentRows += 1
            }
        }
        print(url.lastPathComponent,"rows with visible content",contentRows)
        return contentRows >= 8
    }
}

guard CommandLine.arguments.count > 1 else { exit(2) }
for file in CommandLine.arguments.dropFirst() {
    if !hasContent(file) { exit(1) }
}
