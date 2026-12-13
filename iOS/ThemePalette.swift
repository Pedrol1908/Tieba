import Foundation

/// Static reading surfaces from app/src/main/res/values/colors.xml.
enum NightPalette:String,CaseIterable,Codable {
    case blue = "blue_dark", grey = "grey_dark", black = "amoled_dark"
    var label:String {
        switch self {
        case .blue: "静谧蓝"
        case .grey: "深邃灰"
        case .black: "纯黑"
        }
    }
    var colors:(background:Int,card:Int) {
        switch self {
        case .blue: (0x17212B,0x202B37)
        case .grey: (0x202020,0x2A2A2A)
        case .black: (0x000000,0x101010)
        }
    }
    func sample(card:Bool) -> ThemePalette.Sample {
        let rgb = card ? colors.card : colors.background
        return .init(red:Double(rgb >> 16)/255,green:Double(rgb >> 8 & 255)/255,blue:Double(rgb & 255)/255)
    }
}

/// The upstream five ranges use the same CIE L* stops. Derive the hue from the
/// resolved app accent in sRGB because iOS does not expose Android's system palette.
struct ThemePalette {
    static let tones = [100,99,95,90,80,70,60,50,40,30,20,10,0]
    enum Group:String,CaseIterable {
        case primary, secondary, tertiary, neutral, neutralVariant
        var label:String {
            switch self {
            case .primary: "主色"
            case .secondary: "辅助色"
            case .tertiary: "点缀色"
            case .neutral: "中性色"
            case .neutralVariant: "中性色变体"
            }
        }
    }
    struct Sample {
        let red, green, blue:Double
        var hex:String {
            [red,green,blue].reduce("#") { $0 + String(format:"%02X",Int(($1 * 255).rounded())) }
        }
    }
    private let hue, chroma:Double
    init(red:Double,green:Double,blue:Double) {
        func linear(_ component:Double) -> Double {
            let c = min(1,max(0,component))
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055,2.4)
        }
        func light(_ t:Double) -> Double {
            t > 216.0/24389 ? cbrt(t) : (24389.0/27*t + 16)/116
        }
        let r = linear(red), g = linear(green), b = linear(blue)
        let x = light((0.4124564*r + 0.3575761*g + 0.1804375*b) / 0.95047)
        let y = light(0.2126729*r + 0.7151522*g + 0.0721750*b)
        let z = light((0.0193339*r + 0.1191920*g + 0.9503041*b) / 1.08883)
        let a = 500*(x-y), other = 200*(y-z)
        hue = atan2(other,a)
        let amount = hypot(a,other)
        chroma = amount < 0.01 ? 0 : amount
    }
    func swatch(_ group:Group,_ tone:Int) -> Sample {
        if tone <= 0 { return Sample(red:0,green:0,blue:0) }
        if tone >= 100 { return Sample(red:1,green:1,blue:1) }
        let angle = hue + (group == .tertiary ? Double.pi/3 : 0)
        let target:Double
        switch group {
        case .primary: target = chroma
        case .secondary: target = min(chroma*0.5,16)
        case .tertiary: target = min(chroma*0.75,32)
        case .neutral: target = min(chroma*0.1,4)
        case .neutralVariant: target = min(chroma*0.2,8)
        }
        func inverse(_ t:Double) -> Double {
            t > 6.0/29 ? t*t*t : (116*t-16)*27/24389
        }
        func encode(_ c:Double) -> Double {
            let v = max(0,min(c,1))
            return v <= 0.0031308 ? 12.92*v : 1.055*pow(v,1.0/2.4)-0.055
        }
        let t = (Double(tone)+16)/116
        let y = inverse(t)
        var low = 0.0, high = target
        var result = Sample(red:encode(y),green:encode(y),blue:encode(y))
        // Reduce chroma until the requested lightness fits inside the sRGB gamut.
        for step in 0..<13 {
            let amount = step == 0 ? target : (low+high)/2
            let x = 0.95047*inverse(t + amount*cos(angle)/500)
            let z = 1.08883*inverse(t - amount*sin(angle)/200)
            let r = 3.2404542*x - 1.5371385*y - 0.4985314*z
            let g = -0.9692660*x + 1.8760108*y + 0.0415560*z
            let b = 0.0556434*x - 0.2040259*y + 1.0572252*z
            if min(r,g,b) >= 0 && max(r,g,b) <= 1 {
                result = Sample(red:encode(r),green:encode(g),blue:encode(b))
                if step == 0 { break }
                low = amount
            } else { high = amount }
        }
        return result
    }
}
